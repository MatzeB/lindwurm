"""get_element_pointer.md: the rules of `getelementptr` and `ptradd`.

`simplify_gep()` is LLVM 23's simplifyGEPInst: no indices, zero indices,
poison and undef, zero-size elements, pointer differences, cancelled base
addresses, and constant folding, which, as LLVM's ConstantFoldConstant
does, gives an offset from null or from an integer as `inttoptr` and an
offset from a global as a byte GEP constant expression with the flags its
range allows. The operands are the base and the indices; a `ptradd`
(`simplify_ptradd()`) is a GEP over `i8`.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation
from isel import generic_ops as ops
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    GetElementPtrProperties,
    I_Add,
    I_AShr,
    I_GetElementPtr,
    I_Mul,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_Shl,
    I_Sub,
    I_Xor,
)
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantInt,
    ConstantPointerNull,
    GetElementPtrConstantExpr,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import LayoutError
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import FLAG_NUW
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
)
from llvm_ir.types import Type as LLVMType

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    binary_operands,
    is_all_ones,
    is_poison,
    is_zero,
    producer,
    property_flags,
    same,
    scalar,
    signed,
    splat,
    term_type,
    undef,
)
from .value_tracking import strip_offsets, underlying_object

_I8 = IntegerType(8)


def _indexed_type(source: Type, indices: Sequence[Term]) -> Type | None:
    """LLVM's getIndexedType: the type the last index selects."""
    typ = source
    for index in indices[1:]:
        if isinstance(typ, StructType):
            field = splat(index)
            if field is None or field >= len(typ.element_types):
                return None
            typ = typ.element_types[field]
        elif isinstance(typ, (ArrayType, VectorType)):
            typ = typ.element_type
        else:
            return None
    return typ


def _scalable(source: Type, indices: Sequence[Term]) -> bool:
    if isinstance(source, VectorType) and source.scalable:
        return True
    for index in indices:
        typ = term_type(index)
        if isinstance(typ, VectorType) and typ.scalable:
            return True
    return False


def _address_of(term: Term) -> Term | None:
    """P if `term` is `ptrtoint P` or `ptrtoaddr P`."""
    for name in (I_PtrToInt, I_PtrToAddr):
        cast = producer(term, name)
        if cast is not None:
            return cast.operands[0].value
    return None


def _difference_from(term: Term, base: Term) -> Term | None:
    """Q if `term` is `address(Q) - address(base)`."""
    difference = binary_operands(term, I_Sub)
    if difference is None:
        return None
    to_address, from_address = _address_of(difference[0]), _address_of(difference[1])
    if to_address is None or from_address is None or not same(from_address, base):
        return None
    return to_address


def _bits(typ: LLVMType | None) -> int | None:
    element = None if typ is None else scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


def _pointer_difference(
    ctx: SimplifyContext,
    base: Term,
    index: Term,
    size: int,
    typ: LLVMType,
) -> Simplified | None:
    """gep.pointer-difference, -shift and -div."""
    pointer = scalar(term_type(base) or typ)
    index_bits = _bits(term_type(index))
    if size == 0 or not isinstance(pointer, PointerType) or index_bits is None:
        # Elements of no size: no difference divides by their size.
        return None
    if index_bits < ctx.layout.index_size_bits(pointer.address_space_id):
        return None
    candidates = []
    if size == 1:
        candidates.append(_difference_from(index, base))
    shift = binary_operands(index, I_AShr)
    if shift is not None:
        amount = splat(shift[1])
        if amount is not None and amount < 64 and size == 1 << amount:
            candidates.append(_difference_from(shift[0], base))
    division = binary_operands(index, I_SDiv)
    if division is not None and splat(division[1]) == size:
        candidates.append(_difference_from(division[0], base))
    for target in candidates:
        if (
            target is not None
            and term_type(target) == typ
            and underlying_object(target) is underlying_object(base)
            and (size == 1 or _divisible(target, base, size, index_bits))
        ):
            return target
    return None


def _byte_offset(target: Term, base: Term) -> Term | None:
    """The offset of `target` from `base`, if it is a byte GEP of it."""
    for name in (I_GetElementPtr, I_PtrAdd):
        operation = producer(target, name)
        if operation is None or len(operation.operands) != 2:
            continue
        if not same(operation.operands[0].value, base):
            continue
        if name is I_GetElementPtr:
            source = operation.props(GetElementPtrProperties).source_element_type
            if source != _I8:
                continue
        return operation.operands[1].value
    return None


