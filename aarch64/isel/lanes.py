"""Lane transfers between NEON registers and scalar registers."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import matchers as g
from isel.generic_ops import I_ExtractElement, I_InsertElement, I_ShuffleVector, I_Trunc
from isel.isel import Forward
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import (
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from passes.refusal import RefusedInputError

from ..gen import registers as r
from ..gen.instructions import I_FMOVDr, I_FMOVSr, I_FMOVXDr
from ..instruction_lists import LANE_FORMS, VECTOR_ALU
from .context import Context, _instruction
from .vector_legalize import float_lane, pointer_pair
from .vectors import native_cast, vector_width


def shuffle_mask(value: Value) -> bool:
    """Mask constants have no register use and may have a non-native size."""
    return bool(value.uses) and all(
        isinstance(u, OpOperand) and u.owner.name is I_ShuffleVector and u.number == 2
        for u in value.uses
    )


def _lane_bits(value: Value) -> int:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if bits := float_lane(typ):
        return bits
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


def _low(ctx: Context, value: Value, size: int, bits: int, *, extract: bool) -> Value:
    """The low S/D view is a copy only if allocation separates the registers."""
    cls = r.CLS_FPR64 if size == 64 else r.CLS_FPR128
    sub = r.AArch64SubReg.ssub if bits == 32 else r.AArch64SubReg.dsub
    result = _instruction(ctx, I_FMOVSr if bits == 32 else I_FMOVDr, value)
    if extract:
        read = RegisterClassOperand(cls)
        read.subregister_index = sub
        operand_constraints(g.operation(result))[0] = read
    else:
        typ = result.type
        assert isinstance(typ, RegisterClassResult)
        typ.register_class = cls
        typ.subregister_index = sub
    return result


def element(ctx: Context, op: Operation) -> Value | Forward:
    vector = op.operands[0].value
    size, bits = vector_width(vector), _lane_bits(vector)
    index = _index(op, vector)
    typ = g.value_type(vector)
    assert isinstance(typ, VectorType)
    if float_lane(typ):
        if op.name is I_ExtractElement:
            if size == bits:
                return Forward(vector)
            if not index:
                return _low(ctx, vector, size, bits, extract=True)
            return _instruction(
                ctx, LANE_FORMS["mov", bits, bits, size], vector, idx=index
            )
        scalar = op.operands[1].value
        if size == bits:
            return Forward(scalar)
        source = _low(ctx, scalar, size, bits, extract=False)
        if g.is_undef_or_poison(vector) and not index:
            return source
        return _instruction(
            ctx, LANE_FORMS["ins", size, bits, size], vector, source, idx=index, idx2=0
        )
    if op.name is I_ExtractElement:
        return _instruction(ctx, LANE_FORMS["umov", size, bits, 0], vector, idx=index)
    scalar = op.operands[1].value
    if bits == size or g.is_undef_or_poison(vector):
        return _dup(ctx, size, bits, scalar)
    return _instruction(
        ctx, LANE_FORMS["ins", size, bits, 0], vector, scalar, idx=index
    )


def _reverse_bytes(
    ctx: Context, source: Value, size: int, defined: list[tuple[int, int]]
) -> Value:
    count = size // 8
    for group in (2, 4, 8):
        if all(k % count == (i ^ (group - 1)) for i, k in defined):
            return _instruction(ctx, VECTOR_ALU[f"rev{8 * group}", size, 8], source)
    if size == 128 and all(k % count == 15 - i for i, k in defined):
        halves = _instruction(ctx, VECTOR_ALU["rev64", 128, 8], source)
        return _instruction(ctx, VECTOR_ALU["ext", 128, 8], halves, halves, imm=8)
    raise RefusedInputError("unsupported AArch64 shuffle")


def _permutation(
    ctx: Context, op: Operation, mask: tuple[int | None, ...], size: int, bits: int
) -> Value | Forward:
    """Match lane numbers in the concatenation of the two inputs. A
    missing lane may take any value, including on either side of EXT."""
    lhs, rhs = (v.value for v in op.operands[:2])
    count = len(mask)
    defined = [(i, k) for i, k in enumerate(mask) if k is not None]
    if vector_width(lhs) != size:
        # The shared legalizer pads a D register into Q with undefined
        # lanes, or reads either complete half of Q. Use one lane move.
        if size == 128:
            if all(k == i for i, k in defined) and all(
                g.matches(v, I_Trunc) and native_cast(g.operation(v))
                for v in (lhs, rhs)
            ):
                return _instruction(
                    ctx,
                    VECTOR_ALU["uzp1", 128, bits],
                    g.input_value(lhs, 0),
                    g.input_value(rhs, 0),
                )
            half = count // 2
            if all(k == i % half for i, k in defined):
                return _instruction(ctx, LANE_FORMS["dup", 128, 64, 64], lhs, idx=0)
        else:
            for index in (0, 1):
                if all(k == index * count + i for i, k in defined):
                    return _instruction(
                        ctx, LANE_FORMS["mov", 64, 64, 128], lhs, idx=index
                    )
        raise RefusedInputError("unsupported AArch64 resizing shuffle")
    i, k = defined[0]
    start = (k - i) % (2 * count)
    if all(k == (start + i) % (2 * count) for i, k in defined):
        if start >= count:
            lhs, rhs, start = rhs, lhs, start - count
    elif all(k // count == defined[0][1] // count for _, k in defined):
        # One input, with wraparound. A reversal within each 16, 32 or
        # 64 bits is a REV on bytes for byte lanes.
        lhs = rhs = op.operands[k // count].value
        start %= count
        if not all(k % count == (start + i) % count for i, k in defined):
            if bits == 8:
                return _reverse_bytes(ctx, lhs, size, defined)
            raise RefusedInputError("unsupported AArch64 shuffle")
    else:
        for part in (0, 1):
            if all(
                k == (i % 2) * count + i // 2 + part * (count // 2) for i, k in defined
            ):
                family = "zip"
            elif all(k == 2 * i + part for i, k in defined):
                family = "uzp"
            elif all(k == (i % 2) * count + (i & ~1) + part for i, k in defined):
                family = "trn"
            else:
                continue
            return _instruction(
                ctx, VECTOR_ALU[f"{family}{part + 1}", size, bits], lhs, rhs
            )
        raise RefusedInputError("unsupported AArch64 shuffle")
    if start == 0:
        return Forward(lhs)
    return _instruction(
        ctx, VECTOR_ALU["ext", size, 8], lhs, rhs, imm=start * bits // 8
    )


def shuffle(ctx: Context, op: Operation) -> Value | Forward:
    result = op.results[0]
    size, bits = vector_width(result), _lane_bits(result)
    mask = g.vector_mask(result)
    if mask is None:
        raise RefusedInputError("unsupported AArch64 shuffle mask")
    lane = next((k for k in mask if k is not None), 0)
    if not all(k is None or k == lane for k in mask):
        return _permutation(ctx, op, mask, size, bits)
    if size == bits:
        raise RefusedInputError("unsupported AArch64 shuffle")
    count = vector_width(op.operands[0].value) // bits
    side, index = divmod(lane, count)
    source = op.operands[side].value
    if (
        source.owner.name is I_InsertElement
        and g.int_constant(g.input_value(source, 2)) == index
    ):
        scalar = g.input_value(source, 1)
        typ = g.value_type(source)
        assert isinstance(typ, VectorType)
        if float_lane(typ):
            low = scalar if bits == 64 else _low(ctx, scalar, 64, bits, extract=False)
            return _instruction(ctx, LANE_FORMS["dup", size, bits, 64], low, idx=0)
        return _dup(ctx, size, bits, scalar)
    return _instruction(
        ctx, LANE_FORMS["dup", size, bits, vector_width(source)], source, idx=index
    )
