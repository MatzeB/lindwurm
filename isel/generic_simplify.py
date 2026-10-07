"""Instruction simplification for generic MIR.

`simplify()` looks at an operation that is about to be built -- its name,
operands, result type and properties, but no Operation yet -- and returns
what it computes when that is already known: an existing SSA value, or an
LLVM constant the caller materializes. None means nothing simplified, and
the caller builds the operation as planned. Simplification never creates
operations; that is what combining does.

`SIMPLIFY_RULES` maps each operation name to the function simplifying it.
A rule knows the operand layout of its operation kind and reads operands by
position; `operands` includes any state operand. It folds constants before
trying anything else. It sees the logical LLVM type of the result and may
return a value only if it has that type; `simplify()` also rejects values
whose MIR type differs from the planned result's, such as one without its
register constraint. Constants carry their type. The rules follow
combinespec's `doc/combine/` specifications; see doc/generic_simplify.md.

`simplify_generic_mir()` applies the rules to every pure operation of a
function in place (`simplify_test.py`).
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from fractions import Fraction

from ir.ir import Operation, OperationName, Value
from ir.ir import Type as IRType
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.float_format import (
    FORMATS,
    FloatClass,
    convert,
    decode,
    encode,
    encode_nan,
    float_type_bits,
)
from llvm_ir.function import Function
from llvm_ir.instructions import FLAG_NONNULL, FLAG_NSW, FLAG_NUW, GetElementPtr
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_ppc_fp128
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mioperation import RegisterValueType
from mir.mistate import type_state

from .generic_ops import (
    FloatConstant,
    GeneratedSource,
    GenericAttributes,
    I_AddrSpaceCast,
    I_BitCast,
    I_Constant,
    I_FloatConstant,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_GetElementPtr,
    I_IntConstant,
    I_IntToPtr,
    I_PoisonValue,
    I_PtrAdd,
    I_PtrToAddr,
    I_PtrToInt,
    I_SExt,
    I_SIToFP,
    I_Sub,
    I_Trunc,
    I_UIToFP,
    I_UndefValue,
    I_ZExt,
    IntConstant,
    LegalizedScalarType,
    LLVMSource,
    LLVMValueType,
    constant_operation_name,
)
from .legalize import ScalarLegalizationPolicy, legalize_operation


@dataclass(slots=True)
class SimplifyContext:
    layout: DataLayout
    # The function's `null_pointer_is_valid`: null may then be dereferenced.
    null_pointer_is_valid: bool
    # Set once scalar operations are legalized: new constants then take the
    # forms the policy gives them (I_IntConstant, I_FloatConstant, ARBITRARY).
    legalization: ScalarLegalizationPolicy | None = None


Simplified = Value | Constant
SimplifyRule = Callable[
    [SimplifyContext, Sequence[Value], LLVMType, object], Simplified | None
]


def logical_type(typ: IRType) -> LLVMType | None:
    """The LLVM type of a generic MIR value type, legalized or not."""
    if isinstance(typ, LLVMValueType):
        return typ.llvm_type
    if isinstance(typ, LegalizedScalarType):
        return typ.source_type
    return None


def constant_value(value: Value) -> Constant | None:
    """The constant a generic MIR value is, or None if it is not one."""
    operation = value.owner
    name = operation.name
    if name is I_Constant:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, LLVMSource)
        constant = operation.properties.value
        assert isinstance(constant, Constant)
        return constant
    if name is I_IntConstant:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, IntConstant)
        integer = operation.properties.value
        typ = logical_type(value.type)
        if isinstance(typ, PointerType):
            return ConstantPointerNull(type=typ) if integer == 0 else None
        if not isinstance(typ, IntegerType):
            return None
        return ConstantInt(type=typ, value=integer)
    if name is I_FloatConstant:
        assert isinstance(operation, Operation)
        assert isinstance(operation.properties, FloatConstant)
        typ = logical_type(value.type)
        assert typ is not None
        return ConstantFP(type=typ, bits=operation.properties.bits)
    # ARBITRARY is legalized undef and poison: no use may rely on its bits.
    if name is I_PoisonValue or name is I_UndefValue or name is ARBITRARY:
        typ = logical_type(value.type)
        if typ is None:
            return None
        return PoisonValue(type=typ) if name is I_PoisonValue else UndefValue(type=typ)
    return None


# A lane of a constant: its bits, or the undef or poison value it is.
type Lane = int | UndefValue


def _scalar_bits(typ: LLVMType) -> int | None:
    """The width of an integer or floating-point type."""
    if isinstance(typ, IntegerType):
        return typ.bits
    if typ in FORMATS or typ is typ_ppc_fp128:
        return float_type_bits(typ)
    return None


def _scalar_constant_bits(constant: Constant, typ: LLVMType) -> int | None:
    if isinstance(constant, ConstantInt) and isinstance(typ, IntegerType):
        return constant.value & ((1 << typ.bits) - 1)
    if isinstance(constant, ConstantFP):
        return constant.bits
    return None


def _lanes(constant: Constant, typ: LLVMType) -> tuple[list[Lane], int] | None:
    """The lanes of an integer, floating-point or fixed vector constant and
    their width; a scalar is a single lane."""
    if not isinstance(typ, VectorType):
        bits = _scalar_constant_bits(constant, typ)
        width = _scalar_bits(typ)
        return None if bits is None or width is None else ([bits], width)
    width = _scalar_bits(typ.element_type)
    if typ.scalable or width is None:
        return None
    if isinstance(constant, ConstantAggregateZero):
        return [0] * typ.num_elements, width
    if not isinstance(constant, ConstantVector):
        return None
    lanes: list[Lane] = []
    for lane in constant.operands:
        if isinstance(lane, UndefValue):
            lanes.append(lane)
            continue
        if not isinstance(lane, Constant):
            return None
        bits = _scalar_constant_bits(lane, typ.element_type)
        if bits is None:
            return None
        lanes.append(bits)
    return lanes, width


def _join(layout: DataLayout, lanes: list[Lane], width: int) -> Lane:
    """Lanes of `width` bits, in memory order, as one wider lane. As in LLVM,
    all poison is poison, all undefined is undef, and otherwise undefined
    lanes read as zero."""
    defined = [lane for lane in lanes if isinstance(lane, int)]
    if not defined:
        undef = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
        return undef[0] if undef else lanes[0]
    # A bitcast is a store and a load: lane 0 is at the lowest address.
    ordered = lanes if layout.little_endian else lanes[::-1]
    result = 0
    for index, lane in enumerate(ordered):
        if isinstance(lane, int):
            result |= lane << (index * width)
    return result


def _split(layout: DataLayout, lane: Lane, width: int, count: int) -> list[Lane]:
    """A lane as `count` lanes of `width` bits, in memory order; undef and
    poison split into lanes of their own kind."""
    if isinstance(lane, UndefValue):
        return [lane] * count
    mask = (1 << width) - 1
    parts: list[Lane] = [(lane >> (index * width)) & mask for index in range(count)]
    if not layout.little_endian:
        parts.reverse()
    return parts


def _scalar_constant(lane: Lane, typ: LLVMType) -> Constant:
    if isinstance(lane, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(lane, UndefValue):
        return UndefValue(type=typ)
    if isinstance(typ, IntegerType):
        # An i1 constant holds 0 or 1, every other one its signed value.
        if typ.bits > 1 and lane >= 1 << (typ.bits - 1):
            lane -= 1 << typ.bits
        return ConstantInt(type=typ, value=lane)
    return ConstantFP(type=typ, bits=lane)


def _vector_constant(lanes: list[Lane], typ: VectorType) -> Constant:
    if all(isinstance(lane, PoisonValue) for lane in lanes):
        return PoisonValue(type=typ)
    if all(isinstance(lane, UndefValue) for lane in lanes):
        return UndefValue(type=typ)
    if all(lane == 0 for lane in lanes):
        return ConstantAggregateZero(type=typ)
    element = typ.element_type
    return ConstantVector(typ, [_scalar_constant(lane, element) for lane in lanes])


def _fold_bitcast(
    layout: DataLayout, constant: Constant, typ: LLVMType
) -> Constant | None:
    """`cast.constant` for bitcasts: the same bits as a constant of `typ`.

    Undefined lanes fold as LLVM's ConstantFolding does: lane by lane where
    lanes split or keep their width, read as zero where they merge with
    defined lanes or into a scalar."""
    if isinstance(constant, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(constant, UndefValue):
        return UndefValue(type=typ)
    if layout.size_in_bits(constant.type) != layout.size_in_bits(typ):
        return None
    source = _lanes(constant, constant.type)
    if source is None:
        return None
    lanes, width = source
    if not isinstance(typ, VectorType):
        if _scalar_bits(typ) is None:
            return None
        return _scalar_constant(_join(layout, lanes, width), typ)
    lane_width = _scalar_bits(typ.element_type)
    if typ.scalable or lane_width is None:
        return None
    if width % lane_width == 0:
        count = width // lane_width
        result = [
            part for lane in lanes for part in _split(layout, lane, lane_width, count)
        ]
    elif lane_width % width == 0:
        count = lane_width // width
        result = [
            _join(layout, lanes[index : index + count], width)
            for index in range(0, len(lanes), count)
        ]
    elif all(isinstance(lane, int) for lane in lanes):
        whole = _join(layout, lanes, width)
        result = _split(layout, whole, lane_width, typ.num_elements)
    else:
        return None
    return _vector_constant(result, typ)


def _simplify_bitcast(
    ctx: SimplifyContext,
    operands: Sequence[Value],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """casts.md: `cast.constant`, `cast.identity` and `cast.cancel`."""
    # A cast is pure: its only operand is the source, it takes no state.
    source = operands[0]
    # cast.constant
    constant = constant_value(source)
    if constant is not None:
        folded = _fold_bitcast(ctx.layout, constant, typ)
        if folded is not None:
            return folded
    # cast.identity: bitcast X : T to T -> X
    if logical_type(source.type) == typ:
        return source
    # cast.cancel: bitcast (bitcast X : T to U) to T -> X
    inner_cast = source.owner
    if inner_cast.name is I_BitCast:
        assert isinstance(inner_cast, Operation)
        inner = inner_cast.operands[0].value
        if logical_type(inner.type) == typ:
            return inner
    return None


# The ordered cast pairs whose composition from T back to T is an identity,
# as outer -> inners: casts.md's cast.cancel table. The pointer pairs have
# width conditions as well, see `_cancels()`.
_CANCELLING: dict[OperationName, tuple[OperationName, ...]] = {
    I_Trunc: (I_ZExt, I_SExt),
    I_FPTrunc: (I_FPExt,),
    I_IntToPtr: (I_PtrToInt,),
    I_PtrToInt: (I_IntToPtr,),
    I_PtrToAddr: (I_IntToPtr,),
    I_AddrSpaceCast: (I_AddrSpaceCast,),
}

# The flag of a truncation that an extension undoes (ext.trunc.nowrap).
_NOWRAP_FLAGS: dict[OperationName, int] = {I_ZExt: FLAG_NUW, I_SExt: FLAG_NSW}

# Casts of undef that LLVM folds to zero: their result is bounded.
_UNDEF_TO_ZERO = frozenset((I_ZExt, I_SExt, I_UIToFP, I_SIToFP))


def property_flags(properties: object) -> int:
    """The instruction flags (`FLAG_NUW`, ...) in an operation's properties."""
    while isinstance(properties, GenericAttributes):
        if "flags" in properties.attributes:
            return properties.attributes["flags"]
        properties = properties.source
    if isinstance(properties, GeneratedSource):
        return properties.flags
    if isinstance(properties, LLVMSource):
        return getattr(properties.value, "flags", 0)
    return 0


