"""bitops.md: the rules of `and`, `or` and `xor`.

`simplify_and()`, `simplify_or()` and `simplify_xor()` follow LLVM 23's
simplifyAndInst, simplifyOrInst and simplifyXorInst in order. The rules of
pairs of comparisons are LLVM's simplifyAndOrOfCmps
(`_and_or_of_comparisons()`); those of floating-point comparisons
(`bitops.fcmp.*`) are not implemented yet.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import OperationName
from isel import generic_ops as ops
from isel.generic_analysis.demanded_bits import signed_low_bits
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ops import (
    I_Add,
    I_And,
    I_BitCast,
    I_ExtractValue,
    I_LShr,
    I_Or,
    I_Select,
    I_SExt,
    I_Shl,
    I_Sub,
    I_Trunc,
    I_Xor,
    I_ZExt,
)
from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType

from .binary import (
    expand_commutative,
    fold_or_commute,
    simplify_associative,
    simplify_with_replaced,
    thread_over_phi,
    thread_over_select,
)
from .casts import fold_cast
from .conditions import comparison, dominating_equal, implied_value
from .constant_range import exact_icmp_region
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    binary_operands,
    intrinsic,
    is_all_ones,
    is_poison,
    is_zero,
    not_operand,
    phi_block,
    producer,
    property_flags,
    same,
    scalar,
    splat,
    term_type,
    undef,
    zero,
)
from .fcmp import and_or_of_fcmps
from .icmp import boolean
from .predicates import is_unsigned, swapped
from .value_tracking import is_known_nonzero, is_known_power_of_two


def _pairs(term: Term, name: OperationName) -> list[tuple[Term, Term]]:
    """The operands of a commutative `name` operation, in both orders."""
    operands = binary_operands(term, name)
    if operands is None:
        return []
    first, second = operands
    return [(first, second), (second, first)]


def _either_order(term: Term, name: OperationName, a: Term, b: Term) -> bool:
    """Whether `term` is `a name b` or `b name a`."""
    return any(same(x, a) and same(y, b) for x, y in _pairs(term, name))


def _is_not_of(term: Term, other: Term) -> bool:
    inner = not_operand(term)
    return inner is not None and same(inner, other)


def _boolean(typ: LLVMType) -> bool:
    element = scalar(typ)
    return isinstance(element, IntegerType) and element.bits == 1


def _logic_of_add_sub(
    left: Term, right: Term, name: OperationName, typ: LLVMType
) -> Simplified | None:
    """bitops.addsub-complement: `(X + C) op (~C - X)` is 0 for `and` and
    all ones otherwise (LLVM's simplifyLogicOfAddSub)."""
    for first, second in ((left, right), (right, left)):
        addition = binary_operands(first, I_Add)
        difference = binary_operands(second, I_Sub)
        if addition is None or difference is None:
            continue
        x, c1 = addition
        c2, y = difference
        constant1, constant2 = as_constant(c1), as_constant(c2)
        if constant1 is None or constant2 is None or not same(x, y):
            continue
        element = scalar(typ)
        value1, value2 = splat(constant1), splat(constant2)
        if (
            isinstance(element, IntegerType)
            and value1 is not None
            and value2 is not None
            and value1 ^ value2 == (1 << element.bits) - 1
        ):
            return zero(typ) if name is I_And else all_ones(typ)
    return None


def _complementary_xors(left: Term, right: Term, typ: LLVMType) -> bool:
    """`(A ^ C) op (A ^ ~C)` with a scalar or splat constant C."""
    first, second = binary_operands(left, I_Xor), binary_operands(right, I_Xor)
    if first is None or second is None or not same(first[0], second[0]):
        return False
    element = scalar(typ)
    c1, c2 = splat(first[1]), splat(second[1])
    return (
        isinstance(element, IntegerType)
        and c1 is not None
        and c2 is not None
        and c1 ^ c2 == (1 << element.bits) - 1
    )


def _comparison_like(term: Term) -> tuple[Predicate, Term, Term] | None:
    """An `icmp`, or `trunc nuw A to i1`, which is `A != 0`."""
    found = comparison(term)
    if found is not None:
        return found
    truncation = producer(term, I_Trunc)
    if truncation is not None and property_flags(truncation) & FLAG_NUW:
        typ = term_type(term)
        element = None if typ is None else scalar(typ)
        source = truncation.operands[0].value
        source_type = term_type(source)
        if isinstance(element, IntegerType) and element.bits == 1 and source_type:
            return Predicate.NE, source, zero(source_type)
    return None


def _with_equality(
    ctx: SimplifyContext,
    name: OperationName,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """bitops.equality-substitution: LLVM's simplifyAndOrWithICmpEq. Where
    `left` compares A and B for equality, `right` is evaluated with one
    substituted for the other, without undef refinement."""
    found = _comparison_like(left)
    if found is None or found[0] not in (Predicate.EQ, Predicate.NE):
        return None
    predicate, a, b = found
    absorber = zero(typ) if name is I_And else all_ones(typ)
    identity = all_ones(typ) if name is I_And else zero(typ)
    saved = ctx.use_undef
    ctx.use_undef = False
    try:
        for old, new in ((a, b), (b, a)):
            result = simplify_with_replaced(ctx, right, ((old, new),), ctx.recurse)
            if result is None:
                continue
            if predicate is (Predicate.EQ if name is I_And else Predicate.NE):
                if same(result, absorber):
                    return absorber
                if same(result, identity):
                    return left
                return None
            return right if same(result, absorber) else None
    finally:
        ctx.use_undef = saved
    return None


def _overflow_check(left: Term, right: Term, conjunction: bool) -> bool:
    """bitops.mul-overflow: `(X != 0) & overflow(X * Y)` is the overflow
    and `(X == 0) | ~overflow(X * Y)` its negation, as a zero factor cannot
    overflow (LLVM's isCheckForZeroAndMulWithOverflow)."""
    found = comparison(left)
    if found is None or not is_zero(found[2]):
        return False
    predicate, x, _zero = found
    if predicate is not (Predicate.NE if conjunction else Predicate.EQ):
        return False
    flag = right
    if not conjunction:
        negated = not_operand(right)
        if negated is None:
            return False
        flag = negated
    extract = producer(flag, I_ExtractValue)
    if extract is None or extract.props(ops.IndicesProperties).indices != (1,):
        return False
    found_call = intrinsic(extract.operands[0].value)
    if found_call is None or found_call[0] not in (
        "llvm.umul.with.overflow",
        "llvm.smul.with.overflow",
    ):
        return False
    return any(same(argument, x) for argument in found_call[1][:2])


def _unsigned_range_check(
    ctx: SimplifyContext, zero_compare: Term, unsigned_compare: Term, conjunction: bool
) -> Simplified | None:
    """bitops.cmp.sub-zero, sub-range and zero-range: LLVM's
    simplifyUnsignedRangeCheck."""
    found = comparison(zero_compare)
    other = comparison(unsigned_compare)
    if found is None or other is None or not is_zero(found[2]):
        return None
    equality, y, _zero = found
    if equality not in (Predicate.EQ, Predicate.NE):
        return None
    typ = term_type(unsigned_compare)
    if typ is None:
        return None
    predicate, p, q = other
    difference = binary_operands(y, I_Sub)
    if difference is not None:
        a, b = difference
        relation = None
        if same(p, a) and same(q, b):
            relation = predicate
        elif same(p, b) and same(q, a):
            relation = swapped(predicate)
        if relation is not None and is_unsigned(relation):
            inclusive = relation in (Predicate.UGE, Predicate.ULE)
            if inclusive and equality is Predicate.NE and not conjunction:
                return boolean(typ, True)
            if not inclusive and equality is Predicate.EQ and conjunction:
                return boolean(typ, False)
            if equality is Predicate.NE and not inclusive:
                return unsigned_compare if conjunction else zero_compare
            if equality is Predicate.EQ and inclusive:
                return zero_compare if conjunction else unsigned_compare
        relation = None
        if same(p, y) and same(q, a):
            relation = predicate
        elif same(p, a) and same(q, y):
            relation = swapped(predicate)
        if relation is not None and is_known_nonzero(ctx, b):
            if relation is Predicate.UGE and conjunction and equality is Predicate.NE:
                return unsigned_compare
            if (
                relation is Predicate.ULT
                and not conjunction
                and equality is Predicate.EQ
            ):
                return unsigned_compare
    if same(q, y) and is_unsigned(predicate):
        x, relation = p, predicate
    elif same(p, y) and is_unsigned(predicate):
        x, relation = q, swapped(predicate)
    else:
        return None
    if (
        relation is Predicate.UGT
        and equality is Predicate.EQ
        and is_known_nonzero(ctx, x)
    ):
        return zero_compare if conjunction else unsigned_compare
    if (
        relation is Predicate.ULE
        and equality is Predicate.NE
        and is_known_nonzero(ctx, x)
    ):
        return unsigned_compare if conjunction else zero_compare
    if relation is Predicate.ULT and equality is Predicate.NE:
        return unsigned_compare if conjunction else zero_compare
    if relation is Predicate.UGE and equality is Predicate.EQ:
        return zero_compare if conjunction else unsigned_compare
    if relation is Predicate.ULT and equality is Predicate.EQ and conjunction:
        return boolean(typ, False)
    if relation is Predicate.UGE and equality is Predicate.NE and not conjunction:
        return boolean(typ, True)
    return None


def _constant_regions(
    first: Term, second: Term, conjunction: bool
) -> Simplified | None:
    """bitops.cmp.constant-ranges: LLVM's
    simplifyAndOrOfICmpsWithConstants."""
    left, right = comparison(first), comparison(second)
    if left is None or right is None or not same(left[1], right[1]):
        return None
    c0, c1 = splat(left[2]), splat(right[2])
    typ = term_type(left[1])
    element = None if typ is None else scalar(typ)
    result_type = term_type(first)
    if (
        c0 is None
        or c1 is None
        or not isinstance(element, IntegerType)
        or result_type is None
    ):
        return None
    range0 = exact_icmp_region(left[0], element.bits, c0)
    range1 = exact_icmp_region(right[0], element.bits, c1)
    if conjunction and range0.intersect(range1).is_empty:
        return boolean(result_type, False)
    if not conjunction and range0.union(range1).is_full:
        return boolean(result_type, True)
    if range0.contains(range1):
        return second if conjunction else first
    if range1.contains(range0):
        return first if conjunction else second
    return None


def _ctpop_check(first: Term, second: Term, conjunction: bool) -> Simplified | None:
    """bitops.cmp.ctpop: LLVM's simplifyAndOrOfICmpsWithCtpop."""
    left, right = comparison(first), comparison(second)
    if left is None or right is None:
        return None
    found = intrinsic(left[1])
    constant = splat(left[2])
    if (
        found is None
        or found[0] != "llvm.ctpop"
        or not constant
        or not same(right[1], found[1][0])
        or not is_zero(right[2])
    ):
        return None
    if not conjunction and left[0] is Predicate.EQ and right[0] is Predicate.NE:
        return second
    if conjunction and left[0] is Predicate.NE and right[0] is Predicate.EQ:
        return second
    return None


def _add_bound(first: Term, second: Term, conjunction: bool) -> Simplified | None:
    """bitops.cmp.add-bound: LLVM's simplifyAndOfICmpsWithAdd and
    simplifyOrOfICmpsWithAdd."""
    left, right = comparison(first), comparison(second)
    result_type = term_type(first)
    if left is None or right is None or isinstance(result_type, VectorType):
        return None
    addition = producer(left[1], I_Add)
    if addition is None or result_type is None:
        return None
    v, c0_term = addition.operands[0].value, addition.operands[1].value
    c0, c1 = splat(c0_term), splat(left[2])
    bits = _integer_bits(left[1])
    if (
        c0 is None
        or c1 is None
        or bits is None
        or not same(right[1], v)
        or not same(right[2], c0_term)
    ):
        return None
    flags = property_flags(addition)
    nsw, nuw = bool(flags & FLAG_NSW), bool(flags & FLAG_NUW)
    delta = (c1 - c0) & ((1 << bits) - 1)
    positive = signed_low_bits(c0, bits) > 0
    p0, p1 = left[0], right[0]
    if conjunction:
        if positive:
            if (
                delta == 2
                and p1 is Predicate.SGT
                and (p0 is Predicate.ULT or (p0 is Predicate.SLT and nsw))
            ):
                return boolean(result_type, False)
            if (
                delta == 1
                and p1 is Predicate.SGT
                and (p0 is Predicate.ULE or (p0 is Predicate.SLE and nsw))
            ):
                return boolean(result_type, False)
        if (
            c0
            and nuw
            and p1 is Predicate.UGT
            and (
                (delta == 2 and p0 is Predicate.ULT)
                or (delta == 1 and p0 is Predicate.ULE)
            )
        ):
            return boolean(result_type, False)
        return None
    if positive:
        if (
            delta == 2
            and p1 is Predicate.SLE
            and (p0 is Predicate.UGE or (p0 is Predicate.SGE and nsw))
        ):
            return boolean(result_type, True)
        if (
            delta == 1
            and p1 is Predicate.SLE
            and (p0 is Predicate.UGT or (p0 is Predicate.SGT and nsw))
        ):
            return boolean(result_type, True)
    if (
        c0
        and nuw
        and p1 is Predicate.ULE
        and (
            (delta == 2 and p0 is Predicate.UGE) or (delta == 1 and p0 is Predicate.UGT)
        )
    ):
        return boolean(result_type, True)
    return None


def _integer_bits(term: Term) -> int | None:
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


_CASTS = (I_Trunc, I_ZExt, I_SExt, I_BitCast)


def _and_or_of_comparisons(
    ctx: SimplifyContext, left: Term, right: Term, conjunction: bool
) -> Simplified | None:
    """LLVM's simplifyAndOrOfCmps; through equal casts of the operands
    only a constant result goes (bitops.cmp.cast-constant)."""
    cast = None
    outer_type = term_type(left)
    for name in _CASTS:
        first, second = producer(left, name), producer(right, name)
        if (
            first is not None
            and second is not None
            and term_type(first.operands[0].value)
            == term_type(second.operands[0].value)
        ):
            cast = name
            left, right = first.operands[0].value, second.operands[0].value
            break
    result = and_or_of_fcmps(left, right, conjunction)
    if result is None and (comparison(left) is None or comparison(right) is None):
        return None
    for first, second in ((left, right), (right, left)):
        if result is None:
            result = _unsigned_range_check(ctx, first, second, conjunction)
    if result is None:
        result = _constant_regions(left, right, conjunction)
    for first, second in ((left, right), (right, left)):
        if result is None:
            result = _ctpop_check(first, second, conjunction)
    for first, second in ((left, right), (right, left)):
        if result is None:
            result = _add_bound(first, second, conjunction)
    if result is None or cast is None:
        return result
    constant = as_constant(result)
    if constant is None or outer_type is None:
        return None
    return fold_cast(cast, constant, outer_type)


def _and_commutative(
    ctx: SimplifyContext, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """LLVM's simplifyAndCommutative: bitops.and.logic, the overflow check,
    the power-of-two rows of bitops.and.power2 and equality substitution."""
    # ~A & A
    if _is_not_of(left, right):
        return zero(typ)
    # (A | ?) & A
    if any(same(a, right) for a, _ in _pairs(left, I_Or)):
        return right
    # (X | ~Y) & (X | Y)
    for x, maybe_not in _pairs(left, I_Or):
        y = not_operand(maybe_not)
        if y is not None and _either_order(right, I_Or, x, y):
            return x
    if _overflow_check(left, right, conjunction=True):
        return right
    # -A & A, (A - 1) & A for a power of two or zero A
    negated = producer(left, I_Sub)
    if (
        negated is not None
        and is_zero(negated.operands[0].value)
        and same(negated.operands[1].value, right)
        and is_known_power_of_two(ctx, right, or_zero=True)
    ):
        return right
    decrement = binary_operands(left, I_Add)
    if (
        decrement is not None
        and same(decrement[0], right)
        and is_all_ones(decrement[1])
        and is_known_power_of_two(ctx, right, or_zero=True)
    ):
        return zero(typ)
    # (x << N) & ((x << M) - 1) with N >= M
    shift = producer(left, I_Shl)
    decrement = binary_operands(right, I_Add)
    if shift is not None and decrement is not None and is_all_ones(decrement[1]):
        other = producer(decrement[0], I_Shl)
        x = shift.operands[0].value
        n, m = splat(shift.operands[1].value), None
        if other is not None and same(other.operands[0].value, x):
            m = splat(other.operands[1].value)
        if (
            n is not None
            and m is not None
            and n >= m
            and is_known_power_of_two(ctx, x, or_zero=True)
        ):
            return zero(typ)
    return _with_equality(ctx, I_And, left, right, typ)


def _shift_mask(left: Term, right: Term) -> Simplified | None:
    """bitops.and.shift-mask: a mask that keeps every bit a shift may
    leave."""
    mask = splat(right)
    bits = _integer_bits(right)
    if mask is None or bits is None:
        return None
    full = (1 << bits) - 1
    for name in (I_Shl, I_LShr):
        shift = producer(left, name)
        amount = None if shift is None else splat(shift.operands[1].value)
        if amount is None or amount >= bits:
            continue
        inverted = ~mask & full
        if name is I_Shl and inverted >> amount == 0:
            return left
        if name is I_LShr and (inverted << amount) & full == 0:
            return left
    return None


def _bounded_power(
    ctx: SimplifyContext, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """The last row of bitops.and.power2: `(P - 1) & 2^K` is 0 for a power
    of two P that cannot exceed 2^K."""
    power = splat(right)
    decrement = binary_operands(left, I_Add)
    if (
        power is None
        or not power
        or power & (power - 1)
        or decrement is None
        or not is_all_ones(decrement[1])
        or not is_known_power_of_two(ctx, decrement[0], or_zero=False)
    ):
        return None
    known = known_bits(decrement[0])
    if known is not None and power.bit_length() >= known.maximum.bit_length():
        return zero(typ)
    return None


def _extract_field(left: Term, right: Term) -> Simplified | None:
    """bitops.and.extract-field: `((X << A) | Y) & Mask` is Y or X << A if
    the mask takes all bits of one and none of the other."""
    mask = splat(right)
    bits = _integer_bits(right)
    if mask is None or bits is None:
        return None
    for shifted, y in _pairs(left, I_Or):
        shift = producer(shifted, I_Shl)
        if shift is None or not property_flags(shift) & FLAG_NUW:
            continue
        amount = splat(shift.operands[1].value)
        if amount is None:
            continue
        count = min(amount, bits)
        y_known = known_bits(y)
        x_known = known_bits(shift.operands[0].value)
        if y_known is None or x_known is None:
            continue
        y_width = y_known.count_max_active_bits()
        if y_width > count:
            continue
        x_width = x_known.count_max_active_bits()
        full = (1 << bits) - 1
        y_bits = (1 << y_width) - 1
        x_bits = (((1 << x_width) - 1) << count) & full
        if y_bits & ~mask == 0 and not x_bits & mask:
            return y
        if x_bits & ~mask == 0 and not y_bits & mask:
            return shifted
    return None


def _implication(
    ctx: SimplifyContext, left: Term, right: Term, typ: LLVMType, conjunction: bool
) -> Simplified | None:
    """bitops.boolean-implication."""
    if not _boolean(typ):
        return None
    for premise, conclusion in ((left, right), (right, left)):
        implied = implied_value(ctx, premise, conclusion, premise_true=conjunction)
        if implied is None:
            continue
        if conjunction:
            return premise if implied else boolean(typ, False)
        return premise if not implied else boolean(typ, True)
    return None


def simplify_and(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """bitops.md for AND, in the order of LLVM's simplifyAndInst."""
    folded, left, right = fold_or_commute(I_And, operands, typ)
    if folded is not None:
        return folded
    # bitops.basic
    if is_poison(right):
        return right
    if undef(ctx, right):
        return zero(typ)
    if same(left, right):
        return left
    if is_zero(right):
        return zero(typ)
    if is_all_ones(right):
        return left
    result = _and_commutative(ctx, left, right, typ) or _and_commutative(
        ctx, right, left, typ
    )
    if result is not None:
        return result
    result = (
        _logic_of_add_sub(left, right, I_And, typ)
        or _shift_mask(left, right)
        or _bounded_power(ctx, left, right, typ)
        or _and_or_of_comparisons(ctx, left, right, conjunction=True)
        or simplify_associative(ctx, I_And, left, right, typ)
    )
    if result is not None:
        return result
    for inner in (I_Or, I_Xor):
        result = expand_commutative(ctx, I_And, left, right, inner, typ)
        if result is not None:
            return result
    if producer(left, I_Select) is not None or producer(right, I_Select) is not None:
        # bitops.select-absorb: A & (A && B)
        if _boolean(typ):
            for this, other in ((left, right), (right, left)):
                select = producer(other, I_Select)
                if (
                    select is not None
                    and same(select.operands[0].value, this)
                    and is_zero(select.operands[2].value)
                ):
                    return other
        result = thread_over_select(ctx, I_And, left, right, typ)
        if result is not None:
            return result
    if phi_block(left) is not None or phi_block(right) is not None:
        result = thread_over_phi(ctx, I_And, left, right, typ)
        if result is not None:
            return result
    result = _extract_field(left, right)
    if result is not None:
        return result
    # bitops.and.logic: ((X | Y) ^ X) & ((X | Y) ^ Y)
    for x, disjunction in _pairs(left, I_Xor):
        for first, y in _pairs(disjunction, I_Or):
            if same(first, x) and _either_order(right, I_Xor, disjunction, y):
                return zero(typ)
    # (A ^ C) & (A ^ ~C)
    if _complementary_xors(left, right, typ):
        return zero(typ)
    result = _implication(ctx, left, right, typ, conjunction=True)
    if result is not None:
        return result
    if dominating_equal(ctx, left, right):
        return right
    return None


def _or_logic(x: Term, y: Term, typ: LLVMType) -> Simplified | None:
    """bitops.or.logic and bitops.or.logical-complement: LLVM's
    simplifyOrLogic."""
    # X | ~X, X | ~(X & ?)
    inner = not_operand(y)
    if inner is not None and (
        same(inner, x) or any(same(a, x) for a, _ in _pairs(inner, I_And))
    ):
        return all_ones(typ)
    # X | (X & ?)
    if any(same(a, x) for a, _ in _pairs(y, I_And)):
        return x
    xor = binary_operands(x, I_Xor)
    # (A ^ B) | (A | B)
    if xor is not None and _either_order(y, I_Or, *xor):
        return y
    # ~(A ^ B) | (A | B)
    inverted = not_operand(x)
    inverted_xor = None if inverted is None else binary_operands(inverted, I_Xor)
    if inverted_xor is not None and _either_order(y, I_Or, *inverted_xor):
        return all_ones(typ)
    # (A & ~B) | (A ^ B)
    for a, maybe_not in _pairs(x, I_And):
        b = not_operand(maybe_not)
        if b is not None and _either_order(y, I_Xor, a, b):
            return y
    # (~A ^ B) | (A & B)
    for maybe_not, b in _pairs(x, I_Xor):
        a = not_operand(maybe_not)
        if a is not None and _either_order(y, I_And, a, b):
            return x
    # (~A | B) | (A ^ B)
    for maybe_not, b in _pairs(x, I_Or):
        a = not_operand(maybe_not)
        if a is not None and _either_order(y, I_Xor, a, b):
            return all_ones(typ)
    # (~A & B) | ~(A | B), also of logical and/or
    negated = not_operand(y)
    for name, other in ((I_And, I_Or), (I_Select, I_Select)):
        conjuncts = _logical_pairs(x, name, conjunction=True)
        for maybe_not, b in conjuncts:
            a = not_operand(maybe_not)
            if a is None or negated is None:
                continue
            disjuncts = _logical_pairs(negated, other, conjunction=False)
            if any(
                (same(p, a) and same(q, b)) or (same(p, b) and same(q, a))
                for p, q in disjuncts
            ):
                return maybe_not
    # ~(A ^ B) | (A & B)
    if inverted_xor is not None and _either_order(y, I_And, *inverted_xor):
        return x
    # ~(A & B) | (A ^ B)
    inverted_and = None if inverted is None else binary_operands(inverted, I_And)
    if inverted_and is not None and _either_order(y, I_Xor, *inverted_and):
        return x
    return None


def _logical_pairs(
    term: Term, name: OperationName, *, conjunction: bool
) -> list[tuple[Term, Term]]:
    """The operands of an `and`/`or`, or of the select spelling of a
    logical and (`select A, B, false`) or or (`select A, true, B`), in both
    orders."""
    if name is not I_Select:
        return _pairs(term, name)
    select = producer(term, I_Select)
    if select is None:
        return []
    condition, true_value, false_value = (operand.value for operand in select.operands)
    typ = term_type(term)
    if typ is None or term_type(condition) != typ or not _boolean(typ):
        return []
    if conjunction and is_zero(false_value):
        return [(condition, true_value), (true_value, condition)]
    if not conjunction and splat(true_value) == 1:
        return [(condition, false_value), (false_value, condition)]
    return []


def _masked_add(left: Term, right: Term) -> Simplified | None:
    """bitops.or.masked-add: `((V + N) & ~C) | (V & C)` is V + N for a low
    mask C if N has no bits in C."""
    first, second = binary_operands(left, I_And), binary_operands(right, I_And)
    if first is None or second is None:
        return None
    a, c1_term = first
    b, c2_term = second
    c1, c2 = splat(c1_term), splat(c2_term)
    typ = term_type(left)
    element = None if typ is None else scalar(typ)
    if c1 is None or c2 is None or not isinstance(element, IntegerType):
        return None
    mask = (1 << element.bits) - 1
    if c1 != ~c2 & mask:
        return None
    for addition, base, low in ((a, b, c2), (b, a, c1)):
        if low == 0 or low & (low + 1):
            continue
        for v, n in _pairs(addition, I_Add):
            if same(v, base):
                known = known_bits(n)
                if known is not None and known.maximum & low == 0:
                    return addition
    return None


def _rotated_ones(left: Term, right: Term, typ: LLVMType) -> Simplified | None:
    """bitops.or.rotate-ones: `(-1 << X) | (-1 >> (C - X))` with C at most
    the width is all ones."""
    bits = _integer_bits(left)
    if bits is None:
        return None
    for first, second in ((left, right), (right, left)):
        high, low = producer(first, I_Shl), producer(second, I_LShr)
        if (
            high is None
            or low is None
            or not is_all_ones(high.operands[0].value)
            or not is_all_ones(low.operands[0].value)
        ):
            continue
        x, y = high.operands[1].value, low.operands[1].value
        for amount, other in ((x, y), (y, x)):
            difference = binary_operands(amount, I_Sub)
            if difference is not None and same(difference[1], other):
                constant = splat(difference[0])
                if constant is not None and constant <= bits:
                    return all_ones(typ)
    return None


def _funnel_part(left: Term, right: Term) -> Simplified | None:
    """bitops.or.funnel-shift: `(fshl X, ?, S) | (X << S)` is the funnel
    shift, as is `(fshr ?, X, S) | (X >> S)`."""
    for funnel, shift in ((left, right), (right, left)):
        found = intrinsic(funnel)
        if found is None or len(found[1]) < 3:
            continue
        name, (a, b, amount, *_rest), _callee = found
        if name == "llvm.fshl":
            plain = producer(shift, I_Shl)
            value = a
        elif name == "llvm.fshr":
            plain = producer(shift, I_LShr)
            value = b
        else:
            continue
        if (
            plain is not None
            and same(plain.operands[0].value, value)
            and same(plain.operands[1].value, amount)
        ):
            return funnel
    return None


def simplify_or(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """bitops.md for OR, in the order of LLVM's simplifyOrInst."""
    folded, left, right = fold_or_commute(I_Or, operands, typ)
    if folded is not None:
        return folded
    # bitops.basic
    if is_poison(right):
        return right
    if undef(ctx, right) or is_all_ones(right):
        return all_ones(typ)
    if same(left, right) or is_zero(right):
        return left
    result = (
        _or_logic(left, right, typ)
        or _or_logic(right, left, typ)
        or _logic_of_add_sub(left, right, I_Or, typ)
        or _rotated_ones(left, right, typ)
        or _funnel_part(left, right)
        or _with_equality(ctx, I_Or, left, right, typ)
        or _with_equality(ctx, I_Or, right, left, typ)
        or _and_or_of_comparisons(ctx, left, right, conjunction=False)
    )
    if result is not None:
        return result
    if _overflow_check(left, right, conjunction=False):
        return right
    if _overflow_check(right, left, conjunction=False):
        return left
    result = simplify_associative(ctx, I_Or, left, right, typ)
    if result is not None:
        return result
    result = expand_commutative(ctx, I_Or, left, right, I_And, typ)
    if result is not None:
        return result
    if producer(left, I_Select) is not None or producer(right, I_Select) is not None:
        # bitops.select-absorb: A | (A || B)
        if _boolean(typ):
            for this, other in ((left, right), (right, left)):
                select = producer(other, I_Select)
                if (
                    select is not None
                    and same(select.operands[0].value, this)
                    and splat(select.operands[1].value) == 1
                ):
                    return other
        result = thread_over_select(ctx, I_Or, left, right, typ)
        if result is not None:
            return result
    result = _masked_add(left, right)
    if result is not None:
        return result
    if phi_block(left) is not None or phi_block(right) is not None:
        result = thread_over_phi(ctx, I_Or, left, right, typ)
        if result is not None:
            return result
    # (A ^ C) | (A ^ ~C)
    if _complementary_xors(left, right, typ):
        return all_ones(typ)
    result = _implication(ctx, left, right, typ, conjunction=False)
    if result is not None:
        return result
    if dominating_equal(ctx, left, right):
        return right
    return None


def _and_or_not(left: Term, right: Term) -> Simplified | None:
    """bitops.xor.logic: `(~X & Y) ^ (X | Y)` is X and `((N := ~X) | Y) ^
    (X & Y)` is N, with the inner operations commuted either way."""
    for maybe_not, y in _pairs(left, I_And):
        x = not_operand(maybe_not)
        if x is not None and _either_order(right, I_Or, x, y):
            return x
    for maybe_not, y in _pairs(left, I_Or):
        # The NOT is returned, so its all-ones operand must be complete.
        x = not_operand(maybe_not, complete=True)
        if x is not None and _either_order(right, I_And, x, y):
            return maybe_not
    return None


def simplify_xor(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """`bitops.constant`, `bitops.basic`, `bitops.xor.logic`,
    `bitops.addsub-complement`, `bitops.reassociate`,
    `bitops.dominating-equality` and `bitops.xor.masked-sub` for XOR."""
    folded, left, right = fold_or_commute(I_Xor, operands, typ)
    if folded is not None:
        return folded
    # bitops.basic: X ^ poison, X ^ undef, X ^ 0, X ^ X
    if is_poison(right) or undef(ctx, right):
        return right
    if is_zero(right):
        return left
    if same(left, right):
        return zero(typ)
    # bitops.xor.logic: X ^ ~X
    if _is_not_of(left, right) or _is_not_of(right, left):
        return all_ones(typ)
    result = _and_or_not(left, right) or _and_or_not(right, left)
    if result is not None:
        return result
    result = _logic_of_add_sub(left, right, I_Xor, typ)
    if result is not None:
        return result
    result = simplify_associative(ctx, I_Xor, left, right, typ)
    if result is not None:
        return result
    if dominating_equal(ctx, left, right):
        return zero(typ)
    # bitops.xor.masked-sub: (sub nuw C, X) ^ C for a low-bit mask C
    difference = producer(left, I_Sub)
    if (
        difference is not None
        and property_flags(difference) & FLAG_NUW
        and same(difference.operands[0].value, right)
    ):
        mask = splat(right)
        if mask is not None and mask != 0 and mask & (mask + 1) == 0:
            return difference.operands[1].value
    return None
