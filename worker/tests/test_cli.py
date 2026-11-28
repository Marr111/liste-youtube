from __future__ import annotations

from pathlib import Path

from wlsorter.cli import main
from wlsorter.db import StateStore


def test_init_persists_local_paths_and_status_and_export_work(
    tmp_path: Path, capsys
) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    init_args = [
        "--data-dir",
        str(data_dir),
        "--database",
        str(database),
        "--sync-root",
        str(sync_root),
    ]

    assert main([*init_args, "init"]) == 0
    config = (data_dir / "config.json").read_text(encoding="utf-8")
    assert str(database) in config
    assert str(sync_root) in config
    assert main(["--data-dir", str(data_dir), "status"]) == 0
    assert "Operations: 0" in capsys.readouterr().out
    assert main(["--data-dir", str(data_dir), "export"]) == 0
    assert capsys.readouterr().out == '{"records":[]}\n'
    assert (sync_root / "devices" / "pc-worker" / "meta.json").is_file()
    assert not list(sync_root.rglob("*.sqlite3"))


def test_init_refuses_repository_and_sync_root_overlap(tmp_path: Path) -> None:
    project_root = Path(__file__).resolve().parents[2]
    database = tmp_path / "local.sqlite3"
    assert main(
        [
            "--data-dir",
            str(tmp_path / "data"),
            "--database",
            str(database),
            "--sync-root",
            str(project_root),
            "init",
        ]
    ) == 2
    assert main(
        [
            "--data-dir",
            str(tmp_path / "data"),
            "--database",
            str(project_root / "illegal.sqlite3"),
            "--sync-root",
            str(tmp_path / "sync"),
            "init",
        ]
    ) == 2
    assert not database.exists()


def test_local_sqlite_search_indexes_video_title_and_channel(tmp_path: Path) -> None:
    operation = {
        "v": 1,
        "op": "01J00000000000000000000024",
        "dev": "pc-worker",
        "hlc": "0000000000001300-0000-pc-worker",
        "e": "video",
        "id": "dQw4w9WgXcQ",
        "f": {"title": "Cucina mediterranea", "channel_name": "Ricette facili"},
    }
    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations([operation])
        assert store.search_videos("mediterranea") == ["dQw4w9WgXcQ"]
        assert store.search_videos("Ricette") == ["dQw4w9WgXcQ"]


def test_ingest_ids_command_works_offline_and_is_idempotent(tmp_path: Path, capsys) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    init_args = [
        "--data-dir",
        str(data_dir),
        "--database",
        str(database),
        "--sync-root",
        str(sync_root),
    ]
    assert main([*init_args, "init"]) == 0
    capsys.readouterr()
    ingest_args = [
        *init_args,
        "ingest",
        "ids",
        "https://youtu.be/AbCdEfGh123?feature=shared",
    ]
    assert main(ingest_args) == 0
    assert "New journal operations: 2" in capsys.readouterr().out
    assert main(ingest_args) == 0
    assert "New journal operations: 0" in capsys.readouterr().out
    with StateStore(database) as store:
        assert store.known_video_ids() == {"AbCdEfGh123"}


def test_doctor_is_offline_and_does_not_read_cookie_content(tmp_path: Path, capsys) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    assert main(
        [
            "--data-dir",
            str(data_dir),
            "--database",
            str(database),
            "--sync-root",
            str(sync_root),
            "init",
        ]
    ) == 0
    capsys.readouterr()
    assert main(["--data-dir", str(data_dir), "doctor"]) == 0
    output = capsys.readouterr().out
    assert "Cookie source" in output
    assert "no browser database or cookie contents were read" in output


def test_deleted_video_state_excluded_from_active_queries(tmp_path: Path) -> None:
    operations = [
        {
            "v": 1,
            "op": "01J00000000000000000000031",
            "dev": "pc-worker",
            "hlc": "0000000000001400-0000-pc-worker",
            "e": "video",
            "id": "VidKeep0001",
            "f": {"title": "Cucina attiva", "channel_name": "Chef"},
        },
        {
            "v": 1,
            "op": "01J00000000000000000000032",
            "dev": "pc-worker",
            "hlc": "0000000000001401-0000-pc-worker",
            "e": "video",
            "id": "VidDrop0001",
            "f": {"title": "Cucina eliminata", "channel_name": "Chef"},
        },
        {
            "v": 1,
            "op": "01J00000000000000000000033",
            "dev": "pc-app",
            "hlc": "0000000000001402-0000-pc-app",
            "e": "video_state",
            "id": "VidDrop0001",
            "f": {"deleted": True},
        },
    ]
    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations(operations)
        assert store.entity_counts() == {"video": 1}
        assert [r["id"] for r in store.materialized_records("video")] == ["VidKeep0001"]
        assert store.materialized_records("video_state") == []
        assert len(store.materialized_records("video", include_deleted=True)) == 2
        assert len(store.materialized_records("video_state", include_deleted=True)) == 1
        assert [j["video_id"] for j in store.pending_enrichment(10, 3)] == ["VidKeep0001"]
        assert store.enrichment_counts() == {"pending": 1}
        assert store.search_videos("Cucina") == ["VidKeep0001"]
        assert len(store.state()["records"]) == 3
