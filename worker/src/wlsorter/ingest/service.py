"""Idempotent local imports that emit journal operations."""

from __future__ import annotations

from collections.abc import Iterable, Mapping
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from ..db import StateStore
from ..hlc import HybridClock
from ..journal import make_operation, read_journals, write_segment
from ..state import OperationError
from .urls import VIDEO_ID_PATTERN


def import_video_entries(
    store: StateStore,
    sync_root: Path | str,
    device_id: str,
    entries: Iterable[Mapping[str, Any]],
) -> int:
    """Write new videos to this device's journal; never overwrite known records."""
    root = Path(sync_root)
    if not root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {root}; run `wlsorter init` first")
    read_journals(root, store)
    known_ids = store.known_video_ids()
    normalized_entries: list[dict[str, Any]] = []
    seen: set[str] = set()
    for entry in entries:
        video_id = entry.get("id")
        if not isinstance(video_id, str) or not VIDEO_ID_PATTERN.fullmatch(video_id):
            raise OperationError(f"invalid YouTube video ID: {video_id!r}")
        if video_id in known_ids or video_id in seen:
            continue
        seen.add(video_id)
        normalized_entries.append(dict(entry))
    if not normalized_entries:
        return 0

    now = datetime.now(timezone.utc).isoformat()
    clock = HybridClock(device_id, store.latest_clock(device_id))
    observed_clock = store.latest_clock()
    operations: list[dict[str, Any]] = []
    for position, entry in enumerate(normalized_entries, start=1):
        video_id = str(entry["id"])
        title = entry.get("title") if isinstance(entry.get("title"), str) else None
        duration = entry.get("duration_s")
        if (
            isinstance(duration, bool)
            or not isinstance(duration, (int, float))
            or duration < 0
        ):
            duration = None
        wl_position = entry.get("wl_position")
        if isinstance(wl_position, bool) or not isinstance(wl_position, int) or wl_position < 0:
            wl_position = position
        is_short = entry.get("is_short")
        if not isinstance(is_short, bool):
            is_short = duration < 61 if duration is not None else None
        video_fields = {
            "title": title,
            "channel_id": entry.get("channel_id")
            if isinstance(entry.get("channel_id"), str)
            else None,
            "channel_name": entry.get("channel_name")
            if isinstance(entry.get("channel_name"), str)
            else None,
            "duration_s": duration,
            "status": "available" if title else "pending_enrich",
            "wl_position": wl_position,
            "is_short": is_short,
            "first_seen_at": now,
            "last_seen_at": now,
        }
        operations.append(
            make_operation(
                device_id=device_id,
                hlc=str(clock.tick(observed=[observed_clock] if observed_clock else [])),
                entity="video",
                entity_id=video_id,
                fields=video_fields,
            )
        )
        operations.append(
            make_operation(
                device_id=device_id,
                hlc=str(clock.tick(observed=[observed_clock] if observed_clock else [])),
                entity="video_state",
                entity_id=video_id,
                fields={"watched": False, "hidden": False},
            )
        )
    write_segment(root, device_id, operations)
    return store.apply_operations(operations)
