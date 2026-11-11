"""Hybrid logical clocks used to order journal operations."""

from __future__ import annotations

from dataclasses import dataclass
import re
import time
from collections.abc import Iterable

_HLC_PATTERN = re.compile(r"^(\d{16})-(\d{4})-([A-Za-z0-9][A-Za-z0-9_-]{0,63})$")
MAX_FUTURE_SKEW_MS = 5 * 60 * 1000


class ClockSkewError(ValueError):
    """Raised when a local clock cannot safely produce a bounded HLC."""


@dataclass(frozen=True, order=True)
class HybridLogicalClock:
    physical_ms: int
    counter: int
    device_id: str

    def __post_init__(self) -> None:
        if not 0 <= self.physical_ms <= 9_999_999_999_999_999:
            raise ValueError("physical time must fit in 16 decimal digits")
        if not 0 <= self.counter <= 9_999:
            raise ValueError("counter must fit in 4 decimal digits")
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,63}", self.device_id):
            raise ValueError("invalid device ID in HLC")

    def __str__(self) -> str:
        return f"{self.physical_ms:016d}-{self.counter:04d}-{self.device_id}"

    @classmethod
    def parse(cls, value: str) -> HybridLogicalClock:
        match = _HLC_PATTERN.fullmatch(value)
        if match is None:
            raise ValueError(f"invalid HLC: {value!r}")
        return cls(int(match.group(1)), int(match.group(2)), match.group(3))


class HybridClock:
    """Creates bounded local HLCs without rewriting remote timestamps."""

    def __init__(
        self,
        device_id: str,
        last: HybridLogicalClock | None = None,
        max_future_skew_ms: int = MAX_FUTURE_SKEW_MS,
    ) -> None:
        self.device_id = device_id
        self.last = last
        self.max_future_skew_ms = max_future_skew_ms
        if max_future_skew_ms < 0:
            raise ValueError("max_future_skew_ms cannot be negative")

    def tick(
        self,
        now_ms: int | None = None,
        observed: Iterable[HybridLogicalClock] = (),
    ) -> HybridLogicalClock:
        wall_ms = int(time.time() * 1000) if now_ms is None else now_ms
        if wall_ms < 0:
            raise ClockSkewError("wall clock is before the Unix epoch")
        observed_clocks = list(observed)
        upper_bound = wall_ms + self.max_future_skew_ms
        if self.last is not None and self.last.physical_ms > upper_bound:
            raise ClockSkewError("local clock moved backwards beyond the permitted skew")

        candidates = [wall_ms]
        if self.last is not None:
            candidates.append(self.last.physical_ms)
        candidates.extend(
            item.physical_ms
            for item in observed_clocks
            if item.physical_ms <= upper_bound
        )
        physical_ms = max(candidates)

        counters = [
            item.counter
            for item in observed_clocks
            if item.physical_ms == physical_ms
        ]
        if self.last is not None and self.last.physical_ms == physical_ms:
            counters.append(self.last.counter)
        counter = max(counters) + 1 if counters else 0
        if counter > 9_999:
            if now_ms is None:
                while int(time.time() * 1000) <= physical_ms:
                    time.sleep(0.001)
                return self.tick(int(time.time() * 1000), observed_clocks)
            raise ClockSkewError("HLC counter exhausted within one millisecond")

        self.last = HybridLogicalClock(physical_ms, counter, self.device_id)
        return self.last
