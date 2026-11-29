from __future__ import annotations

import os
from pathlib import Path
import subprocess

import pytest

from wlsorter.db import StateStore
from wlsorter.journal import make_operation, read_journals, write_segment
from wlsorter.sync import FolderTransport, main

REPOSITORY = Path(__file__).parents[2]
VIDEO_ID = "AbCdEfGh123"
LIST_AUTO = "01J00000000000000000000010"
LIST_MANUAL = "01J00000000000000000000011"


def _op(device: str, clock: int, entity: str, entity_id: str, fields: dict[str, object]):
    return make_operation(
        device_id=device,
        hlc=f"{clock:016d}-0000-{device}",
        entity=entity,
        entity_id=entity_id,
        fields=fields,
    )


def test_three_device_folder_transport_converges_without_copying_databases(
    tmp_path: Path,
) -> None:
    devices = {
        "pc-worker": [
            _op("pc-worker", 1_731_283_200_000, "video", VIDEO_ID, {"title": "Synthetic"}),
            _op(
                "pc-worker",
                1_731_283_200_001,
                "video_state",
                VIDEO_ID,
                {
                    "list_id": LIST_AUTO,
                    "source": "auto",
                    "score": 0.92,
                    "suggestions": [{"list_id": LIST_AUTO, "score": 0.92}],
                },
            ),
        ],
        "phone": [
            _op(
                "phone",
                1_731_283_199_999,
                "video_state",
                VIDEO_ID,
                {"list_id": LIST_MANUAL, "source": "manual"},
            )
        ],
        "pc-app": [
            _op(
                "pc-app",
                1_731_283_200_002,
                "video_state",
                VIDEO_ID,
                {"watched": True},
            )
        ],
    }
    roots = {device: tmp_path / device / "sync" for device in devices}
    remote = tmp_path / "remote"
    remote.mkdir()
    transport = FolderTransport()
    for device, operations in devices.items():
        write_segment(roots[device], device, operations, month="2025-01")
        (roots[device] / "state.sqlite3").write_bytes(b"must remain local")
        (roots[device] / "devices" / device / "journal" / "2025-01" / "unfinished.jsonl.part").write_text(
            "partial", encoding="utf-8"
        )
        with StateStore(tmp_path / device / "state.sqlite3") as store:
            store.apply_operations(operations)
        assert transport.push(roots[device], remote, device) == 1

    assert not (remote / "state.sqlite3").exists()
    assert not list(remote.rglob("*.part"))
    states = []
    for device in devices:
        assert transport.pull(remote, roots[device], device) == 2
        with StateStore(tmp_path / device / "state.sqlite3") as store:
            read_journals(roots[device], store)
            states.append(store.state())
    assert states[0] == states[1] == states[2]
    fields = next(
        record["fields"] for record in states[0]["records"]
        if record["entity"] == "video_state"
    )
    assert fields["list_id"] == LIST_MANUAL
    assert fields["source"] == "manual"
    assert fields["watched"] is True


def test_folder_transport_does_not_overwrite_existing_files(tmp_path: Path) -> None:
    source = tmp_path / "source"
    destination = tmp_path / "destination"
    device_journal = source / "devices" / "phone" / "journal" / "2025-01"
    device_journal.mkdir(parents=True)
    segment = device_journal / "01J00000000000000000000001.jsonl"
    segment.write_text("new\n", encoding="utf-8")
    target = destination / segment.relative_to(source)
    target.parent.mkdir(parents=True)
    target.write_text("existing\n", encoding="utf-8")
    assert FolderTransport().pull(source, destination, "pc-worker") == 0
    assert target.read_text(encoding="utf-8") == "existing\n"


