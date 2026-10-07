"""select.md: the rules of `select`.

`simplify_select()` is LLVM 23's simplifySelectInst: constant folding,
constant conditions, the Boolean tables, identical arms, poison and undef
arms, partially defined vector constants, then the helpers for an integer
comparison condition (simplifySelectWithICmpCond: min/max, limits, bit
tests, funnel and abs guards, equivalence substitution), a floating-point
comparison condition (simplifySelectWithFCmp), dominating conditions and
identical loop PHIs. The operands are condition, true value, false value.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import Block, Value
from isel.generic_ops import (
    I_And,
    I_FCmp,
    I_Or,
    I_Select,
    I_ShuffleVector,
    I_Sub,
    I_Trunc,
)
from llvm_ir.constants import (
    Constant,
    ConstantFP,
    ConstantPointerNull,
    PoisonValue,
    UndefValue,
)
from llvm_ir.float_format import FORMATS, FloatClass, decode
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_NNAN,
    FLAG_NSZ,
    Predicate,
)
from llvm_ir.linkage import Linkage
from llvm_ir.types import IntegerType, PointerType, VectorType
from llvm_ir.types import Type as LLVMType

from .binary import simplify_with_replaced
from .conditions import comparison, dominating_condition, implied_value
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    binary_operands,
    constant_elements,
    incoming,
    int_lanes,
    intrinsic,
    is_all_ones,
    is_poison,
    is_zero,
    not_operand,
    phi_block,
    producer,
    property_attribute,
    property_flags,
    property_predicate,
    same,
    scalar,
    splat,
    term_type,
    undef,
    vector_constant,
)
from .icmp import boolean
from .poison import guaranteed_not_poison, implies_poison
from .predicates import inverse, strict, swapped
from .value_tracking import global_value, underlying_object


def _is_true(term: Term) -> bool:
    """m_One: all lanes one, poison lanes aside."""
    return splat(term) == 1


def _boolean_type(typ: LLVMType) -> bool:
    element = scalar(typ)
    return isinstance(element, IntegerType) and element.bits == 1


def _logical(term: Term, conjunction: bool) -> tuple[Term, Term] | None:
    """land/lor: `and`/`or`, or `select X, Y, false`/`select X, true, Y`,
    all of the same Boolean type."""
    typ = term_type(term)
    if typ is None or not _boolean_type(typ):
        return None
    operands = binary_operands(term, I_And if conjunction else I_Or)
    if operands is not None:
        return operands
    select = producer(term, I_Select)
    if select is None:
        return None
    condition, true_value, false_value = (o.value for o in select.operands)
    if term_type(condition) != typ:
        return None
    if conjunction and _null_value(false_value):
        return condition, true_value
    if not conjunction and _one_value(true_value):
        return condition, false_value
    return None


def _null_value(term: Term) -> bool:
    """isNullValue: zero in every lane, no poison."""
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    return lanes is not None and all(lane == 0 for lane in lanes)


def _one_value(term: Term) -> bool:
    """isOneValue: one in every lane, no poison."""
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    return lanes is not None and all(lane == 1 for lane in lanes)


def _commuted_logical(
    term: Term, conjunction: bool, first: Term, second: Term | None = None
) -> bool:
    """m_c_LogicalAnd/Or(first, second), second any value if None."""
    operands = _logical(term, conjunction)
    if operands is None:
        return False
    a, b = operands
    if second is None:
        return same(a, first) or same(b, first)
    return (same(a, first) and same(b, second)) or (same(a, second) and same(b, first))


def _fold(
    condition: Constant, true_value: Constant, false_value: Constant, typ: LLVMType
) -> Constant | None:
    """select.constant: LLVM's ConstantFoldSelectInstruction."""
    if _null_value(condition):
        return false_value
    if is_all_ones(condition) and as_constant(condition) is not None:
        lanes = int_lanes(condition)
        if lanes is not None and not any(
            isinstance(lane, UndefValue) for lane in lanes
        ):
            return true_value
    condition_lanes = constant_elements(condition)
    if isinstance(condition.type, VectorType) and condition_lanes is not None:
        true_lanes = constant_elements(true_value)
        false_lanes = constant_elements(false_value)
        if true_lanes is not None and false_lanes is not None:
            result: list[Constant] = []
            for lane, t, f in zip(
                condition_lanes, true_lanes, false_lanes, strict=True
            ):
                if isinstance(lane, PoisonValue):
                    result.append(PoisonValue(type=t.type))
                elif same(t, f):
                    result.append(t)
                elif isinstance(lane, UndefValue):
                    result.append(t if isinstance(t, UndefValue) else f)
                else:
                    value = splat(lane)
                    if value is None:
                        break
                    result.append(f if value == 0 else t)
            else:
                return vector_constant(result, typ)
    if isinstance(condition, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(condition, UndefValue):
        return true_value if isinstance(true_value, UndefValue) else false_value
    if same(true_value, false_value):
        return true_value
    if isinstance(true_value, PoisonValue):
        return false_value
    if isinstance(false_value, PoisonValue):
        return true_value
    if isinstance(true_value, UndefValue) and _not_poison(false_value):
        return false_value
    if isinstance(false_value, UndefValue) and _not_poison(true_value):
        return true_value
    return None


def _not_poison(constant: Constant) -> bool:
    """The NotPoison of ConstantFoldSelectInstruction: no poison lane, and
    not undef as a whole."""
    if isinstance(constant, UndefValue):
        return False
    lanes = constant_elements(constant)
    return lanes is not None and not any(
        isinstance(lane, PoisonValue) for lane in lanes
    )


def _boolean_rules(
    condition: Term, true_value: Term, false_value: Term
) -> Simplified | None:
    """select.boolean, select.logical-and and select.logical-or."""
    typ = term_type(true_value)
    if typ is None or term_type(condition) != typ:
        return None
    if _is_true(true_value) and is_zero(false_value):
        return condition
    if _commuted_logical(condition, True, true_value, false_value):
        return false_value
    if _commuted_logical(condition, False, true_value, false_value):
        return true_value
    if _commuted_logical(condition, False, false_value) and is_zero(true_value):
        return boolean(typ, False)
    if is_zero(false_value):
        negated = not_operand(condition)
        if negated is not None and _commuted_logical(negated, False, true_value):
            return boolean(typ, False)
        negated = not_operand(true_value)
        if negated is not None and _commuted_logical(negated, False, condition):
            return boolean(typ, False)
        if _commuted_logical(condition, False, true_value):
            return true_value
        if _commuted_logical(true_value, False, condition):
            return condition
        for first, second in ((condition, true_value), (true_value, condition)):
            operands = _logical(first, False)
            if operands is None:
                continue
            for x, maybe_not in (operands, operands[::-1]):
                y = not_operand(maybe_not)
                if y is not None and _commuted_logical(second, False, x, y):
                    return x
    if _is_true(true_value):
        negated = not_operand(condition)
        if negated is not None and _commuted_logical(negated, True, false_value):
            return boolean(typ, True)
        negated = not_operand(false_value)
        if negated is not None and _commuted_logical(negated, True, condition):
            return boolean(typ, True)
        if _commuted_logical(condition, True, false_value):
            return false_value
        if _commuted_logical(false_value, True, condition):
            return condition
    return None


def _partial_vectors(
    ctx: SimplifyContext, true_value: Term, false_value: Term, typ: LLVMType
) -> Constant | None:
    """select.vector-constant."""
    if not isinstance(typ, VectorType) or typ.scalable:
        return None
    true_constant, false_constant = as_constant(true_value), as_constant(false_value)
    if true_constant is None or false_constant is None:
        return None
    true_lanes = constant_elements(true_constant)
    false_lanes = constant_elements(false_constant)
    if true_lanes is None or false_lanes is None:
        return None
    result = []
    for t, f in zip(true_lanes, false_lanes, strict=True):
        if same(t, f):
            result.append(t)
        elif isinstance(t, PoisonValue) or (undef(ctx, t) and guaranteed_not_poison(f)):
            result.append(f)
        elif isinstance(f, PoisonValue) or (undef(ctx, f) and guaranteed_not_poison(t)):
            result.append(t)
        else:
            return None
    return vector_constant(result, typ)


# simplifySelectWithICmpCond

_MIN_MAX_PREDICATE = {
    "llvm.smax": Predicate.SGT,
    "llvm.smin": Predicate.SLT,
    "llvm.umax": Predicate.UGT,
    "llvm.umin": Predicate.ULT,
}


def _select_shuffle(term: Term, y: Term) -> Term | None:
    """Through a select-style shufflevector of `y` and another vector: the
    other vector."""
    shuffle = producer(term, I_ShuffleVector)
    if shuffle is None:
        return None
    mask = property_attribute(shuffle.properties, "mask")
    first, second = shuffle.operands[0].value, shuffle.operands[1].value
    mask_constant = (
        as_constant(shuffle.operands[2].value) if len(shuffle.operands) > 2 else None
    )
    lanes = None
    if mask_constant is not None:
        lanes = int_lanes(mask_constant)
    elif isinstance(mask, tuple):
        lanes = list(mask)
    typ = term_type(first)
    if lanes is None or not isinstance(typ, VectorType):
        return None
    count = typ.num_elements
    if len(lanes) != count:
        return None
    for index, lane in enumerate(lanes):
        if isinstance(lane, UndefValue) or lane is None:
            continue
        if lane not in (index, index + count):
            return None
    if same(first, y):
        return second
    if same(second, y):
        return first
    return None


def _min_max_select(
    predicate: Predicate, left: Term, right: Term, true_value: Term, false_value: Term
) -> Simplified | None:
    """select.minmax: LLVM's simplifyCmpSelOfMaxMin."""
    if same(right, true_value) or same(right, false_value):
        left, right = right, left
        predicate = swapped(predicate)
    if same(left, false_value):
        true_value, false_value = false_value, true_value
        predicate = inverse(predicate)
    x, y = left, right
    shuffled = False
    through = _select_shuffle(false_value, y)
    if through is not None:
        false_value, shuffled = through, True
    found = intrinsic(false_value)
    if found is None or found[0] not in _MIN_MAX_PREDICATE or not same(true_value, x):
        return None
    a, b = found[1][0], found[1][1]
    if not ((same(a, x) and same(b, y)) or (same(a, y) and same(b, x))):
        return None
    ordering = _MIN_MAX_PREDICATE[found[0]]
    if ordering is strict(predicate):
        return false_value
    if shuffled:
        return None
    if predicate is Predicate.EQ:
        return false_value
    if predicate is Predicate.NE:
        return x
    if ordering is strict(inverse(predicate)):
        return x
    return None


def _limit_select(
    predicate: Predicate, left: Term, right: Term, true_value: Term, false_value: Term
) -> Simplified | None:
    """select.minmax-limit: `X > MIN ? X : MIN` and the like are X."""
    typ = term_type(true_value)
    element = None if typ is None else scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    if as_constant(left) is not None:
        left, right = right, left
        predicate = swapped(predicate)
    limit = splat(right)
    bits = element.bits
    if limit is None or not same(right, false_value) or not same(left, true_value):
        return None
    limits = {
        Predicate.SGT: 1 << (bits - 1),
        Predicate.SLT: (1 << (bits - 1)) - 1,
        Predicate.UGT: 0,
        Predicate.ULT: (1 << bits) - 1,
    }
    if predicate in limits and limit == limits[predicate]:
        return left
    return None


def _bit_test(
    true_value: Term, false_value: Term, x: Term, mask: int, bits: int, unset: bool
) -> Simplified | None:
    """select.bit-test: LLVM's simplifySelectBitTest."""
    full = (1 << bits) - 1
    for arm, other in ((true_value, false_value), (false_value, true_value)):
        conjunction = binary_operands(arm, I_And)
        if conjunction is not None and same(other, x) and same(conjunction[0], x):
            constant = splat(conjunction[1])
            if constant is not None and mask == ~constant & full:
                return false_value if unset else true_value
    if mask and mask & (mask - 1) == 0:
        disjunction = producer(true_value, I_Or)
        if (
            disjunction is not None
            and same(false_value, x)
            and same(disjunction.operands[0].value, x)
            and splat(disjunction.operands[1].value) == mask
        ):
            if unset and property_flags(disjunction.properties) & FLAG_DISJOINT:
                return None
            return true_value if unset else false_value
        disjunction = producer(false_value, I_Or)
        if (
            disjunction is not None
            and same(true_value, x)
            and same(disjunction.operands[0].value, x)
            and splat(disjunction.operands[1].value) == mask
        ):
            if not unset and property_flags(disjunction.properties) & FLAG_DISJOINT:
                return None
            return true_value if unset else false_value
    return None


def _complete_constant(term: Term) -> int | None:
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    if lanes is None or any(isinstance(lane, UndefValue) for lane in lanes):
        return None
    return splat(term)


def decompose_bit_test(term: Term) -> tuple[Term, int, bool] | None:
    """LLVM's decomposeBitTest: a condition as `(X & Mask) == 0` (True) or
    `!= 0` (False): sign checks, unsigned power-of-two bounds, a truncation
    to i1 or its negation, and `(X & M) eq/ne 0`."""
    negated = not_operand(term)
    for candidate, invert in ((term, False), (negated, True)):
        if candidate is None:
            continue
        truncation = producer(candidate, I_Trunc)
        typ = term_type(candidate)
        if truncation is not None and typ is not None and _boolean_type(typ):
            # trunc X to i1 is (X & 1) != 0.
            return truncation.operands[0].value, 1, invert
    found = comparison(term)
    if found is None:
        return None
    predicate, x, constant_term = found
    value = _complete_constant(constant_term)
    typ = term_type(x)
    element = None if typ is None else scalar(typ)
    if value is None or not isinstance(element, IntegerType):
        return None
    bits = element.bits
    full = (1 << bits) - 1
    sign = 1 << (bits - 1)
    if predicate is Predicate.SLT and value == 0:
        return x, sign, False
    if predicate is Predicate.SGT and value == full:
        return x, sign, True
    if predicate is Predicate.SLE and value == full:
        return x, sign, False
    if predicate is Predicate.SGE and value == 0:
        return x, sign, True
    if predicate is Predicate.ULT and value and value & (value - 1) == 0:
        return x, ~(value - 1) & full, True
    if predicate is Predicate.UGE and value and value & (value - 1) == 0:
        return x, ~(value - 1) & full, False
    if predicate is Predicate.ULE and (value + 1) & value == 0 and value != full:
        return x, ~value & full, True
    if predicate is Predicate.UGT and (value + 1) & value == 0 and value != full:
        return x, ~value & full, False
    return None


def _equivalence(
    ctx: SimplifyContext,
    replacements: Sequence[tuple[Term, Term]],
    true_value: Term,
    false_value: Term,
) -> Simplified | None:
    """select.equivalence: LLVM's simplifySelectWithEquivalence."""
    saved = ctx.use_undef
    ctx.use_undef = False
    try:
        simplified_false = simplify_with_replaced(
            ctx, false_value, replacements, ctx.recurse, allow_refinement=False
        )
    finally:
        ctx.use_undef = saved
    if simplified_false is None:
        simplified_false = false_value
    simplified_true = simplify_with_replaced(ctx, true_value, replacements, ctx.recurse)
    if simplified_true is None:
        simplified_true = true_value
    return false_value if same(simplified_false, simplified_true) else None


def _dereferenceable_constant(term: Term) -> bool:
    glob = global_value(term)
    return glob is not None and glob.linkage is not Linkage.EXTERNAL_WEAK


def can_replace_pointers(from_: Term, to: Term) -> bool:
    """LLVM's canReplacePointersIfEqual."""
    typ = term_type(to)
    if typ is None or not isinstance(scalar(typ), PointerType):
        return True
    if isinstance(as_constant(to), ConstantPointerNull) and not isinstance(
        typ, VectorType
    ):
        return True
    if as_constant(to) is not None and _dereferenceable_constant(to):
        return True
    return underlying_object(from_) is underlying_object(to)


def _with_icmp_condition(
    ctx: SimplifyContext, condition: Term, true_value: Term, false_value: Term
) -> Simplified | None:
    """LLVM's simplifySelectWithICmpCond."""
    found = comparison(condition)
    if found is None:
        return None
    predicate, left, right = found
    result = _min_max_select(predicate, left, right, true_value, false_value)
    if result is not None:
        return result
    if predicate is Predicate.NE:
        predicate = Predicate.EQ
        true_value, false_value = false_value, true_value
    result = _limit_select(predicate, left, right, true_value, false_value)
    if result is not None:
        return result
    if predicate is Predicate.EQ and is_zero(right):
        conjunction = binary_operands(left, I_And)
        bits = None
        typ = term_type(left)
        element = None if typ is None else scalar(typ)
        if isinstance(element, IntegerType):
            bits = element.bits
        if conjunction is not None and bits is not None:
            mask = _complete_constant(conjunction[1])
            if mask is not None:
                result = _bit_test(
                    true_value, false_value, conjunction[0], mask, bits, True
                )
                if result is not None:
                    return result
        # select.funnel-guard and select.rotate-guard
        for funnel, other, guard in (
            (true_value, false_value, True),
            (false_value, true_value, False),
        ):
            found_call = intrinsic(funnel)
            if found_call is None or found_call[0] not in ("llvm.fshl", "llvm.fshr"):
                continue
            a, b, amount = found_call[1][:3]
            if not same(amount, left):
                continue
            kept = a if found_call[0] == "llvm.fshl" else b
            if guard and same(other, kept):
                return other
            if not guard and same(a, b) and same(other, a):
                return funnel
        # select.abs-guard
        for arm, negated_arm in ((true_value, false_value), (false_value, true_value)):
            absolute = intrinsic(arm)
            negation = producer(negated_arm, I_Sub)
            if (
                absolute is not None
                and absolute[0] == "llvm.abs"
                and same(absolute[1][0], left)
                and negation is not None
                and is_zero(negation.operands[0].value)
            ):
                inner = intrinsic(negation.operands[1].value)
                if (
                    inner is not None
                    and inner[0] == "llvm.abs"
                    and same(inner[1][0], left)
                ):
                    return false_value
    if predicate is Predicate.EQ:
        typ = term_type(left)
        integer = typ is not None and isinstance(scalar(typ), IntegerType)
        if integer or can_replace_pointers(left, right):
            result = _equivalence(ctx, ((left, right),), true_value, false_value)
            if result is not None:
                return result
        if integer or can_replace_pointers(right, left):
            result = _equivalence(ctx, ((right, left),), true_value, false_value)
            if result is not None:
                return result
        disjunction = binary_operands(left, I_Or)
        if disjunction is not None and is_zero(right):
            result = _equivalence(
                ctx,
                ((disjunction[0], right), (disjunction[1], right)),
                true_value,
                false_value,
            )
            if result is not None:
                return result
        conjunction = binary_operands(left, I_And)
        if conjunction is not None and is_all_ones(right):
            result = _equivalence(
                ctx,
                ((conjunction[0], right), (conjunction[1], right)),
                true_value,
                false_value,
            )
            if result is not None:
                return result
    return None


def _bit_test_condition(
    condition: Term, true_value: Term, false_value: Term
) -> Simplified | None:
    """select.bit-test through decomposeBitTest (simplifySelectWithBitTest)."""
    found = decompose_bit_test(condition)
    if found is None:
        return None
    x, mask, unset = found
    typ = term_type(x)
    element = None if typ is None else scalar(typ)
    if not isinstance(element, IntegerType):
        return None
    return _bit_test(true_value, false_value, x, mask, element.bits, unset)


# simplifySelectWithFCmp


def _nonzero_normal(term: Term) -> bool:
    """m_NonZeroNotDenormalFP of a constant, in every lane."""
    constant = as_constant(term)
    if constant is None:
        return False
    lanes = constant_elements(constant)
    if not lanes:
        return False
    for lane in lanes:
        if not isinstance(lane, ConstantFP):
            return False
        fmt = FORMATS.get(lane.type)
        if fmt is None:
            return False
        value = decode(fmt, lane.bits)
        if value.float_class is FloatClass.FINITE:
            if value.magnitude == 0:
                return False
            # Subnormal: the biased exponent is zero.
            if (lane.bits >> fmt.significand_field_bits) & fmt.max_biased_exponent == 0:
                return False
    return True


def _is_equivalence(predicate: Predicate, flags: int, left: Term, right: Term) -> bool:
    """CmpInst::isEquivalence for floating comparisons."""
    constant = left if as_constant(left) is not None else right
    if predicate is Predicate.UEQ:
        return bool(flags & FLAG_NNAN) and _nonzero_normal(constant)
    if predicate is Predicate.OEQ:
        return _nonzero_normal(constant)
    return False


_FP_INVERSE = {
    Predicate.OEQ: Predicate.UNE,
    Predicate.UNE: Predicate.OEQ,
    Predicate.UEQ: Predicate.ONE,
    Predicate.ONE: Predicate.UEQ,
}


def _with_fcmp_condition(
    ctx: SimplifyContext,
    condition: Term,
    true_value: Term,
    false_value: Term,
    properties: object,
) -> Simplified | None:
    """select.fp-equivalence and select.fp-nsz: LLVM's
    simplifySelectWithFCmp."""
    compare = producer(condition, I_FCmp)
    if compare is None:
        return None
    predicate = property_predicate(compare.properties)
    if predicate is None:
        return None
    flags = property_flags(compare.properties)
    left, right = compare.operands[0].value, compare.operands[1].value
    equivalent = _is_equivalence(predicate, flags, left, right)
    inverse_predicate = _FP_INVERSE.get(predicate)
    if inverse_predicate is not None and _is_equivalence(
        inverse_predicate, flags, left, right
    ):
        true_value, false_value = false_value, true_value
        predicate = inverse_predicate
        equivalent = True
    if equivalent:
        for replacement in (((left, right),), ((right, left),)):
            result = _equivalence(ctx, replacement, true_value, false_value)
            if result is not None:
                return result
    if same(left, false_value) and same(right, true_value):
        left, right = right, left
    if not (same(left, true_value) and same(right, false_value)):
        return None
    if property_flags(properties) & FLAG_NSZ:
        if predicate is Predicate.OEQ:
            return false_value
        if predicate is Predicate.UNE:
            return true_value
    return None


# isSelectWithIdenticalPHI


def _incoming_for(phi: Value, block: Block) -> Value | None:
    values = [value for source, value in incoming(phi) if source is block]
    return values[0] if len(values) == 1 else None


def _identical_phi(phi: Term, identical: Term) -> bool:
    """LLVM's isSelectWithIdenticalPHI."""
    block, other_block = phi_block(phi), phi_block(identical)
    if block is None or block is not other_block:
        return False
    assert isinstance(phi, Value) and isinstance(identical, Value)
    edges = incoming(phi)
    if len(edges) != 2:
        return False
    differing = []
    for source, value in edges:
        other = _incoming_for(identical, source)
        if other is None or not same(value, other):
            differing.append(source)
    if len(differing) != 1:
        return False
    first = producer(_incoming_for(phi, differing[0]) or phi, I_Select)
    second = producer(_incoming_for(identical, differing[0]) or identical, I_Select)
    if first is None or second is None:
        return False
    if not same(first.operands[0].value, second.operands[0].value):
        return False
    if same(first.operands[1].value, second.operands[1].value):
        other_value, identical_other = first.operands[2].value, second.operands[2].value
    elif same(first.operands[2].value, second.operands[2].value):
        other_value, identical_other = first.operands[1].value, second.operands[1].value
    else:
        return False
    inner = producer(other_value, I_Select)
    if inner is None or not same(identical_other, identical):
        return False
    a, b = inner.operands[1].value, inner.operands[2].value
    return (same(a, identical) and same(b, phi)) or (
        same(a, phi) and same(b, identical)
    )


def simplify_select(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """select.md in the order of LLVM's simplifySelectInst."""
    condition, true_value, false_value = operands[0], operands[1], operands[2]
    condition_constant = as_constant(condition)
    if condition_constant is not None:
        true_constant, false_constant = (
            as_constant(true_value),
            as_constant(false_value),
        )
        if true_constant is not None and false_constant is not None:
            folded = _fold(condition_constant, true_constant, false_constant, typ)
            if folded is not None:
                return folded
        if isinstance(condition_constant, PoisonValue):
            return PoisonValue(type=typ)
        if undef(ctx, condition):
            return false_value if as_constant(false_value) is not None else true_value
        if _is_true(condition):
            return true_value
        if is_zero(condition):
            return false_value
    result = _boolean_rules(condition, true_value, false_value)
    if result is not None:
        return result
    if same(true_value, false_value):
        return true_value
    if same(condition, true_value):
        if is_zero(false_value):
            return condition
        if _is_true(false_value):
            return boolean(typ, True)
    if same(condition, false_value):
        if _is_true(true_value):
            return condition
        if is_zero(true_value):
            return boolean(typ, False)
    if is_poison(true_value) or (
        undef(ctx, true_value) and implies_poison(false_value, condition)
    ):
        return false_value
    if is_poison(false_value) or (
        undef(ctx, false_value) and implies_poison(true_value, condition)
    ):
        return true_value
    result = _partial_vectors(ctx, true_value, false_value, typ)
    if result is not None:
        return result
    result = (
        _with_icmp_condition(ctx, condition, true_value, false_value)
        or _bit_test_condition(condition, true_value, false_value)
        or _with_fcmp_condition(ctx, condition, true_value, false_value, properties)
    )
    if result is not None:
        return result
    dominating = dominating_condition(ctx)
    if dominating is not None:
        implied = implied_value(ctx, dominating[0], condition, dominating[1])
        if implied is not None:
            return true_value if implied else false_value
    if phi_block(true_value) is not None and phi_block(false_value) is not None:
        if _identical_phi(true_value, false_value):
            return false_value
        if _identical_phi(false_value, true_value):
            return true_value
    return None
