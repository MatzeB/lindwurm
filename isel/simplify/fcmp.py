"""fcmp.md: the rules of `fcmp`, and the floating comparisons of bitops.md.

`simplify_fcmp()` is LLVM 23's simplifyFCmpInst: constant folding, the
trivial predicates, poison and undef operands, self comparisons, known
NaN facts, dominating conditions, class tests against a constant
(fcmpToClassTest without looking through `fabs`), negative and zero
bounds, numeric min/max against a bound, and threading over selects and
PHIs. `and_or_of_fcmps()` is simplifyAndOrOfFCmps for the `and`/`or`
rules. Predicates use LLVM's encoding (`predicates.FP_MASK`).
"""

from __future__ import annotations

from collections.abc import Sequence
from fractions import Fraction

from isel.generic_ops import I_FCmp, I_Select
from llvm_ir.constants import Constant, ConstantFP, PoisonValue, UndefValue
from llvm_ir.float_format import (
    FloatClass,
    FloatFormat,
    decode,
    encode_infinity,
    encode_nan,
)
from llvm_ir.instructions import FLAG_NNAN, Predicate
from llvm_ir.types import Type as LLVMType
from llvm_ir.types import VectorType

from .conditions import comparison, dominating_condition
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    constant_elements,
    int_constant,
    intrinsic,
    phi_block,
    producer,
    property_flags,
    property_predicate,
    same,
    term_type,
    undef,
)
from .floating import (
    FC_ALL,
    FC_NAN,
    FC_NEG_INF,
    FC_NEG_NORMAL,
    FC_NEG_SUBNORMAL,
    FC_POS_INF,
    FC_POS_NORMAL,
    FC_POS_SUBNORMAL,
    FC_ZERO,
    float_format,
    fp_class,
    fp_splat,
    is_any_zero,
    is_positive_zero,
    sign_bit,
)
from .icmp import boolean, boolean_type, thread_over_phi, thread_over_select
from .predicates import (
    FP_EQUAL,
    FP_GREATER,
    FP_LESS,
    FP_MASK,
    FP_UNORDERED,
    fp_inverse,
    fp_swapped,
    fp_unordered,
)

ORDERED = frozenset(
    (
        Predicate.OEQ,
        Predicate.OGT,
        Predicate.OGE,
        Predicate.OLT,
        Predicate.OLE,
        Predicate.ONE,
        Predicate.ORD,
    )
)
UNORDERED = frozenset(
    (
        Predicate.UNO,
        Predicate.UEQ,
        Predicate.UGT,
        Predicate.UGE,
        Predicate.ULT,
        Predicate.ULE,
        Predicate.UNE,
    )
)


# Constant folding


def _outcome(fmt: FloatFormat, left: int, right: int) -> int:
    """How two encodings compare, as one of the FP_* outcome bits."""
    a, b = decode(fmt, left), decode(fmt, right)
    if a.float_class is FloatClass.NAN or b.float_class is FloatClass.NAN:
        return FP_UNORDERED
    x, y = (
        _extended(a.float_class, a.negative, a.magnitude),
        _extended(b.float_class, b.negative, b.magnitude),
    )
    if x == y:
        return FP_EQUAL
    return FP_GREATER if x > y else FP_LESS


def _extended(kind: FloatClass, negative: bool, magnitude: Fraction) -> tuple:
    """An ordering key over the extended reals; zeros of both signs equal."""
    if kind is FloatClass.INFINITY:
        return (-1 if negative else 1, Fraction(0))
    return (0, -magnitude if negative else magnitude)


def holds(predicate: Predicate, fmt: FloatFormat, left: int, right: int) -> bool:
    return bool(FP_MASK[predicate] & _outcome(fmt, left, right))


def _fold_lane(
    predicate: Predicate, fmt: FloatFormat, left: Constant, right: Constant
) -> int | UndefValue | None:
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=boolean_type(left.type))
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        return int(fp_unordered(predicate))
    if isinstance(left, ConstantFP) and isinstance(right, ConstantFP):
        return int(holds(predicate, fmt, left.bits, right.bits))
    return None


