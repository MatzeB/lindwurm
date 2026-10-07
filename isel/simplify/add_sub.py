"""add_sub.md: the rules of integer `add` and `sub`.

`simplify_add()` and `simplify_sub()` follow LLVM 23's simplifyAddInst and
simplifySubInst branch by branch, so that the first applicable rule is the
one LLVM takes. Recursive rules query unflagged operations with the budget
lowered by one (`query()`). Dominating equality needs the block of the
operation and only applies at the top level.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation, Value
from isel.generic_ops import (
    I_Add,
    I_AddrSpaceCast,
    I_BitCast,
    I_Br,
    I_GetElementPtr,
    I_ICmp,
    I_PtrAdd,
    I_PtrToAddr,
    I_PtrToInt,
    I_Sub,
    I_Trunc,
    I_Xor,
    LLVMSource,
)
from llvm_ir.constants import Constant
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.gep import signed_index
from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, GetElementPtr, Predicate
from llvm_ir.types import ArrayType, IntegerType, PointerType, StructType, VectorType
from llvm_ir.types import Type as LLVMType

from .binary import fold_or_commute, simplify_associative
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    binary_operands,
    int_constant,
    is_all_ones,
    is_poison,
    is_undef,
    is_zero,
    not_operand,
    producer,
    property_flags,
    property_predicate,
    query,
    same,
    scalar,
    signed,
    splat,
    term_type,
    zero,
)
from .known_bits import known_bits

_STRIPPED = frozenset((I_GetElementPtr, I_PtrAdd, I_AddrSpaceCast, I_BitCast))


def _negated(term: Term) -> Term | None:
    """X if `term` is `sub 0, X`; poison lanes may stand in for zero."""
    operands = binary_operands(term, I_Sub)
    if operands is None or not is_zero(operands[0]):
        return None
    return operands[1]


def _is_known_negation(left: Term, right: Term) -> bool:
    """add.negation: LLVM's isKnownNegation without requiring nsw."""
    left_negated, right_negated = _negated(left), _negated(right)
    if (left_negated is not None and same(left_negated, right)) or (
        right_negated is not None and same(right_negated, left)
    ):
        return True
    left_sub, right_sub = binary_operands(left, I_Sub), binary_operands(right, I_Sub)
    return (
        left_sub is not None
        and right_sub is not None
        and same(left_sub[0], right_sub[1])
        and same(left_sub[1], right_sub[0])
    )


def _is_sign_mask(term: Term, typ: LLVMType) -> bool:
    element = scalar(typ)
    value = splat(term)
    return isinstance(element, IntegerType) and value == 1 << (element.bits - 1)