def test_rclone_transport_only_preflights_and_copies(tmp_path: Path, monkeypatch) -> None:
    sync_root = tmp_path / "sync"
    (sync_root / "devices" / "pc-worker").mkdir(parents=True)
    monkeypatch.setenv("WLSORTER_DATA_DIR", str(tmp_path / "empty-data"))
    monkeypatch.setenv("WLSORTER_SYNC_ROOT", str(sync_root))
    monkeypatch.setenv("WLSORTER_DEVICE_ID", "pc-worker")
    monkeypatch.setenv("RCLONE_REMOTE", "gdrive")
    monkeypatch.setenv("REMOTE_PATH", "YTLibrary")
    monkeypatch.setenv("RCLONE_BIN", "fake-rclone")
    commands: list[list[str]] = []

    def fake_run(command: list[str], *, check: bool) -> subprocess.CompletedProcess[str]:
        assert check is True
        commands.append(command)
        return subprocess.CompletedProcess(command, 0)

    monkeypatch.setattr("wlsorter.sync.subprocess.run", fake_run)
    assert main(["pull", "--dry-run"]) == 0
    assert main(["push"]) == 0
    assert [command[1] for command in commands] == ["lsd", "copy", "lsd", "copy"]
    pull, push = commands[1], commands[3]
    assert pull[2:4] == ["gdrive:YTLibrary", str(sync_root)]
    assert "- /devices/pc-worker/**" in pull
    assert "+ /devices/*/journal/**/*.jsonl" in pull
    assert "- *.part" in pull
    assert "--dry-run" in pull
    assert push[2:4] == [
        str(sync_root / "devices" / "pc-worker"),
        "gdrive:YTLibrary/devices/pc-worker",
    ]
    assert "--dry-run" not in push
    assert "+ /journal/**/*.jsonl" in push
    assert all(command[1] in {"lsd", "copy"} for command in commands)


def test_failed_rclone_preflight_never_starts_copy(tmp_path: Path, monkeypatch) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    monkeypatch.setenv("WLSORTER_DATA_DIR", str(tmp_path / "empty-data"))
    monkeypatch.setenv("WLSORTER_SYNC_ROOT", str(sync_root))
    commands: list[list[str]] = []

    def fail_lsd(command: list[str], *, check: bool) -> subprocess.CompletedProcess[str]:
        commands.append(command)
        raise subprocess.CalledProcessError(1, command)

    monkeypatch.setattr("wlsorter.sync.subprocess.run", fail_lsd)
    assert main(["pull"]) == 2
    assert [command[1] for command in commands] == ["lsd"]


def test_rclone_transport_supports_drive_root_folder_id_from_config(
    tmp_path: Path, monkeypatch
) -> None:
    import json

    data_dir = tmp_path / "data"
    data_dir.mkdir()
    sync_root = tmp_path / "sync"
    (sync_root / "devices" / "pc-worker").mkdir(parents=True)
    (data_dir / "config.json").write_text(
        json.dumps(
            {
                "device_id": "pc-worker",
                "sync_root": str(sync_root),
                "sync": {
                    "remote": "gdrive",
                    "remote_path": "",
                    "drive_root_folder_id": "1AbCdEfGhIjKlMnOpQrStUv",
                },
            }
        ),
        encoding="utf-8",
    )
    monkeypatch.setenv("WLSORTER_DATA_DIR", str(data_dir))
    monkeypatch.delenv("WLSORTER_SYNC_ROOT", raising=False)
    monkeypatch.delenv("RCLONE_REMOTE", raising=False)
    monkeypatch.delenv("REMOTE_PATH", raising=False)
    monkeypatch.delenv("RCLONE_DRIVE_ROOT_FOLDER_ID", raising=False)
    monkeypatch.setenv("RCLONE_BIN", "fake-rclone")
    commands: list[list[str]] = []

    def fake_run(command: list[str], *, check: bool) -> subprocess.CompletedProcess[str]:
        commands.append(command)
        return subprocess.CompletedProcess(command, 0)

    monkeypatch.setattr("wlsorter.sync.subprocess.run", fake_run)
    assert main(["pull", "--dry-run"]) == 0
    assert main(["push"]) == 0
    assert "--drive-root-folder-id" in commands[0]
    assert "1AbCdEfGhIjKlMnOpQrStUv" in commands[0]
    assert commands[1][2:4] == ["gdrive:", str(sync_root)]
    assert commands[3][2:4] == [
        str(sync_root / "devices" / "pc-worker"),
        "gdrive:devices/pc-worker",
    ]


def _write_fake_executable(path: Path, contents: str) -> None:
    path.write_text(contents, encoding="utf-8")
    path.chmod(0o700)


