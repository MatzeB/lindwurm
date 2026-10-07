"""bitops.md: the rules of `and`, `or` and `xor`.

So far XOR only, as far as add_sub.md's Boolean rule queries it:
`bitops.constant`, the XOR rows of `bitops.basic`, `bitops.xor.logic` and
`bitops.reassociate`, in the order of LLVM's simplifyXorInst.
"""

from __future__ import annotations

from collections.abc import Sequence

from isel.generic_ops import I_And, I_Or, I_Xor
from llvm_ir.types import Type as LLVMType

from .binary import fold_or_commute, simplify_associative
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    binary_operands,
    is_poison,
    is_undef,
    is_zero,
    not_operand,
    same,
    zero,
)


def _and_or_not(left: Term, right: Term) -> Simplified | None:
    """bitops.xor.logic: `(~X & Y) ^ (X | Y)` is X and `((N := ~X) | Y) ^
    (X & Y)` is N, with the inner operations commuted either way."""
    conjunction = binary_operands(left, I_And)
    if conjunction is not None:
        for maybe_not, y in (conjunction, conjunction[::-1]):
            x = not_operand(maybe_not)
            disjunction = binary_operands(right, I_Or)
            if x is not None and disjunction is not None:
                first, second = disjunction
                if (same(first, x) and same(second, y)) or (
                    same(first, y) and same(second, x)
                ):
                    return x
    disjunction = binary_operands(left, I_Or)
    if disjunction is not None:
        for maybe_not, y in (disjunction, disjunction[::-1]):
            # The NOT is returned, so its all-ones operand must be complete.
            x = not_operand(maybe_not, complete=True)
            conjunction = binary_operands(right, I_And)
            if x is not None and conjunction is not None:
                first, second = conjunction
                if (same(first, x) and same(second, y)) or (
                    same(first, y) and same(second, x)
                ):
                    return maybe_not
    return None


def simplify_xor(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """`bitops.constant`, `bitops.basic`, `bitops.xor.logic` and
    `bitops.reassociate` for XOR."""
    folded, left, right = fold_or_commute(I_Xor, operands, typ)
    if folded is not None:
        return folded
    # bitops.basic: X ^ poison, X ^ undef, X ^ 0, X ^ X
    if is_poison(right) or is_undef(right):
        return right
    if is_zero(right):
        return left
    if same(left, right):
        return zero(typ)
    # bitops.xor.logic: X ^ ~X
    left_not, right_not = not_operand(left), not_operand(right)
    if (left_not is not None and same(left_not, right)) or (
        right_not is not None and same(right_not, left)
    ):
        return all_ones(typ)
    result = _and_or_not(left, right)
    if result is None:
        result = _and_or_not(right, left)
    if result is not None:
        return result
    # bitops.reassociate
    return simplify_associative(ctx, I_Xor, left, right, typ)
