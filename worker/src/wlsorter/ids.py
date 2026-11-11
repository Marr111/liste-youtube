"""ULID generation without third-party dependencies."""

from __future__ import annotations

from datetime import datetime, timezone
import os
import time

_CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


def new_ulid(now_ms: int | None = None) -> str:
    timestamp = int(time.time() * 1000) if now_ms is None else now_ms
    if not 0 <= timestamp < 2**48:
        raise ValueError("ULID timestamp is outside the 48-bit range")
    value = (timestamp << 80) | int.from_bytes(os.urandom(10), "big")
    encoded = ["0"] * 26
    for index in range(25, -1, -1):
        encoded[index] = _CROCKFORD[value & 31]
        value >>= 5
    return "".join(encoded)


def utc_month(now: datetime | None = None) -> str:
    current = datetime.now(timezone.utc) if now is None else now.astimezone(timezone.utc)
    return current.strftime("%Y-%m")