def fold_fcmp(
    predicate: Predicate, left: Constant, right: Constant, typ: LLVMType
) -> Constant | None:
    """ConstantFoldCompareInstruction of a floating comparison."""
    if predicate is Predicate.FCMP_FALSE:
        return boolean(typ, False)
    if predicate is Predicate.FCMP_TRUE:
        return boolean(typ, True)
    fmt = float_format(left.type)
    if fmt is None:
        return None
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=typ)
    if not isinstance(left.type, VectorType):
        lane = _fold_lane(predicate, fmt, left, right)
        return None if lane is None else int_constant([lane], typ)
    if left.type.scalable:
        return None
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        return boolean(typ, fp_unordered(predicate))
    left_lanes, right_lanes = constant_elements(left), constant_elements(right)
    if left_lanes is None or right_lanes is None:
        return None
    lanes = []
    for a, b in zip(left_lanes, right_lanes, strict=True):
        lane = _fold_lane(predicate, fmt, a, b)
        if lane is None:
            return None
        lanes.append(lane)
    return int_constant(lanes, typ)


# Class tests


def _zero_test(predicate: Predicate) -> int | None:
    """The classes `fcmp predicate X, 0.0` holds for, in IEEE mode."""
    negative = FC_NEG_INF | FC_NEG_NORMAL | FC_NEG_SUBNORMAL
    positive = FC_POS_INF | FC_POS_NORMAL | FC_POS_SUBNORMAL
    ordered = {
        FP_EQUAL: FC_ZERO,
        FP_LESS: negative,
        FP_GREATER: positive,
    }
    mask = FP_MASK[predicate]
    result = FC_NAN if mask & FP_UNORDERED else 0
    for outcome, classes in ordered.items():
        if mask & outcome:
            result |= classes
    return result


def _infinity_test(predicate: Predicate, negative: bool) -> int:
    """The classes `fcmp predicate X, +-inf` holds for."""
    infinity = FC_NEG_INF if negative else FC_POS_INF
    rest = FC_ALL & ~FC_NAN & ~infinity
    mask = FP_MASK[predicate]
    result = FC_NAN if mask & FP_UNORDERED else 0
    if mask & FP_EQUAL:
        result |= infinity
    # Everything else is greater than -inf, less than +inf.
    if mask & (FP_GREATER if negative else FP_LESS):
        result |= rest
    return result


def class_test(predicate: Predicate, fmt: FloatFormat, bits: int) -> int | None:
    """fcmpToClassTest without looking through `fabs`: the classes of X for
    which `fcmp predicate X, C` holds, if they decide it exactly."""
    value = decode(fmt, bits)
    if predicate in (Predicate.ORD, Predicate.UNO):
        if value.float_class is FloatClass.NAN:
            return 0 if predicate is Predicate.ORD else FC_ALL
        return FC_ALL & ~FC_NAN if predicate is Predicate.ORD else FC_NAN
    if value.float_class is FloatClass.NAN:
        return FC_ALL if fp_unordered(predicate) else 0
    if value.float_class is FloatClass.INFINITY:
        return _infinity_test(predicate, value.negative)
    if value.magnitude == 0:
        return _zero_test(predicate)
    return None


def _splat_allowing_poison(term: Term) -> int | None:
    """m_APFloatAllowPoison: a scalar or a splat but for poison lanes."""
    constant = as_constant(term)
    lanes = None if constant is None else constant_elements(constant)
    if not lanes:
        return None
    values = set()
    for lane in lanes:
        if isinstance(lane, PoisonValue):
            continue
        if not isinstance(lane, ConstantFP):
            return None
        values.add(lane.bits)
    return values.pop() if len(values) == 1 else None


# Implied conditions


def implied_fcmp(
    premise: Term,
    predicate: Predicate,
    left: Term,
    right: Term,
    premise_true: bool,
) -> bool | None:
    """isImpliedCondFCmps for matching operands: whether the comparison
    `premise` (true if `premise_true`) decides `fcmp predicate left,
    right`."""
    found = comparison(premise, I_FCmp)
    if found is None:
        return None
    premise_predicate, l0, l1 = found
    if not premise_true:
        premise_predicate = fp_inverse(premise_predicate)
    if same(l0, right) and same(l1, left):
        premise_predicate = fp_swapped(premise_predicate)
    elif not (same(l0, left) and same(l1, right)):
        return None
    premise_mask, mask = FP_MASK[premise_predicate], FP_MASK[predicate]
    if premise_mask & mask == premise_mask:
        return True
    if premise_mask & ~mask == premise_mask:
        return False
    return None


def _dominating(
    ctx: SimplifyContext, predicate: Predicate, left: Term, right: Term
) -> bool | None:
    """isImpliedByDomCondition."""
    condition = dominating_condition(ctx)
    if condition is None:
        return None
    value, is_true = condition
    return implied_fcmp(value, predicate, left, right, is_true)


# The rules


