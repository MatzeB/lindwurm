"""The bitwise operations `truth_table()` makes of every VPTERNLOG table."""

from __future__ import annotations

from dataclasses import dataclass

from isel.generic_ops import I_And, I_Or, I_Xor
from mir.mioperation import MIOperationName
from x86.isel.wide_intrinsics import truth_table


@dataclass(frozen=True, slots=True)
class Bits:
    """Eight result bits, one per row of a three-input truth table."""

    value: int


@dataclass(slots=True)
class Evaluator:
    operations: int = 0

    def binary(self, name: MIOperationName, a: Bits | int, b: Bits | int) -> Bits:
        self.operations += 1
        x = a.value if isinstance(a, Bits) else a
        y = b.value if isinstance(b, Bits) else b
        if name is I_And:
            return Bits(x & y)
        if name is I_Or:
            return Bits(x | y)
        assert name is I_Xor
        return Bits(x ^ y)


# Row `i` of the table has a = bit 2 of `i`, b = bit 1 and c = bit 0.
_VARIABLES = (Bits(0xF0), Bits(0xCC), Bits(0xAA))


def _evaluate(table: int) -> tuple[int, int]:
    evaluator = Evaluator()
    result = truth_table(evaluator, _VARIABLES, table)
    bits = result.value if isinstance(result, Bits) else result
    return bits & 0xFF, evaluator.operations


def test_every_table() -> None:
    for table in range(256):
        bits, operations = _evaluate(table)
        assert bits == table, f"table {table:#04x} gives {bits:#04x}"
        assert operations <= 8, f"table {table:#04x} takes {operations}"


def test_common_tables() -> None:
    # a ^ b ^ c, the bitwise select of b and c by a, and a lone input.
    assert _evaluate(0x96) == (0x96, 2)
    assert _evaluate(0xCA) == (0xCA, 3)
    assert _evaluate(0xF0) == (0xF0, 0)
    assert _evaluate(0x00) == (0x00, 0)
    assert _evaluate(0xFF) == (0xFF, 0)
