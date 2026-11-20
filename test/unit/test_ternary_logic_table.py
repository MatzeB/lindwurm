"""The truth table of a VPTERNLOG whose operands change places."""

from __future__ import annotations

from itertools import product

from x86.isel._isel_vectors import _permuted_table


def test_permuted_table_computes_the_same_function() -> None:
    for table in range(256):
        for order in ((0, 1, 2), (0, 2, 1), (1, 0, 2), (1, 2, 0), (2, 0, 1), (2, 1, 0)):
            permuted = _permuted_table(table, order)
            for bits in product((0, 1), repeat=3):
                moved = [bits[original] for original in order]
                old = table >> (bits[0] << 2 | bits[1] << 1 | bits[2]) & 1
                new = permuted >> (moved[0] << 2 | moved[1] << 1 | moved[2]) & 1
                assert old == new, (table, order, bits)
