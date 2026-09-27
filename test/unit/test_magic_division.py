"""The constants for division by a constant, checked against Python's division."""

from __future__ import annotations

import random

import pytest

from isel.magic_division import (
    bounded_unsigned_division,
    evaluate_signed,
    evaluate_unsigned,
    is_power_of_two,
    signed_division,
    unsigned_division,
)


def _truncating(a: int, b: int) -> int:
    quotient = abs(a) // abs(b)
    return quotient if (a < 0) == (b < 0) else -quotient


def test_every_8_bit_divisor_and_dividend() -> None:
    for d in range(2, 256):
        if is_power_of_two(d):
            continue
        plan = unsigned_division(d, 8)
        for saturate in (False, True):
            for x in range(256):
                assert evaluate_unsigned(x, plan, 8, saturate=saturate) == x // d
    for d in range(-128, 128):
        if abs(d) < 2 or is_power_of_two(abs(d)):
            continue
        plan = signed_division(d, 8)
        for x in range(-128, 128):
            assert evaluate_signed(x, plan, d, 8) == _truncating(x, d)


def test_16_bit_divisors_against_every_dividend() -> None:
    rng = random.Random(16)  # noqa: S311
    divisors = [*range(2, 100), *(rng.randrange(100, 1 << 16) for _ in range(30))]
    for d in [*divisors, (1 << 16) - 1, (1 << 15) + 1]:
        if is_power_of_two(d):
            continue
        plan = unsigned_division(d, 16)
        for x in range(1 << 16):
            assert evaluate_unsigned(x, plan, 16, saturate=True) == x // d
    for d in [*range(-60, 60), -(1 << 15), (1 << 15) - 1]:
        if abs(d) < 2 or is_power_of_two(abs(d)):
            continue
        plan = signed_division(d, 16)
        for x in range(-(1 << 15), 1 << 15):
            assert evaluate_signed(x, plan, d, 16) == _truncating(x, d)


@pytest.mark.parametrize("width", (32, 64))
def test_wide_divisors_at_boundary_dividends(width: int) -> None:
    rng = random.Random(width)  # noqa: S311
    top = (1 << width) - 1
    for _ in range(2000):
        d = rng.randrange(3, 1 << (width if rng.random() < 0.5 else 20))
        if is_power_of_two(d):
            continue
        plan = unsigned_division(d, width)
        for x in (0, 1, d - 1, d, d + 1, top, top - top % d, top - top % d - 1):
            for saturate in (False, True):
                got = evaluate_unsigned(x, plan, width, saturate=saturate)
                assert got == x // d, (d, x)
        s = rng.randrange(-(1 << (width - 1)), 1 << (width - 1))
        if abs(s) < 2 or is_power_of_two(abs(s)):
            continue
        signed_plan = signed_division(s, width)
        for x in (0, 1, -1, s, -s, (1 << (width - 1)) - 1, -(1 << (width - 1))):
            if -(1 << (width - 1)) <= x < 1 << (width - 1):
                got = evaluate_signed(x, signed_plan, s, width)
                assert got == _truncating(x, s), (s, x)


def test_known_constants() -> None:
    assert unsigned_division(3, 32) == unsigned_division(3, 32).__class__(
        0xAAAAAAAB, 1, increment=False
    )
    # 7 needs 33 bits rounding up; rounding down it takes 32.
    seven = unsigned_division(7, 32)
    assert seven.increment and seven.magic == 0x49249249
    assert signed_division(7, 32).magic == 0x92492493 - (1 << 32)


def test_bounded_divisions_below_every_bound() -> None:
    # Every dividend up to the bound, for bounds that are and are not a power
    # of two less one, and the smallest shift: one less fails somewhere.
    for d in (3, 5, 6, 7, 10, 11, 100, 641):
        for largest in (d, 2 * d + 1, 255, 1000, 4095, 5000):
            plan = bounded_unsigned_division(d, largest)
            for x in range(largest + 1):
                assert (x * plan.magic) >> plan.shift == x // d, (d, largest, x)
            if plan.shift > d.bit_length() - 1:
                smaller = plan.shift - 1
                magic = -(-(1 << smaller) // d)
                assert any(
                    (x * magic) >> smaller != x // d for x in range(largest + 1)
                ), (d, largest)


def test_bounded_division_of_shootout_random() -> None:
    # The dividend of Shootout/random is below 139968 * 3877 + 29573; llc
    # multiplies by the same constant.
    largest = 139967 * 3877 + 29573
    plan = bounded_unsigned_division(139968, largest)
    assert (plan.magic, plan.shift) == (0x1DF75681, 46)
    rng = random.Random(1)  # noqa: S311
    for x in [largest, *(rng.randrange(largest + 1) for _ in range(20000))]:
        assert (x * plan.magic) >> plan.shift == x // 139968
