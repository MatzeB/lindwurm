"""What the rules of integer binary operations share: constant folding,
commuting a constant to the right, and LLVM's simplifyAssociativeBinOp."""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import OperationName
from isel.generic_ops import I_Add, I_And, I_Or, I_Sub, I_Xor
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType

from .context import (
    IntLane,
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    binary_operands,
    int_constant,
    int_lanes,
    query,
    same,
    scalar,
)

COMMUTATIVE = frozenset((I_Add, I_And, I_Or, I_Xor))


def _fold_lane(
    name: OperationName, left: IntLane, right: IntLane, bits: int
) -> IntLane:
    """One lane, as LLVM's ConstantFoldBinaryInstruction: poison propagates;
    undef gives undef, except that `undef ^ undef` is 0 and an undef `and`
    or `or` operand absorbs to 0 or all ones."""
    mask = (1 << bits) - 1
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return left if isinstance(left, PoisonValue) else right
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        both = isinstance(left, UndefValue) and isinstance(right, UndefValue)
        undef = left if isinstance(left, UndefValue) else right
        if name is I_Xor:
            return 0 if both else undef
        if name is I_And:
            return undef if both else 0
        if name is I_Or:
            return undef if both else mask
        return undef
    if name is I_Add:
        return (left + right) & mask
    if name is I_Sub:
        return (left - right) & mask
    if name is I_And:
        return left & right
    if name is I_Or:
        return left | right
    assert name is I_Xor
    return left ^ right


def fold_int_binary(
    name: OperationName, left: Constant, right: Constant, typ: LLVMType
) -> Constant | None:
    """`left name right` of integer or integer vector constants, lane by
    lane; None if it does not fold."""
    element = scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=typ)
    lefts = [left] if isinstance(left, UndefValue) else int_lanes(left)
    rights = [right] if isinstance(right, UndefValue) else int_lanes(right)
    if lefts is None or rights is None:
        return None
    count = typ.num_elements if isinstance(typ, VectorType) else 1
    if len(lefts) == 1:
        lefts = lefts * count
    if len(rights) == 1:
        rights = rights * count
    if len(lefts) != count or len(rights) != count:
        return None
    lanes = [
        _fold_lane(name, lane, other, element.bits)
        for lane, other in zip(lefts, rights, strict=True)
    ]
    return int_constant(lanes, typ)


def fold_or_commute(
    name: OperationName, operands: Sequence[Term], typ: LLVMType
) -> tuple[Simplified | None, Term, Term]:
    """LLVM's foldOrCommuteConstant: the folded constant if both operands
    are constants, else the operands with a constant moved to the right of
    a commutative operation."""
    left, right = operands
    left_constant, right_constant = as_constant(left), as_constant(right)
    if left_constant is not None:
        if right_constant is not None:
            return (
                fold_int_binary(name, left_constant, right_constant, typ),
                left,
                right,
            )
        if name in COMMUTATIVE:
            return None, right, left
    return None, left, right


def simplify_associative(
    ctx: SimplifyContext,
    name: OperationName,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's simplifyAssociativeBinOp: reassociate `left name right` if the
    regrouped operation simplifies completely, or returns an operand that
    already exists."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    inner_left = binary_operands(left, name)
    inner_right = binary_operands(right, name)
    # "(A op B) op C" ==> "A op (B op C)"
    if inner_left is not None:
        a, b = inner_left
        value = query(ctx, name, (b, right), typ, recurse)
        if value is not None:
            if same(value, b):
                return left
            result = query(ctx, name, (a, value), typ, recurse)
            if result is not None:
                return result
    # "A op (B op C)" ==> "(A op B) op C"
    if inner_right is not None:
        b, c = inner_right
        value = query(ctx, name, (left, b), typ, recurse)
        if value is not None:
            if same(value, b):
                return right
            result = query(ctx, name, (value, c), typ, recurse)
            if result is not None:
                return result
    if name not in COMMUTATIVE:
        return None
    # "(A op B) op C" ==> "(C op A) op B"
    if inner_left is not None:
        a, b = inner_left
        value = query(ctx, name, (right, a), typ, recurse)
        if value is not None:
            if same(value, a):
                return left
            result = query(ctx, name, (value, b), typ, recurse)
            if result is not None:
                return result
    # "A op (B op C)" ==> "B op (C op A)"
    if inner_right is not None:
        b, c = inner_right
        value = query(ctx, name, (c, left), typ, recurse)
        if value is not None:
            if same(value, c):
                return right
            result = query(ctx, name, (b, value), typ, recurse)
            if result is not None:
                return result
    return None
