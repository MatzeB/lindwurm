"""Compare into full-width NEON lanes and blend on their bits."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import (
    CompareProperties,
    I_And,
    I_BitCast,
    I_BuiltinCall,
    I_Constant,
    I_ExtractElement,
    I_ICmp,
    I_Or,
    I_SExt,
    I_Xor,
)
from isel.simplify.predicates import swapped
from isel.vector_masks import MaskTarget, lower_vector_masks
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, VectorType
from mir.mifunction import MIFunction

from ..instruction_lists import VECTOR_ALU
from .context import Context, _instruction
from .vector_legalize import native_integer_vector
from .vectors import _bits, vector_width


class NeonMasks(MaskTarget):
    __slots__ = ()

    def compare_width(self, compare: Operation) -> int | None:
        if compare.name is I_ICmp:
            typ = g.value_type(compare.operands[0].value)
            if isinstance(typ, VectorType) and native_integer_vector(typ):
                assert isinstance(typ.element_type, IntegerType)
                return typ.element_type.bits
        return None

    def movmsk(self, width: int) -> tuple[str, VectorType] | None:
        return None


_MASKS = NeonMasks()


def lower_masks(function: MIFunction) -> None:
    if any(
        op.name is I_ICmp and _MASKS.compare_width(op)
        for block in function
        for op in block
    ):
        # Packing the sign bits for a scalar extract, bitcast or reduction
        # requires MOVMSK in the shared pass. Leave those groups intact.
        excluded = {
            operand.value
            for block in function
            for op in block
            if op.name in (I_BitCast, I_ExtractElement, I_BuiltinCall)
            for operand in op.operands
        }
        lower_vector_masks(function, _MASKS, excluded)


def mask_compare(op: Operation) -> bool:
    """An i1 vector has no register of its own. Every reader must
    consume the whole integer mask from a single comparison."""
    if op.name is not I_ICmp or _MASKS.compare_width(op) is None:
        return False
    typ = g.value_type(op.operands[0].value)
    return all(
        isinstance(use, OpOperand)
        and use.owner.name is I_SExt
        and g.value_type(use.owner.results[0]) == typ
        for use in op.results[0].uses
    )


_COMPARE = {
    Predicate.EQ: "cmeq",
    Predicate.NE: "cmeq",
    Predicate.SGE: "cmge",
    Predicate.SGT: "cmgt",
    Predicate.UGE: "cmhs",
    Predicate.UGT: "cmhi",
}


def compare(ctx: Context, op: Operation) -> Value:
    test = g.operation(op.operands[0].value)
    lhs, rhs = g.data_inputs(test)
    width = _MASKS.compare_width(test)
    assert width is not None
    size = vector_width(lhs)
    pred = test.props(CompareProperties).pred
    if pred not in _COMPARE:
        lhs, rhs, pred = rhs, lhs, swapped(pred)
    result = _instruction(ctx, VECTOR_ALU[_COMPARE[pred], size, width], lhs, rhs)
    if pred is Predicate.NE:
        return _instruction(ctx, VECTOR_ALU["not", size, 8], result)
    return result


def blend(ctx: Context, op: Operation) -> Value | None:
    """The shared mask lowering emits (mask & a) | (~mask & b). Choose
    a dying input for the tied operand when the mask has other readers."""
    if op.name is not I_Or:
        return None
    lhs, rhs = g.data_inputs(op)
    size = vector_width(lhs)
    if not (g.matches(lhs, I_And) and g.matches(rhs, I_And)):
        return None
    for direct, inverted in ((lhs, rhs), (rhs, lhs)):
        x, y = g.data_inputs(g.operation(direct))
        for index, other in enumerate(g.data_inputs(g.operation(inverted))):
            if not g.matches(other, I_Xor):
                continue
            source, ones = g.data_inputs(g.operation(other))
            if not g.matches(ones, I_Constant):
                source, ones = ones, source
            if (
                source not in (x, y)
                or not g.matches(ones, I_Constant)
                or _bits(ctx.source, ones) != (1 << size) - 1
            ):
                continue
            a = y if x is source else x
            b = g.input_value(inverted, 1 - index)
            return _blend(ctx, source, a, b, size)
    return None


def _blend(ctx: Context, mask: Value, a: Value, b: Value, size: int) -> Value:
    if len(mask.uses) > 2:
        if len(a.uses) == 1:
            return _instruction(ctx, VECTOR_ALU["bif", size, 8], a, b, mask)
        if len(b.uses) == 1:
            return _instruction(ctx, VECTOR_ALU["bit", size, 8], b, a, mask)
    return _instruction(ctx, VECTOR_ALU["bsl", size, 8], mask, a, b)
