"""Selection of float and double values for AArch64: constants, the bit
casts between S or D and W or X registers, and arithmetic.

A float lives in an FPR32 value, a double in an FPR64 one (S and D of the
V registers). A constant is made as llc makes it (isFPImmLegal): +0.0 by
MOVI D or from WZR, the 256 values of the FMOV immediate by FMOV, any other
with at most two integer moves into W or X and an FMOV from there. The
rest are loads from the function's constant pool, which scalar
legalization makes (`float_immediate()`, isel/pool_entries.py). A plain
store of a constant stores its bits from a general register instead
(`R_STORE_FLOAT_BITS`).

Arithmetic is one instruction per operation: FADD, FSUB, FMUL, FDIV, FNEG,
FABS and FSQRT. FNMUL computes the negation of a product only the
negation reads. `FLOAT_REWRITES` make `I_FMA` of `llvm.fma`,
`llvm.fmuladd` and contractable sums, and take negations into it, for
FMADD, FMSUB, FNMADD and FNMSUB (isel/contraction.py,
isel/fma_negation.py).
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import matchers as g
from isel.contraction import R_FORM_FMA, R_NEGATE_FUSED, contract_sum_rule
from isel.fma_negation import fold_fma_negations
from isel.generic_build import build_iconst, function_of
from isel.generic_ext_ops import I_FMA, FMAProperties
from isel.generic_ops import (
    BuiltinCallProperties,
    FConstProperties,
    I_FAdd,
    I_FConst,
    I_FDiv,
    I_FMul,
    I_FSub,
    I_PoisonValue,
    I_Store,
    I_UndefValue,
    LegalizedScalarType,
    MemoryAccessProperties,
)
from isel.generic_rewrite import GenericRewriteContext
from isel.legalize import ScalarLegalizationContext
from isel.rewrite import RewriteRule
from llvm_ir.types import IntegerType, Type, typ_double, typ_float
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mioperation import MIOperationName

from ..constants import materialize
from ..gen.instructions import (
    I_MOVID,
    I_FABSDr,
    I_FABSSr,
    I_FADDDrr,
    I_FADDSrr,
    I_FDIVDrr,
    I_FDIVSrr,
    I_FMADDDrrr,
    I_FMADDSrrr,
    I_FMOVDi,
    I_FMOVDXr,
    I_FMOVSi,
    I_FMOVSWr,
    I_FMOVWSr,
    I_FMOVXDr,
    I_FMSUBDrrr,
    I_FMSUBSrrr,
    I_FMULDrr,
    I_FMULSrr,
    I_FNEGDr,
    I_FNEGSr,
    I_FNMADDDrrr,
    I_FNMADDSrrr,
    I_FNMSUBDrrr,
    I_FNMSUBSrrr,
    I_FNMULDrr,
    I_FNMULSrr,
    I_FSQRTDr,
    I_FSQRTSr,
    I_FSUBDrr,
    I_FSUBSrr,
)
from ..operands import encode_fp_immediate
from .context import Context, _instruction, _materialize
from .matchers import _bits, data_bits, is_float_value


def float_immediate(typ: Type, bits: int) -> bool:
    """Whether selection makes the float or double constant with these bits
    without a load: at most two integer moves before an FMOV."""
    if typ is typ_float:
        return True
    assert typ is typ_double
    return (
        bits == 0
        or encode_fp_immediate(bits, 64) is not None
        or len(materialize(bits, 64)) <= 2
    )


def _store_float_bits(_ctx: ScalarLegalizationContext, op: Operation) -> bool:
    """Store the bits of a float or double constant from a general register,
    as llc does for every plain store (replaceStoreOfFPConstant), before
    the constant pool takes the constant."""
    value = op.results[0]
    stores = [
        use.owner
        for use in value.uses
        if isinstance(use, OpOperand)
        and use.owner.name is I_Store
        and use.owner.operands[0] is use
        and not use.owner.props(MemoryAccessProperties).volatile
        and use.owner.props(MemoryAccessProperties).ordering is None
    ]
    if not stores:
        return False
    width = data_bits(value)
    carrier = LegalizedScalarType(IntegerType(width), width)
    bits = op.props(FConstProperties).bits
    number = build_iconst(
        function_of(op), carrier, bits - (bits >> (width - 1) << width)
    )
    for store in stores:
        store.operands[0].set(number)
    if not value.uses:
        invalidate_operation(op)
    return True


R_STORE_FLOAT_BITS = RewriteRule(_store_float_bits, operations=(I_FConst,))


def _float_undefined(_ctx: ScalarLegalizationContext, op: Operation) -> bool:
    """An undefined float or double as `ARBITRARY`, as scalar legalization
    makes an undefined integer, which has a carrier type."""
    if not is_float_value(op.results[0]):
        return False
    op.name = ARBITRARY
    op.properties = ArbitraryProperties()
    return True


R_FLOAT_UNDEFINED = RewriteRule(
    _float_undefined, operations=(I_UndefValue, I_PoisonValue)
)


def float_zero(ctx: Context, value: Value) -> Value:
    """+0.0 of the type of `value`, also for an arbitrary one."""
    if data_bits(value) == 64:
        return _instruction(ctx, I_MOVID, imm8=0)
    return _instruction(ctx, I_FMOVWSr, None)


def float_constant(ctx: Context, op: Operation) -> Value:
    value = op.results[0]
    width = data_bits(value)
    bits = op.props(FConstProperties).bits
    if bits == 0:
        return float_zero(ctx, value)
    imm = encode_fp_immediate(bits, width)
    if imm is not None:
        return _instruction(ctx, I_FMOVSi if width == 32 else I_FMOVDi, imm=imm)
    word = _materialize(ctx, bits, width)
    return _instruction(ctx, I_FMOVWSr if width == 32 else I_FMOVXDr, word)


def float_bitcast(ctx: Context, op: Operation) -> Value:
    """FMOV between an S or D register and a W or X one of the same size."""
    (source,) = g.data_inputs(op)
    if is_float_value(source):
        name = I_FMOVSWr if data_bits(source) == 32 else I_FMOVDXr
    else:
        name = I_FMOVWSr if _bits(source) == 32 else I_FMOVXDr
    return _instruction(ctx, name, source)


def is_float_bitcast(op: Operation) -> bool:
    """Whether the bit cast `op` moves between a float or double and an
    integer of its size, which `float_bitcast()` selects."""
    (source,) = g.data_inputs(op)
    result = op.results[0]
    if is_float_value(source) == is_float_value(result):
        return False
    number = result if is_float_value(source) else source
    return isinstance(g.value_type(number), IntegerType) and data_bits(
        source
    ) == data_bits(result)


def _fold_negations(_ctx: GenericRewriteContext, op: Operation) -> bool:
    return fold_fma_negations(op)


# Before type legalization; `fneg` stays itself until selection.
FLOAT_REWRITES = (
    R_FORM_FMA,
    RewriteRule(_fold_negations, operations=(I_FMA,)),
    R_NEGATE_FUSED,
    # llc fuses every contractable sum on AArch64, loops included.
    contract_sum_rule(None),
)

# Per operation, the S and the D form.
_BINARY: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    I_FAdd: (I_FADDSrr, I_FADDDrr),
    I_FSub: (I_FSUBSrr, I_FSUBDrr),
    I_FMul: (I_FMULSrr, I_FMULDrr),
    I_FDiv: (I_FDIVSrr, I_FDIVDrr),
}

# Per negated product and negated addend: Ra + Rn * Rm, Ra - Rn * Rm,
# -Ra - Rn * Rm and -Ra + Rn * Rm.
_FUSED: dict[tuple[bool, bool], tuple[MIOperationName, MIOperationName]] = {
    (False, False): (I_FMADDSrrr, I_FMADDDrrr),
    (True, False): (I_FMSUBSrrr, I_FMSUBDrrr),
    (True, True): (I_FNMADDSrrr, I_FNMADDDrrr),
    (False, True): (I_FNMSUBSrrr, I_FNMSUBDrrr),
}

_INTRINSICS: dict[str, tuple[MIOperationName, MIOperationName]] = {
    "fabs": (I_FABSSr, I_FABSDr),
    "sqrt": (I_FSQRTSr, I_FSQRTDr),
}


def _double(value: Value) -> int:
    return int(data_bits(value) == 64)


def float_binary(ctx: Context, op: Operation) -> Value:
    lhs, rhs = g.data_inputs(op)
    return _instruction(ctx, _BINARY[op.name][_double(op.results[0])], lhs, rhs)


def float_negate(ctx: Context, op: Operation) -> Value:
    """FNEG, or FNMUL of a product only the negation reads: it negates the
    rounded product, as `fneg` does."""
    (value,) = g.data_inputs(op)
    double = _double(value)
    if g.matches(value, I_FMul) and len(value.uses) == 1:
        lhs, rhs = g.data_inputs(g.operation(value))
        return _instruction(ctx, (I_FNMULSrr, I_FNMULDrr)[double], lhs, rhs)
    return _instruction(ctx, (I_FNEGSr, I_FNEGDr)[double], value)


def float_fused(ctx: Context, op: Operation) -> Value:
    a, b, c = g.data_inputs(op)
    props = op.props(FMAProperties)
    names = _FUSED[props.negate_product, props.negate_addend]
    return _instruction(ctx, names[_double(op.results[0])], a, b, c)


def float_intrinsic(op: Operation) -> MIOperationName | None:
    """The instruction of an `llvm.fabs` or `llvm.sqrt` of a float or
    double, which selection takes as it is."""
    name = op.props(BuiltinCallProperties).callee_name
    parts = name.split(".")
    props = g.call_properties(op)
    args = g.call_arguments(op)
    if (
        len(parts) != 3
        or parts[0] != "llvm"
        or parts[1] not in _INTRINSICS
        or parts[2] not in ("f32", "f64")
        or props.bundles
        or len(args) != 1
        or not is_float_value(args[0])
    ):
        return None
    typ = props.function_type.return_type
    if typ is not (typ_float if parts[2] == "f32" else typ_double):
        return None
    return _INTRINSICS[parts[1]][parts[2] == "f64"]
