from __future__ import annotations

import json
from pathlib import Path

import pytest

from wlsorter.assign import assign_unclassified, build_centroids, plan_assignments
from wlsorter.cluster import OllamaClusterNamer, discover_clusters, publish_proposals
from wlsorter import cli
from wlsorter.db import StateStore
from wlsorter.embed.core import (
    EmbeddingMetadata,
    OllamaEmbedder,
    build_video_text,
    clean_description,
    current_embedding_vectors,
    embed_missing,
)
from wlsorter.evaluate import evaluate_manual_assignments
from wlsorter.hlc import HybridClock
from wlsorter.journal import make_operation

FIXTURE = Path(__file__).parent / "fixtures" / "synthetic_videos.jsonl"
DIMENSION = 768
PROMPT = "task: clustering | query: {content}"
CHANNELS = {
    "Officina Python": 0,
    "Banco Elettronico": 1,
    "Ricette di casa": 2,
    "Studio Musicale": 3,
    "Movimento Quotidiano": 4,
}


class FakeEmbedder:
    metadata = EmbeddingMetadata("fake-embedding", DIMENSION, PROMPT)

    def __init__(self) -> None:
        self.batches: list[list[str]] = []

    def embed(self, texts: list[str]) -> list[list[float]]:
        self.batches.append(list(texts))
        vectors = []
        for text in texts:
            vector = [0.0] * DIMENSION
            vector[next(index for channel, index in CHANNELS.items() if channel in text)] = 1.0
            vectors.append(vector)
        return vectors


def _video_operation(video_id: str, fields: dict[str, object], index: int):
    clock = HybridClock("pc-worker")
    return make_operation(
        device_id="pc-worker",
        hlc=str(clock.tick(now_ms=1_731_283_200_000 + index)),
        entity="video",
        entity_id=video_id,
        fields=fields,
    )


def test_embedding_cache_batches_and_invalidates_changed_text(tmp_path: Path) -> None:
    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations(
            [
                _video_operation(
                    "AbCdEfGh123",
                    {"title": "Python basics", "channel_name": "Officina Python"},
                    1,
                ),
                _video_operation(
                    "AbCdEfGh124",
                    {"title": "Basic circuits", "channel_name": "Banco Elettronico"},
                    2,
                ),
                _video_operation(
                    "AbCdEfGh125",
                    {"title": "Home bread", "channel_name": "Ricette di casa"},
                    3,
                ),
            ]
        )
        embedder = FakeEmbedder()
        assert embed_missing(store, embedder, batch_size=2) == 3
        assert [len(batch) for batch in embedder.batches] == [2, 1]
        assert embed_missing(store, embedder, batch_size=2) == 0
        assert len(embedder.batches) == 2
        assert set(current_embedding_vectors(store, embedder.metadata)) == {
            "AbCdEfGh123",
            "AbCdEfGh124",
            "AbCdEfGh125",
        }

        store.apply_operations(
            [
                _video_operation(
                    "AbCdEfGh123",
                    {"title": "Changed Python lesson"},
                    4,
                )
            ]
        )
        assert "AbCdEfGh123" not in current_embedding_vectors(store, embedder.metadata)
        assert embed_missing(store, embedder, batch_size=2) == 1
        assert len(embedder.batches) == 3
        assert set(current_embedding_vectors(store, embedder.metadata)) == {
            "AbCdEfGh123",
            "AbCdEfGh124",
            "AbCdEfGh125",
        }


def test_embedding_text_cleanup_and_loopback_restriction() -> None:
    description = clean_description(
        "Una lezione utile. https://example.test/playlist "
        "Iscriviti al canale! #python #video"
    )
    assert description == "Una lezione utile."
    assert build_video_text(
        {"title": "  Titolo  ", "channel_name": " Canale ", "description_snippet": description}
    ) == "Titolo: Titolo\nCanale: Canale\nDescrizione: Una lezione utile."
    with pytest.raises(ValueError, match="loopback"):
        OllamaEmbedder(base_url="http://example.test")


