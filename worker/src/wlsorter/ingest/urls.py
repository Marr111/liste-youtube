"""Extract YouTube video identifiers from URLs and shared text."""

from __future__ import annotations

import re
from urllib.parse import parse_qs, urlsplit

VIDEO_ID_PATTERN = re.compile(r"^[A-Za-z0-9_-]{11}$")
_URL_PATTERN = re.compile(r"https?://[^\s<>\"']+|(?:www\.)?(?:m\.)?(?:youtube\.com|youtu\.be)/[^\s<>\"']+", re.I)
_TRAILING_PUNCTUATION = ".,;:!?)]}>\"'"
_YOUTUBE_HOSTS = {
    "youtube.com",
    "www.youtube.com",
    "m.youtube.com",
    "music.youtube.com",
}


def _video_id_from_url(value: str) -> str | None:
    candidate = value.rstrip(_TRAILING_PUNCTUATION)
    if "://" not in candidate:
        candidate = "https://" + candidate
    try:
        parsed = urlsplit(candidate)
    except ValueError:
        return None
    host = (parsed.hostname or "").lower()
    video_id: str | None = None
    if host in _YOUTUBE_HOSTS:
        if parsed.path.rstrip("/") == "/watch":
            video_id = parse_qs(parsed.query).get("v", [None])[0]
        else:
            parts = [part for part in parsed.path.split("/") if part]
            if len(parts) >= 2 and parts[0].lower() in {"shorts", "live", "embed", "v"}:
                video_id = parts[1]
    elif host == "youtu.be":
        parts = [part for part in parsed.path.split("/") if part]
        if parts:
            video_id = parts[0]
    return video_id if video_id and VIDEO_ID_PATTERN.fullmatch(video_id) else None


def extract_video_ids(text: str) -> list[str]:
    """Return unique video IDs in first-seen order; ignore non-YouTube links."""
    identifiers: list[str] = []
    seen: set[str] = set()

    def add(identifier: str | None) -> None:
        if identifier and identifier not in seen:
            seen.add(identifier)
            identifiers.append(identifier)

    for match in _URL_PATTERN.finditer(text):
        add(_video_id_from_url(match.group(0)))
    for token in re.split(r"[\s,;]+", text):
        value = token.strip(_TRAILING_PUNCTUATION + "([{<")
        if VIDEO_ID_PATTERN.fullmatch(value):
            add(value)
    return identifiers
