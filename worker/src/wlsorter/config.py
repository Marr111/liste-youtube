"""Local configuration file handling."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

DEFAULT_DEVICE_ID = "pc-worker"
_PROJECT_ROOT = Path(__file__).resolve().parents[3]


def default_config() -> dict[str, Any]:
    return {
        "device_id": DEFAULT_DEVICE_ID,
        "device_name": "PC worker",
        "platform": "linux",
        "sync_root": str(_PROJECT_ROOT / "YTLibrarySync"),
        "database": str(Path.home() / ".local/share/wlsorter/state.sqlite3"),
        "ingest_watch_later": False,
        "embedding": {
            "backend": "ollama",
            "model_id": "embeddinggemma",
            "dimension": 768,
            "prompt_format": "task: clustering | query: {content}",
            "ollama_url": "http://localhost:11434",
        },
        "assignment": {
            "minimum_manual_examples": 5,
            "description_weight": 0.75,
            "threshold": 0.24,
            "margin": 0.09,
            "suggestion_count": 3,
        },
        "discovery": {
            "llm_naming": False,
            "llm_model": "llama3",
            "ollama_url": "http://localhost:11434",
        },
        "sync": {
            "remote": "gdrive",
            "remote_path": "YTLibrary",
            "drive_root_folder_id": None,
        },
    }


def write_config_if_missing(path: Path) -> dict[str, Any]:
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    config = default_config()
    path.write_text(
        json.dumps(config, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    path.chmod(0o600)
    return config