def _scalar(typ: LLVMType) -> LLVMType:
    return typ.element_type if isinstance(typ, VectorType) else typ


def _is_null(constant: Constant) -> bool:
    if isinstance(constant, ConstantInt):
        return constant.value == 0
    if isinstance(constant, ConstantFP):
        return constant.bits == 0
    return isinstance(constant, (ConstantPointerNull, ConstantAggregateZero))


def _null(typ: LLVMType) -> Constant | None:
    if isinstance(typ, VectorType):
        return ConstantAggregateZero(type=typ)
    if isinstance(typ, IntegerType):
        return ConstantInt(type=typ, value=0)
    if isinstance(typ, PointerType):
        return ConstantPointerNull(type=typ)
    if typ in FORMATS or typ is typ_ppc_fp128:
        return ConstantFP(type=typ, bits=0)
    return None


def _signed(value: int, bits: int) -> int:
    """`value` modulo 2**bits as the constant of an iN holds it."""
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    return value


def _fold_scalar_cast(
    name: OperationName, constant: Constant, typ: LLVMType
) -> Constant | None:
    """A cast of a defined, non-null scalar constant."""
    if isinstance(constant, ConstantInt):
        source = constant.type
        assert isinstance(source, IntegerType)
        unsigned = constant.value & ((1 << source.bits) - 1)
        if name is I_ZExt and isinstance(typ, IntegerType):
            return ConstantInt(type=typ, value=_signed(unsigned, typ.bits))
        if name in (I_SExt, I_Trunc) and isinstance(typ, IntegerType):
            value = _signed(unsigned, source.bits) if source.bits > 1 else -unsigned
            return ConstantInt(type=typ, value=_signed(value, typ.bits))
        fmt = FORMATS.get(typ)
        if name in (I_UIToFP, I_SIToFP) and fmt is not None:
            value = unsigned
            if name is I_SIToFP:
                value = _signed(unsigned, source.bits) if source.bits > 1 else -unsigned
            bits, _exact = encode(fmt, value < 0, Fraction(abs(value)))
            return ConstantFP(type=typ, bits=bits)
        return None
    if not isinstance(constant, ConstantFP):
        return None
    fmt = FORMATS.get(constant.type)
    if fmt is None:
        return None
    value = decode(fmt, constant.bits)
    if name in (I_FPExt, I_FPTrunc):
        target = FORMATS.get(typ)
        if target is None:
            return None
        if value.float_class is FloatClass.NAN:
            # The payload keeps its distance from the quiet bit, losing low
            # bits when narrowed, and a signaling NaN is quieted.
            shift = target.fraction_bits - fmt.fraction_bits
            payload = value.payload << shift if shift >= 0 else value.payload >> -shift
            bits = encode_nan(target, value.negative, payload, signaling=False)
        else:
            bits, _exact = convert(constant.bits, fmt, target)
        return ConstantFP(type=typ, bits=bits)
    if name in (I_FPToSI, I_FPToUI) and isinstance(typ, IntegerType):
        if value.float_class is not FloatClass.FINITE:
            return PoisonValue(type=typ)
        # Rounds toward zero; a result out of range is poison.
        integer = int(value.magnitude)
        if value.negative:
            integer = -integer
        if name is I_FPToSI:
            low, high = -(1 << (typ.bits - 1)), (1 << (typ.bits - 1)) - 1
            if typ.bits == 1:
                low, high = -1, 0
        else:
            low, high = 0, (1 << typ.bits) - 1
        if not low <= integer <= high:
            return PoisonValue(type=typ)
        return ConstantInt(type=typ, value=_signed(integer, typ.bits))
    return None


