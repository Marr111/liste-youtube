from __future__ import annotations

import pytest

from wlsorter.hlc import ClockSkewError, HybridClock, HybridLogicalClock


def test_hlc_string_round_trip_and_lexicographic_order() -> None:
    first = HybridLogicalClock(1731283200000, 3, "phone")
    second = HybridLogicalClock(1731283200000, 3, "pc-app")
    assert HybridLogicalClock.parse(str(first)) == first
    assert str(second) < str(first)


def test_local_clock_advances_for_same_millisecond_and_observed_clock() -> None:
    clock = HybridClock("phone")
    assert str(clock.tick(now_ms=1000)) == "0000000000001000-0000-phone"
    assert str(clock.tick(now_ms=1000)) == "0000000000001000-0001-phone"
    remote = HybridLogicalClock(1250, 7, "pc-worker")
    assert str(clock.tick(now_ms=1000, observed=[remote])) == "0000000000001250-0008-phone"


def test_remote_clock_beyond_skew_is_not_adopted() -> None:
    clock = HybridClock("phone", max_future_skew_ms=300_000)
    remote = HybridLogicalClock(500_001, 50, "pc-worker")
    assert str(clock.tick(now_ms=1, observed=[remote])) == "0000000000000001-0000-phone"


def test_local_clock_does_not_emit_beyond_future_skew_after_wall_clock_regression() -> None:
    clock = HybridClock("phone", HybridLogicalClock(400_000, 0, "phone"))
    with pytest.raises(ClockSkewError):
        clock.tick(now_ms=1)


def test_counter_exhaustion_is_reported() -> None:
    clock = HybridClock("phone", HybridLogicalClock(1000, 9999, "phone"))
    with pytest.raises(ClockSkewError):
        clock.tick(now_ms=1000)
