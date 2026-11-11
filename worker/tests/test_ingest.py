from __future__ import annotations

import csv
import json
from pathlib import Path

import pytest

from wlsorter.db import StateStore
from wlsorter.ingest.service import import_video_entries
from wlsorter.ingest.takeout import load_takeout_ids
from wlsorter.ingest.urls import extract_video_ids
from wlsorter.ingest.ytdlp import (
    WATCH_LATER_URL,
    extract_video_metadata,
    extract_watch_later,
)

VIDEO_A = "AbCdEfGh123"
VIDEO_B = "QwErTyUi456"


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        (VIDEO_A, [VIDEO_A]),
        (
            f"https://youtu.be/{VIDEO_A}?si=demo, https://www.youtube.com/watch?v={VIDEO_B}&t=20",
            [VIDEO_A, VIDEO_B],
        ),
        (
            f"Shared https://m.youtube.com/shorts/{VIDEO_A} and "
            f"https://youtube.com/live/{VIDEO_B}.",
            [VIDEO_A, VIDEO_B],
        ),
        (f"https://youtube.com.evil.example/watch?v={VIDEO_A}", []),
        (f"https://youtube.com/watch?v=short", []),
    ],
)
def test_extract_video_ids(text: str, expected: list[str]) -> None:
    assert extract_video_ids(text) == expected


def test_takeout_csv_deduplicates_id_and_url_columns(tmp_path: Path) -> None:
    path = tmp_path / "watch-later.csv"
    with path.open("w", newline="", encoding="utf-8") as file:
        writer = csv.DictWriter(file, fieldnames=["Video ID", "Video URL", "Title"])
        writer.writeheader()
        writer.writerow(
            {
                "Video ID": VIDEO_A,
                "Video URL": f"https://youtu.be/{VIDEO_A}",
                "Title": "Titolo sintetico",
            }
        )
        writer.writerow(
            {
                "Video ID": "",
                "Video URL": f"https://youtube.com/watch?v={VIDEO_B}",
                "Title": "Altro titolo",
            }
        )
    assert load_takeout_ids(path) == [VIDEO_A, VIDEO_B]


def test_takeout_json_reads_supported_video_fields(tmp_path: Path) -> None:
    path = tmp_path / "takeout.json"
    path.write_text(
        json.dumps(
            {
                "items": [
                    {"videoId": VIDEO_A, "title": "Dato sintetico"},
                    {"url": f"https://youtube.com/shorts/{VIDEO_B}"},
                ]
            }
        ),
        encoding="utf-8",
    )
    assert load_takeout_ids(path) == [VIDEO_A, VIDEO_B]


def test_takeout_rejects_unknown_file_type(tmp_path: Path) -> None:
    path = tmp_path / "takeout.txt"
    path.write_text(VIDEO_A, encoding="utf-8")
    with pytest.raises(ValueError, match=".csv or .json"):
        load_takeout_ids(path)


def test_yt_dlp_adapter_is_flat_and_requires_explicit_cookie_source() -> None:
    observed: dict[str, object] = {}

    class FakeYoutubeDL:
        def __init__(self, options):
            observed["options"] = options

        def __enter__(self):
            return self

        def __exit__(self, *_):
            return None

        def extract_info(self, url, download):
            observed["url"] = url
            observed["download"] = download
            return {
                "entries": [
                    {
                        "id": VIDEO_A,
                        "title": "Demo",
                        "channel_id": "channel-1",
                        "channel": "Canale demo",
                        "duration": 60,
                    },
                    {"id": "invalid"},
                    {"id": VIDEO_B, "duration": None},
                ]
            }

    entries = extract_watch_later(
        cookie_file=Path("/not-read/test-cookies.txt"),
        ydl_factory=FakeYoutubeDL,
    )
    assert observed["url"] == WATCH_LATER_URL
    assert observed["download"] is False
    assert observed["options"]["extract_flat"] is True
    assert observed["options"]["cookiefile"] == "/not-read/test-cookies.txt"
    assert [entry["id"] for entry in entries] == [VIDEO_A, VIDEO_B]
    assert entries[0]["is_short"] is True


def test_yt_dlp_adapter_refuses_implicit_or_ambiguous_cookie_source() -> None:
    with pytest.raises(ValueError, match="select exactly one"):
        extract_watch_later(ydl_factory=lambda _: None)
    with pytest.raises(ValueError, match="select exactly one"):
        extract_watch_later(
            cookie_file="/not-read/cookies.txt",
            browser="firefox",
            ydl_factory=lambda _: None,
        )


def test_yt_dlp_metadata_adapter_uses_explicit_browser_and_cleans_description() -> None:
    observed: dict[str, object] = {}

    class FakeYoutubeDL:
        def __init__(self, options):
            observed["options"] = options

        def __enter__(self):
            return self

        def __exit__(self, *_):
            return None

        def extract_info(self, url, download):
            observed["url"] = url
            observed["download"] = download
            return {
                "title": "Lezione",
                "channel": "Canale",
                "channel_id": "channel-1",
                "duration": 120,
                "description": "Descrizione https://example.test/xx #tag",
            }

    metadata = extract_video_metadata(
        VIDEO_A,
        browser="firefox",
        ydl_factory=FakeYoutubeDL,
    )
    assert observed["url"] == f"https://www.youtube.com/watch?v={VIDEO_A}"
    assert observed["download"] is False
    assert observed["options"]["extract_flat"] is False
    assert observed["options"]["cookiesfrombrowser"] == ("firefox",)
    assert metadata["description_snippet"] == "Descrizione"
    assert metadata["is_short"] is False


def test_local_import_is_incremental_and_emits_initial_state(tmp_path: Path) -> None:
    sync_root = tmp_path / "sync"
    device_root = sync_root / "devices" / "pc-worker" / "journal"
    device_root.mkdir(parents=True)
    with StateStore(tmp_path / "state.sqlite3") as store:
        entries = [
            {
                "id": VIDEO_A,
                "title": "Titolo sintetico",
                "channel_name": "Canale demo",
                "duration_s": 60,
                "wl_position": 3,
            },
            {"id": VIDEO_B},
            {"id": VIDEO_A, "title": "Duplicato nello stesso input"},
        ]
        assert import_video_entries(store, sync_root, "pc-worker", entries) == 4
        assert import_video_entries(store, sync_root, "pc-worker", entries) == 0
        state = store.state()
        video = next(record for record in state["records"] if record["id"] == VIDEO_A)
        video_state = next(
            record
            for record in state["records"]
            if record["entity"] == "video_state" and record["id"] == VIDEO_A
        )
        assert video["fields"]["status"] == "available"
        assert video["fields"]["wl_position"] == 3
        assert video_state["fields"] == {"hidden": False, "watched": False}
        assert len(list(sync_root.rglob("*.jsonl"))) == 1
        assert not list(sync_root.rglob("*.part"))
