"""The profitability arithmetic of x86/cmov_conversion.py, after LLVM's."""

from __future__ import annotations

import pytest

from x86.cmov_conversion import _optimized_cmov_depth, _worth_converting_loop


@pytest.mark.parametrize(
    ("true_depth", "false_depth", "expected"),
    [(0, 0, 0), (4, 0, 3), (0, 4, 3), (8, 1, 7), (5, 5, 5), (1, 2, 2)],
)
def test_optimized_cmov_depth_weights_one_side_three_quarters(
    true_depth: int, false_depth: int, expected: int
) -> None:
    assert _optimized_cmov_depth(true_depth, false_depth) == expected


@pytest.mark.parametrize(
    ("depths", "expected"),
    [
        # Independent iterations: the processor overlaps them, so a shorter
        # path inside one gains nothing, however large (LLVM converts the
        # first, whose gain takes an eighth of the depth).
        ([(32, 28), (32, 28)], False),
        ([(40, 36), (40, 36)], False),
        ([(76, 66), (76, 66)], False),
        # Below the threshold of 4 cycles.
        ([(9, 6), (9, 6)], False),
        # Carried over: the gain must grow half as fast as the depth.
        ([(22, 15), (38, 18)], True),
        ([(20, 16), (40, 34)], False),
        # Growing depth, shrinking gain.
        ([(20, 10), (40, 34)], False),
    ],
)
def test_loop_profitability(depths: list[tuple[int, int]], expected: bool) -> None:
    assert _worth_converting_loop(depths) is expected