def _min_max_bound(
    predicate: Predicate, left: Term, fmt: FloatFormat, bound: int
) -> bool | None:
    """fcmp.minmax-bound."""
    found = intrinsic(left)
    if found is None or len(found[1]) != 2:
        return None
    name = found[0]
    maximum = name in ("llvm.maxnum", "llvm.maximumnum")
    if not maximum and name not in ("llvm.minnum", "llvm.minimumnum"):
        return None
    inner = fp_splat(found[1][1])
    if inner is None:
        return None
    if not holds(Predicate.OGT if maximum else Predicate.OLT, fmt, inner, bound):
        return None
    # The result is on one side of the bound and never NaN.
    mask = FP_MASK[predicate] & (FP_EQUAL | FP_LESS | FP_GREATER)
    if mask in (0, FP_EQUAL):
        return False
    if mask & FP_LESS and mask & FP_GREATER:
        return True
    if mask & FP_GREATER:
        return maximum
    return not maximum


def _with_constant(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
) -> Simplified | None:
    """fcmp.class-test, fcmp.negative-constant, fcmp.minmax-bound."""
    fmt = float_format(term_type(left))
    bits = _splat_allowing_poison(right)
    if fmt is None or bits is None:
        return None
    test = class_test(predicate, fmt, bits)
    if test is not None and ctx.function is not None:
        known = fp_class(left, flags, ctx=ctx).classes
        if not known & test:
            return boolean(typ, False)
        if not known & ~test:
            return boolean(typ, True)
    value = decode(fmt, bits)
    if value.float_class is FloatClass.NAN:
        return boolean(typ, fp_unordered(predicate))
    if value.negative and not (
        value.float_class is FloatClass.FINITE and value.magnitude == 0
    ):
        known = fp_class(left, flags, ctx=ctx)
        if known.cannot_be_ordered_less_than_zero():
            if predicate in (Predicate.UGE, Predicate.UGT, Predicate.UNE):
                return boolean(typ, True)
            if predicate in (Predicate.OEQ, Predicate.OLE, Predicate.OLT):
                return boolean(typ, False)
    result = _min_max_bound(predicate, left, fmt, bits)
    return None if result is None else boolean(typ, result)


def _with_zero(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    typ: LLVMType,
    flags: int,
) -> Simplified | None:
    """fcmp.zero-bound."""
    known = fp_class(left, flags, ctx=ctx)
    if not known.cannot_be_ordered_less_than_zero():
        return None
    if predicate in (Predicate.OGE, Predicate.ULT):
        if flags & FLAG_NNAN or not known.nan:
            return boolean(typ, predicate is Predicate.OGE)
    elif predicate in (Predicate.UGE, Predicate.OLT):
        return boolean(typ, predicate is Predicate.UGE)
    return None


