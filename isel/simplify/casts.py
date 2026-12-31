"""casts.md: the rules of every cast.

Every cast is pure: its only operand is the source, and it takes no state.
Bitcasts keep bits and fold vectors by lanes in memory order
(`fold_bitcast()`); the other casts share `_simplify_cast()`, which takes
the operation name, behind one small function per cast for the rule table.
"""

from __future__ import annotations

from collections.abc import Sequence
from fractions import Fraction

from ir.ir import Operation, OperationName, Value
from isel.generic_analysis.known_bits import known_bits, num_sign_bits
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    GetElementPtrProperties,
    I_AddrSpaceCast,
    I_BitCast,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_GetElementPtr,
    I_IntToPtr,
    I_PtrToAddr,
    I_PtrToInt,
    I_SExt,
    I_SIToFP,
    I_Sub,
    I_Trunc,
    I_UIToFP,
    I_ZExt,
)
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
from llvm_ir.instructions import FLAG_NONNULL, FLAG_NSW, FLAG_NUW
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_ppc_fp128
from llvm_ir.types import Type as LLVMType

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    logical_type,
    producer,
    property_flags,
    scalar,
    signed,
    term_type,
)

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


def fold_bitcast(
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
    if (isinstance(constant.type, VectorType) and constant.type.scalable) or (
        isinstance(typ, VectorType) and typ.scalable
    ):
        return None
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


def simplify_bitcast(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """casts.md: `cast.constant`, `cast.identity` and `cast.cancel`."""
    # A cast is pure: its only operand is the source, it takes no state.
    source = operands[0]
    # cast.constant
    constant = as_constant(source)
    if constant is not None:
        folded = fold_bitcast(ctx.layout, constant, typ)
        if folded is not None:
            return folded
    # cast.identity: bitcast X : T to T -> X
    if term_type(source) == typ:
        return source
    # cast.cancel: bitcast (bitcast X : T to U) to T -> X
    inner_cast = producer(source, I_BitCast)
    if inner_cast is not None:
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


def _fold_scalar_cast(
    name: OperationName, constant: Constant, typ: LLVMType
) -> Constant | None:
    """A cast of a defined, non-null scalar constant."""
    if isinstance(constant, ConstantInt):
        source = constant.type
        assert isinstance(source, IntegerType)
        unsigned = constant.value & ((1 << source.bits) - 1)
        if name is I_ZExt and isinstance(typ, IntegerType):
            return ConstantInt(type=typ, value=signed(unsigned, typ.bits))
        if name in (I_SExt, I_Trunc) and isinstance(typ, IntegerType):
            value = signed(unsigned, source.bits) if source.bits > 1 else -unsigned
            return ConstantInt(type=typ, value=signed(value, typ.bits))
        fmt = FORMATS.get(typ)
        if name in (I_UIToFP, I_SIToFP) and fmt is not None:
            value = unsigned
            if name is I_SIToFP:
                value = signed(unsigned, source.bits) if source.bits > 1 else -unsigned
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
        return ConstantInt(type=typ, value=signed(integer, typ.bits))
    return None


def fold_cast(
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
            folded = fold_cast(name, lane, typ.element_type)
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
    element = scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


def _address_space(typ: LLVMType) -> int | None:
    element = scalar(typ)
    return element.address_space_id if isinstance(element, PointerType) else None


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
        properties = operation.props(GetElementPtrProperties)
        if len(operands) != 2 or properties.source_element_type != IntegerType(8):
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
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """casts.md for every cast but bitcast: `cast.constant`,
    `addrspacecast.nonnull.null`, `cast.identity`, `cast.cancel`,
    `ext.trunc.nowrap`, `ext.trunc.known` and `ptrtoaddr.ptradd.roundtrip`."""
    # A cast is pure: its only operand is the source, it takes no state.
    source = operands[0]
    constant = as_constant(source)
    if constant is not None:
        folded = fold_cast(name, constant, typ)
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
    if name in (I_ZExt, I_SExt, I_Trunc) and term_type(source) == typ:
        return source
    if isinstance(source, Constant):
        return None
    inner = source.owner
    inner_name = inner.name
    # cast.cancel: cast2 (cast1 X : T to U) to T -> X
    if inner_name in _CANCELLING.get(name, ()):
        assert isinstance(inner, Operation)
        x = inner.operands[0].value
        if logical_type(x.type) == typ and _cancels(ctx, name, inner, typ):
            return x
    # ext.trunc.nowrap: zext (trunc nuw X) -> X, sext (trunc nsw X) -> X;
    # ext.trunc.known: the same when known bits show the flag would hold.
    elif inner_name is I_Trunc and (required := _NOWRAP_FLAGS.get(name, 0)):
        assert isinstance(inner, Operation)
        x = inner.operands[0].value
        if logical_type(x.type) == typ and (
            property_flags(inner) & required or _truncation_keeps(name, inner, x, typ)
        ):
            return x
    if name is I_PtrToAddr:
        return _ptrtoaddr_roundtrip(ctx, source, typ)
    return None


def _truncation_keeps(
    name: OperationName, trunc: Operation, x: Term, typ: LLVMType
) -> bool:
    """ext.trunc.known: the truncation of X loses nothing that the extension
    would not restore: the bits above the narrow width are known zero for a
    zext, copies of the narrow sign bit for a sext, as if the truncation had
    its nuw or nsw. LLVM's DAG removes the mask a zext of a truncation
    becomes through known bits."""
    narrow_type = term_type(trunc.results[0])
    narrow = None if narrow_type is None else scalar(narrow_type)
    wide = scalar(typ)
    if not isinstance(narrow, IntegerType) or not isinstance(wide, IntegerType):
        return False
    if name is I_ZExt:
        known = known_bits(x)
        high = ((1 << wide.bits) - 1) & ~((1 << narrow.bits) - 1)
        return known is not None and known.zero & high == high
    return num_sign_bits(x) > wide.bits - narrow.bits


def simplify_trunc(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_Trunc, operands, typ, properties)


def simplify_zext(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_ZExt, operands, typ, properties)


def simplify_sext(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_SExt, operands, typ, properties)


def simplify_fptrunc(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPTrunc, operands, typ, properties)


def simplify_fpext(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPExt, operands, typ, properties)


def simplify_uitofp(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_UIToFP, operands, typ, properties)


def simplify_sitofp(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_SIToFP, operands, typ, properties)


def simplify_fptoui(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPToUI, operands, typ, properties)


def simplify_fptosi(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_FPToSI, operands, typ, properties)


def simplify_inttoptr(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_IntToPtr, operands, typ, properties)


def simplify_ptrtoint(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_PtrToInt, operands, typ, properties)


def simplify_ptrtoaddr(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_PtrToAddr, operands, typ, properties)


def simplify_addrspacecast(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_cast(ctx, I_AddrSpaceCast, operands, typ, properties)
