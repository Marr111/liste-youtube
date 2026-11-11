"""Resumable, rate-limited metadata enrichment."""

from __future__ import annotations

from collections.abc import Callable, Mapping
from datetime import datetime, timezone
import logging
from pathlib import Path
import time
from typing import Any

from ..db import StateStore
from ..hlc import HybridClock
from ..journal import make_operation, read_journals, write_segment
from .ytdlp import MetadataFetchError

logger = logging.getLogger(__name__)
MetadataFetcher = Callable[[str], Mapping[str, Any]]


def enrich_pending(
    store: StateStore,
    sync_root: Path | str,
    device_id: str,
    fetch_metadata: MetadataFetcher,
    *,
    limit: int = 50,
    min_interval: float = 1.0,
    max_attempts: int = 3,
    sleep: Callable[[float], None] = time.sleep,
) -> tuple[int, int]:
    if limit < 1:
        raise ValueError("limit must be at least one")
    if min_interval < 0:
        raise ValueError("min_interval cannot be negative")
    if max_attempts < 1:
        raise ValueError("max_attempts must be at least one")
    root = Path(sync_root)
    if not root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {root}; run `wlsorter init` first")

    read_journals(root, store)
    store.recover_interrupted_enrichment()
    jobs = store.pending_enrichment(limit, max_attempts)
    clock = HybridClock(device_id, store.latest_clock(device_id))
    observed_clock = store.latest_clock()
    completed = 0
    failed = 0
    last_request_at: float | None = None

    for job in jobs:
        video_id = str(job["video_id"])
        if store.video_fields(video_id).get("enriched_at"):
            store.finish_enrichment(video_id)
            completed += 1
            continue
        previous_attempts = int(job["attempts"])
        for attempt in range(previous_attempts, max_attempts):
            if last_request_at is not None and min_interval:
                delay = min_interval - (time.monotonic() - last_request_at)
                if delay > 0:
                    sleep(delay)
            store.start_enrichment(video_id)
            try:
                metadata = fetch_metadata(video_id)
            except KeyboardInterrupt:
                store.defer_enrichment(video_id)
                raise
            except MetadataFetchError as error:
                last_request_at = time.monotonic()
                if error.retryable and attempt + 1 < max_attempts:
                    try:
                        sleep(max(min_interval, 1.0) * (2**attempt))
                    except KeyboardInterrupt:
                        store.defer_enrichment(video_id)
                        raise
                    continue
                store.fail_enrichment(video_id, error.code)
                logger.warning("Metadata enrichment failed for %s (%s)", video_id, error.code)
                failed += 1
                break
            else:
                last_request_at = time.monotonic()

            fields = dict(metadata)
            fields["enriched_at"] = datetime.now(timezone.utc).isoformat()
            operation = make_operation(
                device_id=device_id,
                hlc=str(
                    clock.tick(observed=[observed_clock] if observed_clock else [])
                ),
                entity="video",
                entity_id=video_id,
                fields=fields,
            )
            write_segment(root, device_id, [operation])
            store.apply_operations([operation])
            store.finish_enrichment(video_id)
            completed += 1
            break
        else:
            store.fail_enrichment(video_id, "attempt_limit_reached")
            failed += 1
    return completed, failed