def simplify_fcmp(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """fcmp.md in the order of LLVM's simplifyFCmpInst."""
    predicate = property_predicate(properties)
    if predicate is None or predicate not in FP_MASK:
        return None
    flags = property_flags(properties)
    left, right = operands[0], operands[1]
    left_constant, right_constant = as_constant(left), as_constant(right)
    if left_constant is not None:
        # fcmp.constant
        if right_constant is not None:
            folded = fold_fcmp(predicate, left_constant, right_constant, typ)
            if folded is not None:
                return folded
        else:
            left, right = right, left
            predicate = fp_swapped(predicate)
    # fcmp.trivial
    if predicate is Predicate.FCMP_FALSE:
        return boolean(typ, False)
    if predicate is Predicate.FCMP_TRUE:
        return boolean(typ, True)
    # fcmp.poison
    if isinstance(as_constant(left), PoisonValue) or isinstance(
        as_constant(right), PoisonValue
    ):
        return PoisonValue(type=typ)
    # fcmp.undef
    if undef(ctx, left) or undef(ctx, right):
        return boolean(typ, fp_unordered(predicate))
    # fcmp.self
    if same(left, right):
        if predicate in (Predicate.UEQ, Predicate.UGE, Predicate.ULE):
            return boolean(typ, True)
        if predicate in (Predicate.ONE, Predicate.OGT, Predicate.OLT):
            return boolean(typ, False)
    # fcmp.ordered
    if predicate in (Predicate.ORD, Predicate.UNO):
        right_class = fp_class(right, ctx=ctx)
        left_class = fp_class(left, ctx=ctx)
        if flags & FLAG_NNAN or (not right_class.nan and not left_class.nan):
            return boolean(typ, predicate is Predicate.ORD)
        if right_class.always_nan() or left_class.always_nan():
            return boolean(typ, predicate is Predicate.UNO)
    # fcmp.dominating-condition
    implied = _dominating(ctx, predicate, left, right)
    if implied is not None:
        return boolean(typ, implied)
    result = _with_constant(ctx, predicate, left, right, typ, flags)
    if result is not None:
        return result
    if is_any_zero(right):
        result = _with_zero(ctx, predicate, left, typ, flags)
        if result is not None:
            return result
    # fcmp.select, fcmp.phi
    if producer(left, I_Select) is not None or producer(right, I_Select) is not None:
        result = thread_over_select(ctx, predicate, left, right, typ, I_FCmp)
        if result is not None:
            return result
    if phi_block(left) is not None or phi_block(right) is not None:
        return thread_over_phi(ctx, predicate, left, right, typ, I_FCmp)
    return None


# And and or of comparisons (bitops.md)


def _is_or_fabs(term: Term, value: Term) -> bool:
    if same(term, value):
        return True
    found = intrinsic(term)
    return found is not None and found[0] == "llvm.fabs" and same(found[1][0], value)


def _nan_test(
    test: tuple[Predicate, Term, Term],
    other: tuple[Predicate, Term, Term],
    other_term: Term,
    typ: LLVMType,
    conjunction: bool,
) -> Simplified | None:
    """bitops.fcmp.nan-test: `test` is `ord`/`uno` of X and +0.0."""
    predicate, x, zero = test
    other_predicate, a, b = other
    if predicate not in (Predicate.ORD, Predicate.UNO):
        return None
    if conjunction:
        if other_predicate not in ORDERED:
            return None
    elif other_predicate not in UNORDERED:
        return None
    if not (_is_or_fabs(a, x) or _is_or_fabs(b, x)) or not is_positive_zero(zero):
        return None
    if (predicate in ORDERED) == (other_predicate in ORDERED):
        return other_term
    return boolean(typ, not conjunction)


def _region_points(fmt: FloatFormat, constants: Sequence[int]) -> list[int]:
    """Encodings that meet every region of comparisons with `constants`:
    the constants, a value between and beyond them, infinities, NaN."""
    points = [
        encode_infinity(fmt, False),
        encode_infinity(fmt, True),
        encode_nan(fmt, False, 0, False),
    ]
    for bits in constants:
        points.append(bits)
        value = decode(fmt, bits)
        if value.float_class is not FloatClass.FINITE:
            continue
        # The neighbours of a finite value, by encoding.
        if value.magnitude == 0:
            points.extend((1, 1 | sign_bit(fmt)))
        else:
            points.extend((bits + 1, bits - 1))
    return points


def _constant_regions(
    first: Term, second: Term, conjunction: bool
) -> Simplified | None:
    """bitops.fcmp.constant-ranges: simplifyAndOrOfFCmpsWithConstants on
    LLVM's exact regions (makeExactFCmpRegion), compared at the points
    where they can differ."""
    left, right = comparison(first, I_FCmp), comparison(second, I_FCmp)
    if left is None or right is None or not same(left[1], right[1]):
        return None
    fmt = float_format(term_type(left[1]))
    c0, c1 = fp_splat(left[2]), fp_splat(right[2])
    if fmt is None or c0 is None or c1 is None:
        return None
    p0, p1 = left[0], right[0]
    if not conjunction:
        p0, p1 = fp_inverse(p0), fp_inverse(p1)
    for predicate, bits in ((p0, c0), (p1, c1)):
        nan = decode(fmt, bits).float_class is FloatClass.NAN
        if predicate in (Predicate.ONE, Predicate.UNE) and not nan:
            return None
    points = [p for p in _region_points(fmt, (c0, c1)) if p >> fmt.bits == 0]
    in0 = [holds(p0, fmt, x, c0) for x in points]
    in1 = [holds(p1, fmt, x, c1) for x in points]
    typ = term_type(first)
    if typ is None:
        return None
    if not any(a and b for a, b in zip(in0, in1, strict=True)):
        return boolean(typ, not conjunction)
    if all(a or not b for a, b in zip(in0, in1, strict=True)):
        return second
    if all(b or not a for a, b in zip(in0, in1, strict=True)):
        return first
    return None


def and_or_of_fcmps(first: Term, second: Term, conjunction: bool) -> Simplified | None:
    """simplifyAndOrOfFCmps."""
    left, right = comparison(first, I_FCmp), comparison(second, I_FCmp)
    if left is None or right is None:
        return None
    if term_type(left[1]) != term_type(right[1]):
        return None
    typ = term_type(first)
    if typ is None:
        return None
    result = _nan_test(left, right, second, typ, conjunction)
    if result is not None:
        return result
    result = _nan_test(right, left, first, typ, conjunction)
    if result is not None:
        return result
    return _constant_regions(first, second, conjunction) or _constant_regions(
        second, first, conjunction
    )
