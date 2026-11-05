"""Scalar floating-point selects that can stay in XMM registers.

Match FP comparisons of either precision before the generic flags/CMOV path.
Only the low scalar lane is significant. Ordinary LLVM FP environment rules
apply, as for arithmetic; constrained comparisons are not handled here.
See doc/x86_isel.md for predicate, min/max and subtarget choices.
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ops import CompareProperties
from isel.isel import isel_parent
from llvm_ir.instructions import Predicate
from llvm_ir.types import typ_double, typ_float
from mir.mioperation import MIOperationName, new_mi_operation
from x86 import isel
from x86.gen import instructions as ins
from x86.gen.features import X86Feature
from x86.isel.isel_context import X86ISel
from x86.operands import add_reg_op, add_reg_res

# CMPSS/CMPSD predicate immediate and whether to exchange the operands.
# UEQ/ONE require AVX's extended predicates; SSE keeps the CMOV fallback.
_MASK_PREDICATES = {
    Predicate.OEQ: (0, False),
    Predicate.OLT: (1, False),
    Predicate.OLE: (2, False),
    Predicate.UNO: (3, False),
    Predicate.UNE: (4, False),
    Predicate.UGE: (5, False),
    Predicate.UGT: (6, False),
    Predicate.ORD: (7, False),
    Predicate.OGT: (1, True),
    Predicate.OGE: (2, True),
    Predicate.ULE: (5, True),
    Predicate.ULT: (6, True),
    Predicate.UEQ: (8, False),
    Predicate.ONE: (12, False),
}

# Normalize the comparison to compare the true arm against the false arm.
_SWAPPED_MINMAX = {
    Predicate.OLT: Predicate.OGT,
    Predicate.OGT: Predicate.OLT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}


def _value(ctx: X86ISel, value: Value) -> Value:
    result = isel._isel_value_now(ctx, value)
    assert result is not None
    return result


def _binary(
    block: Block,
    op: MIOperationName,
    first: Value,
    second: Value,
    cc: int | None = None,
) -> Value:
    properties = None if cc is None else op.properties_type(cc=cc)
    operation = new_mi_operation(op, block, properties)
    add_reg_op(operation, op.OP_src1, first)
    add_reg_op(operation, op.OP_src2, second)
    return add_reg_res(operation, op.RES_dst)


def _minmax(
    ctx: X86ISel, select: Operation, compare: Operation, block: Block
) -> Value | None:
    _, true, false = g.data_inputs(select)
    lhs, rhs = g.data_inputs(compare)
    pred = compare.props(CompareProperties).pred
    if pred not in _SWAPPED_MINMAX:
        return None
    if lhs is false and rhs is true:
        pred = _SWAPPED_MINMAX[pred]
    elif lhs is not true or rhs is not false:
        return None
    # MIN/MAX choose their second operand for unordered or equal inputs.
    # These four predicates choose the same arm for both cases. OLE/OGE and
    # ULT/UGT do not, so folding those would change NaNs or signed zero.
    minimum = pred in (Predicate.OLT, Predicate.ULE)
    if pred in (Predicate.ULE, Predicate.UGE):
        true, false = false, true
    if g.value_type(select.results[0]) is typ_float:
        op = ins.I_MINSSrr if minimum else ins.I_MAXSSrr
    else:
        op = ins.I_MINSDrr if minimum else ins.I_MAXSDrr
    return _binary(block, op, _value(ctx, true), _value(ctx, false))


def select_fp(ctx: X86ISel, select: Operation) -> Value | None:
    """Return an XMM select, or None for the existing GPR/CMOV lowering."""
    if g.value_type(select.results[0]) not in (typ_float, typ_double):
        return None
    compare, true, false = g.data_inputs(select)
    if not g.matches(compare, generic_ops.I_FCmp):
        return None
    compare_type = g.value_type(g.input_value(compare, 0))
    if compare_type not in (typ_float, typ_double):
        return None
    if g.operation(compare).props(CompareProperties).pred in (
        Predicate.FCMP_TRUE,
        Predicate.FCMP_FALSE,
    ):
        return _value(
            ctx,
            true
            if g.operation(compare).props(CompareProperties).pred is Predicate.FCMP_TRUE
            else false,
        )
    block = isel_parent(ctx, select)
    if (result := _minmax(ctx, select, g.operation(compare), block)) is not None:
        return result
    avx = X86Feature.FeatureAVX in ctx.policy.features
    cc, swap = _MASK_PREDICATES[g.operation(compare).props(CompareProperties).pred]
    if cc >= 8 and not avx:
        return None
    lhs, rhs = g.data_inputs(g.operation(compare))
    if swap:
        lhs, rhs = rhs, lhs
    single = g.value_type(select.results[0]) is typ_float
    # Emit legacy forms here; select_vex removes ties and chooses VEX forms.
    # Extended predicates only reach that rewrite in AVX-enabled functions.
    op = ins.I_CMPSSrri if compare_type is typ_float else ins.I_CMPSDrri
    mask = _binary(block, op, _value(ctx, lhs), _value(ctx, rhs), cc)
    if compare_type is typ_float and not single:
        # The float comparison defines only 32 mask bits. Duplicate them
        # before a double blend (or bitwise fallback) reads all low 64 bits.
        op = ins.I_PSHUFDri
        shuffle = new_mi_operation(op, block, op.properties_type(src2=0))
        add_reg_op(shuffle, op.OP_src1, mask)
        mask = add_reg_res(shuffle, op.RES_dst)
    # A double mask already defines all bits a float selection reads.
    # Positive zero is all zero bits; negative zero must take the full path.
    if g.float_constant_bits(false) == 0:
        return _binary(block, ins.I_ANDPSrr, mask, _value(ctx, true))
    if g.float_constant_bits(true) == 0:
        return _binary(block, ins.I_ANDNPSrr, mask, _value(ctx, false))
    first, second = _value(ctx, false), _value(ctx, true)
    if avx or X86Feature.FeatureSSE41 in ctx.policy.features:
        if avx:
            op = ins.I_VBLENDVPSrrr if single else ins.I_VBLENDVPDrrr
        else:
            op = ins.I_BLENDVPSrr0 if single else ins.I_BLENDVPDrr0
        operation = new_mi_operation(op, block)
        if not avx:
            add_reg_op(operation, op.OP_XMM0, mask)
        add_reg_op(operation, op.OP_src1, first)
        add_reg_op(operation, op.OP_src2, second)
        if avx:
            add_reg_op(operation, op.OP_src3, mask)
        return add_reg_res(operation, op.RES_dst)
    selected = _binary(block, ins.I_ANDPSrr, mask, second)
    otherwise = _binary(block, ins.I_ANDNPSrr, mask, first)
    return _binary(block, ins.I_ORPSrr, selected, otherwise)
