"""Command-line entry point for offline worker operations."""

from __future__ import annotations

import argparse
import json
import logging
import os
from pathlib import Path
import platform
import sys
from typing import Sequence
from datetime import datetime, timezone

from .config import default_config, write_config_if_missing
from .db import StateStore
from .journal import read_journals
from .state import canonical_json

logger = logging.getLogger("wlsorter")


def _paths(args: argparse.Namespace) -> tuple[Path, Path, Path]:
    data_dir = Path(args.data_dir).expanduser()
    config_path = data_dir / "config.json"
    config = json.loads(config_path.read_text(encoding="utf-8")) if config_path.exists() else default_config()
    database = Path(args.database).expanduser() if args.database else Path(config["database"]).expanduser()
    sync_root = Path(args.sync_root).expanduser() if args.sync_root else Path(config["sync_root"]).expanduser()
    return data_dir, database, sync_root


def _parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(prog="wlsorter")
    parser.add_argument("--data-dir", default=os.environ.get("WLSORTER_DATA_DIR", "~/.local/share/wlsorter"))
    parser.add_argument("--database", default=os.environ.get("WLSORTER_DATABASE"))
    parser.add_argument("--sync-root", default=os.environ.get("WLSORTER_SYNC_ROOT"))
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser("init", help="create local config/database and sync folders")
    subparsers.add_parser("status", help="show local database and journal statistics")
    export_parser = subparsers.add_parser("export", help="write the current canonical state")
    export_parser.add_argument("--output", help="output path; defaults to stdout")
    sync_parser = subparsers.add_parser("read-journal", help="apply local journal files to this database")
    sync_parser.add_argument("--sync-root", dest="journal_root", help="folder to scan (offline/local)")
    return parser


def _initialize(args: argparse.Namespace) -> int:
    data_dir, database, sync_root = _paths(args)
    project_root = Path(__file__).resolve().parents[3]
    resolved_sync_root = sync_root.resolve()
    resolved_database = database.resolve()
    if resolved_sync_root.is_relative_to(project_root):
        raise ValueError("SYNC_ROOT must be outside the project repository")
    if resolved_database.is_relative_to(resolved_sync_root):
        raise ValueError("SQLite database must be outside SYNC_ROOT")
    config_path = data_dir / "config.json"
    config = write_config_if_missing(config_path)
    config["database"] = str(database)
    config["sync_root"] = str(sync_root)
    config_path.write_text(
        json.dumps(config, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    config_path.chmod(0o600)
    device_id = str(config.get("device_id", "pc-worker"))
    database.parent.mkdir(parents=True, exist_ok=True)
    with StateStore(database):
        pass
    device_root = sync_root / "devices" / device_id
    (device_root / "journal").mkdir(parents=True, exist_ok=True)
    metadata_path = device_root / "meta.json"
    if not metadata_path.exists():
        metadata = {
            "device_id": device_id,
            "name": config.get("device_name", device_id),
            "platform": config.get("platform", platform.system().lower()),
            "created_at": datetime.now(timezone.utc).isoformat(),
        }
        metadata_path.write_text(
            json.dumps(metadata, ensure_ascii=False, sort_keys=True) + "\n",
            encoding="utf-8",
        )
    format_path = sync_root / "format.json"
    if not format_path.exists():
        format_path.parent.mkdir(parents=True, exist_ok=True)
        format_path.write_text('{"format_version":1}\n', encoding="utf-8")
    print(f"Initialized local database: {database}")
    print(f"Device journal directory: {device_root}")
    return 0


def _status(args: argparse.Namespace) -> int:
    _, database, sync_root = _paths(args)
    if not database.exists():
        print("Database not initialized. Run: wlsorter init")
        return 1
    with StateStore(database) as store:
        counts = store.entity_counts()
        state = store.state()
        print(f"Database: {database}")
        print(f"Videos: {counts.get('video', 0)}")
        print(f"Lists: {counts.get('list', 0)}")
        print(f"Video states: {counts.get('video_state', 0)}")
        print(f"Operations: {store.seen_operation_count()}")
        print(f"Sync root available: {'yes' if sync_root.is_dir() else 'no'}")
        print(f"Materialized records: {len(state['records'])}")
    return 0


def _export(args: argparse.Namespace) -> int:
    _, database, _ = _paths(args)
    if not database.exists():
        print("Database not initialized. Run: wlsorter init", file=sys.stderr)
        return 1
    with StateStore(database) as store:
        content = canonical_json(store.state()) + "\n"
    if args.output:
        output = Path(args.output).expanduser()
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(content, encoding="utf-8")
    else:
        print(content, end="")
    return 0


def main(argv: Sequence[str] | None = None) -> int:
    logging.basicConfig(level=logging.INFO, format="%(levelname)s: %(message)s")
    args = _parser().parse_args(argv)
    try:
        if args.command == "init":
            return _initialize(args)
        if args.command == "status":
            return _status(args)
        if args.command == "export":
            return _export(args)
        if args.command == "read-journal":
            root = Path(args.journal_root).expanduser() if args.journal_root else _paths(args)[2]
            _, database, _ = _paths(args)
            with StateStore(database) as store:
                count = read_journals(root, store)
                print(f"Applied operations: {count}")
            return 0
    except (OSError, ValueError, json.JSONDecodeError) as error:
        logger.error("%s", error)
        return 2
    return 2
