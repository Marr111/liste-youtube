from __future__ import annotations

from pathlib import Path

import pytest

from wlsorter.db import StateStore
from wlsorter.ingest.enrichment import enrich_pending
from wlsorter.ingest.ytdlp import MetadataFetchError

VIDEO_ID = "AbCdEfGh123"


def _store_with_pending_video(tmp_path: Path) -> tuple[StateStore, Path]:
    sync_root = tmp_path / "sync"
    (sync_root / "devices" / "pc-worker" / "journal").mkdir(parents=True)
    store = StateStore(tmp_path / "state.sqlite3")
    store.apply_operations(
        [
            {
                "v": 1,
                "op": "01J00000000000000000000025",
                "dev": "pc-worker",
                "hlc": "0000000000001400-0000-pc-worker",
                "e": "video",
                "id": VIDEO_ID,
                "f": {"title": None, "status": "pending_enrich"},
            }
        ]
    )
    return store, sync_root


def test_enrichment_resumes_after_keyboard_interrupt(tmp_path: Path) -> None:
    store, sync_root = _store_with_pending_video(tmp_path)
    try:
        def interrupt(_: str):
            raise KeyboardInterrupt

        with pytest.raises(KeyboardInterrupt):
            enrich_pending(
                store,
                sync_root,
                "pc-worker",
                interrupt,
                min_interval=0,
            )
        assert store.pending_enrichment(10, 3)[0]["attempts"] == 0

        completed, failed = enrich_pending(
            store,
            sync_root,
            "pc-worker",
            lambda _: {
                "title": "Titolo arricchito",
                "channel_name": "Canale sintetico",
                "status": "available",
            },
            min_interval=0,
        )
        assert (completed, failed) == (1, 0)
        assert store.video_fields(VIDEO_ID)["title"] == "Titolo arricchito"
        assert store.video_fields(VIDEO_ID)["enriched_at"]
        assert store.enrichment_counts() == {"done": 1}
    finally:
        store.close()


def test_transient_failures_back_off_and_retry(tmp_path: Path) -> None:
    store, sync_root = _store_with_pending_video(tmp_path)
    attempts = 0
    waits: list[float] = []

    def fetch(_: str):
        nonlocal attempts
        attempts += 1
        if attempts < 3:
            raise MetadataFetchError("temporary_http_error", retryable=True)
        return {"title": "Recovered", "status": "available"}

    try:
        completed, failed = enrich_pending(
            store,
            sync_root,
            "pc-worker",
            fetch,
            min_interval=0,
            sleep=waits.append,
        )
        assert (completed, failed) == (1, 0)
        assert attempts == 3
        assert waits == [1.0, 2.0]
        assert store.enrichment_counts() == {"done": 1}
    finally:
        store.close()


def test_nonretryable_error_is_recorded_without_secret_text(tmp_path: Path) -> None:
    store, sync_root = _store_with_pending_video(tmp_path)
    try:
        completed, failed = enrich_pending(
            store,
            sync_root,
            "pc-worker",
            lambda _: (_ for _ in ()).throw(MetadataFetchError("extract_failed")),
            min_interval=0,
        )
        assert (completed, failed) == (0, 1)
        row = store.connection.execute(
            "SELECT status, error_code FROM enrichment_jobs WHERE video_id = ?",
            (VIDEO_ID,),
        ).fetchone()
        assert tuple(row) == ("failed", "extract_failed")
    finally:
        store.close()


def test_enriched_journal_replay_repairs_interrupted_queue_state(tmp_path: Path) -> None:
    store, sync_root = _store_with_pending_video(tmp_path)
    store.apply_operations(
        [
            {
                "v": 1,
                "op": "01J00000000000000000000026",
                "dev": "pc-worker",
                "hlc": "0000000000001401-0000-pc-worker",
                "e": "video",
                "id": VIDEO_ID,
                "f": {
                    "title": "Already enriched",
                    "status": "available",
                    "enriched_at": "2025-01-01T00:00:00+00:00",
                },
            }
        ]
    )
    try:
        completed, failed = enrich_pending(
            store,
            sync_root,
            "pc-worker",
            lambda _: pytest.fail("completed journal entry must not be fetched again"),
            min_interval=0,
        )
        assert (completed, failed) == (1, 0)
        assert store.enrichment_counts() == {"done": 1}
    finally:
        store.close()