def _possible_values(term: Term, bits: int, depth: int = 0) -> set[int] | None:
    """The values `term` may have, modulo 2**bits, when there are few:
    constants, known bits leaving at most 8 bits open, and constant
    multiples, shifts and sums of such."""
    mask = (1 << bits) - 1
    constant = splat(term)
    if constant is not None:
        return {constant & mask}
    if depth < 4:
        for name in (I_Mul, I_Shl, I_Add):
            operands = binary_operands(term, name)
            factor = None if operands is None else splat(operands[1])
            if operands is None or factor is None:
                continue
            inner = _possible_values(operands[0], bits, depth + 1)
            if inner is None:
                continue
            if name is I_Mul:
                return {(value * factor) & mask for value in inner}
            if name is I_Shl:
                return {(value << factor) & mask for value in inner}
            return {(value + factor) & mask for value in inner}
    known = known_bits(term)
    if known is None or known.bits != bits:
        return None
    unknown = [bit for bit in range(bits) if not (known.zero | known.one) >> bit & 1]
    if len(unknown) > 8:
        return None
    values = set()
    for choice in range(1 << len(unknown)):
        value = known.one
        for position, bit in enumerate(unknown):
            if choice >> position & 1:
                value |= 1 << bit
        values.add(value)
    return values


def _divisible(target: Term, base: Term, size: int, bits: int) -> bool:
    """Whether the byte difference of `target` and `base` is a multiple of
    `size`. LLVM's scaled pointer-difference folds do not check this, which
    get_element_pointer.md records as a correctness issue; we do."""
    offset = _byte_offset(target, base)
    if offset is None:
        return False
    if size & (size - 1) == 0:
        known = known_bits(offset)
        if known is not None and known.zero & (size - 1) == size - 1:
            return True
    values = _possible_values(offset, bits)
    return values is not None and all(
        signed(value, bits) % size == 0 for value in values
    )


def _inttoptr(value: int, bits: int, typ: LLVMType) -> Constant:
    integer = IntegerType(bits)
    return ConstantExpr(
        typ,
        operands=[ConstantInt(type=integer, value=signed(value, bits))],
        opcode=ConstantExprOpcode.INTTOPTR,
    )


def _cancelled_base(
    ctx: SimplifyContext, base: Term, indices: Sequence[Term], last: Type, typ: LLVMType
) -> Simplified | None:
    """ptradd.negated-address and ptradd.complement-address."""
    pointer = term_type(base)
    if not isinstance(pointer, PointerType):
        return None
    try:
        if ctx.layout.alloc_size(last) != 1:
            return None
    except LayoutError:
        return None
    if not all(is_zero(index) for index in indices[:-1]):
        return None
    index_bits = ctx.layout.index_size_bits(pointer.address_space_id)
    final = indices[-1]
    final_type = term_type(final)
    if final_type is None or isinstance(final_type, VectorType):
        return None
    if _bits(final_type) != index_bits:
        return None
    assert not isinstance(base, Constant)
    stripped, offset = strip_offsets(ctx, base, inbounds_only=True)
    offset &= (1 << index_bits) - 1
    negation = binary_operands(final, I_Sub)
    if negation is not None and is_zero(negation[0]):
        cast = producer(negation[1], I_PtrToInt)
        if cast is not None and same(cast.operands[0].value, stripped) and offset:
            return _inttoptr(offset, index_bits, typ)
    complement = binary_operands(final, I_Xor)
    if complement is not None and is_all_ones(complement[1]):
        cast = producer(complement[0], I_PtrToInt)
        if cast is not None and same(cast.operands[0].value, stripped) and offset != 1:
            return _inttoptr(offset - 1, index_bits, typ)
    return None


