from __future__ import annotations

import json
from itertools import permutations
import logging
from pathlib import Path
import shutil

import pytest

from wlsorter.db import StateStore
from wlsorter.hlc import HybridClock
from wlsorter.ids import new_ulid
from wlsorter.journal import make_operation, read_journals, write_segment
from wlsorter.state import OperationError, canonical_bytes

FIXTURES = Path(__file__).parents[2] / "spec" / "fixtures"
VIDEO_ID = "dQw4w9WgXcQ"
LIST_ID = "01J00000000000000000000010"


def _operations(path: Path) -> list[dict[str, object]]:
    operations = []
    for line in path.read_text(encoding="utf-8").splitlines():
        try:
            operation = json.loads(line)
        except json.JSONDecodeError:
            continue
        if operation["v"] == 1:
            operations.append(operation)
    return operations


@pytest.mark.parametrize("fixture_name", [f"case-{index:02}.jsonl" for index in range(1, 10)])
def test_shared_fixture_produces_expected_state(tmp_path: Path, fixture_name: str) -> None:
    fixture = FIXTURES / fixture_name
    sync_root = tmp_path / "sync"
    target = sync_root / "devices" / "pc-worker" / "journal" / "2025-01"
    target.mkdir(parents=True)
    shutil.copyfile(fixture, target / "fixture.jsonl")
    expected_path = fixture.with_name(fixture.stem + ".expected.json")
    expected = json.loads(expected_path.read_text())

    with StateStore(tmp_path / "local.sqlite3") as store:
        assert read_journals(sync_root, store) >= 1
        assert store.state() == expected
        assert canonical_bytes(store.state()) == expected_path.read_bytes()
        assert read_journals(sync_root, store) == 0


def test_manual_assignment_wins_in_both_arrival_orders(tmp_path: Path) -> None:
    automatic = {
        "v": 1,
        "op": "01J00000000000000000000015",
        "dev": "pc-worker",
        "hlc": "0000000000000900-0000-pc-worker",
        "e": "video_state",
        "id": VIDEO_ID,
        "f": {
            "list_id": LIST_ID,
            "source": "auto",
            "score": 0.9,
            "suggestions": [{"list_id": LIST_ID, "score": 0.9}],
        },
    }
    manual = {
        "v": 1,
        "op": "01J00000000000000000000016",
        "dev": "phone",
        "hlc": "0000000000000800-0000-phone",
        "e": "video_state",
        "id": VIDEO_ID,
        "f": {"list_id": None, "source": "manual"},
    }
    states = []
    for index, sequence in enumerate(([automatic, manual], [manual, automatic])):
        with StateStore(tmp_path / f"manual-{index}.sqlite3") as store:
            store.apply_operations(sequence)
            states.append(store.state())
    assert states[0] == states[1]
    fields = states[0]["records"][0]["fields"]
    assert fields == {"list_id": None, "source": "manual", "score": None, "suggestions": None}


def test_generated_operation_orders_and_duplicates_converge(tmp_path: Path) -> None:
    operations = [
        {
            "v": 1,
            "op": "01J00000000000000000000020",
            "dev": "pc-worker",
            "hlc": "0000000000001200-0000-pc-worker",
            "e": "video_state",
            "id": VIDEO_ID,
            "f": {
                "list_id": LIST_ID,
                "source": "auto",
                "score": 0.9,
                "suggestions": [{"list_id": LIST_ID, "score": 0.9}],
            },
        },
        {
            "v": 1,
            "op": "01J00000000000000000000021",
            "dev": "phone",
            "hlc": "0000000000001100-0000-phone",
            "e": "video_state",
            "id": VIDEO_ID,
            "f": {"list_id": None, "source": "manual"},
        },
        {
            "v": 1,
            "op": "01J00000000000000000000022",
            "dev": "phone",
            "hlc": "0000000000001150-0000-phone",
            "e": "video_state",
            "id": VIDEO_ID,
            "f": {"list_id": "01J00000000000000000000011", "source": "manual"},
        },
        {
            "v": 1,
            "op": "01J00000000000000000000023",
            "dev": "pc-app",
            "hlc": "0000000000001050-0000-pc-app",
            "e": "video_state",
            "id": VIDEO_ID,
            "f": {"watched": True},
        },
    ]
    expected = None
    for index, order in enumerate(permutations(operations)):
        with StateStore(tmp_path / f"permutation-{index}.sqlite3") as store:
            store.apply_operations([*order, order[0]])
            state = store.state()
        if expected is None:
            expected = state
        assert state == expected
    assert expected is not None
    assert expected["records"][0]["fields"]["list_id"] == "01J00000000000000000000011"


