"""What the rules of integer binary operations share: constant folding,
commuting a constant to the right, and LLVM's simplifyAssociativeBinOp."""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Operation, OperationName, Value
from isel.generic_ops import (
    I_Add,
    I_And,
    I_AShr,
    I_Call,
    I_Freeze,
    I_GetElementPtr,
    I_LShr,
    I_Mul,
    I_Or,
    I_SDiv,
    I_Select,
    I_Shl,
    I_SRem,
    I_Sub,
    I_UDiv,
    I_URem,
    I_Xor,
)
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NSW,
)
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType
from mir.mistate import type_state

from .context import (
    IntLane,
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    binary_operands,
    callee,
    dominates_phi,
    incoming,
    int_constant,
    int_lanes,
    intrinsic_base,
    is_undef,
    is_zero,
    phi_block,
    producer,
    property_flags,
    query,
    same,
    scalar,
    signed,
    splat,
    term_type,
    undef,
)
from .poison import POISON_FLAGS, can_create_poison, implies_poison

COMMUTATIVE = frozenset((I_Add, I_And, I_Or, I_Xor, I_Mul))
DIVISIONS = frozenset((I_UDiv, I_SDiv, I_URem, I_SRem))
SHIFTS = frozenset((I_Shl, I_LShr, I_AShr))


def _fold_lane(
    name: OperationName, left: IntLane, right: IntLane, bits: int
) -> IntLane:
    """One lane, as LLVM's ConstantFoldBinaryInstruction: poison propagates;
    undef gives undef, except that `undef ^ undef` is 0 and an undef `and`
    or `or` operand absorbs to 0 or all ones."""
    mask = (1 << bits) - 1
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return left if isinstance(left, PoisonValue) else right
    if name in SHIFTS:
        # An undefined amount may be too large: poison. An undefined value
        # shifted is 0.
        if isinstance(right, UndefValue):
            return PoisonValue(type=IntegerType(bits))
        if isinstance(left, UndefValue):
            return 0
        if right >= bits:
            return PoisonValue(type=IntegerType(bits))
        if name is I_Shl:
            return (left << right) & mask
        if name is I_LShr:
            return left >> right
        return (signed(left, bits) >> right) & mask if bits > 1 else left
    if name in DIVISIONS:
        # A zero or undefined divisor is poison, an undefined dividend 0.
        if isinstance(right, UndefValue) or right == 0:
            return PoisonValue(type=IntegerType(bits))
        if isinstance(left, UndefValue):
            return 0
        if name is I_UDiv:
            return left // right
        if name is I_URem:
            return left % right
        dividend, divisor = signed_value(left, bits), signed_value(right, bits)
        if dividend == -(1 << (bits - 1)) and divisor == -1:
            return PoisonValue(type=IntegerType(bits))
        quotient = abs(dividend) // abs(divisor)
        if (dividend < 0) != (divisor < 0):
            quotient = -quotient
        if name is I_SDiv:
            return quotient & mask
        return (dividend - quotient * divisor) & mask
    if name is I_Mul and (
        isinstance(left, UndefValue) or isinstance(right, UndefValue)
    ):
        # undef * undef is undef, undef times an odd constant undef, else 0.
        if isinstance(left, UndefValue) and isinstance(right, UndefValue):
            return left
        other = right if isinstance(left, UndefValue) else left
        assert isinstance(other, int)
        return (left if isinstance(left, UndefValue) else right) if other & 1 else 0
    if name is I_Mul:
        assert isinstance(left, int) and isinstance(right, int)
        return (left * right) & mask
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


def signed_value(lane: int, bits: int) -> int:
    """A lane, modulo 2**bits, as a signed number; an i1 1 is -1."""
    return lane - (1 << bits) if lane >> (bits - 1) else lane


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


def thread_over_select(
    ctx: SimplifyContext,
    name: OperationName,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's threadBinOpOverSelect: `name` of a select operand (and the
    other operand) simplifies if it does on both arms alike."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    select = producer(left, I_Select)
    on_left = select is not None
    if select is None:
        select = producer(right, I_Select)
        if select is None:
            return None
    _condition, true_value, false_value = (operand.value for operand in select.operands)
    if on_left:
        true_result = query(ctx, name, (true_value, right), typ, recurse)
        false_result = query(ctx, name, (false_value, right), typ, recurse)
    else:
        true_result = query(ctx, name, (left, true_value), typ, recurse)
        false_result = query(ctx, name, (left, false_value), typ, recurse)
    if true_result is None and false_result is None:
        return None
    if (
        true_result is not None
        and false_result is not None
        and same(true_result, false_result)
    ):
        return true_result
    if true_result is not None and undef(ctx, true_result):
        return false_result
    if false_result is not None and undef(ctx, false_result):
        return true_result
    if (
        true_result is not None
        and false_result is not None
        and same(true_result, true_value)
        and same(false_result, false_value)
    ):
        return left if on_left else right
    # One arm simplified to `x name y`, the other is that operation.
    if (true_result is None) == (false_result is None):
        return None
    simplified = true_result if false_result is None else false_result
    assert simplified is not None
    operation = producer(simplified, name)
    if operation is None or property_flags(operation.properties) & POISON_FLAGS:
        return None
    unsimplified = false_value if false_result is None else true_value
    other_left = unsimplified if on_left else left
    other_right = right if on_left else unsimplified
    first, second = (operand.value for operand in operation.operands)
    if (same(first, other_left) and same(second, other_right)) or (
        name in COMMUTATIVE and same(second, other_left) and same(first, other_right)
    ):
        return simplified
    return None