def test_embed_cli_runs_with_an_injected_offline_backend(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    assert cli.main(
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
    with StateStore(database) as store:
        store.apply_operations(
            [
                _video_operation(
                    "AbCdEfGh123",
                    {"title": "Python basics", "channel_name": "Officina Python"},
                    1,
                )
            ]
        )
    embedder = FakeEmbedder()
    monkeypatch.setattr(cli, "_configured_embedder", lambda _: embedder)
    assert cli.main(
        [
            "--data-dir",
            str(data_dir),
            "--database",
            str(database),
            "--sync-root",
            str(sync_root),
            "embed",
            "--batch-size",
            "1",
        ]
    ) == 0
    assert "New embeddings: 1" in capsys.readouterr().out
    with StateStore(database) as store:
        assert set(current_embedding_vectors(store, embedder.metadata)) == {"AbCdEfGh123"}


def test_run_once_defaults_to_an_offline_no_ingest_pipeline(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    args = [
        "--data-dir",
        str(data_dir),
        "--database",
        str(database),
        "--sync-root",
        str(sync_root),
    ]
    assert cli.main([*args, "init"]) == 0
    capsys.readouterr()
    monkeypatch.setattr(cli, "_configured_embedder", lambda _: FakeEmbedder())
    monkeypatch.setattr(
        cli,
        "extract_watch_later",
        lambda **_: pytest.fail("Watch Later ingest is disabled by default"),
    )
    assert cli.main([*args, "run-once"]) == 0
    assert "Run once completed: imported 0" in capsys.readouterr().out


def test_assignment_thresholds_suggestions_and_manual_protection() -> None:
    lists = ["01J00000000000000000000010", "01J00000000000000000000011", "01J00000000000000000000012"]
    centroids = {
        lists[0]: [1.0, 0.0],
        lists[1]: [0.0, 1.0],
        lists[2]: [-1.0, 0.0],
    }
    videos = [
        {"id": "AbCdEfGh123"},
        {"id": "AbCdEfGh124"},
        {"id": "AbCdEfGh125"},
    ]
    states = [
        {"id": "AbCdEfGh125", "fields": {"list_id": lists[1], "source": "manual"}}
    ]
    vectors = {
        "AbCdEfGh123": [1.0, 0.0],
        "AbCdEfGh124": [0.7071067812, 0.7071067812],
        "AbCdEfGh125": [0.0, 1.0],
    }
    updates = plan_assignments(
        videos,
        states,
        centroids,
        [],
        vectors,
        threshold=0.8,
        margin=0.2,
        suggestion_count=3,
    )
    by_video = {update["video_id"]: update["fields"] for update in updates}
    assert by_video["AbCdEfGh123"]["list_id"] == lists[0]
    assert by_video["AbCdEfGh124"]["list_id"] is None
    assert [item["list_id"] for item in by_video["AbCdEfGh124"]["suggestions"]] == lists
    assert "AbCdEfGh125" not in by_video
    knn_updates = plan_assignments(
        videos,
        states,
        {},
        [
            ("seed-a", lists[0], [1.0, 0.0]),
            ("seed-b", lists[1], [0.0, 1.0]),
            ("seed-c", lists[2], [-1.0, 0.0]),
        ],
        vectors,
        threshold=0.8,
        margin=0.2,
        method="knn",
    )
    knn_by_video = {update["video_id"]: update["fields"] for update in knn_updates}
    assert knn_by_video["AbCdEfGh123"]["list_id"] == lists[0]
    assert knn_by_video["AbCdEfGh124"]["list_id"] is None


def test_assignment_integrates_manual_seeds_and_writes_only_safe_updates(
    tmp_path: Path,
) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    list_ids = ["01J00000000000000000000010", "01J00000000000000000000011"]
    videos = []
    for list_index, channel in enumerate(("Officina Python", "Banco Elettronico")):
        list_id = list_ids[list_index]
        videos.append(
            make_operation(
                device_id="pc-worker",
                hlc=f"0001731283200000-{list_index:04d}-pc-worker",
                entity="list",
                entity_id=list_id,
                fields={"name": channel, "description": channel},
            )
        )
        for index in range(5):
            video_id = f"V{list_index}{index:09d}"
            videos.extend(
                [
                    _video_operation(
                        video_id,
                        {"title": f"Manual example {index}", "channel_name": channel},
                        10 + list_index * 10 + index,
                    ),
                    make_operation(
                        device_id="pc-worker",
                        hlc=f"0001731283200100-{index:04d}-pc-worker",
                        entity="video_state",
                        entity_id=video_id,
                        fields={"list_id": list_id, "source": "manual"},
                    ),
                ]
            )
    auto_id = "V2000000000"
    manual_id = "V3000000000"
    videos.extend(
        [
            _video_operation(
                auto_id,
                {"title": "Unsorted Python", "channel_name": "Officina Python"},
                40,
            ),
            _video_operation(
                manual_id,
                {"title": "Keep manual choice", "channel_name": "Officina Python"},
                41,
            ),
            make_operation(
                device_id="pc-worker",
                hlc="0001731283200200-0000-pc-worker",
                entity="video_state",
                entity_id=manual_id,
                fields={"list_id": list_ids[1], "source": "manual"},
            ),
        ]
    )
    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations(videos)
        applied = assign_unclassified(
            store,
            str(sync_root),
            "pc-worker",
            FakeEmbedder(),
            threshold=0.8,
            margin=0.2,
            minimum_manual_examples=5,
        )
        assert applied == 1
        states = {row["id"]: row["fields"] for row in store.materialized_records("video_state")}
        assert states[auto_id]["source"] == "auto"
        assert states[auto_id]["list_id"] == list_ids[0]
        assert states[manual_id]["source"] == "manual"
        assert states[manual_id]["list_id"] == list_ids[1]


def test_discovery_finds_five_synthetic_topics() -> None:
    videos = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines()]
    assert len(videos) == 250
    vectors = {}
    for video in videos:
        vector = [0.0] * DIMENSION
        vector[CHANNELS[video["channel_name"]]] = 1.0
        vectors[video["id"]] = vector

    proposals, silhouette = discover_clusters(videos, vectors, max_clusters=8)
    assert len(proposals) == 5
    assert silhouette == pytest.approx(1.0)
    assert sorted(proposal["size"] for proposal in proposals) == [50] * 5
    assert all(proposal["top_channels"][0]["count"] == 50 for proposal in proposals)
    with StateStore(":memory:") as store:
        store.save_proposals(proposals)
        store.save_proposals(proposals)
        pending = store.pending_proposals()
        assert {item["signature"] for item in pending} == {
            item["signature"] for item in proposals
        }


def test_publish_proposals_emits_idempotent_journal_operations(tmp_path: Path) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    videos = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines()][:20]
    vectors = {}
    for video in videos:
        vector = [0.0] * DIMENSION
        vector[CHANNELS[video["channel_name"]]] = 1.0
        vectors[video["id"]] = vector
    proposals, _ = discover_clusters(videos, vectors, max_clusters=4)
    assert proposals
    with StateStore(tmp_path / "state.sqlite3") as store:
        first = publish_proposals(store, sync_root, "pc-worker", proposals)
        second = publish_proposals(store, sync_root, "pc-worker", proposals)
        assert first == len(proposals)
        assert second == 0
        materialized = store.materialized_records("proposal")
        assert len(materialized) == len(proposals)
        assert all(record["fields"]["status"] == "pending" for record in materialized)


def test_evaluation_uses_manual_examples_and_reports_insufficient_data() -> None:
    too_few = [
        {"id": f"AbCdEfGh12{index}", "fields": {"list_id": "list-a", "source": "manual"}}
        for index in range(4)
    ]
    too_few_vectors = {record["id"]: [1.0, 0.0] for record in too_few}
    report = evaluate_manual_assignments(too_few, too_few_vectors)
    assert report["enough_data"] is False
    assert report["metrics"] == []

    one_list = [
        {"id": f"AbCdEfGh1{index:02d}", "fields": {"list_id": "list-a", "source": "manual"}}
        for index in range(5)
    ]
    one_list_vectors = {record["id"]: [1.0, 0.0] for record in one_list}
    assert evaluate_manual_assignments(one_list, one_list_vectors)["enough_data"] is False

    states = []
    vectors = {}
    for index in range(10):
        video_id = f"AbCdEfGh{index:03d}"
        list_id = "list-a" if index < 5 else "list-b"
        states.append({"id": video_id, "fields": {"list_id": list_id, "source": "manual"}})
        vectors[video_id] = [1.0, 0.0] if index < 5 else [0.0, 1.0]
    report = evaluate_manual_assignments(states, vectors)
    assert report["enough_data"] is True
    assert report["recommendation"] is not None
    assert report["recommendation"]["accuracy"] == 1.0
    assert report["recommendation"]["coverage"] == 1.0


def test_centroid_blending_with_list_description_weight() -> None:
    list_id = "01J00000000000000000000010"
    lists = [{"id": list_id, "fields": {"name": "Elettronica", "description": "Circuiti"}}]
    states = [
        {"id": f"V000000000{index}", "fields": {"list_id": list_id, "source": "manual"}}
        for index in range(5)
    ]
    vectors = {f"V000000000{index}": [1.0, 0.0] for index in range(5)}
    description_vectors = {list_id: [0.0, 1.0]}

    pure, _ = build_centroids(
        lists,
        states,
        vectors,
        description_vectors,
        minimum_manual_examples=5,
        description_weight=0.0,
    )
    blended, _ = build_centroids(
        lists,
        states,
        vectors,
        description_vectors,
        minimum_manual_examples=5,
        description_weight=0.5,
    )
    assert pure[list_id] == pytest.approx([1.0, 0.0])
    assert blended[list_id] == pytest.approx([0.7071067812, 0.7071067812])


def test_cluster_namer_is_opt_in_loopback_only_and_falls_back() -> None:
    with pytest.raises(ValueError, match="loopback"):
        OllamaClusterNamer(base_url="http://example.test")

    videos = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines()][:20]
    vectors = {}
    for video in videos:
        vector = [0.0] * DIMENSION
        vector[CHANNELS[video["channel_name"]]] = 1.0
        vectors[video["id"]] = vector

    class _CustomNamer:
        def suggest_name(self, proposal):
            return "  Elettronica & Circuiti  "

    class _FailingNamer:
        def suggest_name(self, proposal):
            raise OSError("offline")

    named, _ = discover_clusters(videos, vectors, max_clusters=2, namer=_CustomNamer())
    assert named[0]["suggested_name"] == "Elettronica & Circuiti"

    fallback, _ = discover_clusters(videos, vectors, max_clusters=2, namer=_FailingNamer())
    assert fallback[0]["suggested_name"] and fallback[0]["suggested_name"] != "Elettronica & Circuiti"


