"""icmp.md: the rules of integer and pointer comparisons.

`simplify_icmp()` is LLVM 23's simplifyICmpInst, its helpers called in its
order: constant folding, poison/undef/self, Boolean operands
(simplifyICmpOfBools), comparisons with zero and constants, annotated
ranges, casts, known inequality, binary operations
(simplifyICmpWithBinOp), min/max, assumptions, intrinsics, monotonic
values, dominating conditions, pointers (computePointerICmp), and threading
over selects and PHIs. `compare()` asks the same of a comparison that does
not exist, for other rules.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation, OperationName, OpOperand, Value
from isel.generic_analysis.demanded_bits import signed_low_bits
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ops import (
    I_Add,
    I_And,
    I_AShr,
    I_BitCast,
    I_FCmp,
    I_ICmp,
    I_IntToPtr,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_Select,
    I_SExt,
    I_Shl,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_UIToFP,
    I_URem,
    I_Xor,
    I_ZExt,
)
from llvm_ir.constants import Constant, ConstantPointerNull, PoisonValue, UndefValue
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import FLAG_EXACT, FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.linkage import Linkage
from llvm_ir.types import IntegerType, PointerType, VectorType
from llvm_ir.types import Type as LLVMType

from .casts import fold_cast
from .conditions import (
    comparison,
    implied_by_assumption,
    implied_by_dominating_condition,
    implied_value,
)
from .constant_range import annotated_range, constant_range, exact_icmp_region
from .context import (
    IntLane,
    QueryProperties,
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    binary_operands,
    dominates_phi,
    incoming,
    int_constant,
    int_lanes,
    intrinsic,
    is_all_ones,
    is_poison,
    is_zero,
    not_operand,
    phi_block,
    producer,
    property_flags,
    property_predicate,
    query,
    same,
    scalar,
    splat,
    term_type,
    undef,
    zero,
)
from .poison import implies_poison
from .predicates import (
    INTEGER,
    fp_swapped,
    inverse,
    is_equality,
    is_relational,
    is_signed,
    is_unsigned,
    signed,
    swapped,
    true_when_equal,
    unsigned,
)
from .predicates import compare as compare_values
from .value_tracking import (
    global_value,
    is_alloc_disjoint,
    is_alloc_like_call,
    is_alloca,
    is_byval,
    is_dereferenceable_argument,
    is_known_non_equal,
    is_known_nonzero,
    is_noalias_call,
    null_is_valid,
    object_size,
    strip_offsets,
    underlying_objects,
)


def boolean(typ: LLVMType, value: bool) -> Constant:
    """The `i1` or `<N x i1>` constant true or false."""
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([int(value)] * lanes, typ)


def boolean_type(operand: LLVMType) -> LLVMType:
    """The type of a comparison of `operand`s."""
    if isinstance(operand, VectorType):
        return VectorType(IntegerType(1), operand.num_elements, operand.scalable)
    return IntegerType(1)


def _bits(term: Term) -> int | None:
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


def _is_pointer(term: Term) -> bool:
    typ = term_type(term)
    return typ is not None and isinstance(scalar(typ), PointerType)


def compare(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
    recurse: int,
    name: OperationName = I_ICmp,
) -> Simplified | None:
    """Simplify `icmp predicate left, right` (or the `name` comparison),
    which does not exist, with `recurse` levels below it (LLVM's
    simplifyCmpInst)."""
    return query(
        ctx, name, (left, right), typ, recurse, QueryProperties(predicate=predicate)
    )


# Constant folding


def _fold_lane(
    predicate: Predicate, left: IntLane, right: IntLane, bits: int
) -> IntLane:
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=IntegerType(1))
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        both = isinstance(left, UndefValue) and isinstance(right, UndefValue)
        if is_equality(predicate) or both:
            return UndefValue(type=IntegerType(1))
        return int(true_when_equal(predicate))
    return int(compare_values(predicate, left, right, bits))


def _pointer_fold(
    ctx: SimplifyContext, predicate: Predicate, left: Constant, right: Constant
) -> bool | None:
    """Null and global pointer constants: null equals null, a global is not
    null, distinct global variables are apart."""
    left_null = isinstance(left, ConstantPointerNull)
    right_null = isinstance(right, ConstantPointerNull)
    if left_null and right_null:
        return true_when_equal(predicate)
    if not is_equality(predicate):
        return None
    left_global = left if isinstance(left, GlobalValue) else None
    right_global = right if isinstance(right, GlobalValue) else None
    for glob, other_null in ((left_global, right_null), (right_global, left_null)):
        if (
            glob is not None
            and other_null
            and glob.linkage is not Linkage.EXTERNAL_WEAK
            and not null_is_valid(ctx, left.type)
        ):
            return predicate is Predicate.NE
    if left_global is not None and right_global is not None:
        if left_global is right_global:
            return predicate is Predicate.EQ
        if (
            left_global.linkage is not Linkage.EXTERNAL_WEAK
            and right_global.linkage is not Linkage.EXTERNAL_WEAK
            and isinstance(left_global, GlobalVariable)
            and isinstance(right_global, GlobalVariable)
        ):
            return predicate is Predicate.NE
    return None


def fold_comparison(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Constant,
    right: Constant,
    typ: LLVMType,
) -> Constant | None:
    """icmp.constant: LLVM's ConstantFoldCompareInstOperands."""
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        both = isinstance(left, UndefValue) and isinstance(right, UndefValue)
        if is_equality(predicate) or both:
            return UndefValue(type=typ)
        return boolean(typ, true_when_equal(predicate))
    bits = _bits(left)
    if bits is None:
        result = _pointer_fold(ctx, predicate, left, right)
        return None if result is None else boolean(typ, result)
    left_lanes, right_lanes = int_lanes(left), int_lanes(right)
    if left_lanes is None or right_lanes is None or len(left_lanes) != len(right_lanes):
        return None
    lanes = [
        _fold_lane(predicate, a, b, bits)
        for a, b in zip(left_lanes, right_lanes, strict=True)
    ]
    return int_constant(lanes, typ)


