"""Opt-in yt-dlp extraction of the private Watch Later playlist."""

from __future__ import annotations

from collections.abc import Callable, Mapping
from pathlib import Path
import re
from typing import Any

from .urls import VIDEO_ID_PATTERN

WATCH_LATER_URL = "https://www.youtube.com/playlist?list=WL"


class YtDlpUnavailableError(RuntimeError):
    """yt-dlp is missing or no explicit cookie source was selected."""


class MetadataFetchError(RuntimeError):
    def __init__(self, code: str, retryable: bool = False) -> None:
        self.code = code
        self.retryable = retryable
        super().__init__(code)


def _factory_and_options(
    *,
    cookie_file: Path | str | None,
    browser: str | None,
    extract_flat: bool,
    ydl_factory: Callable[[dict[str, Any]], Any] | None,
) -> tuple[Callable[[dict[str, Any]], Any], dict[str, Any]]:
    if bool(cookie_file) == bool(browser):
        raise ValueError("select exactly one of cookie_file or browser")
    if ydl_factory is None:
        try:
            from yt_dlp import YoutubeDL
        except ImportError as error:
            raise YtDlpUnavailableError(
                "yt-dlp is not installed; install it in the worker environment"
            ) from error
        ydl_factory = YoutubeDL

    options: dict[str, Any] = {
        "extract_flat": extract_flat,
        "skip_download": True,
        "quiet": True,
        "no_warnings": True,
    }
    if cookie_file:
        options["cookiefile"] = str(Path(cookie_file).expanduser())
    else:
        options["cookiesfrombrowser"] = (browser,)
    return ydl_factory, options


def extract_watch_later(
    *,
    cookie_file: Path | str | None = None,
    browser: str | None = None,
    ydl_factory: Callable[[dict[str, Any]], Any] | None = None,
) -> list[dict[str, Any]]:
    """Fetch flat playlist entries; callers must explicitly select cookie access."""
    factory, options = _factory_and_options(
        cookie_file=cookie_file,
        browser=browser,
        extract_flat=True,
        ydl_factory=ydl_factory,
    )
    with factory(options) as ydl:
        playlist = ydl.extract_info(WATCH_LATER_URL, download=False)
    if not isinstance(playlist, Mapping):
        return []
    entries = playlist.get("entries") or []
    result = []
    for position, entry in enumerate(entries, start=1):
        if not isinstance(entry, Mapping):
            continue
        video_id = entry.get("id")
        if not isinstance(video_id, str) or not VIDEO_ID_PATTERN.fullmatch(video_id):
            continue
        duration = entry.get("duration")
        if isinstance(duration, bool) or not isinstance(duration, (int, float)):
            duration = None
        result.append(
            {
                "id": video_id,
                "title": entry.get("title") if isinstance(entry.get("title"), str) else None,
                "channel_id": entry.get("channel_id")
                if isinstance(entry.get("channel_id"), str)
                else None,
                "channel_name": entry.get("channel")
                if isinstance(entry.get("channel"), str)
                else None,
                "duration_s": duration,
                "wl_position": position,
                "is_short": duration is not None and duration < 61,
            }
        )
    return result


def extract_video_metadata(
    video_id: str,
    *,
    cookie_file: Path | str | None = None,
    browser: str | None = None,
    ydl_factory: Callable[[dict[str, Any]], Any] | None = None,
) -> dict[str, Any]:
    """Fetch one video's metadata using an explicitly selected cookie source."""
    if not VIDEO_ID_PATTERN.fullmatch(video_id):
        raise ValueError(f"invalid YouTube video ID: {video_id!r}")
    factory, options = _factory_and_options(
        cookie_file=cookie_file,
        browser=browser,
        extract_flat=False,
        ydl_factory=ydl_factory,
    )
    try:
        from yt_dlp.utils import DownloadError
    except ImportError:
        download_errors: tuple[type[BaseException], ...] = ()
    else:
        download_errors = (DownloadError,)
    try:
        with factory(options) as ydl:
            info = ydl.extract_info(f"https://www.youtube.com/watch?v={video_id}", download=False)
    except download_errors as error:
        detail = str(error).lower()
        retryable = any(
            marker in detail
            for marker in ("429", "500", "502", "503", "504", "too many requests")
        )
        raise MetadataFetchError(
            "temporary_http_error" if retryable else "extract_failed",
            retryable=retryable,
        ) from None
    if not isinstance(info, Mapping):
        raise MetadataFetchError("metadata_unavailable")
    duration = info.get("duration")
    if isinstance(duration, bool) or not isinstance(duration, (int, float)) or duration < 0:
        duration = None
    title = info.get("title") if isinstance(info.get("title"), str) else None
    raw_description = info.get("description")
    description = raw_description if isinstance(raw_description, str) else ""
    description = re.sub(r"https?://\S+", "", description)
    description = re.sub(r"(?:#\w+\s*)+$", "", description).strip()
    return {
        "title": title,
        "channel_id": info.get("channel_id") if isinstance(info.get("channel_id"), str) else None,
        "channel_name": info.get("channel") if isinstance(info.get("channel"), str) else None,
        "duration_s": duration,
        "description_snippet": description[:500] or None,
        "status": "available" if title else "unavailable",
        "is_short": duration < 61 if duration is not None else None,
    }