def thread_over_phi(
    ctx: SimplifyContext,
    name: OperationName,
    left: Term,
    right: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's threadBinOpOverPHI: `name` of a PHI operand and a value
    dominating it simplifies if it does to one result for every incoming
    value but the PHI itself."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    if phi_block(left) is not None:
        phi, other, on_left = left, right, True
    elif phi_block(right) is not None:
        phi, other, on_left = right, left, False
    else:
        return None
    assert isinstance(phi, Value)
    if not dominates_phi(ctx, other, phi):
        return None
    common: Simplified | None = None
    for source, value in incoming(phi):
        if value is phi:
            continue
        operands = (value, other) if on_left else (other, value)
        # The incoming block's terminator is the context of its query.
        result = query(ctx, name, operands, typ, recurse, block=source)
        if result is None or (common is not None and not same(result, common)):
            return None
        common = result
    return common


def _expand(
    ctx: SimplifyContext,
    name: OperationName,
    term: Term,
    other: Term,
    inner: OperationName,
    typ: LLVMType,
    recurse: int,
) -> Simplified | None:
    """LLVM's expandBinOp: `(B0 inner B1) name other` as `(B0 name other)
    inner (B1 name other)` if both halves simplify, without relying on
    undef, and their combination is B or simplifies too."""
    operands = binary_operands(term, inner)
    if operands is None:
        return None
    first, second = operands
    left = query(ctx, name, (first, other), typ, recurse, use_undef=False)
    if left is None:
        return None
    right = query(ctx, name, (second, other), typ, recurse, use_undef=False)
    if right is None:
        return None
    if (same(left, first) and same(right, second)) or (
        inner in COMMUTATIVE and same(left, second) and same(right, first)
    ):
        return term
    return query(ctx, inner, (left, right), typ, recurse)


def expand_commutative(
    ctx: SimplifyContext,
    name: OperationName,
    left: Term,
    right: Term,
    inner: OperationName,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's expandCommutativeBinOp: distribute `name` over an `inner`
    operand on either side."""
    if not ctx.recurse:
        return None
    recurse = ctx.recurse - 1
    result = _expand(ctx, name, left, right, inner, typ, recurse)
    if result is None:
        result = _expand(ctx, name, right, left, inner, typ, recurse)
    return result


def _negated(term: Term, need_nsw: bool) -> Term | None:
    """X if `term` is `sub 0, X` (with nsw if needed); poison lanes may
    stand in for zero."""
    operation = producer(term, I_Sub)
    if operation is None or not is_zero(operation.operands[0].value):
        return None
    if need_nsw and not property_flags(operation.properties) & FLAG_NSW:
        return None
    return operation.operands[1].value


def is_known_negation(left: Term, right: Term, *, need_nsw: bool = False) -> bool:
    """LLVM's isKnownNegation: one is `0 - other`, or they are `A - B` and
    `B - A`; with `need_nsw` the subtractions must not wrap."""
    left_negated, right_negated = _negated(left, need_nsw), _negated(right, need_nsw)
    if (left_negated is not None and same(left_negated, right)) or (
        right_negated is not None and same(right_negated, left)
    ):
        return True
    left_sub, right_sub = producer(left, I_Sub), producer(right, I_Sub)
    if left_sub is None or right_sub is None:
        return False
    if need_nsw and not (
        property_flags(left_sub.properties)
        & property_flags(right_sub.properties)
        & FLAG_NSW
    ):
        return False
    a, b = (operand.value for operand in left_sub.operands)
    c, d = (operand.value for operand in right_sub.operands)
    return same(a, d) and same(b, c)


def _replace_operands(
    ctx: SimplifyContext,
    operation: Operation,
    replacements: Sequence[tuple[Term, Term]],
    allow_refinement: bool,
    recurse: int,
) -> list[Term] | None:
    operands: list[Term] = []
    replaced = False
    for operand in operation.operands:
        value = operand.value
        if value.type is type_state:
            operands.append(value)
            continue
        result = simplify_with_replaced(
            ctx, value, replacements, recurse, allow_refinement=allow_refinement
        )
        if result is None:
            result = value
        else:
            replaced = replaced or not same(result, value)
        if not ctx.use_undef and is_undef(result):
            return None
        operands.append(result)
    return operands if replaced else None


def _binary_identity(
    name: OperationName, typ: LLVMType, right: bool
) -> Constant | None:
    """LLVM's getBinOpIdentity (`right`: also those only on the right)."""
    if name in (I_Add, I_Or, I_Xor):
        return int_constant_like(typ, 0)
    if name is I_And:
        return int_constant_like(typ, -1)
    if name is I_Mul:
        return int_constant_like(typ, 1)
    if right and name in (I_Sub, I_Shl, I_LShr, I_AShr):
        return int_constant_like(typ, 0)
    if right and name in (I_UDiv, I_SDiv):
        return int_constant_like(typ, 1)
    return None


def _binary_absorber(name: OperationName, typ: LLVMType) -> Constant | None:
    """LLVM's getBinOpAbsorber."""
    if name in (I_And, I_Mul):
        return int_constant_like(typ, 0)
    if name is I_Or:
        return int_constant_like(typ, -1)
    return None


def int_constant_like(typ: LLVMType, value: int) -> Constant | None:
    element = scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([value & ((1 << element.bits) - 1)] * lanes, typ)


def _non_refining(
    operation: Operation,
    operands: list[Term],
    replacements: Sequence[tuple[Term, Term]],
    typ: LLVMType,
) -> Simplified | None:
    """The few folds simplifyWithOpsReplaced makes without refinement."""
    name = operation.name
    if name in COMMUTATIVE or name in SHIFTS or name in DIVISIONS or name is I_Sub:
        left, right = operands[0], operands[1]
        identity = _binary_identity(name, typ, right=False)
        if identity is not None and same(left, identity):
            return right
        identity = _binary_identity(name, typ, right=True)
        if identity is not None and same(right, identity):
            return left
        if name in (I_And, I_Or) and same(left, right):
            if property_flags(operation.properties) & FLAG_DISJOINT:
                return None
            return left
        if name in (I_Sub, I_Xor) and any(
            same(left, new) and same(right, new) for _old, new in replacements
        ):
            return int_constant_like(typ, 0)
        absorber = _binary_absorber(name, typ)
        if (
            absorber is not None
            and (same(left, absorber) or same(right, absorber))
            and any(
                implies_poison(operation.results[0], old) for old, _new in replacements
            )
        ):
            return absorber
    if name is I_GetElementPtr and len(operands) == 2 and is_zero(operands[1]):
        return operands[0]
    if name is I_Call:
        return _non_refining_intrinsic(operation, operands, typ)
    return None


def _non_refining_intrinsic(
    operation: Operation, operands: list[Term], typ: LLVMType
) -> Simplified | None:
    """`scmp`/`ucmp` of equal operands is 0, a min/max with its identity
    the other operand, if the call has no poison-generating attributes."""
    function = callee(operation)
    if function is None:
        return None
    base = intrinsic_base(function.name)
    arguments = [
        operand
        for operand in operands[1:]
        if not (isinstance(operand, Value) and operand.type is type_state)
    ]
    if len(arguments) != 2:
        return None
    left, right = arguments
    if base in ("llvm.scmp", "llvm.ucmp") and same(left, right):
        return int_constant_like(typ, 0)
    element = scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    bits = element.bits
    identities = {
        "llvm.umax": 0,
        "llvm.umin": (1 << bits) - 1,
        "llvm.smax": 1 << (bits - 1),
        "llvm.smin": (1 << (bits - 1)) - 1,
    }
    identity = identities.get(base)
    if identity is None:
        return None
    if splat(right) == identity:
        return left
    if splat(left) == identity:
        return right
    return None


def simplify_with_replaced(
    ctx: SimplifyContext,
    term: Term,
    replacements: Sequence[tuple[Term, Term]],
    recurse: int,
    *,
    allow_refinement: bool = True,
) -> Simplified | None:
    """LLVM's simplifyWithOpsReplaced: what `term` simplifies to with each
    `old` of `replacements` replaced by its `new` in the operations it is
    computed by, at most `recurse` deep; None unless that changes it.
    Without `allow_refinement` only folds that do not refine are made."""
    for old, new in replacements:
        if same(term, old):
            return new
    if recurse <= 0 or isinstance(term, Constant):
        return None
    if any(as_constant(old) is not None for old, _new in replacements):
        return None
    recurse -= 1
    operation = term.owner
    if not isinstance(operation, Operation) or operation.name is I_Freeze:
        return None
    operands = _replace_operands(
        ctx, operation, replacements, allow_refinement, recurse
    )
    typ = term_type(term)
    if operands is None or typ is None:
        return None
    if allow_refinement:
        result = query(
            ctx, operation.name, operands, typ, recurse, operation.properties
        )
        # The query may give back the term itself: no replacement.
        return None if result is not None and same(result, term) else result
    result = _non_refining(operation, operands, replacements, typ)
    if result is not None:
        return result
    if not all(
        as_constant(operand) is not None
        for operand in operands
        if not (isinstance(operand, Value) and operand.type is type_state)
    ):
        return None
    # Intrinsics are taken without their poison arguments, as LLVM does.
    if can_create_poison(operation, consider_flags=operation.name is not I_Call):
        return None
    return query(ctx, operation.name, operands, typ, recurse, operation.properties)
