from __future__ import annotations

import pytest

from isel.magic_division import divisibility_test, is_power_of_two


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