def test_same_operation_id_with_different_payload_is_quarantined_commutatively(
    tmp_path: Path,
) -> None:
    first = make_operation(
        device_id="phone",
        hlc="0000000000001000-0000-phone",
        entity="video",
        entity_id=VIDEO_ID,
        fields={"title": "first"},
        operation_id="01J00000000000000000000017",
    )
    second = dict(first, f={"title": "second"})
    states = []
    for index, sequence in enumerate(([first, second], [second, first])):
        with StateStore(tmp_path / f"collision-{index}.sqlite3") as store:
            store.apply_operations(sequence)
            assert store.collision_count() == 1
            states.append(store.state())
    assert states == [{"records": []}, {"records": []}]


def test_segment_write_is_atomic_and_repeat_import_is_idempotent(tmp_path: Path) -> None:
    sync_root = tmp_path / "sync"
    clock = HybridClock("pc-worker")
    operation = make_operation(
        device_id="pc-worker",
        hlc=str(clock.tick(now_ms=1731283200000)),
        entity="video",
        entity_id=VIDEO_ID,
        fields={"title": "Locale"},
    )
    path = write_segment(sync_root, "pc-worker", [operation], month="2025-01")
    assert path.suffix == ".jsonl"
    assert path.read_bytes().endswith(b"\n")
    assert not list(path.parent.glob("*.part"))

    with StateStore(tmp_path / "local.sqlite3") as store:
        assert read_journals(sync_root, store) == 1
        assert read_journals(sync_root, store) == 0
        assert store.seen_operation_count() == 1


def test_malformed_and_truncated_rows_are_skipped_individually(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    sync_root = tmp_path / "sync"
    folder = sync_root / "devices" / "phone" / "journal" / "2025-01"
    folder.mkdir(parents=True)
    (folder / "segment.jsonl").write_text(
        '{"v":1,"op":"01J00000000000000000000018","dev":"phone",'
        '"hlc":"0000000000001000-0000-phone","e":"video","id":"'
        + VIDEO_ID
        + '","f":{"title":"kept"}}\n'
        'not json\n'
        '{"v":1,"op":"01J00000000000000000000019","dev":"phone",'
        '"hlc":"0000000000001001-0000-phone","e":"video","id":"'
        + VIDEO_ID
        + '","f":{"channel_name":"incomplete"}}',
        encoding="utf-8",
    )
    segment_path = folder / "segment.jsonl"
    with StateStore(tmp_path / "local.sqlite3") as store, caplog.at_level(logging.WARNING):
        assert read_journals(sync_root, store) == 1
        fields = store.state()["records"][0]["fields"]
        assert fields == {"title": "kept"}
        with segment_path.open("a", encoding="utf-8") as segment:
            segment.write("\n")
        assert read_journals(sync_root, store) == 1
        assert store.state()["records"][0]["fields"] == {
            "channel_name": "incomplete",
            "title": "kept",
        }
    assert "malformed journal row" in caplog.text
    assert "incomplete final line" in caplog.text


def test_restore_from_copied_journal_without_original_database(tmp_path: Path) -> None:
    source = FIXTURES / "case-01.jsonl"
    drive_copy = tmp_path / "remote-copy"
    device_journal = drive_copy / "devices" / "pc-worker" / "journal" / "2025-01"
    device_journal.mkdir(parents=True)
    shutil.copyfile(source, device_journal / "segment.jsonl")
    fresh_database = tmp_path / "reinstalled" / "state.sqlite3"
    with StateStore(fresh_database) as restored:
        assert read_journals(drive_copy, restored) == 2
        expected = json.loads(source.with_name(source.stem + ".expected.json").read_text())
        assert restored.state() == expected
    assert fresh_database.exists()


def test_invalid_assignment_is_rejected() -> None:
    with pytest.raises(OperationError, match="must include source"):
        make_operation(
            device_id="phone",
            hlc="0000000000001000-0000-phone",
            entity="video_state",
            entity_id=VIDEO_ID,
            fields={"list_id": LIST_ID},
        )


def test_unique_ulid_format() -> None:
    first = new_ulid(1731283200000)
    second = new_ulid(1731283200000)
    assert len(first) == 26 and first[0] in "01234567"
    assert first != second