def _boolean(
    ctx: SimplifyContext, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """add_sub.boolean: an i1 addition or subtraction is an XOR."""
    element = scalar(typ)
    if not ctx.recurse or not isinstance(element, IntegerType) or element.bits != 1:
        return None
    return query(ctx, I_Xor, (left, right), typ, ctx.recurse - 1)


def simplify_add(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """`add_sub.constant`, `add_sub.basic`, `add.negation`, `add.cancel`,
    `add.complement`, `add.signmask`, `add.nuw-ones`, `add_sub.boolean` and
    `add.reassociate`."""
    folded, left, right = fold_or_commute(I_Add, operands, typ)
    if folded is not None:
        return folded
    # add_sub.basic: X + poison, X + undef, X + 0
    if is_poison(right) or is_undef(right):
        return right
    if is_zero(right):
        return left
    if _is_known_negation(left, right):
        return zero(typ)
    # add.cancel: X + (Y - X) -> Y, (Y - X) + X -> Y
    for difference, other in ((right, left), (left, right)):
        sub = binary_operands(difference, I_Sub)
        if sub is not None and same(sub[1], other):
            return sub[0]
    # add.complement: X + ~X -> AllOne
    left_not, right_not = not_operand(left), not_operand(right)
    if (left_not is not None and same(left_not, right)) or (
        right_not is not None and same(right_not, left)
    ):
        return all_ones(typ)
    flags = property_flags(properties)
    # add.signmask: add nsw/nuw (xor Y, SignMask), SignMask -> Y
    if flags & (FLAG_NSW | FLAG_NUW) and _is_sign_mask(right, typ):
        xor = binary_operands(left, I_Xor)
        if xor is not None and same(xor[1], right):
            return xor[0]
    # add.nuw-ones: add nuw X, AllOne -> AllOne
    if flags & FLAG_NUW and is_all_ones(right):
        return right
    result = _boolean(ctx, left, right, typ)
    if result is not None:
        return result
    return simplify_associative(ctx, I_Add, left, right, typ)


def _dominating_equal(ctx: SimplifyContext, left: Term, right: Term) -> bool:
    """sub.dominating-equality: whether the only way into the operation's
    block is a branch on `left == right` that found them equal, as LLVM's
    isImpliedByDomCondition sees the single predecessor."""
    block = ctx.block
    if block is None or len(block.ins) != 1:
        return False
    edge = block.ins[0]
    branch = edge.source.terminator()
    if branch.name is not I_Br or len(edge.source.outs) != 2:
        return False
    true_edge, false_edge = edge.source.outs
    if true_edge.dest is false_edge.dest:
        return False
    compare = producer(branch.operands[0].value, I_ICmp)
    if compare is None:
        return False
    first, second = (operand.value for operand in compare.operands)
    if not (
        (same(first, left) and same(second, right))
        or (same(first, right) and same(second, left))
    ):
        return False
    predicate = property_predicate(compare.properties)
    if edge is true_edge:
        return predicate is Predicate.EQ
    return predicate is Predicate.NE


def _constant_gep_offset(gep: GetElementPtr, layout: DataLayout) -> int | None:
    """The byte offset of a GEP whose indices are all constant, scalar or
    splat, also of vectors of pointers; None for any other."""
    indices = gep.operands[1:]
    typ: LLVMType = gep.source_element_type
    offset = 0
    try:
        for position, index in enumerate(indices):
            amount = splat(index) if isinstance(index, Constant) else None
            index_type = scalar(index.type)
            if amount is None or not isinstance(index_type, IntegerType):
                return None
            amount = signed_index(amount, index_type.bits)
            if position == 0:
                offset += amount * layout.alloc_size(typ)
            elif isinstance(typ, StructType):
                offset += layout.struct_layout(typ).field_offsets[amount]
                typ = typ.element_types[amount]
            elif isinstance(typ, (ArrayType, VectorType)):
                typ = typ.element_type
                offset += amount * layout.alloc_size(typ)
            else:
                return None
    except (LayoutError, IndexError):
        return None
    return offset


def _strip_offsets(ctx: SimplifyContext, value: Value) -> tuple[Value, int]:
    """The base of `value` and its constant byte offset, through GEPs and
    ptradds with constant offsets and through pointer casts, as LLVM's
    stripAndAccumulateConstantOffsets with non-inbounds GEPs allowed."""
    offset = 0
    while True:
        operation = value.owner
        name = operation.name
        if name not in _STRIPPED:
            return value, offset
        assert isinstance(operation, Operation)
        if name is I_GetElementPtr:
            source = operation.properties
            assert isinstance(source, LLVMSource)
            gep = source.value
            assert isinstance(gep, GetElementPtr)
            constant = _constant_gep_offset(gep, ctx.layout)
            if constant is None:
                return value, offset
            offset += constant
        elif name is I_PtrAdd:
            step = operation.operands[1].value
            amount, step_type = splat(step), term_type(step)
            if step_type is not None:
                step_type = scalar(step_type)
            if amount is None or not isinstance(step_type, IntegerType):
                return value, offset
            offset += signed(amount, step_type.bits)
        value = operation.operands[0].value


def _pointer_difference(
    ctx: SimplifyContext, left: Term, right: Term, typ: LLVMType
) -> Constant | None:
    """sub.pointer-difference: `(ptrtoint P0) - (ptrtoint P1)` of pointers
    at constant offsets from the same base is the difference of the
    offsets, at the index width and then cast with sign to the result."""
    pointers = []
    for term in (left, right):
        cast = producer(term, I_PtrToInt) or producer(term, I_PtrToAddr)
        if cast is None:
            return None
        pointers.append(cast.operands[0].value)
    left_base, left_offset = _strip_offsets(ctx, pointers[0])
    right_base, right_offset = _strip_offsets(ctx, pointers[1])
    if left_base is not right_base:
        return None
    pointer = scalar(term_type(pointers[0]) or typ)
    element = scalar(typ)
    if not isinstance(pointer, PointerType) or not isinstance(element, IntegerType):
        return None
    # The difference at the index width, then sign-extended or truncated.
    index_bits = ctx.layout.index_size_bits(pointer.address_space_id)
    difference = (left_offset - right_offset) & ((1 << index_bits) - 1)
    if difference >> (index_bits - 1):
        difference -= 1 << index_bits
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([difference & ((1 << element.bits) - 1)] * lanes, typ)


def _is_low_mask(term: Term) -> bool:
    value = splat(term)
    return value is not None and value != 0 and value & (value + 1) == 0


def simplify_sub(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """`add_sub.constant`, `add_sub.basic`, `sub.dominating-equality`,
    `sub.negation`, `sub.reassociate`, `sub.trunc`,
    `sub.pointer-difference`, `add_sub.boolean` and `sub.masked-xor`."""
    folded, left, right = fold_or_commute(I_Sub, operands, typ)
    if folded is not None:
        return folded
    # add_sub.basic: poison and undef on either side, X - 0, X - X
    if is_poison(left) or is_poison(right):
        return left if is_poison(left) else right
    if is_undef(left) or is_undef(right):
        return left if is_undef(left) else right
    if is_zero(right):
        return left
    if same(left, right):
        return zero(typ)
    if _dominating_equal(ctx, left, right):
        return zero(typ)
    flags = property_flags(properties)
    # sub.negation: 0 - X
    if is_zero(left):
        if flags & FLAG_NUW:
            return zero(typ)
        known = known_bits(right)
        if known is not None and known.zero == known.mask >> 1:
            # X is 0 or the minimum signed value, which nsw excludes.
            return zero(typ) if flags & FLAG_NSW else right
    recurse = ctx.recurse - 1
    if ctx.recurse:
        # sub.reassociate: (X + Y) - Z
        addition = binary_operands(left, I_Add)
        if addition is not None:
            x, y = addition
            for first, second in ((y, x), (x, y)):
                value = query(ctx, I_Sub, (first, right), typ, recurse)
                if value is not None:
                    result = query(ctx, I_Add, (second, value), typ, recurse)
                    if result is not None:
                        return result
        # X - (Y + Z)
        addition = binary_operands(right, I_Add)
        if addition is not None:
            y, z = addition
            for first, second in ((y, z), (z, y)):
                value = query(ctx, I_Sub, (left, first), typ, recurse)
                if value is not None:
                    result = query(ctx, I_Sub, (value, second), typ, recurse)
                    if result is not None:
                        return result
        # Z - (X - Y)
        difference = binary_operands(right, I_Sub)
        if difference is not None:
            x, y = difference
            value = query(ctx, I_Sub, (left, x), typ, recurse)
            if value is not None:
                result = query(ctx, I_Add, (value, y), typ, recurse)
                if result is not None:
                    return result
        # sub.trunc: trunc X - trunc Y -> trunc (X - Y)
        left_trunc, right_trunc = producer(left, I_Trunc), producer(right, I_Trunc)
        if left_trunc is not None and right_trunc is not None:
            x, y = left_trunc.operands[0].value, right_trunc.operands[0].value
            source = term_type(x)
            if source is not None and source == term_type(y):
                value = query(ctx, I_Sub, (x, y), source, recurse)
                if value is not None:
                    result = query(ctx, I_Trunc, (value,), typ, recurse)
                    if result is not None:
                        return result
    difference = _pointer_difference(ctx, left, right, typ)
    if difference is not None:
        return difference
    result = _boolean(ctx, left, right, typ)
    if result is not None:
        return result
    # sub.masked-xor: sub nuw C, (xor X, C) -> X for a low-bit mask C
    if flags & FLAG_NUW:
        xor = binary_operands(right, I_Xor)
        if xor is not None and same(xor[1], left) and _is_low_mask(left):
            return xor[0]
    return None
