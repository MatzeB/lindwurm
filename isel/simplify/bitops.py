"""bitops.md: the rules of `and`, `or` and `xor`.

`simplify_and()`, `simplify_or()` and `simplify_xor()` follow LLVM 23's
simplifyAndInst, simplifyOrInst and simplifyXorInst in order. Not yet
implemented: the rules that reason about comparisons (`bitops.cmp.*`,
`bitops.fcmp.*`, equality substitution, implication), power-of-two masks,
shifted masks, field extraction, rotates and funnel shifts, and the
multiplication overflow check.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import OperationName
from isel.generic_ops import I_Add, I_And, I_Or, I_Select, I_Sub, I_Xor
from llvm_ir.instructions import FLAG_NUW
from llvm_ir.types import IntegerType
from llvm_ir.types import Type as LLVMType

from .binary import (
    expand_commutative,
    fold_or_commute,
    simplify_associative,
    thread_over_phi,
    thread_over_select,
)
from .conditions import dominating_equal
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    binary_operands,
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
from .known_bits import known_bits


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


def _and_commutative(left: Term, right: Term, typ: LLVMType) -> Simplified | None:
    """bitops.and.logic as far as LLVM's simplifyAndCommutative has it."""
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
    return None


def simplify_and(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """`bitops.constant`, `bitops.basic`, `bitops.and.logic`,
    `bitops.addsub-complement`, `bitops.reassociate`, `bitops.distribute`,
    `bitops.select-absorb`, `bitops.select-thread`, `bitops.phi-thread` and
    `bitops.dominating-equality` for AND."""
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
    result = _and_commutative(left, right, typ) or _and_commutative(right, left, typ)
    if result is not None:
        return result
    result = _logic_of_add_sub(left, right, I_And, typ)
    if result is not None:
        return result
    result = simplify_associative(ctx, I_And, left, right, typ)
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
    # bitops.and.logic: ((X | Y) ^ X) & ((X | Y) ^ Y)
    for x, disjunction in _pairs(left, I_Xor):
        for first, y in _pairs(disjunction, I_Or):
            if same(first, x) and _either_order(right, I_Xor, disjunction, y):
                return zero(typ)
    # (A ^ C) & (A ^ ~C)
    if _complementary_xors(left, right, typ):
        return zero(typ)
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


def simplify_or(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """`bitops.constant`, `bitops.basic`, `bitops.or.logic`,
    `bitops.or.logical-complement`, `bitops.addsub-complement`,
    `bitops.reassociate`, `bitops.distribute`, `bitops.select-absorb`,
    `bitops.select-thread`, `bitops.or.masked-add`, `bitops.phi-thread` and
    `bitops.dominating-equality` for OR."""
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
    result = _or_logic(left, right, typ) or _or_logic(right, left, typ)
    if result is not None:
        return result
    result = _logic_of_add_sub(left, right, I_Or, typ)
    if result is not None:
        return result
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
        and property_flags(difference.properties) & FLAG_NUW
        and same(difference.operands[0].value, right)
    ):
        mask = splat(right)
        if mask is not None and mask != 0 and mask & (mask + 1) == 0:
            return difference.operands[1].value
    return None
