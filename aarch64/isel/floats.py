"""Selection of half, float and double values for AArch64: constants, the
bit casts between H, S or D and W or X registers, arithmetic and
conversions.

A half lives in an FPR16 value, a float in an FPR32, a double in an FPR64
one (H, S and D of the V registers); each instruction is named by that
width (`_named()`), and half needs FP16 (doc/aarch64_float.md, "Half"). A
constant is made as llc makes it (isFPImmLegal): +0.0 by MOVI D or from
WZR, the 256 values of the FMOV immediate by FMOV, any other with at most
two integer moves into W or X and an FMOV from there. The rest are loads
from the function's constant pool, which scalar legalization makes
(`float_immediate()`, isel/pool_entries.py). A plain store of a constant
stores its bits from a general register instead (`R_STORE_FLOAT_BITS`).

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
from isel.contraction import R_FORM_FMA_HALF, R_NEGATE_FUSED, contract_sum_rule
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
from llvm_ir.types import IntegerType, Type, VectorType, typ_double, typ_float, typ_half
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mioperation import (
    MIOperationName,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)

from ..constants import materialize
from ..gen import instructions
from ..gen import registers as r
from ..gen.instructions import (
    I_MOVID,
    I_BIFv16i8,
    I_BITv16i8,
    I_CSELWr,
    I_CSELXr,
    I_FCVTDHr,
    I_FCVTDSr,
    I_FCVTHDr,
    I_FCVTHSr,
    I_FCVTSDr,
    I_FCVTSHr,
    I_FMOVDXr,
    I_FMOVHr,
    I_FMOVHWr,
    I_FMOVSWr,
    I_FMOVWHr,
    I_FMOVWSr,
    I_FMOVXDr,
    I_FNEGv2f64,
    I_MOVIv2d_ns,
    I_MVNIv4i32,
    I_MVNIv8i16,
    I_SUBSWrs,
    I_SUBSXrs,
)
from ..operands import encode_fp_immediate
from .context import Context, _compare_imm, _extend, _flags, _instruction, _materialize
from .matchers import _bits, _width, data_bits, float_letter, is_float_value
from .vector_legalize import float_lane
from .vectors import FLOAT_INTRINSICS, low_lane, vector_width


def float_immediate(typ: Type, bits: int) -> bool:
    """Whether selection makes the half, float or double constant with
    these bits without a load: at most two integer moves before an FMOV."""
    if typ is not typ_double:
        return True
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


def _named(stem: str, value: Value, form: str = "") -> MIOperationName:
    """The instruction `stem` of the width of `value`: FADDSrr for stem
    FADD, a float and form rr."""
    return getattr(instructions, f"I_{stem}{float_letter(value)}{form}")


def float_zero(ctx: Context, value: Value) -> Value:
    """+0.0 of the type of `value`, also for an arbitrary one."""
    if data_bits(value) == 64:
        return _instruction(ctx, I_MOVID, imm8=0)
    return _instruction(ctx, _FROM_GENERAL[data_bits(value)], None)


# FMOV into an H, S or D register from a W or X one, and back.
_FROM_GENERAL = {16: I_FMOVWHr, 32: I_FMOVWSr, 64: I_FMOVXDr}
_TO_GENERAL = {16: I_FMOVHWr, 32: I_FMOVSWr, 64: I_FMOVDXr}


def float_constant(ctx: Context, op: Operation) -> Value:
    value = op.results[0]
    width = data_bits(value)
    bits = op.props(FConstProperties).bits
    if bits == 0:
        return float_zero(ctx, value)
    imm = encode_fp_immediate(bits, width)
    if imm is not None:
        return _instruction(ctx, _named("FMOV", value, "i"), imm=imm)
    word = _materialize(ctx, bits, max(width, 32))
    return _instruction(ctx, _FROM_GENERAL[width], word)


def float_bitcast(ctx: Context, op: Operation) -> Value:
    """FMOV between an H, S or D register and a W or X one of the size."""
    (source,) = g.data_inputs(op)
    width = data_bits(source)
    table = _TO_GENERAL if is_float_value(source) else _FROM_GENERAL
    return _instruction(ctx, table[width], source)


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
    R_FORM_FMA_HALF,
    RewriteRule(_fold_negations, operations=(I_FMA,)),
    R_NEGATE_FUSED,
    # llc fuses every contractable sum on AArch64, loops included.
    contract_sum_rule(None, scalar_half=True),
)

# Per operation, the stem of its instruction.
_BINARY: dict[OperationName, str] = {
    I_FAdd: "FADD",
    I_FSub: "FSUB",
    I_FMul: "FMUL",
    I_FDiv: "FDIV",
}

# Per negated product and negated addend: Ra + Rn * Rm, Ra - Rn * Rm,
# -Ra - Rn * Rm and -Ra + Rn * Rm.
_FUSED: dict[tuple[bool, bool], str] = {
    (False, False): "FMADD",
    (True, False): "FMSUB",
    (True, True): "FNMADD",
    (False, True): "FNMSUB",
}


_FLOAT_SUFFIXES = {"f16": typ_half, "f32": typ_float, "f64": typ_double}


def float_binary(ctx: Context, op: Operation) -> Value:
    lhs, rhs = g.data_inputs(op)
    return _instruction(ctx, _named(_BINARY[op.name], op.results[0], "rr"), lhs, rhs)


def float_negate(ctx: Context, op: Operation) -> Value:
    """FNEG, or FNMUL of a product only the negation reads: it negates the
    rounded product, as `fneg` does."""
    (value,) = g.data_inputs(op)
    if g.matches(value, I_FMul) and len(value.uses) == 1:
        lhs, rhs = g.data_inputs(g.operation(value))
        return _instruction(ctx, _named("FNMUL", value, "rr"), lhs, rhs)
    return _instruction(ctx, _named("FNEG", value, "r"), value)


def float_fused(ctx: Context, op: Operation) -> Value:
    a, b, c = g.data_inputs(op)
    props = op.props(FMAProperties)
    stem = _FUSED[props.negate_product, props.negate_addend]
    return _instruction(ctx, _named(stem, op.results[0], "rrr"), a, b, c)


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
        or parts[1] not in FLOAT_INTRINSICS
        or parts[2] not in _FLOAT_SUFFIXES
        or props.bundles
        or len(args) != FLOAT_INTRINSICS[parts[1]][2]
        or not all(map(is_float_value, args))
        or props.function_type.return_type is not _FLOAT_SUFFIXES[parts[2]]
    ):
        return None
    stem, form, _ = FLOAT_INTRINSICS[parts[1]]
    return _named(stem, args[0], form)


def is_copysign(op: Operation) -> bool:
    """Scalar and native vector forms of llvm.copysign."""
    name = op.props(BuiltinCallProperties).callee_name
    parts = name.split(".")
    args = g.call_arguments(op)
    if (
        parts[:2] != ["llvm", "copysign"]
        or len(args) != 2
        or g.call_properties(op).bundles
    ):
        return False
    typ = g.value_type(args[0])
    if isinstance(typ, VectorType):
        return bool(
            vector_width(op.results[0])
            and (bits := float_lane(typ))
            and name == f"llvm.copysign.v{typ.num_elements}f{bits}"
            and g.value_type(args[1]) == typ
            and g.call_properties(op).function_type.return_type == typ
        )
    return (
        len(parts) == 3
        and parts[2] in _FLOAT_SUFFIXES
        and all(g.value_type(arg) is _FLOAT_SUFFIXES[parts[2]] for arg in args)
    )


def _quad(ctx: Context, value: Value, bits: int) -> Value:
    """`value` in the low lane of a Q register: a copy only if allocation
    separates them; a half through its S view."""
    if bits == 128:
        return value
    if bits == 16:
        value = _instruction(ctx, I_FMOVHr, value)
        typ = value.type
        assert isinstance(typ, RegisterClassResult)
        typ.register_class = r.CLS_FPR32
        typ.subregister_index = r.AArch64SubReg.hsub
        bits = 32
    return low_lane(ctx, value, 128, bits, extract=False)


def float_copysign(ctx: Context, op: Operation) -> Value:
    """The magnitude of the first argument with the sign of the second, as
    llc: BIF inserts the sign bit of the second into the first, through a
    mask of all bits but the sign, MVNI for half and float and an all-ones
    MOVI negated as doubles for double, in Q registers; or BIT, the
    reverse, into the register of the sign."""
    magnitude, sign = g.call_arguments(op)
    typ = g.value_type(magnitude)
    bits = float_lane(typ) if isinstance(typ, VectorType) else data_bits(magnitude)
    size = vector_width(magnitude) or bits
    if bits == 64:
        ones = _instruction(ctx, I_MOVIv2d_ns, imm8=255)
        mask = _instruction(ctx, I_FNEGv2f64, ones)
    elif bits == 32:
        mask = _instruction(ctx, I_MVNIv4i32, imm8=0x80, shift=24)
    else:
        mask = _instruction(ctx, I_MVNIv8i16, imm8=0x80, shift=8)
    # BIT writes into the register of the sign instead where the
    # magnitude lives on, as a constant or for other readers.
    if len(sign.uses) == 1 and (
        len(magnitude.uses) > 1 or g.float_constant_bits(magnitude) is not None
    ):
        whole = _instruction(
            ctx, I_BITv16i8, _quad(ctx, sign, size), _quad(ctx, magnitude, size), mask
        )
    else:
        whole = _instruction(
            ctx, I_BIFv16i8, _quad(ctx, magnitude, size), _quad(ctx, sign, size), mask
        )
    if size == 128:
        return whole
    if size != 16:
        return low_lane(ctx, whole, 128, size, extract=True)
    single = low_lane(ctx, whole, 128, 32, extract=True)
    result = _instruction(ctx, I_FMOVHr, single)
    read = RegisterClassOperand(r.CLS_FPR32)
    read.subregister_index = r.AArch64SubReg.hsub
    operand_constraints(g.operation(result))[0] = read
    return result


def _to_float(signed: bool, width: int, result: Value) -> MIOperationName:
    """SCVTF or UCVTF from a W or X register."""
    prefix = "S" if signed else "U"
    return _named(f"{prefix}CVTFU{'X' if width == 64 else 'W'}", result, "ri")


def _to_integer(signed: bool, width: int, source: Value) -> MIOperationName:
    """FCVTZS or FCVTZU into a W or X register."""
    prefix = "FCVTZS" if signed else "FCVTZU"
    return _named(f"{prefix}U{'X' if width == 64 else 'W'}", source, "r")


# FCVT per width of the source and of the result.
_FCVT = {
    (16, 32): I_FCVTSHr,
    (16, 64): I_FCVTDHr,
    (32, 64): I_FCVTDSr,
    (32, 16): I_FCVTHSr,
    (64, 16): I_FCVTHDr,
    (64, 32): I_FCVTSDr,
}
_LT = 11
_GT = 12
_LO = 3


def float_conversion(ctx: Context, op: Operation) -> Value:
    """fpext, fptrunc and the conversions between integers and floats."""
    (source,) = g.data_inputs(op)
    result = op.results[0]
    if op.name in (I_FPExt, I_FPTrunc):
        name = _FCVT[data_bits(source), data_bits(result)]
        return _instruction(ctx, name, source)
    if op.name in (I_SIToFP, I_UIToFP):
        signed = op.name is I_SIToFP
        width = _width(source)
        if _bits(source) < width:
            source = _extend(ctx, source, _bits(source), width, signed)
        return _instruction(ctx, _to_float(signed, width, result), source)
    # A narrower unsigned result fits the signed range of its register.
    signed = op.name is I_FPToSI or _bits(result) < _width(result)
    name = _to_integer(signed, _width(result), source)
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
    width = _width(op.results[0])
    if kind == "lround":
        name = _named(f"FCVTASU{'X' if width == 64 else 'W'}", source, "r")
        return _instruction(ctx, name, source)
    rounded = _instruction(ctx, _named("FRINTX", source, "r"), source)
    return _instruction(ctx, _to_integer(True, width, source), rounded)


def float_saturating(ctx: Context, op: Operation) -> Value:
    signed = saturating_conversion(op)
    assert signed is not None
    (source,) = g.call_arguments(op)
    result = op.results[0]
    width = _width(result)
    bits = _bits(result)
    value = _instruction(ctx, _to_integer(signed, width, source), source)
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
