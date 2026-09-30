"""Upper bounds of unsigned integer values, for cheaper code where a value
is known to be small.

`unsigned_upper_bound(value)` returns a number no unsigned value of `value`
exceeds, at most `2^bits - 1` for an `iN`. It looks through constants,
`urem`, `udiv`, `and`, `lshr` by constants, `zext`, and through `add`, `mul`
and `shl` where the bounds of their operands rule out wrapping; `select` and
`phi` take the largest bound of their inputs. A cycle through phis, and
anything else, is unbounded. The walk is limited in depth.

Instruction selection divides by a constant with a shorter multiplication
where the dividend is bounded (`isel/magic_division.py`), as LLVM uses the
dividend's known leading zeros.
"""

from __future__ import annotations

from ir.ir import BlockArgument
from isel import generic as g
from isel import generic_ops
from llvm_ir.constants import ConstantInt
from llvm_ir.types import IntegerType

_DEPTH = 12


def _unsigned_constant(value: g.SourceValue) -> int | None:
    if not isinstance(g.payload(value), ConstantInt):
        return None
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return g.attr(value, "value") & (1 << typ.bits) - 1


def unsigned_upper_bound(value: g.SourceValue) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return _bound(value, typ.bits, _DEPTH, set())


def _bound(value: g.SourceValue, bits: int, depth: int, visiting: set[int]) -> int:
    full = (1 << bits) - 1
    constant = _unsigned_constant(value)
    if constant is not None:
        return constant
    if depth == 0 or id(value) in visiting:
        return full
    visiting = visiting | {id(value)}
    depth -= 1

    if isinstance(value, BlockArgument):
        incoming = [
            g.incoming_value(value, pred)
            for pred in [edge.source for edge in g.value_block(value).ins]
        ]
        return max((_bound(v, bits, depth, visiting) for v in incoming), default=full)
    if g.defining_op(value) is None:
        return full

    def operand(index: int) -> int:
        assert g.defining_op(value) is not None
        inner = g.input_value(value, index)
        inner_type = g.value_type(inner)
        if not isinstance(inner_type, IntegerType):
            return full
        return _bound(inner, inner_type.bits, depth, visiting)

    if g.matches(value, generic_ops.I_URem):
        divisor = _unsigned_constant(g.input_value(value, 1))
        if divisor:
            return min(operand(0), divisor - 1)
    elif g.matches(value, generic_ops.I_UDiv):
        divisor = _unsigned_constant(g.input_value(value, 1))
        if divisor:
            return operand(0) // divisor
    elif g.matches(value, generic_ops.I_And):
        return min(operand(0), operand(1))
    elif g.matches(value, generic_ops.I_LShr):
        amount = _unsigned_constant(g.input_value(value, 1))
        if amount is not None and amount < bits:
            return operand(0) >> amount
    elif g.matches(value, generic_ops.I_ZExt):
        return operand(0)
    elif g.matches(value, generic_ops.I_Add):
        total = operand(0) + operand(1)
        if total <= full:
            return total
    elif g.matches(value, generic_ops.I_Mul):
        product = operand(0) * operand(1)
        if product <= full:
            return product
    elif g.matches(value, generic_ops.I_Shl):
        amount = _unsigned_constant(g.input_value(value, 1))
        if amount is not None and amount < bits:
            shifted = operand(0) << amount
            if shifted <= full:
                return shifted
    elif g.matches(value, generic_ops.I_Select):
        return max(operand(1), operand(2))
    return full