def _fold_cast(
    name: OperationName, constant: Constant, typ: LLVMType
) -> Constant | None:
    """`cast.constant` for casts other than bitcast, after LLVM's
    ConstantFoldCastInstruction: poison stays poison, undef becomes zero
    where the result is bounded and undef otherwise, null stays null except
    across address spaces, vectors fold lane by lane."""
    if isinstance(constant, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(constant, UndefValue):
        return _null(typ) if name in _UNDEF_TO_ZERO else UndefValue(type=typ)
    if name is I_AddrSpaceCast:
        return None
    if _is_null(constant):
        return _null(typ)
    if isinstance(typ, VectorType):
        if typ.scalable or not isinstance(constant, ConstantVector):
            return None
        lanes = []
        for lane in constant.operands:
            if not isinstance(lane, Constant):
                return None
            folded = _fold_cast(name, lane, typ.element_type)
            if folded is None:
                return None
            lanes.append(folded)
        # As LLVM's constants are uniqued: whole poison, undef or zero.
        if all(isinstance(lane, PoisonValue) for lane in lanes):
            return PoisonValue(type=typ)
        if all(isinstance(lane, UndefValue) for lane in lanes):
            return UndefValue(type=typ)
        if all(_is_null(lane) for lane in lanes):
            return ConstantAggregateZero(type=typ)
        return ConstantVector(typ, lanes)
    return _fold_scalar_cast(name, constant, typ)


def _integer_bits(typ: LLVMType) -> int | None:
    scalar = _scalar(typ)
    return scalar.bits if isinstance(scalar, IntegerType) else None


def _address_space(typ: LLVMType) -> int | None:
    scalar = _scalar(typ)
    return scalar.address_space_id if isinstance(scalar, PointerType) else None


def _cancels(
    ctx: SimplifyContext, outer: OperationName, inner: Operation, typ: LLVMType
) -> bool:
    """Whether `outer (inner X : T to U) to T` is X, given T and the names
    match the cast.cancel table: the pointer pairs keep every bit."""
    middle = logical_type(inner.results[0].type)
    if middle is None:
        return False
    layout = ctx.layout
    if outer is I_IntToPtr:
        bits, space = _integer_bits(middle), _address_space(typ)
        return (
            bits is not None
            and space is not None
            and bits >= layout.pointer_size_bits(space)
        )
    if outer in (I_PtrToInt, I_PtrToAddr):
        bits, space = _integer_bits(typ), _address_space(middle)
        if bits is None or space is None:
            return False
        if outer is I_PtrToInt:
            return layout.pointer_size_bits(space) >= bits
        return layout.index_size_bits(space) >= bits
    return True


def _ptradd_parts(value: Value) -> tuple[Value, Value] | None:
    """The base and byte offset of a ptradd, which LLVM spells as a GEP
    over i8."""
    operation = value.owner
    name = operation.name
    if name is not I_PtrAdd and name is not I_GetElementPtr:
        return None
    assert isinstance(operation, Operation)
    operands = operation.operands
    if name is I_GetElementPtr:
        source = operation.properties
        assert isinstance(source, LLVMSource)
        gep = source.value
        assert isinstance(gep, GetElementPtr)
        if len(operands) != 2 or gep.source_element_type != IntegerType(8):
            return None
    return operands[0].value, operands[1].value


def _ptrtoaddr_roundtrip(
    ctx: SimplifyContext, source: Value, typ: LLVMType
) -> Value | None:
    """ptrtoaddr.ptradd.roundtrip:
    ptrtoaddr (ptradd P, (sub X, (address P))) to iN -> X."""
    parts = _ptradd_parts(source)
    if parts is None:
        return None
    base, offset = parts
    space = _address_space(logical_type(base.type) or typ)
    if (
        not isinstance(typ, IntegerType)
        or space is None
        or ctx.layout.index_size_bits(space) != typ.bits
    ):
        return None
    sub = offset.owner
    if sub.name is not I_Sub:
        return None
    assert isinstance(sub, Operation)
    x, address = (operand.value for operand in sub.operands)
    to_address = address.owner
    if to_address.name is not I_PtrToInt and to_address.name is not I_PtrToAddr:
        return None
    assert isinstance(to_address, Operation)
    if to_address.operands[0].value is base and logical_type(x.type) == typ:
        return x
    return None


def _simplify_cast(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Value],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """casts.md for every cast but bitcast: `cast.constant`,
    `addrspacecast.nonnull.null`, `cast.identity`, `cast.cancel`,
    `ext.trunc.nowrap` and `ptrtoaddr.ptradd.roundtrip`."""
    # A cast is pure: its only operand is the source, it takes no state.
    source = operands[0]
    constant = constant_value(source)
    if constant is not None:
        folded = _fold_cast(name, constant, typ)
        if folded is not None:
            return folded
        # addrspacecast.nonnull.null: a null operand breaks the promise.
        if (
            name is I_AddrSpaceCast
            and isinstance(constant, ConstantPointerNull)
            and _address_space(constant.type) == 0
            and not ctx.null_pointer_is_valid
            and property_flags(properties) & FLAG_NONNULL
        ):
            return PoisonValue(type=typ)
    # cast.identity: zext, sext, trunc X : T to T -> X; MIR may build them.
    if name in (I_ZExt, I_SExt, I_Trunc) and logical_type(source.type) == typ:
        return source
    inner = source.owner
    inner_name = inner.name
    # cast.cancel: cast2 (cast1 X : T to U) to T -> X
    if inner_name in _CANCELLING.get(name, ()):
        assert isinstance(inner, Operation)
        x = inner.operands[0].value
        if logical_type(x.type) == typ and _cancels(ctx, name, inner, typ):
            return x
    # ext.trunc.nowrap: zext (trunc nuw X) -> X, sext (trunc nsw X) -> X
    elif inner_name is I_Trunc and (required := _NOWRAP_FLAGS.get(name, 0)):
        assert isinstance(inner, Operation)
        x = inner.operands[0].value
        if logical_type(x.type) == typ and property_flags(inner.properties) & required:
            return x
    if name is I_PtrToAddr:
        return _ptrtoaddr_roundtrip(ctx, source, typ)
    return None


def _simplify_trunc(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_Trunc, operands, typ, properties)


def _simplify_zext(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_ZExt, operands, typ, properties)


def _simplify_sext(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_SExt, operands, typ, properties)


def _simplify_fptrunc(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPTrunc, operands, typ, properties)


def _simplify_fpext(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPExt, operands, typ, properties)


def _simplify_uitofp(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_UIToFP, operands, typ, properties)


def _simplify_sitofp(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_SIToFP, operands, typ, properties)


def _simplify_fptoui(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPToUI, operands, typ, properties)


def _simplify_fptosi(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPToSI, operands, typ, properties)


def _simplify_inttoptr(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_IntToPtr, operands, typ, properties)


def _simplify_ptrtoint(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_PtrToInt, operands, typ, properties)


def _simplify_ptrtoaddr(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_PtrToAddr, operands, typ, properties)


def _simplify_addrspacecast(
    ctx: SimplifyContext, operands: Sequence[Value], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_AddrSpaceCast, operands, typ, properties)


SIMPLIFY_RULES: dict[OperationName, SimplifyRule] = {
    I_BitCast: _simplify_bitcast,
    I_Trunc: _simplify_trunc,
    I_ZExt: _simplify_zext,
    I_SExt: _simplify_sext,
    I_FPTrunc: _simplify_fptrunc,
    I_FPExt: _simplify_fpext,
    I_UIToFP: _simplify_uitofp,
    I_SIToFP: _simplify_sitofp,
    I_FPToUI: _simplify_fptoui,
    I_FPToSI: _simplify_fptosi,
    I_IntToPtr: _simplify_inttoptr,
    I_PtrToInt: _simplify_ptrtoint,
    I_PtrToAddr: _simplify_ptrtoaddr,
    I_AddrSpaceCast: _simplify_addrspacecast,
}


def simplify(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Value],
    result_type: RegisterValueType,
    properties: object,
) -> Simplified | None:
    """What an operation `name` of these operands and properties computes,
    if that is an existing value or a constant; None if it must be built.

    `operands` are those the operation would take, in order, and
    `result_type` the type of its single data result.
    """
    rule = SIMPLIFY_RULES.get(name)
    if rule is None:
        return None
    typ = logical_type(result_type)
    if typ is None:
        return None
    result = rule(ctx, operands, typ, properties)
    if isinstance(result, Value):
        found = result.type
        if (
            not isinstance(found, RegisterValueType)
            or found != result_type
            or found.register_constraint != result_type.register_constraint
        ):
            return None
    elif isinstance(result, Constant):
        assert result.type == typ, "simplified to a constant of another type"
    return result


