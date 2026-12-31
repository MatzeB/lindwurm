"""Floating NEON operations on full lanes of a D or Q register."""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_ops import I_FPExt, I_FPTrunc, I_SIToFP, I_UIToFP
from llvm_ir.types import VectorType

from ..gen.instructions import I_CSINVWr, I_FCSELDrrr
from ..instruction_lists import LANE_FORMS, VECTOR_ALU
from .conditions import condition_flags
from .context import Context, _instruction
from .vector_legalize import FP_CONVERSIONS
from .vectors import vector_width


def convert(ctx: Context, op: Operation) -> Value:
    """Match widths before conversion by extending an integer or an
    exactly representable float. A narrower integer result needs only
    the low bits for all in-range inputs of a non-saturating cast."""
    source, result = op.operands[0].value, op.results[0]
    src, dst = vector_width(source), vector_width(result)
    form = FP_CONVERSIONS[op.name]
    if op.name in (I_FPExt, I_FPTrunc):
        return _instruction(ctx, VECTOR_ALU[form, dst, 32], source)
    typ = g.value_type(result)
    assert isinstance(typ, VectorType)
    size = max(src, dst)
    bits = size // typ.num_elements
    if src < dst:
        if op.name in (I_SIToFP, I_UIToFP):
            extend = "sshll" if op.name is I_SIToFP else "ushll"
            source = _instruction(ctx, VECTOR_ALU[extend, 64, 32], source, imm=0)
        else:
            source = _instruction(ctx, VECTOR_ALU["fcvtl", 128, 32], source)
    value = _instruction(ctx, VECTOR_ALU[form, size, bits], source)
    if dst < src:
        return _instruction(ctx, VECTOR_ALU["xtn", 64, 32], value)
    return value


def select_vector(ctx: Context, op: Operation) -> Value:
    """Select a whole D by its bit pattern, or broadcast the scalar
    condition to a Q mask for a destructive bitwise select."""
    test, lhs, rhs = g.data_inputs(op)
    flags, cond = condition_flags(ctx, test, op.block)
    if vector_width(lhs) == 64:
        return _instruction(ctx, I_FCSELDrrr, lhs, rhs, flags, cond=cond)
    bits = _instruction(ctx, I_CSINVWr, None, None, flags, cond=cond ^ 1)
    mask = _instruction(ctx, LANE_FORMS["dup", 128, 32, 0], bits)
    return _instruction(ctx, VECTOR_ALU["bsl", 128, 8], mask, lhs, rhs)
