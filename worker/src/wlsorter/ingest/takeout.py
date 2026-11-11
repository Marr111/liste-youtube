"""Import video IDs from local Google Takeout CSV or JSON files."""

from __future__ import annotations

import csv
import json
from pathlib import Path
import re
from typing import Any

from .urls import VIDEO_ID_PATTERN, extract_video_ids

_RELEVANT_KEY = re.compile(r"(video|url|link|watch|^id$)", re.I)


def _ids_for_value(value: Any) -> list[str]:
    if not isinstance(value, str):
        return []
    result = extract_video_ids(value)
    candidate = value.strip()
    if VIDEO_ID_PATTERN.fullmatch(candidate) and candidate not in result:
        result.append(candidate)
    return result


def _walk_json(value: Any) -> list[str]:
    identifiers: list[str] = []
    if isinstance(value, dict):
        for key, child in value.items():
            if _RELEVANT_KEY.search(str(key)):
                identifiers.extend(_ids_for_value(child))
            if isinstance(child, (dict, list)):
                identifiers.extend(_walk_json(child))
    elif isinstance(value, list):
        for child in value:
            identifiers.extend(_walk_json(child))
    return identifiers


def load_takeout_ids(path: Path | str) -> list[str]:
    source = Path(path)
    suffix = source.suffix.lower()
    content = source.read_text(encoding="utf-8-sig")
    if suffix == ".json":
        try:
            values = _walk_json(json.loads(content))
        except json.JSONDecodeError as error:
            raise ValueError(f"invalid Takeout JSON at {source}:{error.lineno}") from error
    elif suffix == ".csv":
        values = []
        reader = csv.DictReader(content.splitlines())
        if reader.fieldnames is None:
            raise ValueError(f"Takeout CSV has no header: {source}")
        for row in reader:
            for key, value in row.items():
                if key is not None and _RELEVANT_KEY.search(key):
                    values.extend(_ids_for_value(value))
    else:
        raise ValueError("Takeout input must be a .csv or .json file")
    return list(dict.fromkeys(values))
