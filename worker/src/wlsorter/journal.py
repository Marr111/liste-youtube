"""Append-only journal segment writing and resilient reading."""

from __future__ import annotations

import hashlib
import json
import logging
import os
from pathlib import Path
import re
from collections.abc import Iterable, Mapping
from typing import Any

from .db import StateStore
from .ids import new_ulid, utc_month
from .state import OperationError, canonical_bytes, validate_operation

logger = logging.getLogger(__name__)
_DEVICE_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")


def make_operation(
    *,
    device_id: str,
    hlc: str,
    entity: str,
    entity_id: str,
    fields: Mapping[str, Any],
    operation_id: str | None = None,
) -> dict[str, Any]:
    operation = {
        "v": 1,
        "op": operation_id or new_ulid(),
        "dev": device_id,
        "hlc": hlc,
        "e": entity,
        "id": entity_id,
        "f": dict(fields),
    }
    return validate_operation(operation)


def write_segment(
    sync_root: Path | str,
    device_id: str,
    operations: Iterable[Mapping[str, Any]],
    month: str | None = None,
) -> Path:
    """Write one complete segment via an exclusive .part file and atomic link."""
    root = Path(sync_root)
    if not _DEVICE_ID.fullmatch(device_id):
        raise ValueError("device_id must contain only ASCII letters, numbers, '_' or '-'")
    root.mkdir(parents=True, exist_ok=True)
    devices_dir = root / "devices"
    if root.is_symlink() or devices_dir.is_symlink():
        raise ValueError("sync root and devices directory must not be symbolic links")
    month_value = month or utc_month()
    if len(month_value) != 7 or month_value[4] != "-":
        raise ValueError("month must use YYYY-MM")
    device_dir = devices_dir / device_id
    journal_dir = device_dir / "journal"
    if device_dir.is_symlink() or journal_dir.is_symlink():
        raise ValueError("device and journal directories must not be symbolic links")
    device_root = journal_dir / month_value
    device_root.mkdir(parents=True, exist_ok=True)
    segment_id = new_ulid()
    final_path = device_root / f"{segment_id}.jsonl"
    part_path = device_root / f"{segment_id}.jsonl.part"
    lines = []
    for operation in operations:
        valid = validate_operation(dict(operation))
        if valid["dev"] != device_id:
            raise ValueError("all segment operations must belong to its device_id")
        lines.append(canonical_bytes(valid))
    if not lines:
        raise ValueError("cannot write an empty journal segment")

    descriptor = os.open(part_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            for line in lines:
                stream.write(line)
            stream.flush()
            os.fsync(stream.fileno())
        os.link(part_path, final_path)
        part_path.unlink()
        directory_descriptor = os.open(device_root, os.O_RDONLY)
        try:
            os.fsync(directory_descriptor)
        finally:
            os.close(directory_descriptor)
    except Exception:
        if part_path.exists():
            part_path.unlink()
        raise
    return final_path


def _read_segment(path: Path) -> tuple[list[dict[str, Any]], str, bool]:
    if path.is_symlink() or not path.is_file():
        raise OperationError(f"journal segment is not a regular file: {path}")
    raw = path.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    lines = raw.splitlines(keepends=True)
    operations: list[dict[str, Any]] = []
    complete = True
    for line_number, raw_line in enumerate(lines, start=1):
        if not raw_line.endswith(b"\n"):
            logger.warning("Ignoring incomplete final line in %s:%d", path, line_number)
            complete = False
            continue
        if not raw_line.strip():
            logger.warning("Ignoring empty line in %s:%d", path, line_number)
            continue
        try:
            decoded = json.loads(raw_line)
            if isinstance(decoded, dict) and decoded.get("v") != 1:
                logger.warning(
                    "Ignoring unsupported journal version %r in %s:%d",
                    decoded.get("v"),
                    path,
                    line_number,
                )
                continue
            operations.append(validate_operation(decoded))
        except (json.JSONDecodeError, UnicodeDecodeError, OperationError) as error:
            logger.warning("Skipping malformed journal row %s:%d: %s", path, line_number, error)
    return operations, digest, complete


def read_journals(sync_root: Path | str, store: StateStore) -> int:
    root = Path(sync_root)
    if not root.is_dir():
        raise FileNotFoundError(f"sync root does not exist: {root}")
    resolved_root = root.resolve()
    applied = 0
    for path in sorted(root.glob("devices/*/journal/**/*.jsonl")):
        if (
            path.is_symlink()
            or not path.is_file()
            or any(parent.is_symlink() for parent in path.parents if parent != root.parent)
            or not path.resolve().is_relative_to(resolved_root)
        ):
            logger.warning("Skipping non-regular journal path: %s", path)
            continue
        operations, digest, complete = _read_segment(path)
        relative_path = path.relative_to(root).as_posix()
        segment = (relative_path, digest) if complete else None
        applied += store.apply_operations(operations, segment)
    return applied