def _constant_offset(
    ctx: SimplifyContext, source: Type, indices: Sequence[Constant]
) -> int | None:
    """The byte offset of constant indices; undef counts as 0."""
    typ = source
    offset = 0
    try:
        for position, index in enumerate(indices):
            if isinstance(index, UndefValue):
                amount = 0
                bits = 1
            else:
                amount = splat(index)
                bits = _bits(index.type)
                if amount is None or bits is None:
                    return None
            value = signed(amount, bits) if bits > 1 else -amount
            if position == 0:
                offset += value * ctx.layout.alloc_size(typ)
            elif isinstance(typ, StructType):
                offset += ctx.layout.struct_layout(typ).field_offsets[amount]
                typ = typ.element_types[amount]
            elif isinstance(typ, (ArrayType, VectorType)):
                typ = typ.element_type
                offset += value * ctx.layout.alloc_size(typ)
            else:
                return None
    except (LayoutError, IndexError):
        return None
    return offset


def _fold(
    ctx: SimplifyContext,
    base: Constant,
    source: Type,
    indices: Sequence[Constant],
    typ: LLVMType,
    inbounds: bool,
    nuw: bool,
) -> Constant | None:
    """gep.constant: the GEP of constants, canonicalized."""
    if isinstance(typ, VectorType) or not isinstance(typ, PointerType):
        return None
    offset = _constant_offset(ctx, source, indices)
    if offset is None:
        return None
    index_bits = ctx.layout.index_size_bits(typ.address_space_id)
    if isinstance(base, ConstantPointerNull):
        if offset == 0:
            return base
        return _inttoptr(offset, index_bits, typ)
    if isinstance(base, ConstantExpr) and base.opcode is ConstantExprOpcode.INTTOPTR:
        integer = base.operands[0]
        if isinstance(integer, ConstantInt):
            bits = _bits(integer.type) or index_bits
            return _inttoptr(integer.value + offset, bits, typ)
        return None
    if isinstance(base, GlobalVariable):
        if offset == 0:
            return base
        try:
            size = ctx.layout.alloc_size(base.value_type)
        except LayoutError:
            size = -1
        within = 0 <= offset <= size
        inbounds = inbounds or within
        nuw = nuw or (inbounds and offset >= 0)
        index_type = IntegerType(index_bits)
        return GetElementPtrConstantExpr(
            typ,
            operands=[
                base,
                ConstantInt(type=index_type, value=signed(offset, index_bits)),
            ],
            opcode=ConstantExprOpcode.GETELEMENTPTR,
            nuw=nuw,
            source_element_type=_I8,
            inbounds=inbounds,
        )
    return None


def _simplify(
    ctx: SimplifyContext,
    base: Term,
    indices: Sequence[Term],
    source: Type,
    typ: LLVMType,
    inbounds: bool,
    nuw: bool,
) -> Simplified | None:
    if not indices:
        return base
    last = _indexed_type(source, indices)
    # gep.identity: all indices zero, without a splat
    if term_type(base) == typ and all(is_zero(index) for index in indices):
        return base
    # gep.poison, gep.undef
    if is_poison(base) or any(is_poison(index) for index in indices):
        return PoisonValue(type=typ)
    if undef(ctx, base):
        return UndefValue(type=typ)
    scalable = _scalable(source, indices)
    if len(indices) == 1 and not scalable:
        try:
            size = ctx.layout.alloc_size(source)
        except LayoutError:
            size = None
        if size is not None:
            # gep.zero-size
            if size == 0 and term_type(base) == typ:
                return base
            result = _pointer_difference(ctx, base, indices[0], size, typ)
            if result is not None:
                return result
    if not scalable and last is not None and not isinstance(base, Constant):
        result = _cancelled_base(ctx, base, indices, last, typ)
        if result is not None:
            return result
    base_constant = as_constant(base)
    index_constants = [as_constant(index) for index in indices]
    if base_constant is None or any(index is None for index in index_constants):
        return None
    folded = _fold(
        ctx,
        base_constant,
        source,
        [index for index in index_constants if index is not None],
        typ,
        inbounds,
        nuw,
    )
    return base if folded is base_constant else folded


def simplify_gep(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """get_element_pointer.md for GEPs."""
    if not isinstance(properties, Operation):
        return None
    record = properties.props(ops.GetElementPtrProperties)
    source = record.source_element_type
    inbounds = record.inbounds
    nuw = record.nuw
    return _simplify(ctx, operands[0], operands[1:], source, typ, inbounds, nuw)


def simplify_ptradd(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """get_element_pointer.md for ptradds, GEPs over `i8`."""
    nuw = bool(property_flags(properties) & FLAG_NUW)
    return _simplify(ctx, operands[0], operands[1:2], _I8, typ, False, nuw)
