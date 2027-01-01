"""The constants for division by a constant, checked against Python's division."""

from __future__ import annotations

import random

import pytest

from isel.magic_division import (
    UnsignedDivision,
    bounded_unsigned_division,
    evaluate_exact,
    evaluate_signed,
    evaluate_unsigned,
    exact_division,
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
    # Powers of two and the most negative divisor too, for vector lanes.
    for d in range(-128, 128):
        if abs(d) < 2:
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
    for d in [*range(-60, 60), -(1 << 15), (1 << 15) - 1, 1 << 14, -(1 << 14)]:
        if abs(d) < 2:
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
        # A bound: the dividends that leave the remainder d - 1 are where the
        # magic number goes wrong first.
        largest = rng.randrange(d, top + 1)
        plan = unsigned_division(d, width, largest)
        k = largest - (largest + 1) % d
        for x in (0, d - 1, largest, largest - largest % d, k, max(k - d, 0)):
            got = evaluate_unsigned(x, plan, width, saturate=True)
            assert got == x // d, (d, largest, x)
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
    # 10^9 = 2^9 * 1953125 needs 65 bits rounding up; shifted right by 9
    # first, the dividend has 9 leading zeros and llc's magic number works.
    billion = unsigned_division(10**9, 64)
    assert billion == UnsignedDivision(0x44B82FA09B5A53, 11, False, pre_shift=9)
    assert unsigned_division(14, 32) == UnsignedDivision(0x92492493, 2, False, 1)
    # A known bound can spare the pre-shift.
    assert unsigned_division(14, 32, (1 << 31) - 1).pre_shift == 0


def test_even_divisors_shift_instead_of_incrementing() -> None:
    # Only odd divisors increment; a pre-shift comes without it.
    for width in (8, 16, 32, 64):
        for d in range(3, 3000):
            if is_power_of_two(d) or d >= 1 << width:
                continue
            plan = unsigned_division(d, width)
            assert not (plan.increment and plan.pre_shift)
            if plan.increment:
                assert d & 1
            if plan.pre_shift:
                assert d % (1 << plan.pre_shift) == 0
                assert (d >> plan.pre_shift) & 1


def test_every_8_bit_divisor_below_every_bound() -> None:
    for d in range(2, 256):
        if is_power_of_two(d):
            continue
        for largest in range(256):
            plan = unsigned_division(d, 8, largest)
            for x in range(largest + 1):
                got = evaluate_unsigned(x, plan, 8, saturate=True)
                assert got == x // d, (d, largest, x)


def test_every_8_bit_exact_division() -> None:
    for d in range(1, 256):
        plan = exact_division(d, 8)
        for x in range(0, 256, d):
            assert evaluate_exact(x, plan, 8, signed=False) == x // d
    for d in range(-128, 128):
        if d == 0:
            continue
        plan = exact_division(d, 8)
        for q in range(-128, 128):
            x = q * d
            if -128 <= x < 128 and -128 <= q < 128:
                assert evaluate_exact(x, plan, 8, signed=True) == q, (d, x)


@pytest.mark.parametrize("width", (32, 64))
def test_wide_exact_division(width: int) -> None:
    rng = random.Random(width + 1)  # noqa: S311
    for _ in range(2000):
        d = rng.randrange(1, 1 << rng.randrange(1, width))
        unsigned = exact_division(d, width)
        for q in (
            0,
            1,
            ((1 << width) - 1) // d,
            rng.randrange(((1 << width) - 1) // d),
        ):
            assert evaluate_exact(q * d, unsigned, width, signed=False) == q
        for s in (d, -d):
            signed = exact_division(s, width)
            bound = (1 << (width - 1)) // d
            for q in (0, 1, -1, bound - 1, -bound, rng.randrange(-bound, bound)):
                x = q * s
                if -(1 << (width - 1)) <= x < 1 << (width - 1):
                    assert evaluate_exact(x, signed, width, signed=True) == q


def test_bounded_divisions_below_every_bound() -> None:
    # Every dividend up to the bound, for bounds that are and are not a power
    # of two less one, and the smallest shift: one less fails somewhere.
    for d in (3, 5, 6, 7, 10, 11, 100, 641):
        for largest in (d, 2 * d + 1, 255, 1000, 4095, 5000):
            plan = bounded_unsigned_division(d, largest)
            for x in range(largest + 1):
                assert (x * plan.magic) >> plan.shift == x // d, (d, largest, x)
            # Below d - 1 every quotient is 0 and the plan is that of d - 1.
            if plan.shift > d.bit_length() - 1 and largest >= d - 1:
                smaller = plan.shift - 1
                magic = -(-(1 << smaller) // d)
                assert any(
                    (x * magic) >> smaller != x // d for x in range(largest + 1)
                ), (d, largest)


def test_bounded_divisions_of_every_8_bit_bound() -> None:
    # Every divisor and every bound in 8 bits, those below d - 1 and 0
    # included: there every quotient is 0.
    for d in range(3, 256):
        if is_power_of_two(d):
            continue
        for largest in range(256):
            plan = bounded_unsigned_division(d, largest)
            for x in range(largest + 1):
                assert (x * plan.magic) >> plan.shift == x // d, (d, largest, x)


def test_bounded_division_of_shootout_random() -> None:
    # The dividend of Shootout/random is below 139968 * 3877 + 29573; llc
    # multiplies by the same constant.
    largest = 139967 * 3877 + 29573
    plan = bounded_unsigned_division(139968, largest)
    assert (plan.magic, plan.shift) == (0x1DF75681, 46)
    rng = random.Random(1)  # noqa: S311
    for x in [largest, *(rng.randrange(largest + 1) for _ in range(20000))]:
        assert (x * plan.magic) >> plan.shift == x // 139968


def test_bounded_shift_within_the_product() -> None:
    # What keeps a target's shift within its register: from the divisor up,
    # 2^shift <= divisor * magic <= largest * magic, so a product known to
    # fit n bits has a shift below n. Below the divisor nothing does, and
    # the targets take the quotient 0 there.
    for d in range(3, 256):
        if is_power_of_two(d):
            continue
        for largest in range(d, 256):
            plan = bounded_unsigned_division(d, largest)
            assert 1 << plan.shift <= d * plan.magic <= largest * plan.magic
    plan = bounded_unsigned_division(67280421310721, (1 << 45) - 1)
    assert (plan.magic, plan.shift) == (274177, 64)


def _boundary_divisors(width: int) -> list[int]:
    """Unsigned divisors at the edges of `width` bits, factors of 2^32 + 1
    and 2^64 + 1 among them, without powers of two."""
    half = 1 << (width - 1)
    candidates = [
        3, 5, 6, 7, 10, 641, 274177, 6700417, 67280421310721,
        half - 3, half - 1, half + 1, half + 3, 3 << (width - 3),
        (1 << width) - 3, (1 << width) - 2, (1 << width) - 1,
    ]  # fmt: skip
    return sorted(
        {d for d in candidates if 3 <= d < 1 << width and not is_power_of_two(d)}
    )


def _boundary_dividends(d: int, width: int) -> list[int]:
    top = (1 << width) - 1
    half = 1 << (width - 1)
    values = [0, 1, d - 2, d - 1, d, d + 1, 2 * d - 1, 2 * d, half - 1, half, top]
    values += [top - top % d, top - top % d - 1, top - 1]
    return sorted({x for x in values if 0 <= x <= top})


@pytest.mark.parametrize("width", (16, 32, 64))
def test_unsigned_plans_at_boundaries(width: int) -> None:
    # Bounds below, at and above the divisor, for the plan of the whole width
    # and the bounded one, at every boundary dividend the bound admits.
    top = (1 << width) - 1
    for d in _boundary_divisors(width):
        dividends = _boundary_dividends(d, width)
        for largest in sorted({0, 1, d - 2, d - 1, d, d + 1, 2 * d - 1, top - 1, top}):
            if not 0 <= largest <= top:
                continue
            admitted = [x for x in dividends if x <= largest] + [largest]
            k = largest - (largest + 1) % d
            admitted += [x for x in (k, k - d) if 0 <= x <= largest]
            plan = unsigned_division(d, width, largest)
            bounded = bounded_unsigned_division(d, largest)
            for x in admitted:
                for saturate in (False, True):
                    got = evaluate_unsigned(x, plan, width, saturate=saturate)
                    assert got == x // d, (d, largest, x)
                assert (x * bounded.magic) >> bounded.shift == x // d, (d, largest, x)


@pytest.mark.parametrize("width", (16, 32, 64))
def test_signed_and_exact_plans_at_boundaries(width: int) -> None:
    low, high = -(1 << (width - 1)), (1 << (width - 1)) - 1
    divisors = [d for d in _boundary_divisors(width) if d <= high]
    divisors += [2, 4, 1 << (width - 2)]
    for magnitude in divisors:
        for d in (magnitude, -magnitude):
            plan = signed_division(d, width)
            dividends = {0, 1, -1, low, low + 1, high, high - 1}
            for q in (1, 2, high // magnitude, -(high // magnitude)):
                dividends |= {q * d - 1, q * d, q * d + 1}
            for x in sorted(v for v in dividends if low <= v <= high):
                assert evaluate_signed(x, plan, d, width) == _truncating(x, d), (d, x)
    plan = signed_division(low, width)
    for x in (low, low + 1, -1, 0, 1, high):
        assert evaluate_signed(x, plan, low, width) == _truncating(x, low), x
    top = (1 << width) - 1
    for d in [1, *_boundary_divisors(width), 1 << (width - 1)]:
        unsigned = exact_division(d, width)
        for q in sorted({0, 1, 2, top // d, top // d - 1}):
            if 0 <= q * d <= top:
                assert evaluate_exact(q * d, unsigned, width, signed=False) == q
        if d > high + 1:
            continue
        for s in (d, -d):
            signed = exact_division(s, width)
            bound = (high + 1) // d
            for q in (0, 1, -1, bound - 1, -bound, 1 - bound):
                x = q * s
                if low <= x <= high:
                    got = evaluate_exact(x, signed, width, signed=True)
                    assert got == q, (s, x)