# simplifyICmpOfBools


def _of_bools(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.boolean and icmp.boolean-implication."""
    if _bits(left) != 1:
        return None
    if is_zero(right):
        if predicate in (Predicate.NE, Predicate.UGT, Predicate.SLT):
            return left
        if predicate in (Predicate.EQ, Predicate.ULE, Predicate.SGE):
            negated = not_operand(left)
            if negated is not None:
                return negated
        elif predicate in (Predicate.ULT, Predicate.SGT):
            return boolean(typ, False)
        elif predicate in (Predicate.UGE, Predicate.SLE):
            return boolean(typ, True)
    elif splat(right) == 1:
        if predicate in (Predicate.EQ, Predicate.UGE, Predicate.SLE):
            return left
        if predicate in (Predicate.NE, Predicate.ULT, Predicate.SGT):
            negated = not_operand(left)
            if negated is not None:
                return negated
        elif predicate in (Predicate.UGT, Predicate.SLT):
            return boolean(typ, False)
        elif predicate in (Predicate.ULE, Predicate.SGE):
            return boolean(typ, True)
    # icmp.boolean-implication
    if predicate in (Predicate.UGE, Predicate.SLE):
        if implied_value(ctx, right, left) is True:
            return boolean(typ, True)
    elif predicate in (Predicate.ULE, Predicate.SGE) and (
        implied_value(ctx, left, right) is True
    ):
        return boolean(typ, True)
    return None


# simplifyICmpWithZero and simplifyICmpWithConstant


def _normalize_zero(predicate: Predicate, right: Term) -> Predicate | None:
    """icmp.zero: the predicate against zero that is equivalent to comparing
    with `right`, or None. AllOne goes before one, which matters for i1."""
    if is_zero(right):
        return predicate
    if is_all_ones(right):
        if predicate is Predicate.SGT:
            return Predicate.SGE
        if predicate is Predicate.SLE:
            return Predicate.SLT
        return None
    if splat(right) == 1:
        return {
            Predicate.SGE: Predicate.SGT,
            Predicate.UGE: Predicate.UGT,
            Predicate.SLT: Predicate.SLE,
            Predicate.ULT: Predicate.ULE,
        }.get(predicate)
    return None


def _with_zero(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.zero: LLVM's simplifyICmpWithZero."""
    if _is_pointer(left):
        normalized = predicate if is_zero(right) else None
    else:
        normalized = _normalize_zero(predicate, right)
    if normalized is None:
        return None
    if normalized is Predicate.ULT:
        return boolean(typ, False)
    if normalized is Predicate.UGE:
        return boolean(typ, True)
    if normalized in (Predicate.EQ, Predicate.ULE):
        return boolean(typ, False) if is_known_nonzero(ctx, left) else None
    if normalized in (Predicate.NE, Predicate.UGT):
        return boolean(typ, True) if is_known_nonzero(ctx, left) else None
    known = known_bits(left)
    if known is None:
        return None
    sign = 1 << (known.bits - 1)
    negative, nonnegative = bool(known.one & sign), bool(known.zero & sign)
    if normalized is Predicate.SLT:
        if negative or nonnegative:
            return boolean(typ, negative)
    elif normalized is Predicate.SLE:
        if negative:
            return boolean(typ, True)
        if nonnegative and is_known_nonzero(ctx, left):
            return boolean(typ, False)
    elif normalized is Predicate.SGE:
        if negative or nonnegative:
            return boolean(typ, nonnegative)
    elif normalized is Predicate.SGT:
        if negative:
            return boolean(typ, False)
        if nonnegative and is_known_nonzero(ctx, left):
            return boolean(typ, True)
    return None


def _sign_bit_check(predicate: Predicate, value: int, bits: int) -> bool | None:
    """LLVM's isSignBitCheck: whether `X predicate value` tests the sign
    bit, and then whether it holds for negative X."""
    sign = 1 << (bits - 1)
    mask = (1 << bits) - 1
    checks = {
        (Predicate.SLT, 0): True,
        (Predicate.SLE, mask): True,
        (Predicate.SGT, mask): False,
        (Predicate.SGE, 0): False,
        (Predicate.UGT, sign - 1): True,
        (Predicate.UGE, sign): True,
        (Predicate.ULT, sign): False,
        (Predicate.ULE, sign - 1): False,
    }
    return checks.get((predicate, value))


def _elementwise(source: LLVMType, result: LLVMType) -> bool:
    if isinstance(source, VectorType) != isinstance(result, VectorType):
        return False
    return not (
        isinstance(source, VectorType)
        and isinstance(result, VectorType)
        and source.num_elements != result.num_elements
    )


def _with_constant(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.uitofp-sign, icmp.constant-range and icmp.mul-residue: LLVM's
    simplifyICmpWithConstant."""
    value = splat(right)
    bits = _bits(right)
    if value is None or bits is None:
        return None
    # icmp.uitofp-sign: the sign of an unsigned conversion is clear
    cast = producer(left, I_BitCast)
    if cast is not None and producer(cast.operands[0].value, I_UIToFP) is not None:
        source, result = term_type(cast.operands[0].value), term_type(left)
        if source is not None and result is not None and _elementwise(source, result):
            negative = _sign_bit_check(predicate, value, bits)
            if negative is not None:
                return boolean(typ, not negative)
    # icmp.constant-range
    region = exact_icmp_region(predicate, bits, value)
    if region.is_empty:
        return boolean(typ, False)
    if region.is_full:
        return boolean(typ, True)
    left_range = constant_range(ctx, left, is_signed(predicate))
    if not left_range.is_full:
        if region.contains(left_range):
            return boolean(typ, True)
        if region.inverse().contains(left_range):
            return boolean(typ, False)
    # icmp.mul-residue
    multiplication = producer(left, I_Mul)
    if is_equality(predicate) and multiplication is not None:
        factor = splat(multiplication.operands[1].value)
        flags = property_flags(multiplication)
        if factor:
            if flags & FLAG_NUW and value % factor:
                return boolean(typ, predicate is Predicate.NE)
            dividend = signed_low_bits(value, bits)
            divisor = signed_low_bits(factor, bits)
            if flags & FLAG_NSW and abs(dividend) % abs(divisor):
                return boolean(typ, predicate is Predicate.NE)
    return None


# Casts


def _address_cast(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
    recurse: int,
) -> Simplified | None:
    """icmp.address-cast: compare the pointers of address-wide casts."""
    for name in (I_PtrToInt, I_PtrToAddr):
        cast = producer(left, name)
        if cast is None:
            continue
        pointer = cast.operands[0].value
        pointer_type = term_type(pointer)
        if not isinstance(pointer_type, PointerType):
            continue
        address = ctx.layout.index_size_bits(pointer_type.address_space_id)
        if _bits(left) != address:
            continue
        right_constant = as_constant(right)
        if right_constant is not None:
            other = fold_cast(I_IntToPtr, right_constant, pointer_type)
            if other is not None:
                return compare(ctx, predicate, pointer, other, typ, recurse)
            continue
        for other_name in (I_PtrToInt, I_PtrToAddr):
            other_cast = producer(right, other_name)
            if other_cast is not None:
                other_pointer = other_cast.operands[0].value
                if term_type(other_pointer) == pointer_type:
                    return compare(ctx, predicate, pointer, other_pointer, typ, recurse)
    return None


def _extension_constant(
    ctx: SimplifyContext,
    name: OperationName,
    predicate: Predicate,
    source: Term,
    source_type: LLVMType,
    constant: Constant,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.extension against an immediate: compare the source with the
    truncated constant if it extends back unchanged, otherwise decide by
    where the constant lies."""
    truncated = fold_cast(I_Trunc, constant, source_type)
    extended = None if truncated is None else fold_cast(name, truncated, constant.type)
    if truncated is None or extended is None:
        return None
    equal = fold_comparison(ctx, Predicate.EQ, extended, constant, typ)
    if equal is None:
        return None
    if is_all_ones(equal):
        if ctx.recurse:
            return compare(
                ctx,
                unsigned(predicate) if name is I_ZExt else predicate,
                source,
                truncated,
                typ,
                ctx.recurse - 1,
            )
        return None
    if not is_zero(equal):
        return None
    if predicate is Predicate.EQ:
        return boolean(typ, False)
    if predicate is Predicate.NE:
        return boolean(typ, True)
    if name is I_ZExt:
        if predicate in (Predicate.UGT, Predicate.UGE):
            return boolean(typ, False)
        if predicate in (Predicate.ULT, Predicate.ULE):
            return boolean(typ, True)
    zero_constant = zero(constant.type)
    if predicate in (Predicate.SGT, Predicate.SGE):
        return fold_comparison(ctx, Predicate.SLT, constant, zero_constant, typ)
    if predicate in (Predicate.SLT, Predicate.SLE):
        return fold_comparison(ctx, Predicate.SGE, constant, zero_constant, typ)
    if not ctx.recurse:
        return None
    source_zero = zero(source_type)
    if predicate in (Predicate.UGT, Predicate.UGE):
        return compare(ctx, Predicate.SLT, source, source_zero, typ, ctx.recurse - 1)
    return compare(ctx, Predicate.SGE, source, source_zero, typ, ctx.recurse - 1)


def _with_cast(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.address-cast and icmp.extension."""
    if ctx.recurse:
        result = _address_cast(ctx, predicate, left, right, typ, ctx.recurse - 1)
        if result is not None:
            return result
    for name, other_name in ((I_ZExt, I_SExt), (I_SExt, I_ZExt)):
        cast = producer(left, name)
        if cast is None:
            continue
        source = cast.operands[0].value
        source_type = term_type(source)
        if source_type is None:
            return None
        same_kind, other_kind = producer(right, name), producer(right, other_name)
        if same_kind is not None:
            other_source = same_kind.operands[0].value
            if ctx.recurse and term_type(other_source) == source_type:
                return compare(
                    ctx,
                    unsigned(predicate) if name is I_ZExt else predicate,
                    source,
                    other_source,
                    typ,
                    ctx.recurse - 1,
                )
            return None
        if other_kind is not None:
            if same(other_kind.operands[0].value, source):
                if name is I_ZExt:
                    trues, falses = (
                        (Predicate.ULE, Predicate.SGE),
                        (
                            Predicate.UGT,
                            Predicate.SLT,
                        ),
                    )
                else:
                    trues, falses = (
                        (Predicate.UGE, Predicate.SLE),
                        (
                            Predicate.ULT,
                            Predicate.SGT,
                        ),
                    )
                if predicate in trues:
                    return boolean(typ, True)
                if predicate in falses:
                    return boolean(typ, False)
            return None
        constant = as_constant(right)
        if constant is not None and int_lanes(constant) is not None:
            return _extension_constant(
                ctx, name, predicate, source, source_type, constant, typ
            )
    return None


# simplifyICmpWithBinOp


def _wrap_free(predicate: Predicate, flags: int) -> bool:
    return (
        is_equality(predicate)
        or (is_unsigned(predicate) and bool(flags & FLAG_NUW))
        or (is_signed(predicate) and bool(flags & FLAG_NSW))
    )


def _adds_cancel(predicate: Predicate, left: Operation, right: Operation) -> bool:
    """LLVM's trySimplifyICmpWithAdds: a signed comparison of `X + C1` and
    `X +nsw C2` cancels if C1 lies between 0 and C2."""
    if not is_signed(predicate):
        return False
    for first, second in ((left, right), (right, left)):
        if not property_flags(second) & FLAG_NSW:
            continue
        x1, c1 = (o.value for o in first.operands)
        x2, c2 = (o.value for o in second.operands)
        constant1, constant2 = splat(c1), splat(c2)
        bits = _bits(c1)
        if constant1 is None or constant2 is None or bits is None or not same(x1, x2):
            continue
        a, b = signed_low_bits(constant1, bits), signed_low_bits(constant2, bits)
        if 0 <= a <= b or b <= a <= 0:
            return True
    return False


def _add_cancellation(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.add-cancel."""
    recurse = ctx.recurse - 1
    left_add, right_add = producer(left, I_Add), producer(right, I_Add)
    a = b = c = d = None
    left_free = right_free = False
    if left_add is not None:
        a, b = (o.value for o in left_add.operands)
        left_free = _wrap_free(predicate, property_flags(left_add))
    if right_add is not None:
        c, d = (o.value for o in right_add.operands)
        right_free = _wrap_free(predicate, property_flags(right_add))
    operand_type = term_type(left)
    if operand_type is None:
        return None
    if (
        a is not None
        and b is not None
        and left_free
        and (same(a, right) or same(b, right))
    ):
        other = b if same(a, right) else a
        result = compare(ctx, predicate, other, zero(operand_type), typ, recurse)
        if result is not None:
            return result
    if (
        c is not None
        and d is not None
        and right_free
        and (same(c, left) or same(d, left))
    ):
        other = d if same(c, left) else c
        result = compare(ctx, predicate, zero(operand_type), other, typ, recurse)
        if result is not None:
            return result
    if a is None or b is None or c is None or d is None:
        return None
    assert left_add is not None and right_add is not None
    if not ((left_free and right_free) or _adds_cancel(predicate, left_add, right_add)):
        return None
    if same(a, c):
        pair = (b, d)
    elif same(a, d):
        pair = (b, c)
    elif same(b, c):
        pair = (a, d)
    elif same(b, d):
        pair = (a, c)
    else:
        return None
    return compare(ctx, predicate, pair[0], pair[1], typ, recurse)


def _known_sign(term: Term) -> bool | None:
    """True if known negative, False if known nonnegative."""
    known = known_bits(term)
    if known is None:
        return None
    sign = 1 << (known.bits - 1)
    if known.one & sign:
        return True
    if known.zero & sign:
        return False
    return None


def _binop_on_left(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's simplifyICmpWithBinOpOnLHS: icmp.or-sign, icmp.urem-bound,
    icmp.strict-decrease, icmp.scaled-bound, icmp.odd-sub and the unsigned
    bounds of `or` and `and`."""
    # icmp pred (X | Y), X
    disjunction = binary_operands(left, I_Or)
    if disjunction is not None:
        others = [y for x, y in (disjunction, disjunction[::-1]) if same(x, right)]
        if others:
            y = others[0]
            if predicate is Predicate.ULT:
                return boolean(typ, False)
            if predicate is Predicate.UGE:
                return boolean(typ, True)
            if predicate in (Predicate.SLT, Predicate.SGE):
                right_sign, y_sign = _known_sign(right), _known_sign(y)
                if right_sign is False and y_sign is True:
                    return boolean(typ, predicate is Predicate.SLT)
                if right_sign is True or y_sign is False:
                    return boolean(typ, predicate is Predicate.SGE)
    # icmp pred (X & Y), X
    conjunction = binary_operands(left, I_And)
    if conjunction is not None and (
        same(conjunction[0], right) or same(conjunction[1], right)
    ):
        if predicate is Predicate.UGT:
            return boolean(typ, False)
        if predicate is Predicate.ULE:
            return boolean(typ, True)
    # icmp.urem-bound: icmp pred (urem X, Y), Y
    remainder = producer(left, I_URem)
    if remainder is not None and same(remainder.operands[1].value, right):
        nonnegative = _known_sign(right) is False
        if predicate in (Predicate.EQ, Predicate.UGT, Predicate.UGE) or (
            predicate in (Predicate.SGT, Predicate.SGE) and nonnegative
        ):
            return boolean(typ, False)
        if predicate in (Predicate.NE, Predicate.ULT, Predicate.ULE) or (
            predicate in (Predicate.SLT, Predicate.SLE) and nonnegative
        ):
            return boolean(typ, True)
    # icmp.strict-decrease: x >>u C or x /u C against nonzero x
    for name, excluded in ((I_LShr, 0), (I_UDiv, 1)):
        operation = producer(left, name)
        if operation is None or not same(operation.operands[0].value, right):
            continue
        constant = as_constant(operation.operands[1].value)
        lanes = None if constant is None else int_lanes(constant)
        amount = splat(operation.operands[1].value)
        if (
            amount is None
            or amount == excluded
            or lanes is None
            or any(isinstance(lane, UndefValue) for lane in lanes)
        ):
            continue
        if is_known_nonzero(ctx, right):
            if predicate in (Predicate.EQ, Predicate.UGE, Predicate.UGT):
                return boolean(typ, False)
            if predicate in (Predicate.NE, Predicate.ULT, Predicate.ULE):
                return boolean(typ, True)
    # icmp.scaled-bound: (x*C1)/C2, (x*C1)>>C2, (x<<C1)/C2 <=u x
    if _scaled_bound(left, right):
        if predicate is Predicate.UGT:
            return boolean(typ, False)
        if predicate is Predicate.ULE:
            return boolean(typ, True)
    # icmp.odd-sub: (C - X) == X for odd C
    difference = producer(left, I_Sub)
    if difference is not None and is_equality(predicate):
        constant = splat(difference.operands[0].value)
        if (
            constant is not None
            and constant & 1
            and same(difference.operands[1].value, right)
        ):
            return boolean(typ, predicate is Predicate.NE)
    return None


def _complete_splat(term: Term) -> int | None:
    """A scalar or splat constant without poison lanes."""
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    if lanes is None or any(isinstance(lane, UndefValue) for lane in lanes):
        return None
    return splat(term)


def _scaled_bound(left: Term, right: Term) -> bool:
    bits = _bits(right)
    if bits is None:
        return False
    for outer in (I_UDiv, I_LShr):
        operation = producer(left, outer)
        if operation is None:
            continue
        inner, c2_term = operation.operands[0].value, operation.operands[1].value
        c2 = _complete_splat(c2_term)
        if c2 is None:
            continue
        multiplication = producer(inner, I_Mul)
        if multiplication is not None and same(multiplication.operands[0].value, right):
            c1 = _complete_splat(multiplication.operands[1].value)
            if c1 is not None:
                if outer is I_UDiv and c1 <= c2:
                    return True
                if outer is I_LShr and c2 < bits and c1 <= 1 << c2:
                    return True
        shift = producer(inner, I_Shl)
        if (
            outer is I_UDiv
            and shift is not None
            and same(shift.operands[0].value, right)
        ):
            c1 = _complete_splat(shift.operands[1].value)
            if c1 is not None and c1 < bits and 1 << c1 <= c2:
                return True
    return False


def _is_power_of_two_constant(term: Term) -> int | None:
    value = splat(term)
    return value if value is not None and value and value & (value - 1) == 0 else None


def _with_binop(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's simplifyICmpWithBinOp."""
    if ctx.recurse:
        result = _add_cancellation(ctx, predicate, left, right, typ)
        if result is not None:
            return result
    result = _binop_on_left(ctx, predicate, left, right, typ)
    if result is not None:
        return result
    result = _binop_on_left(ctx, swapped(predicate), right, left, typ)
    if result is not None:
        return result
    # icmp.neg-zext: 0 - (zext X) pred C
    if not is_unsigned(predicate):
        negation = producer(left, I_Sub)
        constant = _complete_splat(right) if negation is not None else None
        bits = _bits(right)
        if (
            negation is not None
            and is_zero(negation.operands[0].value)
            and producer(negation.operands[1].value, I_ZExt) is not None
            and constant is not None
            and bits is not None
        ):
            value = signed_low_bits(constant, bits)
            if value > 0:
                if predicate in (Predicate.SLT, Predicate.NE):
                    return boolean(typ, True)
                if predicate in (Predicate.SGE, Predicate.EQ):
                    return boolean(typ, False)
            if value >= 0:
                if predicate is Predicate.SLE:
                    return boolean(typ, True)
                if predicate is Predicate.SGT:
                    return boolean(typ, False)
    # icmp.power2-shift
    shift = producer(left, I_Shl)
    if shift is not None:
        base = _is_power_of_two_constant(shift.operands[0].value)
        value = splat(right)
        bits = _bits(right)
        if base is not None and value is not None and bits is not None:
            flags = property_flags(shift)
            if (
                is_equality(predicate)
                and (value == 0 or value & (value - 1))
                and (value != 0 or base == 1 or flags & (FLAG_NSW | FLAG_NUW))
            ):
                return boolean(typ, predicate is Predicate.NE)
            if value == 1 << (bits - 1):
                if predicate is Predicate.UGT:
                    return boolean(typ, False)
                if predicate is Predicate.ULE:
                    return boolean(typ, True)
    return _common_binop(ctx, predicate, left, right, typ)


def _common_binop(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.common-binop: the same operation on both sides."""
    if not ctx.recurse or isinstance(left, Constant) or isinstance(right, Constant):
        return None
    left_operation, right_operation = left.owner, right.owner
    if (
        not isinstance(left_operation, Operation)
        or not isinstance(right_operation, Operation)
        or left_operation.name is not right_operation.name
        or len(left_operation.operands) < 2
        or len(right_operation.operands) < 2
        or len(left_operation.results) > 2
    ):
        return None
    name = left_operation.name
    recurse = ctx.recurse - 1
    left_flags = property_flags(left_operation)
    right_flags = property_flags(right_operation)
    both = left_flags & right_flags
    l0, l1 = left_operation.operands[0].value, left_operation.operands[1].value
    r0, r1 = right_operation.operands[0].value, right_operation.operands[1].value
    if same(l0, r0):
        if name is I_Shl:
            if (
                both & FLAG_NUW
                and (not is_signed(predicate) or both & FLAG_NSW)
                and is_known_nonzero(ctx, l0)
            ):
                result = compare(ctx, predicate, l1, r1, typ, recurse)
                if result is not None:
                    return result
        elif name in (I_And, I_Or) and is_relational(predicate):
            first, second = _complete_splat(l1), _complete_splat(r1)
            bits = _bits(l1)
            if first is not None and second is not None and bits is not None:
                relation = predicate
                if first & ~second:
                    first, second = second, first
                    relation = swapped(relation)
                if not first & ~second:
                    if relation is Predicate.ULE:
                        return boolean(typ, True)
                    if relation is Predicate.UGT:
                        return boolean(typ, False)
                    sign = 1 << (bits - 1)
                    if bool(first & sign) == bool(second & sign):
                        if relation is Predicate.SLE:
                            return boolean(typ, True)
                        if relation is Predicate.SGT:
                            return boolean(typ, False)
    if same(l1, r1):
        allowed = False
        if name in (I_UDiv, I_LShr):
            allowed = not is_signed(predicate) and bool(both & FLAG_EXACT)
        elif name is I_SDiv:
            allowed = is_equality(predicate) and bool(both & FLAG_EXACT)
        elif name is I_AShr:
            allowed = bool(both & FLAG_EXACT)
        elif name is I_Shl:
            allowed = bool(both & (FLAG_NUW | FLAG_NSW)) and (
                both & FLAG_NSW or not is_signed(predicate)
            )
        if allowed:
            return compare(ctx, predicate, l0, r0, typ, recurse)
    return None


# Min/max, intrinsics and monotonic values

_MIN_MAX = {
    "llvm.smax": (Predicate.SGE, False),
    "llvm.smin": (Predicate.SLE, True),
    "llvm.umax": (Predicate.UGE, False),
    "llvm.umin": (Predicate.ULE, True),
}


def _min_max_operands(
    term: Term, names: tuple[str, ...]
) -> tuple[str, Value, Value] | None:
    found = intrinsic(term)
    if found is None or found[0] not in names:
        return None
    return found[0], found[1][0], found[1][1]


def _equivalent_condition(
    term: Term, predicate: Predicate, a: Term, b: Term
) -> Simplified | None:
    """LLVM's extractEquivalentCondition: the condition of a select spelling
    of min/max, if it is `icmp predicate a, b` (or swapped)."""
    select = producer(term, I_Select)
    if select is None:
        return None
    found = comparison(select.operands[0].value)
    if found is None:
        return None
    found_predicate, x, y = found
    if found_predicate is predicate and same(x, a) and same(y, b):
        return select.operands[0].value
    if found_predicate is swapped(predicate) and same(x, b) and same(y, a):
        return select.operands[0].value
    return None


def _with_min_max(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.minmax and icmp.minmax-common: LLVM's simplifyICmpWithMinMax."""
    for group in (("llvm.smax", "llvm.smin"), ("llvm.umax", "llvm.umin")):
        maximum, minimum = group
        greater_equal = _MIN_MAX[maximum][0]
        less_equal = _MIN_MAX[minimum][0]
        relation = None
        a = b = None
        equal = None
        for this, other, on_left in ((left, right, True), (right, left, False)):
            found = _min_max_operands(this, group)
            if found is None:
                continue
            name, x, y = found
            if not (same(x, other) or same(y, other)):
                continue
            a, b = (x, y) if same(x, other) else (y, x)
            if name == maximum:
                equal = greater_equal
                relation = predicate if on_left else swapped(predicate)
            else:
                equal = less_equal
                relation = swapped(predicate) if on_left else predicate
            break
        if relation is None or equal is None or a is None or b is None:
            continue
        # Analysed as `max(A, B) relation A`, in the ordering of the group.
        strict_greater = Predicate.SGT if maximum == "llvm.smax" else Predicate.UGT
        less = Predicate.SLE if maximum == "llvm.smax" else Predicate.ULE
        greater = Predicate.SGE if maximum == "llvm.smax" else Predicate.UGE
        smaller = Predicate.SLT if maximum == "llvm.smax" else Predicate.ULT
        if relation in (Predicate.EQ, less):
            for side in (left, right):
                result = _equivalent_condition(side, equal, a, b)
                if result is not None:
                    return result
            if ctx.recurse:
                result = compare(ctx, equal, a, b, typ, ctx.recurse - 1)
                if result is not None:
                    return result
        elif relation in (Predicate.NE, strict_greater):
            unequal = inverse(equal)
            for side in (left, right):
                result = _equivalent_condition(side, unequal, a, b)
                if result is not None:
                    return result
            if ctx.recurse:
                result = compare(ctx, unequal, a, b, typ, ctx.recurse - 1)
                if result is not None:
                    return result
        elif relation is greater:
            return boolean(typ, True)
        elif relation is smaller:
            return boolean(typ, False)
    # icmp.minmax-common: max(A, B) against min(A, C)
    for this, other, relation in (
        (left, right, predicate),
        (right, left, swapped(predicate)),
    ):
        for maximum, minimum, at_least, below in (
            ("llvm.smax", "llvm.smin", Predicate.SGE, Predicate.SLT),
            ("llvm.umax", "llvm.umin", Predicate.UGE, Predicate.ULT),
        ):
            high = _min_max_operands(this, (maximum,))
            low = _min_max_operands(other, (minimum,))
            if high is None or low is None:
                continue
            if any(same(x, y) for x in high[1:] for y in low[1:]):
                if relation is at_least:
                    return boolean(typ, True)
                if relation is below:
                    return boolean(typ, False)
    return None


def _intrinsic_on_left(
    predicate: Predicate, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """icmp.saturation: LLVM's simplifyICmpWithIntrinsicOnLHS."""
    found = intrinsic(left)
    if found is None or len(found[1]) < 2:
        return None
    name, (x, y, *_rest), _callee = found
    if name == "llvm.uadd.sat":
        addition = binary_operands(right, I_Add)
        if addition is not None and (
            (same(addition[0], x) and same(addition[1], y))
            or (same(addition[0], y) and same(addition[1], x))
        ):
            if predicate is Predicate.UGE:
                return boolean(typ, True)
            if predicate is Predicate.ULT:
                return boolean(typ, False)
    elif name == "llvm.usub.sat":
        difference = binary_operands(right, I_Sub)
        if difference is not None and same(difference[0], x) and same(difference[1], y):
            if predicate is Predicate.ULE:
                return boolean(typ, True)
            if predicate is Predicate.UGT:
                return boolean(typ, False)
    return None


def _monotonic_values(ctx: SimplifyContext, term: Term, greater: bool) -> list[Term]:
    """LLVM's getUnsignedMonotonicValues, one level deep."""
    result = [term]
    if isinstance(term, Constant):
        return result
    if greater:
        disjunction = binary_operands(term, I_Or)
        if disjunction is not None:
            result.extend(disjunction)
        found = intrinsic(term)
        if found is not None and found[0] == "llvm.uadd.sat":
            result.extend(found[1][:2])
        multiplication = producer(term, I_Mul)
        if multiplication is not None and property_flags(multiplication) & FLAG_NUW:
            x, y = (o.value for o in multiplication.operands)
            if is_known_nonzero(ctx, x):
                result.append(y)
            if is_known_nonzero(ctx, y):
                result.append(x)
    else:
        conjunction = binary_operands(term, I_And)
        if conjunction is not None:
            result.extend(conjunction)
        for name in (I_URem, I_UDiv, I_LShr):
            operation = producer(term, name)
            if operation is not None:
                result.append(operation.operands[0].value)
        found = intrinsic(term)
        if found is not None and found[0] == "llvm.usub.sat":
            result.append(found[1][0])
    return result


def _monotonic(
    ctx: SimplifyContext, predicate: Predicate, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """icmp.monotonic: LLVM's simplifyICmpUsingMonotonicValues."""
    if predicate not in (Predicate.UGE, Predicate.ULT):
        return None
    greater = _monotonic_values(ctx, left, greater=True)
    lower = _monotonic_values(ctx, right, greater=False)
    if any(same(g, value) for g in greater for value in lower):
        return boolean(typ, predicate is Predicate.UGE)
    return None


# Pointers


def _storage_kind(ctx: SimplifyContext, term: Term) -> str | None:
    if is_byval(ctx, term):
        return "byval"
    if is_alloca(term) is not None:
        return "alloca"
    if isinstance(global_value(term), GlobalVariable):
        return "global"
    if is_dereferenceable_argument(ctx, term):
        return "dereferenceable"
    return None


def _non_overlapping(ctx: SimplifyContext, first: Term, second: Term) -> bool:
    """LLVM's haveNonOverlappingStorage."""
    left, right = _storage_kind(ctx, first), _storage_kind(ctx, second)
    if left == "byval":
        return right in ("alloca", "global", "byval", "dereferenceable")
    if right == "byval":
        return left in ("alloca", "global", "byval", "dereferenceable")
    if left == "dereferenceable":
        return right == "alloca"
    if right == "dereferenceable":
        return left == "alloca"
    return left == "alloca" and right in ("alloca", "global")


def _captured(allocation: Term) -> bool:
    """The custom capture walk of computePointerICmp: any use but a
    comparison against a value loaded from a global captures."""
    if isinstance(allocation, Constant):
        return True
    uses = allocation.uses
    if len(uses) > 20:
        return True
    for use in uses:
        if not isinstance(use, OpOperand):
            return True
        user = use.owner
        if user.name is not I_ICmp:
            return True
        other = user.operands[1 - use.number].value
        load = producer(other, I_Load)
        if load is None or global_value(load.operands[0].value) is None:
            return True
    return False


def _pointer_compare(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """icmp.pointer-offset, icmp.pointer-disjoint, icmp.pointer-noalias
    and icmp.pointer-nonescaping: LLVM's computePointerICmp."""
    if (
        is_signed(predicate)
        or isinstance(left, Constant)
        or isinstance(right, Constant)
    ):
        return None
    if as_constant(left) is not None and as_constant(right) is not None:
        return None
    pointer = term_type(left)
    element = None if pointer is None else scalar(pointer)
    if not isinstance(element, PointerType) or isinstance(pointer, VectorType):
        return None
    signed_predicate = signed(predicate)
    inbounds_only = not is_equality(predicate)
    left_base, left_offset = strip_offsets(ctx, left, inbounds_only=inbounds_only)
    right_base, right_offset = strip_offsets(ctx, right, inbounds_only=inbounds_only)
    index_bits = ctx.layout.index_size_bits(element.address_space_id)
    if left_base is right_base:
        return boolean(
            typ, compare_values(signed_predicate, left_offset, right_offset, index_bits)
        )
    if not is_equality(predicate):
        return None
    unequal = boolean(typ, predicate is Predicate.NE)
    if _non_overlapping(ctx, left_base, right_base):
        left_size, right_size = (
            object_size(ctx, left_base),
            object_size(ctx, right_base),
        )
        if left_size and right_size:
            distance = signed_low_bits(
                (left_offset - right_offset) & ((1 << index_bits) - 1), index_bits
            )
            if (distance >= 0 and distance < left_size) or (
                distance < 0 and -distance < right_size
            ):
                return unequal
    left_objects = underlying_objects(left_base)
    right_objects = underlying_objects(right_base)
    if (
        all(is_noalias_call(o) for o in left_objects)
        and all(is_alloc_disjoint(ctx, o) for o in right_objects)
    ) or (
        all(is_noalias_call(o) for o in right_objects)
        and all(is_alloc_disjoint(ctx, o) for o in left_objects)
    ):
        return unequal
    allocation = None
    if is_alloc_like_call(left_base) and is_known_nonzero(ctx, right_base):
        allocation = left_base
    elif is_alloc_like_call(right_base) and is_known_nonzero(ctx, left_base):
        allocation = right_base
    if allocation is not None and not _captured(allocation):
        return unequal
    return None


# Threading


def _select_case(
    ctx: SimplifyContext,
    predicate: Predicate,
    value: Term,
    other: Term,
    condition: Term,
    typ: LLVMType,
    recurse: int,
    outcome: bool,
    name: OperationName,
) -> Simplified | None:
    """LLVM's simplifyCmpSelCase."""
    result = compare(ctx, predicate, value, other, typ, recurse, name)
    if result is not None and same(result, condition):
        return boolean(typ, outcome)
    if result is None:
        found = comparison(condition, name)
        if found is not None:
            found_predicate, x, y = found
            exchanged = (fp_swapped if name is I_FCmp else swapped)(predicate)
            if (found_predicate is predicate and same(x, value) and same(y, other)) or (
                found_predicate is exchanged and same(x, other) and same(y, value)
            ):
                return boolean(typ, outcome)
    return result


def thread_over_select(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
    name: OperationName = I_ICmp,
) -> Simplified | None:
    """icmp.select and fcmp.select: LLVM's threadCmpOverSelect for the
    comparison `name`."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    if producer(left, I_Select) is None:
        left, right = right, left
        predicate = (fp_swapped if name is I_FCmp else swapped)(predicate)
    select = producer(left, I_Select)
    if select is None:
        return None
    condition, true_value, false_value = (o.value for o in select.operands)
    true_result = _select_case(
        ctx, predicate, true_value, right, condition, typ, recurse, True, name
    )
    if true_result is None:
        return None
    false_result = _select_case(
        ctx, predicate, false_value, right, condition, typ, recurse, False, name
    )
    if false_result is None:
        return None
    if same(true_result, false_result):
        return true_result
    condition_type, right_type = term_type(condition), term_type(right)
    if isinstance(condition_type, VectorType) != isinstance(right_type, VectorType):
        return None
    if is_zero(false_result) and implies_poison(true_result, condition):
        result = query(ctx, I_And, (condition, true_result), typ, recurse)
        if result is not None:
            return result
    if splat(true_result) == 1 and implies_poison(false_result, condition):
        result = query(ctx, I_Or, (condition, false_result), typ, recurse)
        if result is not None:
            return result
    if splat(false_result) == 1 and is_zero(true_result):
        result = query(ctx, I_Xor, (condition, all_ones(typ)), typ, recurse)
        if result is not None:
            return result
    return None


def thread_over_phi(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
    name: OperationName = I_ICmp,
) -> Simplified | None:
    """icmp.phi and fcmp.phi: LLVM's threadCmpOverPHI for the comparison
    `name`."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    if phi_block(left) is None:
        left, right = right, left
        predicate = (fp_swapped if name is I_FCmp else swapped)(predicate)
    if phi_block(left) is None:
        return None
    assert isinstance(left, Value)
    if not dominates_phi(ctx, right, left):
        return None
    common: Simplified | None = None
    for source, value in incoming(left):
        if value is left:
            continue
        result = query(
            ctx,
            name,
            (value, right),
            typ,
            recurse,
            QueryProperties(predicate=predicate),
            block=source,
        )
        if result is None or (common is not None and not same(result, common)):
            return None
        common = result
    return common


def simplify_icmp(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """icmp.md in the order of LLVM's simplifyICmpInst."""
    predicate = property_predicate(properties)
    if predicate is None or predicate not in INTEGER:
        return None
    left, right = operands[0], operands[1]
    left_constant, right_constant = as_constant(left), as_constant(right)
    if left_constant is not None:
        if right_constant is not None:
            return fold_comparison(ctx, predicate, left_constant, right_constant, typ)
        left, right = right, left
        predicate = swapped(predicate)
    # icmp.basic
    if is_poison(right):
        return PoisonValue(type=typ)
    if undef(ctx, right) and is_equality(predicate):
        return UndefValue(type=typ)
    if same(left, right) or undef(ctx, right):
        return boolean(typ, true_when_equal(predicate))
    for rule in (_of_bools, _with_zero, _with_constant):
        result = rule(ctx, predicate, left, right, typ)
        if result is not None:
            return result
    # icmp.annotated-ranges
    right_range = annotated_range(ctx, right)
    left_range = annotated_range(ctx, left) if right_range is not None else None
    if right_range is not None and left_range is not None:
        if left_range.icmp(predicate, right_range):
            return boolean(typ, True)
        if left_range.icmp(inverse(predicate), right_range):
            return boolean(typ, False)
    result = _with_cast(ctx, predicate, left, right, typ)
    if result is not None:
        return result
    # icmp.known-unequal
    if (
        is_equality(predicate)
        and not is_zero(right)
        and is_known_non_equal(ctx, left, right)
    ):
        return boolean(typ, predicate is Predicate.NE)
    for rule in (_with_binop, _with_min_max):
        result = rule(ctx, predicate, left, right, typ)
        if result is not None:
            return result
    # icmp.assume
    implied = implied_by_assumption(ctx, predicate, left, right)
    if implied is not None:
        return boolean(typ, implied)
    result = _intrinsic_on_left(predicate, left, right, typ) or _intrinsic_on_left(
        swapped(predicate), right, left, typ
    )
    if result is not None:
        return result
    result = _monotonic(ctx, predicate, left, right, typ) or _monotonic(
        ctx, swapped(predicate), right, left, typ
    )
    if result is not None:
        return result
    # icmp.dominating-condition
    implied = implied_by_dominating_condition(ctx, predicate, left, right)
    if implied is not None:
        return boolean(typ, implied)
    if _is_pointer(left):
        result = _pointer_compare(ctx, predicate, left, right, typ)
        if result is not None:
            return result
    left_cast, right_cast = producer(left, I_PtrToInt), producer(right, I_PtrToInt)
    if left_cast is not None and right_cast is not None:
        pointer = left_cast.operands[0].value
        other = right_cast.operands[0].value
        pointer_type = term_type(pointer)
        if (
            isinstance(pointer_type, PointerType)
            and term_type(other) == pointer_type
            and ctx.layout.pointer_size_bits(pointer_type.address_space_id)
            == _bits(left)
        ):
            result = _pointer_compare(ctx, predicate, pointer, other, typ)
            if result is not None:
                return result
    if producer(left, I_Select) is not None or producer(right, I_Select) is not None:
        result = thread_over_select(ctx, predicate, left, right, typ)
        if result is not None:
            return result
    if phi_block(left) is not None or phi_block(right) is not None:
        return thread_over_phi(ctx, predicate, left, right, typ)
    return None
