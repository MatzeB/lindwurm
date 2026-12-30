"""The range query ignores attributes it cannot interpret."""

from __future__ import annotations

from isel.simplify.constant_range import parse_range


def test_range_width() -> None:
    assert parse_range("i32 -4, 5") == (32, -4, 5)
    assert parse_range("iBAD 0, 1") is None
    assert parse_range("i 0, 1") is None