@pytest.mark.parametrize("dry_run", [True, False])
def test_sync_shell_orchestrates_in_order_with_fake_commands(
    tmp_path: Path, dry_run: bool
) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    calls = tmp_path / "calls.txt"
    fake_sync = tmp_path / "fake-sync"
    fake_worker = tmp_path / "fake-worker"
    _write_fake_executable(
        fake_sync,
        '#!/usr/bin/env bash\nprintf "%s\\n" "$*" >>"$CALLS_FILE"\n',
    )
    _write_fake_executable(
        fake_worker,
        '#!/usr/bin/env bash\nprintf "worker %s\\n" "$*" >>"$CALLS_FILE"\n'
        'exit "${FAKE_WORKER_EXIT:-0}"\n',
    )
    env = os.environ | {
        "WLSORTER_SYNC_ROOT": str(sync_root),
        "WLSORTER_SYNC_BIN": str(fake_sync),
        "WLSORTER_BIN": str(fake_worker),
        "CALLS_FILE": str(calls),
        "HOME": str(tmp_path),
    }
    arguments = ["bash", str(REPOSITORY / "scripts" / "sync.sh")]
    if dry_run:
        arguments.append("--dry-run")
    result = subprocess.run(arguments, check=False, capture_output=True, text=True, env=env)
    assert result.returncode == 0, result.stderr + result.stdout
    lines = calls.read_text(encoding="utf-8").splitlines()
    if dry_run:
        assert lines == ["pull --dry-run", "push --dry-run"]
    else:
        assert lines == ["pull", "worker run-once", "push"]


def test_sync_pushes_local_work_even_when_worker_fails(tmp_path: Path) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    calls = tmp_path / "calls.txt"
    fake_sync = tmp_path / "fake-sync"
    fake_worker = tmp_path / "fake-worker"
    _write_fake_executable(
        fake_sync,
        '#!/usr/bin/env bash\nprintf "%s\\n" "$*" >>"$CALLS_FILE"\n',
    )
    _write_fake_executable(
        fake_worker,
        '#!/usr/bin/env bash\nprintf "worker %s\\n" "$*" >>"$CALLS_FILE"\nexit 9\n',
    )
    env = os.environ | {
        "WLSORTER_SYNC_ROOT": str(sync_root),
        "WLSORTER_SYNC_BIN": str(fake_sync),
        "WLSORTER_BIN": str(fake_worker),
        "CALLS_FILE": str(calls),
        "HOME": str(tmp_path),
    }
    result = subprocess.run(
        ["bash", str(REPOSITORY / "scripts" / "sync.sh")],
        check=False,
        capture_output=True,
        text=True,
        env=env,
    )
    assert result.returncode == 9
    assert calls.read_text(encoding="utf-8").splitlines() == [
        "pull",
        "worker run-once",
        "push",
    ]


def test_rclone_push_also_pushes_local_desktop_app_devices(tmp_path: Path) -> None:
    sync_root = tmp_path / "sync"
    (sync_root / "devices" / "pc-worker" / "journal" / "2026-11").mkdir(parents=True)
    (sync_root / "devices" / "pc-app-abc12345" / "journal" / "2026-11").mkdir(parents=True)
    calls = tmp_path / "calls.txt"
    fake_sync = tmp_path / "fake-sync"
    _write_fake_executable(
        fake_sync,
        '#!/usr/bin/env bash\nprintf "%s:%s\\n" "$WLSORTER_DEVICE_ID" "$*" >>"$CALLS_FILE"\n',
    )
    env = os.environ | {
        "WLSORTER_SYNC_ROOT": str(sync_root),
        "WLSORTER_SYNC_BIN": str(fake_sync),
        "CALLS_FILE": str(calls),
        "HOME": str(tmp_path),
    }
    result = subprocess.run(
        ["bash", str(REPOSITORY / "scripts" / "rclone-push.sh")],
        check=False,
        capture_output=True,
        text=True,
        env=env,
    )
    assert result.returncode == 0, result.stderr + result.stdout
    assert calls.read_text(encoding="utf-8").splitlines() == [
        "pc-worker:push",
        "pc-app-abc12345:push",
    ]
