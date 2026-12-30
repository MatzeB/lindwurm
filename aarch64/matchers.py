"""Generic MIR patterns shared by AArch64 arithmetic and addressing modes."""

from __future__ import annotations

from ir.ir import Value
from isel import generic_ops as ops
from isel import matchers as g


def left_shift(value: Value) -> tuple[Value, int] | None:
    """Recognize a logical left shift, including a scale introduced by GEP."""
    if not g.matches(value, ops.I_Shl, ops.I_Mul):
        return None
    source, amount = g.data_inputs(g.operation(value))
    bits = g.integer_bits(value)
    if value.owner.name is ops.I_Mul:
        if g.int_constant(source) is not None:
            source, amount = amount, source
        factor = g.int_constant(amount)
        if factor is None:
            return None
        factor &= (1 << bits) - 1
        if factor.bit_count() != 1:
            return None
        return source, factor.bit_length() - 1
    n = g.int_constant(amount)
    return (source, n) if n is not None and 0 <= n < bits else None