def test_discover_publish_and_phone_acceptance_roundtrip(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    from wlsorter.journal import read_journals, write_segment

    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    args = [
        "--data-dir",
        str(data_dir),
        "--database",
        str(database),
        "--sync-root",
        str(sync_root),
    ]
    assert cli.main([*args, "init"]) == 0
    videos = [json.loads(line) for line in FIXTURE.read_text(encoding="utf-8").splitlines()][:20]
    with StateStore(database) as store:
        store.apply_operations(
            [
                _video_operation(
                    video["id"],
                    {
                        "title": video["title"],
                        "channel_name": video["channel_name"],
                        "status": "available",
                    },
                    index,
                )
                for index, video in enumerate(videos, start=1)
            ]
        )
    monkeypatch.setattr(cli, "_configured_embedder", lambda _: FakeEmbedder())
    assert cli.main([*args, "discover", "--max-clusters", "2"]) == 0

    with StateStore(database) as store:
        published = store.materialized_records("proposal")
        assert published
        proposal_id = published[0]["id"]
        member_ids = published[0]["fields"]["video_ids"]

    created_list_id = "01J00000000000000000000090"
    phone_clock = HybridClock("phone")
    phone_ops = [
        make_operation(
            device_id="phone",
            hlc=str(phone_clock.tick(now_ms=1_900_000_000_000)),
            entity="list",
            entity_id=created_list_id,
            fields={"name": "Lista accettata", "description": "Officina Python", "deleted": False},
        ),
        make_operation(
            device_id="phone",
            hlc=str(phone_clock.tick(now_ms=1_900_000_000_001)),
            entity="proposal",
            entity_id=proposal_id,
            fields={"status": "accepted", "created_list_id": created_list_id},
        ),
        *[
            make_operation(
                device_id="phone",
                hlc=str(phone_clock.tick(now_ms=1_900_000_000_010 + idx)),
                entity="video_state",
                entity_id=vid,
                fields={"list_id": created_list_id, "source": "manual"},
            )
            for idx, vid in enumerate(member_ids[:5])
        ],
    ]
    write_segment(sync_root, "phone", phone_ops)

    with StateStore(database) as store:
        assert read_journals(sync_root, store) == len(phone_ops)
        proposal_after = {r["id"]: r["fields"] for r in store.materialized_records("proposal")}
        assert proposal_after[proposal_id]["status"] == "accepted"
        assert proposal_after[proposal_id]["created_list_id"] == created_list_id

    assert cli.main([*args, "assign"]) == 0
    with StateStore(database) as store:
        states = {r["id"]: r["fields"] for r in store.materialized_records("video_state")}
        for vid in member_ids[:5]:
            assert states[vid]["source"] == "manual"
            assert states[vid]["list_id"] == created_list_id


def test_assignment_uses_list_name_fallback_when_list_has_zero_manual_examples(
    tmp_path: Path,
) -> None:
    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    python_list_id = "01J00000000000000000000050"
    electronics_list_id = "01J00000000000000000000051"
    ops = [
        make_operation(
            device_id="pc-worker",
            hlc="0001731283200000-0000-pc-worker",
            entity="list",
            entity_id=python_list_id,
            fields={"name": "Officina Python", "description": ""},
        ),
        make_operation(
            device_id="pc-worker",
            hlc="0001731283200000-0001-pc-worker",
            entity="list",
            entity_id=electronics_list_id,
            fields={"name": "Banco Elettronico", "description": ""},
        ),
        _video_operation(
            "V5000000001",
            {"title": "Python tips", "channel_name": "Officina Python"},
            10,
        ),
        _video_operation(
            "V5000000002",
            {"title": "Circuiti base", "channel_name": "Banco Elettronico"},
            11,
        ),
    ]
    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations(ops)
        applied = assign_unclassified(
            store,
            str(sync_root),
            "pc-worker",
            FakeEmbedder(),
            threshold=0.8,
            margin=0.2,
            minimum_manual_examples=5,
        )
        assert applied == 2
        states = {row["id"]: row["fields"] for row in store.materialized_records("video_state")}
        assert states["V5000000001"]["list_id"] == python_list_id
        assert states["V5000000001"]["source"] == "auto"
        assert states["V5000000002"]["list_id"] == electronics_list_id
        assert states["V5000000002"]["source"] == "auto"


def test_discover_skips_deleted_and_hidden_videos(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    data_dir = tmp_path / "data"
    database = tmp_path / "local" / "state.sqlite3"
    sync_root = tmp_path / "sync"
    args = [
        "--data-dir",
        str(data_dir),
        "--database",
        str(database),
        "--sync-root",
        str(sync_root),
    ]
    assert cli.main([*args, "init"]) == 0
    with StateStore(database) as store:
        store.apply_operations(
            [
                _video_operation(
                    "VID00000001",
                    {"title": "Python visible", "channel_name": "Officina Python"},
                    1,
                ),
                _video_operation(
                    "VID00000002",
                    {"title": "Elettronica visible", "channel_name": "Banco Elettronico"},
                    2,
                ),
                _video_operation(
                    "VID00000003",
                    {"title": "Ricetta nascosta", "channel_name": "Ricette di casa"},
                    3,
                ),
                _video_operation(
                    "VID00000004",
                    {"title": "Musica eliminata", "channel_name": "Studio Musicale"},
                    4,
                ),
                make_operation(
                    device_id="pc-worker",
                    hlc="0001731283200010-0000-pc-worker",
                    entity="video_state",
                    entity_id="VID00000003",
                    fields={"hidden": True},
                ),
                make_operation(
                    device_id="pc-worker",
                    hlc="0001731283200010-0001-pc-worker",
                    entity="video_state",
                    entity_id="VID00000004",
                    fields={"deleted": True},
                ),
            ]
        )
    monkeypatch.setattr(cli, "_configured_embedder", lambda _: FakeEmbedder())
    assert cli.main([*args, "discover", "--max-clusters", "4"]) == 0
    with StateStore(database) as store:
        proposals = store.materialized_records("proposal")
        clustered_ids = {
            vid
            for record in proposals
            for vid in record["fields"].get("video_ids", [])
        }
        assert clustered_ids == {"VID00000001", "VID00000002"}


def test_build_centroids_prioritizes_list_title_over_manual_examples() -> None:
    lists = [
        {"id": "list-econ", "fields": {"name": "economia", "description": ""}},
    ]
    # 5 manual examples pointing along y-axis, while the list title points along x-axis.
    states = [
        {"id": f"V{i}", "fields": {"list_id": "list-econ", "source": "manual"}}
        for i in range(5)
    ]
    vectors = {f"V{i}": [0.0, 1.0] for i in range(5)}
    description_vectors = {"list-econ": [1.0, 0.0]}

    centroids, _ = build_centroids(
        lists,
        states,
        vectors,
        description_vectors,
        minimum_manual_examples=5,
    )
    centroid = centroids["list-econ"]
    # Default description_weight (0.75) keeps the list title dominant over manual videos.
    assert centroid[0] > centroid[1]


def test_anisotropic_embeddings_are_centered_and_placeholder_videos_are_skipped(
    tmp_path: Path,
) -> None:
    from wlsorter.embed.core import normalize_vector

    class ConeEmbedder:
        """Simulates narrow-cone embeddings (high shared bias, small topic offsets)."""

        metadata = EmbeddingMetadata("cone-embedding", 128, PROMPT)

        def _vec(self, topic: int) -> list[float]:
            # Strong shared cone along dim 0 (norm of mean > 0.9), topic offset on dim 1..3.
            vec = [0.0] * 128
            vec[0] = 0.95
            if topic == 1:
                vec[1] = 0.25
            elif topic == 2:
                vec[2] = 0.25
            elif topic == 3:
                # Hub word slightly closer to dim 0 mean
                vec[0] = 0.99
                vec[3] = 0.14
            return normalize_vector(vec)

        def embed(self, texts: list[str]) -> list[list[float]]:
            out = []
            for text in texts:
                low = text.lower()
                if "economia" in low or "finanza" in low:
                    out.append(self._vec(1))
                elif "sport" in low or "corsa" in low:
                    out.append(self._vec(2))
                else:
                    out.append(self._vec(3))
            return out

    sync_root = tmp_path / "sync"
    sync_root.mkdir()
    econ_id = "01J00000000000000000000060"
    sport_id = "01J00000000000000000000061"
    hub_id = "01J00000000000000000000062"

    ops = [
        make_operation(
            device_id="pc-worker",
            hlc="0001731283200000-0000-pc-worker",
            entity="list",
            entity_id=econ_id,
            fields={"name": "economia", "description": ""},
        ),
        make_operation(
            device_id="pc-worker",
            hlc="0001731283200000-0001-pc-worker",
            entity="list",
            entity_id=sport_id,
            fields={"name": "sport", "description": ""},
        ),
        make_operation(
            device_id="pc-worker",
            hlc="0001731283200000-0002-pc-worker",
            entity="list",
            entity_id=hub_id,
            fields={"name": "giochi", "description": ""},
        ),
        _video_operation("V_DEL_00001", {"title": "Deleted video"}, 1),
    ]
    for i in range(6):
        ops.append(_video_operation(f"V_ECON_{i:04d}", {"title": f"Finanza {i}"}, 10 + i))
        ops.append(_video_operation(f"V_SPRT_{i:04d}", {"title": f"Corsa {i}"}, 20 + i))

    with StateStore(tmp_path / "state.sqlite3") as store:
        store.apply_operations(ops)
        applied = assign_unclassified(
            store,
            str(sync_root),
            "pc-worker",
            ConeEmbedder(),
        )
        assert applied == 12
        states = {row["id"]: row["fields"] for row in store.materialized_records("video_state")}
        assert "V_DEL_00001" not in states
        for i in range(6):
            assert states[f"V_ECON_{i:04d}"]["list_id"] == econ_id
            assert states[f"V_SPRT_{i:04d}"]["list_id"] == sport_id