def materialize_constant(
    ctx: SimplifyContext,
    function: MIFunction,
    constant: Constant,
    result_type: RegisterValueType,
) -> Value:
    """Define `constant` as a value of `result_type` at the start of the
    entry block, as LLVM-to-MIR transfer does; placement moves it later.
    Legalization turns it into the form a legalized constant has."""
    entry = function.entry()
    operation = Operation(
        constant_operation_name(constant),
        entry,
        None if isinstance(constant, UndefValue) else LLVMSource(constant),
    )
    entry.operations.insert(0, operation)
    result = operation.add_result(result_type)
    if ctx.legalization is not None:
        legalize_operation(function, operation, ctx.legalization)
    return result


def _simplify_operation(
    ctx: SimplifyContext, function: MIFunction, operation: Operation
) -> bool:
    if len(operation.results) != 1:
        return False
    result_type = operation.results[0].type
    if result_type is type_state or not isinstance(result_type, RegisterValueType):
        return False
    operands = [operand.value for operand in operation.operands]
    if any(value.type is type_state for value in operands):
        return False
    simplified = simplify(
        ctx, operation.name, operands, result_type, operation.properties
    )
    if simplified is None:
        return False
    if isinstance(simplified, Constant):
        simplified = materialize_constant(ctx, function, simplified, result_type)
    replace_uses_with(operation.results[0], simplified)
    invalidate_operation(operation)
    return True


def null_pointer_is_valid(function: Function) -> bool:
    """Whether an LLVM function has the `null_pointer_is_valid` attribute."""
    return any(
        attribute.name == "null_pointer_is_valid" and not attribute.is_string
        for attribute in (
            *function.attributes,
            *(a for group in function.attribute_groups for a in group.attributes),
        )
    )


def simplify_generic_mir(function: MIFunction, ctx: SimplifyContext) -> bool:
    """Simplify every pure operation of `function` until nothing changes;
    return whether anything did. What becomes unused stays in place."""
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            for operation in list(block.operations):
                if _simplify_operation(ctx, function, operation):
                    changed = again = True
    return changed
