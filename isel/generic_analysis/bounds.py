"""Upper bounds of scalar unsigned generic MIR integers for selection.

`unsigned_upper_bound(value)` returns a number no unsigned value of `value`
exceeds, at most `2^bits - 1` for an `iN`. It looks through constants,
`urem`, `udiv`, `and`, `lshr` by constants, `zext`, and through `add`, `mul`
and `shl` where the bounds of their operands rule out wrapping. A `select`
takes the largest bound of its arms; block arguments take the largest bound
of their incoming edge values.
The walk consumes at most 12 levels and returns the type's full range for
a revisited value or an unsupported operation. Arithmetic only sharpens a
bound when the operand bounds prove that the result cannot wrap.

This is a range query, separate from `known_bits()` in the same package:
`urem x, 10` is at most 9 even though the bit query does not analyze `urem`;
a select of 1 or 2 is at most 2, while their shared known bits allow 3.
Known bits also accepts vector terms, tracks wraparound bits, uses depth 6,
and gives PHI inputs its last query level rather than walking every edge
with a remaining depth and a path-local visited set. Neither query replaces
the other.

`dominated_upper_bound(value, block)` sharpens that bound inside `block`
by the unsigned comparisons of `value` with a constant that the branches
on its single-predecessor chain took on the way there: a block reached
only through the true edge of `icmp ult %d, 4097` gets 4096 for `%d`.

Instruction selection divides by a constant with a shorter multiplication
where the dividend is bounded (`isel/magic_division.py`), as LLVM uses the
dividend's known leading zeros.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel import generic_ops
from isel import matchers as g
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType

_DEPTH = 12
# Single-predecessor steps `dominated_upper_bound()` walks back.
_CHAIN = 8


def _unsigned_constant(value: Value) -> int | None:
    if g.int_constant(value) is None:
        return None
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return (
        g.operation(value).props(generic_ops.IConstProperties).value
        & (1 << typ.bits) - 1
    )


def unsigned_upper_bound(value: Value) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return _bound(value, typ.bits, _DEPTH, set())


def dominated_upper_bound(value: Value, block: Block) -> int:
    bound = unsigned_upper_bound(value)
    for _ in range(_CHAIN):
        if len(block.ins) != 1:
            break
        edge = block.ins[0]
        source = edge.source
        branch = source.terminator()
        if branch.name is generic_ops.I_Br and len(source.outs) == 2:
            true_edge, false_edge = source.outs
            if true_edge.dest is not false_edge.dest:
                limit = _branch_limit(
                    branch.operands[0].value, value, edge is true_edge
                )
                if limit is not None:
                    bound = min(bound, limit)
        block = source
    return bound


def _branch_limit(condition: Value, value: Value, taken: bool) -> int | None:
    """The largest `value` with which `condition` has the outcome `taken`,
    if `condition` compares `value` unsigned with a constant."""
    if not g.matches(condition, generic_ops.I_ICmp):
        return None
    compare = g.operation(condition)
    predicate = compare.props(generic_ops.CompareProperties).pred
    first, second = (operand.value for operand in compare.operands)
    if second is value and first is not value:
        first, second = second, first
        predicate = _SWAPPED.get(predicate)
    if first is not value or predicate is None:
        return None
    constant = _unsigned_constant(second)
    if constant is None:
        return None
    if not taken:
        predicate = _INVERSE.get(predicate)
    if predicate is Predicate.ULT:
        return constant - 1 if constant else None
    if predicate is Predicate.ULE:
        return constant
    return None


_SWAPPED = {
    Predicate.ULT: Predicate.UGT,
    Predicate.UGT: Predicate.ULT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}
_INVERSE = {
    Predicate.ULT: Predicate.UGE,
    Predicate.UGE: Predicate.ULT,
    Predicate.ULE: Predicate.UGT,
    Predicate.UGT: Predicate.ULE,
}


def _bound(value: Value, bits: int, depth: int, visiting: set[Value]) -> int:
    full = (1 << bits) - 1
    constant = _unsigned_constant(value)
    if constant is not None:
        return constant
    if depth == 0 or value in visiting:
        return full
    visiting = visiting | {value}
    depth -= 1

    if isinstance(value.owner, Block):
        incoming = [edge.operands[value.number].value for edge in value.owner.ins]
        return max((_bound(v, bits, depth, visiting) for v in incoming), default=full)
    operation = g.defining_op(value)
    if operation is None:
        return full

    def operand(index: int) -> int:
        inner = operation.operands[index].value
        inner_type = g.value_type(inner)
        if not isinstance(inner_type, IntegerType):
            return full
        return _bound(inner, inner_type.bits, depth, visiting)

    if operation.name is generic_ops.I_URem:
        divisor = _unsigned_constant(operation.operands[1].value)
        if divisor:
            return min(operand(0), divisor - 1)
    elif operation.name is generic_ops.I_UDiv:
        divisor = _unsigned_constant(operation.operands[1].value)
        if divisor:
            return operand(0) // divisor
    elif operation.name is generic_ops.I_And:
        return min(operand(0), operand(1))
    elif operation.name is generic_ops.I_LShr:
        amount = _unsigned_constant(operation.operands[1].value)
        if amount is not None and amount < bits:
            return operand(0) >> amount
    elif operation.name is generic_ops.I_ZExt:
        return operand(0)
    elif operation.name is generic_ops.I_Add:
        total = operand(0) + operand(1)
        if total <= full:
            return total
    elif operation.name is generic_ops.I_Mul:
        product = operand(0) * operand(1)
        if product <= full:
            return product
    elif operation.name is generic_ops.I_Shl:
        amount = _unsigned_constant(operation.operands[1].value)
        if amount is not None and amount < bits:
            shifted = operand(0) << amount
            if shifted <= full:
                return shifted
    elif operation.name is generic_ops.I_Select:
        return max(operand(1), operand(2))
    return full
