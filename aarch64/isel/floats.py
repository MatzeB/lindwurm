"""Selection of float and double values for AArch64: constants, the bit
casts between S or D and W or X registers, arithmetic and conversions.

A float lives in an FPR32 value, a double in an FPR64 one (S and D of the
V registers). A constant is made as llc makes it (isFPImmLegal): +0.0 by
MOVI D or from WZR, the 256 values of the FMOV immediate by FMOV, any other
with at most two integer moves into W or X and an FMOV from there. The
rest are loads from the function's constant pool, which scalar
legalization makes (`float_immediate()`, isel/pool_entries.py). A plain
store of a constant stores its bits from a general register instead
(`R_STORE_FLOAT_BITS`).

Arithmetic is one instruction per operation: FADD, FSUB, FMUL, FDIV, FNEG,
FABS and FSQRT, and so are the roundings, minimum and maximum
(`float_intrinsic()`) and `lround` and `lrint` (FCVTAS; FRINTX and
FCVTZS). The math intrinsics without an instruction are calls, made before
selection (isel/runtime_calls.py, aarch64/passes.py). FNMUL computes the
negation of a product only the negation reads. `FLOAT_REWRITES` make
`I_FMA` of `llvm.fma`, `llvm.fmuladd` and contractable sums, and take
negations into it, for FMADD, FMSUB, FNMADD and FNMSUB
(isel/contraction.py, isel/fma_negation.py).

Conversions are one instruction as in llc: FCVT between S and D, SCVTF and
UCVTF from an integer extended to its W or X register, FCVTZS and FCVTZU
to one. A conversion to an unsigned integer narrower than its register
is FCVTZS, which is exact on the whole range, and its result needs no
masking: one outside the range is poison. `llvm.fptosi.sat` and
`llvm.fptoui.sat` are FCVTZS and FCVTZU, which saturate to 32 or 64 bits
themselves (NaN gives zero); a narrower result clamps afterwards with CMP
and CSEL. Wider integers and half are refused until library calls come
(`_selectable_conversion()` of the selector's check).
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
    I_FPExt,
    I_FPToSI,
    I_FPTrunc,
    I_FSub,
    I_PoisonValue,
    I_SIToFP,
    I_Store,
    I_UIToFP,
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
from ..gen import instructions
from ..gen.instructions import (
    I_MOVID,
    I_CSELWr,
    I_CSELXr,
    I_FABSDr,
    I_FABSSr,
    I_FADDDrr,
    I_FADDSrr,
    I_FCVTDSr,
    I_FCVTSDr,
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
    I_FRINTXDr,
    I_FRINTXSr,
    I_FSQRTDr,
    I_FSQRTSr,
    I_FSUBDrr,
    I_FSUBSrr,
    I_SUBSWrs,
    I_SUBSXrs,
)
from ..operands import encode_fp_immediate
from .context import Context, _compare_imm, _extend, _flags, _instruction, _materialize
from .matchers import _bits, _width, data_bits, is_float_value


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


def _float_forms(stem: str, form: str) -> tuple[MIOperationName, MIOperationName]:
    return (
        getattr(instructions, f"I_{stem}S{form}"),
        getattr(instructions, f"I_{stem}D{form}"),
    )


# The instructions of float and double per intrinsic, and its operand count.
_INTRINSICS: dict[str, tuple[MIOperationName, MIOperationName, int]] = {
    "fabs": (I_FABSSr, I_FABSDr, 1),
    "sqrt": (I_FSQRTSr, I_FSQRTDr, 1),
    **{
        stem: (*_float_forms(f"FRINT{mode}", "r"), 1)
        for stem, mode in (
            ("floor", "M"),
            ("ceil", "P"),
            ("trunc", "Z"),
            ("round", "A"),
            ("rint", "X"),
            ("nearbyint", "I"),
            ("roundeven", "N"),
        )
    },
    **{
        stem: (*_float_forms(op, "rr"), 2)
        for stem, op in (
            ("minnum", "FMINNM"),
            ("maxnum", "FMAXNM"),
            ("minimum", "FMIN"),
            ("maximum", "FMAX"),
        )
    },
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
    """The instruction of an intrinsic of a float or double that is one
    instruction on its operands: `llvm.fabs`, `llvm.sqrt`, the roundings
    (FRINTM for `floor`, P `ceil`, Z `trunc`, A `round`, X `rint`, I
    `nearbyint`, N `roundeven`), `minnum` and `maxnum` (FMINNM, FMAXNM,
    which return the number of a number and a quiet NaN, as IEEE 754-2008
    minNum and LLVM's intrinsics; a signaling NaN gives NaN, which LLVM
    allows) and `minimum` and `maximum` (FMIN, FMAX: NaN, and -0 below
    +0)."""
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
        or len(args) != _INTRINSICS[parts[1]][2]
        or not all(map(is_float_value, args))
    ):
        return None
    typ = props.function_type.return_type
    if typ is not (typ_float if parts[2] == "f32" else typ_double):
        return None
    single, double, _ = _INTRINSICS[parts[1]]
    return double if parts[2] == "f64" else single


# Per signedness, register width and float width (`_converting()`).
_TO_FLOAT = {
    (signed, width, double): getattr(
        instructions,
        f"I_{'S' if signed else 'U'}CVTFU{'X' if width == 64 else 'W'}"
        f"{'D' if double else 'S'}ri",
    )
    for signed in (False, True)
    for width in (32, 64)
    for double in (False, True)
}
_TO_INTEGER = {
    (signed, width, double): getattr(
        instructions,
        f"I_FCVTZ{'S' if signed else 'U'}U{'X' if width == 64 else 'W'}"
        f"{'D' if double else 'S'}r",
    )
    for signed in (False, True)
    for width in (32, 64)
    for double in (False, True)
}
_LT = 11
_GT = 12
_LO = 3


def float_conversion(ctx: Context, op: Operation) -> Value:
    """fpext, fptrunc and the conversions between integers and floats."""
    (source,) = g.data_inputs(op)
    result = op.results[0]
    if op.name is I_FPExt:
        return _instruction(ctx, I_FCVTDSr, source)
    if op.name is I_FPTrunc:
        return _instruction(ctx, I_FCVTSDr, source)
    if op.name in (I_SIToFP, I_UIToFP):
        signed = op.name is I_SIToFP
        width = _width(source)
        if _bits(source) < width:
            source = _extend(ctx, source, _bits(source), width, signed)
        name = _TO_FLOAT[signed, width, data_bits(result) == 64]
        return _instruction(ctx, name, source)
    # A narrower unsigned result fits the signed range of its register.
    signed = op.name is I_FPToSI or _bits(result) < _width(result)
    name = _TO_INTEGER[signed, _width(result), data_bits(source) == 64]
    return _instruction(ctx, name, source)


def saturating_conversion(op: Operation) -> bool | None:
    """Whether `op` is `llvm.fptosi.sat` (True) or `llvm.fptoui.sat`
    (False) from a float or double to an integer of at most 64 bits."""
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.fptosi.sat.", "llvm.fptoui.sat.")):
        return None
    props = g.call_properties(op)
    args = g.call_arguments(op)
    typ = props.function_type.return_type
    if (
        props.bundles
        or len(args) != 1
        or not is_float_value(args[0])
        or not isinstance(typ, IntegerType)
        or typ.bits > 64
    ):
        return None
    return name.startswith("llvm.fptosi.sat.")


def rounding_conversion(op: Operation) -> str | None:
    """`lround` for `llvm.lround` and `llvm.llround`, `lrint` for
    `llvm.lrint` and `llvm.llrint` of a float or double to i32 or i64, or
    None."""
    name = op.props(BuiltinCallProperties).callee_name
    parts = name.split(".")
    props = g.call_properties(op)
    args = g.call_arguments(op)
    typ = props.function_type.return_type
    if (
        len(parts) != 4
        or parts[1] not in ("lround", "llround", "lrint", "llrint")
        or props.bundles
        or len(args) != 1
        or not is_float_value(args[0])
        or not isinstance(typ, IntegerType)
        or typ.bits not in (32, 64)
    ):
        return None
    return "lround" if parts[1].endswith("round") else "lrint"


def float_rounding_conversion(ctx: Context, op: Operation) -> Value:
    """FCVTAS for `lround`, which rounds half away from zero as `round`;
    FRINTX and FCVTZS for `lrint`, which rounds in the current mode, as
    llc. Out of range, the result is unspecified, and saturation is one."""
    kind = rounding_conversion(op)
    (source,) = g.call_arguments(op)
    double = data_bits(source) == 64
    width = _width(op.results[0])
    if kind == "lround":
        name = getattr(
            instructions,
            f"I_FCVTASU{'X' if width == 64 else 'W'}{'D' if double else 'S'}r",
        )
        return _instruction(ctx, name, source)
    rounded = _instruction(ctx, (I_FRINTXSr, I_FRINTXDr)[double], source)
    return _instruction(ctx, _TO_INTEGER[True, width, double], rounded)


def float_saturating(ctx: Context, op: Operation) -> Value:
    signed = saturating_conversion(op)
    assert signed is not None
    (source,) = g.call_arguments(op)
    result = op.results[0]
    width = _width(result)
    bits = _bits(result)
    name = _TO_INTEGER[signed, width, data_bits(source) == 64]
    value = _instruction(ctx, name, source)
    if bits == width:
        return value
    csel = I_CSELXr if width == 64 else I_CSELWr
    high = (1 << (bits - signed)) - 1
    value = _instruction(
        ctx,
        csel,
        value,
        _materialize(ctx, high, width),
        _limit_flags(ctx, value, high, width),
        cond=_LT if signed else _LO,
    )
    if not signed:
        return value
    low = -(1 << (bits - 1))
    return _instruction(
        ctx,
        csel,
        value,
        _materialize(ctx, low, width),
        _limit_flags(ctx, value, low, width),
        cond=_GT,
    )


def _limit_flags(ctx: Context, value: Value, limit: int, width: int) -> Value:
    flags = _compare_imm(ctx, value, limit, width)
    if flags is not None:
        return flags
    name = I_SUBSXrs if width == 64 else I_SUBSWrs
    return _flags(
        _instruction(ctx, name, value, _materialize(ctx, limit, width), shift=0)
    )
