from __future__ import annotations

import pytest

from isel.magic_division import DivisibilityTest, divisibility_test, is_power_of_two


@pytest.mark.parametrize("width", [3, 4, 5, 8])
@pytest.mark.parametrize("signed", [False, True])
def test_divisibility_all_values(width: int, signed: bool) -> None:
    modulus = 1 << width
    mask = modulus - 1
    maximum = modulus // 2 if signed else modulus
    for divisor in range(3, maximum):
        if is_power_of_two(divisor):
            continue
        for sign in (1, -1) if signed else (1,):
            plan = divisibility_test(divisor * sign, width, signed=signed)
            for bits in range(modulus):
                value = bits - modulus if signed and bits >= modulus // 2 else bits
                product = (bits * plan.inverse + plan.bias) & mask
                rotated = (
                    (product >> plan.rotate) | (product << (width - plan.rotate))
                ) & mask
                assert (rotated <= plan.limit) == (value % divisor == 0)


@pytest.mark.parametrize("width", [3, 4, 5, 8])
def test_unsigned_remainder_all_values(width: int) -> None:
    modulus = 1 << width
    mask = modulus - 1
    for divisor in range(3, modulus):
        if is_power_of_two(divisor):
            continue
        for remainder in range(divisor):
            plan = divisibility_test(divisor, width, signed=False, remainder=remainder)
            for value in range(modulus):
                product = (value * plan.inverse + plan.bias) & mask
                rotated = (
                    (product >> plan.rotate) | (product << (width - plan.rotate))
                ) & mask
                assert (rotated <= plan.limit) == (value % divisor == remainder)


def _passes(plan: DivisibilityTest, bits: int, width: int) -> bool:
    mask = (1 << width) - 1
    product = (bits * plan.inverse + plan.bias) & mask
    rotated = ((product >> plan.rotate) | (product << (width - plan.rotate))) & mask
    return rotated <= plan.limit


@pytest.mark.parametrize("width", [16, 32, 64])
def test_divisibility_at_boundaries(width: int) -> None:
    # Divisors at the edges of the width, and factors of 2^32 + 1 and
    # 2^64 + 1, against multiples and their neighbours at both ends.
    top = (1 << width) - 1
    half = 1 << (width - 1)
    candidates = [3, 6, 641, 274177, 6700417, 67280421310721, half - 1, half + 1]
    candidates += [3 << (width - 3), top - 2, top - 1, top]
    for divisor in candidates:
        if not 3 <= divisor <= top or is_power_of_two(divisor):
            continue
        quotients = {0, 1, 2, top // divisor - 1, top // divisor}
        values = {0, 1, top, top - 1, half, half - 1}
        for q in quotients:
            values |= {q * divisor + e for e in (-1, 0, 1, 2)}
        values = {v for v in values if 0 <= v <= top}
        for remainder in sorted({0, 1, divisor - 1}):
            plan = divisibility_test(divisor, width, signed=False, remainder=remainder)
            for value in sorted(values):
                assert _passes(plan, value, width) == (value % divisor == remainder)
        if divisor >= half:
            continue
        for d in (divisor, -divisor):
            plan = divisibility_test(d, width, signed=True)
            bound = half // divisor
            for q in (0, 1, -1, bound - 1, -bound, 1 - bound):
                for e in (-1, 0, 1):
                    value = q * divisor + e
                    if -half <= value < half:
                        bits = value & top
                        assert _passes(plan, bits, width) == (value % divisor == 0)
