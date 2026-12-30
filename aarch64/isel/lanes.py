"""Lane transfers between NEON registers and scalar integer registers."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import I_ExtractElement, I_InsertElement, I_ShuffleVector
from llvm_ir.types import IntegerType, VectorType
from passes.refusal import RefusedInputError

from ..gen.instructions import I_FMOVXDr
from ..instruction_lists import LANE_FORMS
from .context import Context, _instruction
from .vector_legalize import pointer_pair
from .vectors import vector_width


def shuffle_mask(value: Value) -> bool:
    """Mask constants have no register use and may have a non-native size."""
    return bool(value.uses) and all(
        isinstance(u, OpOperand) and u.owner.name is I_ShuffleVector and u.number == 2
        for u in value.uses
    )


def _lane_bits(value: Value) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if pointer_pair(typ):
        return 64
    assert isinstance(typ.element_type, IntegerType)
    return typ.element_type.bits


def _index(op: Operation, vector: Value) -> int:
    index = g.int_constant(op.operands[-1].value)
    if index is None:
        raise RefusedInputError("unsupported AArch64 variable vector lane")
    if not 0 <= index < vector_width(vector) // _lane_bits(vector):
        return 0  # The result is poison.
    return index


def _dup(ctx: Context, size: int, bits: int, source: Value) -> Value:
    if bits == size:
        return _instruction(ctx, I_FMOVXDr, source)
    return _instruction(ctx, LANE_FORMS["dup", size, bits, 0], source)


def element(ctx: Context, op: Operation) -> Value:
    vector = op.operands[0].value
    size, bits = vector_width(vector), _lane_bits(vector)
    index = _index(op, vector)
    if op.name is I_ExtractElement:
        return _instruction(ctx, LANE_FORMS["umov", size, bits, 0], vector, idx=index)
    scalar = op.operands[1].value
    if bits == size or g.is_undef_or_poison(vector):
        return _dup(ctx, size, bits, scalar)
    return _instruction(
        ctx, LANE_FORMS["ins", size, bits, 0], vector, scalar, idx=index
    )


def shuffle(ctx: Context, op: Operation) -> Value:
    result = op.results[0]
    size, bits = vector_width(result), _lane_bits(result)
    mask = g.vector_mask(result)
    if mask is None:
        raise RefusedInputError("unsupported AArch64 shuffle mask")
    lane = next((k for k in mask if k is not None), 0)
    if not all(k is None or k == lane for k in mask) or size == bits:
        raise RefusedInputError("unsupported AArch64 shuffle")
    count = vector_width(op.operands[0].value) // bits
    side, index = divmod(lane, count)
    source = op.operands[side].value
    if (
        source.owner.name is I_InsertElement
        and g.int_constant(g.input_value(source, 2)) == index
    ):
        return _dup(ctx, size, bits, g.input_value(source, 1))
    return _instruction(
        ctx, LANE_FORMS["dup", size, bits, vector_width(source)], source, idx=index
    )
