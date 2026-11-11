"""Offline environment diagnostics; never inspects credential contents."""

from __future__ import annotations

from importlib.util import find_spec
import os
from pathlib import Path
import shutil
import sqlite3
import sys
from typing import Any


def diagnose(config: dict[str, Any], database: Path, sync_root: Path) -> list[tuple[str, str]]:
    checks: list[tuple[str, str]] = []
    python_ok = sys.version_info >= (3, 11)
    checks.append(
        ("Python", "OK" if python_ok else "MISSING", sys.version.split()[0] + " (requires >=3.11)")
    )
    ytdlp_available = find_spec("yt_dlp") is not None
    checks.append(
        ("yt-dlp", "OK" if ytdlp_available else "MISSING", "optional; required for Watch Later ingest")
    )
    checks.append(
        (
            "rclone",
            "OK" if shutil.which("rclone") else "MISSING",
            "optional; sync scripts use only additive copy",
        )
    )
    backend = str(config.get("embedding", {}).get("backend", "ollama"))
    if backend == "ollama":
        available = shutil.which("ollama") is not None
        checks.append(
            ("EmbeddingGemma", "OK" if available else "MISSING", "Ollama executable lookup only; no server request")
        )
    else:
        checks.append(("EmbeddingGemma", "CHECK", f"configured backend: {backend}"))
    checks.append(
        (
            "Cookie source",
            "CONFIGURED" if os.environ.get("WLSORTER_COOKIES_FILE") else "NOT SELECTED",
            "no browser database or cookie contents were read",
        )
    )
    checks.append(("Local database", "OK" if database.exists() else "NOT INITIALIZED", str(database)))
    checks.append(
        (
            "Sync folder",
            "OK" if sync_root.is_dir() else "NOT INITIALIZED",
            "local directory status only; no remote connection",
        )
    )
    try:
        with sqlite3.connect(":memory:") as connection:
            connection.execute("CREATE VIRTUAL TABLE fts_probe USING fts5(value)")
        checks.append(("FTS5", "OK", "SQLite full-text search available"))
    except sqlite3.OperationalError:
        checks.append(("FTS5", "FALLBACK", "substring search will be used"))
    return checks
