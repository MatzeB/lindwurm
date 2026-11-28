//! bitops.md: the rules of `and`, `or` and `xor` (Python's `isel/simplify/bitops.py`).
//!
//! [`simplify_and`], [`simplify_or`] and [`simplify_xor`] follow LLVM 23's simplifyAndInst,
//! simplifyOrInst and simplifyXorInst in order. The rules of pairs of comparisons are LLVM's
//! simplifyAndOrOfCmps (`and_or_of_comparisons()`); those of floating-point comparisons
//! (`bitops.fcmp.*`) are not implemented yet.
use super::binary::{
    expand_commutative, fold_or_commute, simplify_associative, simplify_with_replaced,
    thread_over_phi, thread_over_select,
};
use super::casts::fold_cast;
use super::conditions::{comparison, dominating_equal, implied_value};
use super::constant_range::exact_icmp_region;
use super::context::{
    FLAG_NSW, FLAG_NUW, Props, Simplified, Sx, Term, all_ones, as_constant, binary_operands,
    intrinsic, is_all_ones, is_poison, is_zero, mask, not_operand, phi_block, producer,
    property_flags, same, scalar, splat, splat_of, term_type, undef, zero,
};
use super::fcmp::and_or_of_fcmps;
use super::icmp::boolean;
use super::predicates::{is_unsigned, swapped};
use super::value_tracking::{is_known_nonzero, is_known_power_of_two};
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Signed, ToPrimitive, Zero};

/// The operands of a commutative `name` operation, in both orders.
fn pairs(sx: &Sx<'_>, term: &Term, name: GenericOp) -> Vec<(Term, Term)> {
    let Some((first, second)) = binary_operands(sx, term, name) else {
        return Vec::new();
    };
    vec![(first.clone(), second.clone()), (second, first)]
}

/// Whether `term` is `a name b` or `b name a`.
fn either_order(sx: &Sx<'_>, term: &Term, name: GenericOp, a: &Term, b: &Term) -> bool {
    pairs(sx, term, name)
        .iter()
        .any(|(x, y)| same(sx, x, a) && same(sx, y, b))
}

fn is_not_of(sx: &Sx<'_>, term: &Term, other: &Term) -> bool {
    not_operand(sx, term, false).is_some_and(|inner| same(sx, &inner, other))
}

fn is_boolean(ty: &LlvmType) -> bool {
    matches!(scalar(ty), LlvmType::Integer(1))
}

/// The integer element type's width of `ty`.
fn element_bits(ty: &LlvmType) -> Option<u32> {
    match scalar(ty) {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

/// The two operands of an operation.
fn operand(sx: &Sx<'_>, operation: crate::ir::OperationId, index: usize) -> Term {
    Term::Value(sx.operand(operation, index))
}

/// bitops.addsub-complement: `(X + C) op (~C - X)` is 0 for `and` and all ones otherwise (LLVM's
/// simplifyLogicOfAddSub).
fn logic_of_add_sub(
    sx: &Sx<'_>,
    left: &Term,
    right: &Term,
    name: GenericOp,
    ty: &LlvmType,
) -> Option<Simplified> {
    for (first, second) in [(left, right), (right, left)] {
        let addition = binary_operands(sx, first, GenericOp::Add);
        let difference = binary_operands(sx, second, GenericOp::Sub);
        let (Some((x, c1)), Some((c2, y))) = (addition, difference) else {
            continue;
        };
        let (constant1, constant2) = (as_constant(sx, &c1), as_constant(sx, &c2));
        let (Some(constant1), Some(constant2)) = (constant1, constant2) else {
            continue;
        };
        if !same(sx, &x, &y) {
            continue;
        }
        let (value1, value2) = (splat_of(&constant1), splat_of(&constant2));
        if let (Some(bits), Some(value1), Some(value2)) = (element_bits(ty), value1, value2)
            && (value1 ^ value2) == mask(bits)
        {
            return Some(Term::Const(if name == GenericOp::And {
                zero(ty)
            } else {
                all_ones(ty)
            }));
        }
    }
    None
}

/// `(A ^ C) op (A ^ ~C)` with a scalar or splat constant C.
fn complementary_xors(sx: &Sx<'_>, left: &Term, right: &Term, ty: &LlvmType) -> bool {
    let first = binary_operands(sx, left, GenericOp::Xor);
    let second = binary_operands(sx, right, GenericOp::Xor);
    let (Some(first), Some(second)) = (first, second) else {
        return false;
    };
    if !same(sx, &first.0, &second.0) {
        return false;
    }
    let (c1, c2) = (splat(sx, &first.1), splat(sx, &second.1));
    match (element_bits(ty), c1, c2) {
        (Some(bits), Some(c1), Some(c2)) => (c1 ^ c2) == mask(bits),
        _ => false,
    }
}

/// An `icmp`, or `trunc nuw A to i1`, which is `A != 0`.
fn comparison_like(sx: &Sx<'_>, term: &Term) -> Option<(Predicate, Term, Term)> {
    if let Some(found) = comparison(sx, term, GenericOp::Icmp) {
        return Some(found);
    }
    let truncation = producer(sx, term, GenericOp::Trunc)?;
    if property_flags(sx, Props::Op(truncation)) & FLAG_NUW != 0 {
        let element = term_type(sx, term).map(|ty| scalar(&ty).clone());
        let source = operand(sx, truncation, 0);
        let source_type = term_type(sx, &source);
        if element == Some(LlvmType::Integer(1))
            && let Some(source_type) = source_type
        {
            return Some((Predicate::Ne, source, Term::Const(zero(&source_type))));
        }
    }
    None
}

/// bitops.equality-substitution: LLVM's simplifyAndOrWithICmpEq. Where `left` compares A and B
/// for equality, `right` is evaluated with one substituted for the other, without undef
/// refinement.
fn with_equality(
    sx: &mut Sx<'_>,
    name: GenericOp,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let (predicate, a, b) = comparison_like(sx, left)?;
    if !matches!(predicate, Predicate::Eq | Predicate::Ne) {
        return None;
    }
    let (absorber, identity) = if name == GenericOp::And {
        (zero(ty), all_ones(ty))
    } else {
        (all_ones(ty), zero(ty))
    };
    let (absorber, identity) = (Term::Const(absorber), Term::Const(identity));
    let saved = sx.use_undef;
    sx.use_undef = false;
    let mut outcome = None;
    for (old, new) in [(&a, &b), (&b, &a)] {
        let recurse = sx.recurse;
        let Some(result) =
            simplify_with_replaced(sx, right, &[(old.clone(), new.clone())], recurse, true)
        else {
            continue;
        };
        let expected = if name == GenericOp::And {
            Predicate::Eq
        } else {
            Predicate::Ne
        };
        if predicate == expected {
            if same(sx, &result, &absorber) {
                outcome = Some(absorber);
            } else if same(sx, &result, &identity) {
                outcome = Some(left.clone());
            }
            break;
        }
        if same(sx, &result, &absorber) {
            outcome = Some(right.clone());
        }
        break;
    }
    sx.use_undef = saved;
    outcome
}

/// bitops.mul-overflow: `(X != 0) & overflow(X * Y)` is the overflow and `(X == 0) |
/// ~overflow(X * Y)` its negation, as a zero factor cannot overflow (LLVM's
/// isCheckForZeroAndMulWithOverflow).
fn overflow_check(sx: &Sx<'_>, left: &Term, right: &Term, conjunction: bool) -> bool {
    let Some((predicate, x, zero_term)) = comparison(sx, left, GenericOp::Icmp) else {
        return false;
    };
    if !is_zero(sx, &zero_term) {
        return false;
    }
    if predicate
        != (if conjunction {
            Predicate::Ne
        } else {
            Predicate::Eq
        })
    {
        return false;
    }
    let mut flag = right.clone();
    if !conjunction {
        let Some(negated) = not_operand(sx, right, false) else {
            return false;
        };
        flag = negated;
    }
    let Some(extract) = producer(sx, &flag, GenericOp::ExtractValue) else {
        return false;
    };
    let GenericProps::Indices(record) = sx.generic(extract) else {
        panic!("extractvalue without indices");
    };
    if record.indices != [1] {
        return false;
    }
    let Some((name, arguments)) = intrinsic(sx, &operand(sx, extract, 0)) else {
        return false;
    };
    if !matches!(
        name.as_str(),
        "llvm.umul.with.overflow" | "llvm.smul.with.overflow"
    ) {
        return false;
    }
    arguments
        .iter()
        .take(2)
        .any(|&argument| same(sx, &Term::Value(argument), &x))
}

/// bitops.cmp.sub-zero, sub-range and zero-range: LLVM's simplifyUnsignedRangeCheck.
fn unsigned_range_check(
    sx: &Sx<'_>,
    zero_compare: &Term,
    unsigned_compare: &Term,
    conjunction: bool,
) -> Option<Simplified> {
    let found = comparison(sx, zero_compare, GenericOp::Icmp);
    let other = comparison(sx, unsigned_compare, GenericOp::Icmp);
    let (Some((equality, y, zero_term)), Some((predicate, p, q))) = (found, other) else {
        return None;
    };
    if !is_zero(sx, &zero_term) {
        return None;
    }
    if !matches!(equality, Predicate::Eq | Predicate::Ne) {
        return None;
    }
    let ty = term_type(sx, unsigned_compare)?;
    let pick = |first: bool| {
        Some(if first {
            zero_compare.clone()
        } else {
            unsigned_compare.clone()
        })
    };
    if let Some((a, b)) = binary_operands(sx, &y, GenericOp::Sub) {
        let mut relation = None;
        if same(sx, &p, &a) && same(sx, &q, &b) {
            relation = Some(predicate);
        } else if same(sx, &p, &b) && same(sx, &q, &a) {
            relation = Some(swapped(predicate));
        }
        if let Some(relation) = relation
            && is_unsigned(relation)
        {
            let inclusive = matches!(relation, Predicate::Uge | Predicate::Ule);
            if inclusive && equality == Predicate::Ne && !conjunction {
                return Some(Term::Const(boolean(&ty, true)));
            }
            if !inclusive && equality == Predicate::Eq && conjunction {
                return Some(Term::Const(boolean(&ty, false)));
            }
            if equality == Predicate::Ne && !inclusive {
                return pick(!conjunction);
            }
            if equality == Predicate::Eq && inclusive {
                return pick(conjunction);
            }
        }
        let mut relation = None;
        if same(sx, &p, &y) && same(sx, &q, &a) {
            relation = Some(predicate);
        } else if same(sx, &p, &a) && same(sx, &q, &y) {
            relation = Some(swapped(predicate));
        }
        if let Some(relation) = relation
            && is_known_nonzero(sx, &b, 0)
        {
            if relation == Predicate::Uge && conjunction && equality == Predicate::Ne {
                return Some(unsigned_compare.clone());
            }
            if relation == Predicate::Ult && !conjunction && equality == Predicate::Eq {
                return Some(unsigned_compare.clone());
            }
        }
    }
    let (x, relation) = if same(sx, &q, &y) && is_unsigned(predicate) {
        (p, predicate)
    } else if same(sx, &p, &y) && is_unsigned(predicate) {
        (q, swapped(predicate))
    } else {
        return None;
    };
    if relation == Predicate::Ugt && equality == Predicate::Eq && is_known_nonzero(sx, &x, 0) {
        return pick(conjunction);
    }
    if relation == Predicate::Ule && equality == Predicate::Ne && is_known_nonzero(sx, &x, 0) {
        return pick(!conjunction);
    }
    if relation == Predicate::Ult && equality == Predicate::Ne {
        return pick(!conjunction);
    }
    if relation == Predicate::Uge && equality == Predicate::Eq {
        return pick(conjunction);
    }
    if relation == Predicate::Ult && equality == Predicate::Eq && conjunction {
        return Some(Term::Const(boolean(&ty, false)));
    }
    if relation == Predicate::Uge && equality == Predicate::Ne && !conjunction {
        return Some(Term::Const(boolean(&ty, true)));
    }
    None
}

/// bitops.cmp.constant-ranges: LLVM's simplifyAndOrOfICmpsWithConstants.
fn constant_regions(
    sx: &Sx<'_>,
    first: &Term,
    second: &Term,
    conjunction: bool,
) -> Option<Simplified> {
    let left = comparison(sx, first, GenericOp::Icmp)?;
    let right = comparison(sx, second, GenericOp::Icmp)?;
    if !same(sx, &left.1, &right.1) {
        return None;
    }
    let (c0, c1) = (splat(sx, &left.2), splat(sx, &right.2));
    let bits = term_type(sx, &left.1).and_then(|ty| element_bits(&ty));
    let result_type = term_type(sx, first);
    let (Some(c0), Some(c1), Some(bits), Some(result_type)) = (c0, c1, bits, result_type) else {
        return None;
    };
    let range0 = exact_icmp_region(left.0, bits, &c0);
    let range1 = exact_icmp_region(right.0, bits, &c1);
    if conjunction && range0.intersect(&range1).is_empty() {
        return Some(Term::Const(boolean(&result_type, false)));
    }
    if !conjunction && range0.union(&range1).is_full() {
        return Some(Term::Const(boolean(&result_type, true)));
    }
    if range0.contains(&range1) {
        return Some(if conjunction { second } else { first }.clone());
    }
    if range1.contains(&range0) {
        return Some(if conjunction { first } else { second }.clone());
    }
    None
}

/// bitops.cmp.ctpop: LLVM's simplifyAndOrOfICmpsWithCtpop.
fn ctpop_check(sx: &Sx<'_>, first: &Term, second: &Term, conjunction: bool) -> Option<Simplified> {
    let left = comparison(sx, first, GenericOp::Icmp)?;
    let right = comparison(sx, second, GenericOp::Icmp)?;
    let (name, arguments) = intrinsic(sx, &left.1)?;
    let constant = splat(sx, &left.2);
    if name != "llvm.ctpop"
        || constant.is_none_or(|c| c.is_zero())
        || !same(sx, &right.1, &Term::Value(arguments[0]))
        || !is_zero(sx, &right.2)
    {
        return None;
    }
    if !conjunction && left.0 == Predicate::Eq && right.0 == Predicate::Ne {
        return Some(second.clone());
    }
    if conjunction && left.0 == Predicate::Ne && right.0 == Predicate::Eq {
        return Some(second.clone());
    }
    None
}

/// bitops.cmp.add-bound: LLVM's simplifyAndOfICmpsWithAdd and simplifyOrOfICmpsWithAdd.
fn add_bound(sx: &Sx<'_>, first: &Term, second: &Term, conjunction: bool) -> Option<Simplified> {
    let left = comparison(sx, first, GenericOp::Icmp);
    let right = comparison(sx, second, GenericOp::Icmp);
    let result_type = term_type(sx, first);
    let (Some(left), Some(right)) = (left, right) else {
        return None;
    };
    if result_type.as_ref().is_some_and(LlvmType::is_vector) {
        return None;
    }
    let addition = producer(sx, &left.1, GenericOp::Add)?;
    let result_type = result_type?;
    let (v, c0_term) = (operand(sx, addition, 0), operand(sx, addition, 1));
    let (c0, c1) = (splat(sx, &c0_term), splat(sx, &left.2));
    let bits = integer_bits(sx, &left.1);
    let (Some(c0), Some(c1), Some(bits)) = (c0, c1, bits) else {
        return None;
    };
    if !same(sx, &right.1, &v) || !same(sx, &right.2, &c0_term) {
        return None;
    }
    let flags = property_flags(sx, Props::Op(addition));
    let (nsw, nuw) = (flags & FLAG_NSW != 0, flags & FLAG_NUW != 0);
    let delta = (&c1 - &c0) & mask(bits);
    let positive = signed_low_bits(&c0, bits).is_positive();
    let (p0, p1) = (left.0, right.0);
    let delta_is = |value: u32| delta == BigInt::from(value);
    use Predicate::*;
    if conjunction {
        if positive {
            if delta_is(2) && p1 == Sgt && (p0 == Ult || (p0 == Slt && nsw)) {
                return Some(Term::Const(boolean(&result_type, false)));
            }
            if delta_is(1) && p1 == Sgt && (p0 == Ule || (p0 == Sle && nsw)) {
                return Some(Term::Const(boolean(&result_type, false)));
            }
        }
        if !c0.is_zero()
            && nuw
            && p1 == Ugt
            && ((delta_is(2) && p0 == Ult) || (delta_is(1) && p0 == Ule))
        {
            return Some(Term::Const(boolean(&result_type, false)));
        }
        return None;
    }
    if positive {
        if delta_is(2) && p1 == Sle && (p0 == Uge || (p0 == Sge && nsw)) {
            return Some(Term::Const(boolean(&result_type, true)));
        }
        if delta_is(1) && p1 == Sle && (p0 == Ugt || (p0 == Sgt && nsw)) {
            return Some(Term::Const(boolean(&result_type, true)));
        }
    }
    if !c0.is_zero()
        && nuw
        && p1 == Ule
        && ((delta_is(2) && p0 == Uge) || (delta_is(1) && p0 == Ugt))
    {
        return Some(Term::Const(boolean(&result_type, true)));
    }
    None
}

fn integer_bits(sx: &Sx<'_>, term: &Term) -> Option<u32> {
    element_bits(&term_type(sx, term)?)
}

const CASTS: [GenericOp; 4] = [
    GenericOp::Trunc,
    GenericOp::Zext,
    GenericOp::Sext,
    GenericOp::Bitcast,
];

/// LLVM's simplifyAndOrOfCmps; through equal casts of the operands only a constant result goes
/// (bitops.cmp.cast-constant).
fn and_or_of_comparisons(
    sx: &mut Sx<'_>,
    left: &Term,
    right: &Term,
    conjunction: bool,
) -> Option<Simplified> {
    let mut cast = None;
    let outer_type = term_type(sx, left);
    let (mut left, mut right) = (left.clone(), right.clone());
    for name in CASTS {
        let first = producer(sx, &left, name);
        let second = producer(sx, &right, name);
        if let (Some(first), Some(second)) = (first, second) {
            let first = operand(sx, first, 0);
            let second = operand(sx, second, 0);
            if term_type(sx, &first) == term_type(sx, &second) {
                cast = Some(name);
                (left, right) = (first, second);
                break;
            }
        }
    }
    let mut result = and_or_of_fcmps(sx, &left, &right, conjunction);
    if result.is_none()
        && (comparison(sx, &left, GenericOp::Icmp).is_none()
            || comparison(sx, &right, GenericOp::Icmp).is_none())
    {
        return None;
    }
    for (first, second) in [(&left, &right), (&right, &left)] {
        if result.is_none() {
            result = unsigned_range_check(sx, first, second, conjunction);
        }
    }
    if result.is_none() {
        result = constant_regions(sx, &left, &right, conjunction);
    }
    for (first, second) in [(&left, &right), (&right, &left)] {
        if result.is_none() {
            result = ctpop_check(sx, first, second, conjunction);
        }
    }
    for (first, second) in [(&left, &right), (&right, &left)] {
        if result.is_none() {
            result = add_bound(sx, first, second, conjunction);
        }
    }
    let (Some(result), Some(cast)) = (&result, cast) else {
        return result;
    };
    let constant = as_constant(sx, result)?;
    let outer_type = outer_type?;
    fold_cast(cast, &constant, &outer_type).map(Term::Const)
}

/// LLVM's simplifyAndCommutative: bitops.and.logic, the overflow check, the power-of-two rows
/// of bitops.and.power2 and equality substitution.
fn and_commutative(
    sx: &mut Sx<'_>,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    // ~A & A
    if is_not_of(sx, left, right) {
        return Some(Term::Const(zero(ty)));
    }
    // (A | ?) & A
    if pairs(sx, left, GenericOp::Or)
        .iter()
        .any(|(a, _)| same(sx, a, right))
    {
        return Some(right.clone());
    }
    // (X | ~Y) & (X | Y)
    for (x, maybe_not) in pairs(sx, left, GenericOp::Or) {
        if let Some(y) = not_operand(sx, &maybe_not, false)
            && either_order(sx, right, GenericOp::Or, &x, &y)
        {
            return Some(x);
        }
    }
    if overflow_check(sx, left, right, true) {
        return Some(right.clone());
    }
    // -A & A, (A - 1) & A for a power of two or zero A
    if let Some(negated) = producer(sx, left, GenericOp::Sub)
        && is_zero(sx, &operand(sx, negated, 0))
        && same(sx, &operand(sx, negated, 1), right)
        && is_known_power_of_two(sx, right, true, 0)
    {
        return Some(right.clone());
    }
    if let Some((first, second)) = binary_operands(sx, left, GenericOp::Add)
        && same(sx, &first, right)
        && is_all_ones(sx, &second)
        && is_known_power_of_two(sx, right, true, 0)
    {
        return Some(Term::Const(zero(ty)));
    }
    // (x << N) & ((x << M) - 1) with N >= M
    let shift = producer(sx, left, GenericOp::Shl);
    let decrement = binary_operands(sx, right, GenericOp::Add);
    if let (Some(shift), Some(decrement)) = (shift, decrement)
        && is_all_ones(sx, &decrement.1)
    {
        let other = producer(sx, &decrement.0, GenericOp::Shl);
        let x = operand(sx, shift, 0);
        let n = splat(sx, &operand(sx, shift, 1));
        let mut m = None;
        if let Some(other) = other
            && same(sx, &operand(sx, other, 0), &x)
        {
            m = splat(sx, &operand(sx, other, 1));
        }
        if let (Some(n), Some(m)) = (n, m)
            && n >= m
            && is_known_power_of_two(sx, &x, true, 0)
        {
            return Some(Term::Const(zero(ty)));
        }
    }
    with_equality(sx, GenericOp::And, left, right, ty)
}

/// bitops.and.shift-mask: a mask that keeps every bit a shift may leave.
fn shift_mask(sx: &Sx<'_>, left: &Term, right: &Term) -> Option<Simplified> {
    let mask_value = splat(sx, right)?;
    let bits = integer_bits(sx, right)?;
    let full = mask(bits);
    for name in [GenericOp::Shl, GenericOp::Lshr] {
        let Some(shift) = producer(sx, left, name) else {
            continue;
        };
        let Some(amount) = splat(sx, &operand(sx, shift, 1)) else {
            continue;
        };
        if amount >= BigInt::from(bits) {
            continue;
        }
        let amount = amount.to_u32().expect("a shift amount below the width");
        let inverted = &full ^ &mask_value;
        if name == GenericOp::Shl && (&inverted >> amount).is_zero() {
            return Some(left.clone());
        }
        if name == GenericOp::Lshr && ((&inverted << amount) & &full).is_zero() {
            return Some(left.clone());
        }
    }
    None
}

/// The last row of bitops.and.power2: `(P - 1) & 2^K` is 0 for a power of two P that cannot
/// exceed 2^K.
fn bounded_power(sx: &Sx<'_>, left: &Term, right: &Term, ty: &LlvmType) -> Option<Simplified> {
    let power = splat(sx, right)?;
    if power.is_zero() || !(&power & (&power - 1u8)).is_zero() {
        return None;
    }
    let (base, decrement) = binary_operands(sx, left, GenericOp::Add)?;
    if !is_all_ones(sx, &decrement) || !is_known_power_of_two(sx, &base, false, 0) {
        return None;
    }
    let known = known_bits(sx, &base, 0);
    if let Some(known) = known
        && power.bits() >= known.maximum().bits()
    {
        return Some(Term::Const(zero(ty)));
    }
    None
}

/// bitops.and.extract-field: `((X << A) | Y) & Mask` is Y or X << A if the mask takes all bits
/// of one and none of the other.
fn extract_field(sx: &Sx<'_>, left: &Term, right: &Term) -> Option<Simplified> {
    let mask_value = splat(sx, right)?;
    let bits = integer_bits(sx, right)?;
    for (shifted, y) in pairs(sx, left, GenericOp::Or) {
        let Some(shift) = producer(sx, &shifted, GenericOp::Shl) else {
            continue;
        };
        if property_flags(sx, Props::Op(shift)) & FLAG_NUW == 0 {
            continue;
        }
        let Some(amount) = splat(sx, &operand(sx, shift, 1)) else {
            continue;
        };
        let count = amount.min(BigInt::from(bits)).to_u32().expect("a width");
        let y_known = known_bits(sx, &y, 0);
        let x_known = known_bits(sx, &operand(sx, shift, 0), 0);
        let (Some(y_known), Some(x_known)) = (y_known, x_known) else {
            continue;
        };
        let y_width = y_known.count_max_active_bits();
        if y_width > count {
            continue;
        }
        let x_width = x_known.count_max_active_bits();
        let full = mask(bits);
        let y_bits = mask(y_width);
        let x_bits = (mask(x_width) << count) & &full;
        if (&y_bits & !&mask_value).is_zero() && (&x_bits & &mask_value).is_zero() {
            return Some(y);
        }
        if (&x_bits & !&mask_value).is_zero() && (&y_bits & &mask_value).is_zero() {
            return Some(shifted);
        }
    }
    None
}

/// bitops.boolean-implication.
fn implication(
    sx: &Sx<'_>,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    conjunction: bool,
) -> Option<Simplified> {
    if !is_boolean(ty) {
        return None;
    }
    for (premise, conclusion) in [(left, right), (right, left)] {
        let Some(implied) = implied_value(sx, premise, conclusion, conjunction, 0) else {
            continue;
        };
        if conjunction {
            return Some(if implied {
                premise.clone()
            } else {
                Term::Const(boolean(ty, false))
            });
        }
        return Some(if !implied {
            premise.clone()
        } else {
            Term::Const(boolean(ty, true))
        });
    }
    None
}

/// The select `term` is, if it is one: condition, true value, false value.
fn select_operands(sx: &Sx<'_>, term: &Term) -> Option<(Term, Term, Term)> {
    let select = producer(sx, term, GenericOp::Select)?;
    Some((
        operand(sx, select, 0),
        operand(sx, select, 1),
        operand(sx, select, 2),
    ))
}

/// bitops.md for AND, in the order of LLVM's simplifyAndInst.
pub fn simplify_and(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::And, operands, ty);
    if folded.is_some() {
        return folded;
    }
    let (left, right) = (&left, &right);
    // bitops.basic
    if is_poison(sx, right) {
        return Some(right.clone());
    }
    if undef(sx, right) {
        return Some(Term::Const(zero(ty)));
    }
    if same(sx, left, right) {
        return Some(left.clone());
    }
    if is_zero(sx, right) {
        return Some(Term::Const(zero(ty)));
    }
    if is_all_ones(sx, right) {
        return Some(left.clone());
    }
    let result =
        and_commutative(sx, left, right, ty).or_else(|| and_commutative(sx, right, left, ty));
    if result.is_some() {
        return result;
    }
    let result = logic_of_add_sub(sx, left, right, GenericOp::And, ty)
        .or_else(|| shift_mask(sx, left, right))
        .or_else(|| bounded_power(sx, left, right, ty))
        .or_else(|| and_or_of_comparisons(sx, left, right, true))
        .or_else(|| simplify_associative(sx, GenericOp::And, left, right, ty));
    if result.is_some() {
        return result;
    }
    for inner in [GenericOp::Or, GenericOp::Xor] {
        let result = expand_commutative(sx, GenericOp::And, left, right, inner, ty);
        if result.is_some() {
            return result;
        }
    }
    if producer(sx, left, GenericOp::Select).is_some()
        || producer(sx, right, GenericOp::Select).is_some()
    {
        // bitops.select-absorb: A & (A && B)
        if is_boolean(ty) {
            for (this, other) in [(left, right), (right, left)] {
                if let Some((condition, _, false_value)) = select_operands(sx, other)
                    && same(sx, &condition, this)
                    && is_zero(sx, &false_value)
                {
                    return Some(other.clone());
                }
            }
        }
        let result = thread_over_select(sx, GenericOp::And, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    if phi_block(sx, left).is_some() || phi_block(sx, right).is_some() {
        let result = thread_over_phi(sx, GenericOp::And, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    let result = extract_field(sx, left, right);
    if result.is_some() {
        return result;
    }
    // bitops.and.logic: ((X | Y) ^ X) & ((X | Y) ^ Y)
    for (x, disjunction) in pairs(sx, left, GenericOp::Xor) {
        for (first, y) in pairs(sx, &disjunction, GenericOp::Or) {
            if same(sx, &first, &x) && either_order(sx, right, GenericOp::Xor, &disjunction, &y) {
                return Some(Term::Const(zero(ty)));
            }
        }
    }
    // (A ^ C) & (A ^ ~C)
    if complementary_xors(sx, left, right, ty) {
        return Some(Term::Const(zero(ty)));
    }
    let result = implication(sx, left, right, ty, true);
    if result.is_some() {
        return result;
    }
    if dominating_equal(sx, left, right) {
        return Some(right.clone());
    }
    None
}

/// bitops.or.logic and bitops.or.logical-complement: LLVM's simplifyOrLogic.
fn or_logic(sx: &Sx<'_>, x: &Term, y: &Term, ty: &LlvmType) -> Option<Simplified> {
    let ones = || Some(Term::Const(all_ones(ty)));
    // X | ~X, X | ~(X & ?)
    if let Some(inner) = not_operand(sx, y, false)
        && (same(sx, &inner, x)
            || pairs(sx, &inner, GenericOp::And)
                .iter()
                .any(|(a, _)| same(sx, a, x)))
    {
        return ones();
    }
    // X | (X & ?)
    if pairs(sx, y, GenericOp::And)
        .iter()
        .any(|(a, _)| same(sx, a, x))
    {
        return Some(x.clone());
    }
    // (A ^ B) | (A | B)
    if let Some((a, b)) = binary_operands(sx, x, GenericOp::Xor)
        && either_order(sx, y, GenericOp::Or, &a, &b)
    {
        return Some(y.clone());
    }
    // ~(A ^ B) | (A | B)
    let inverted = not_operand(sx, x, false);
    let inverted_xor = inverted
        .as_ref()
        .and_then(|inverted| binary_operands(sx, inverted, GenericOp::Xor));
    if let Some((a, b)) = &inverted_xor
        && either_order(sx, y, GenericOp::Or, a, b)
    {
        return ones();
    }
    // (A & ~B) | (A ^ B)
    for (a, maybe_not) in pairs(sx, x, GenericOp::And) {
        if let Some(b) = not_operand(sx, &maybe_not, false)
            && either_order(sx, y, GenericOp::Xor, &a, &b)
        {
            return Some(y.clone());
        }
    }
    // (~A ^ B) | (A & B)
    for (maybe_not, b) in pairs(sx, x, GenericOp::Xor) {
        if let Some(a) = not_operand(sx, &maybe_not, false)
            && either_order(sx, y, GenericOp::And, &a, &b)
        {
            return Some(x.clone());
        }
    }
    // (~A | B) | (A ^ B)
    for (maybe_not, b) in pairs(sx, x, GenericOp::Or) {
        if let Some(a) = not_operand(sx, &maybe_not, false)
            && either_order(sx, y, GenericOp::Xor, &a, &b)
        {
            return ones();
        }
    }
    // (~A & B) | ~(A | B), also of logical and/or
    let negated = not_operand(sx, y, false);
    for (name, other) in [
        (GenericOp::And, GenericOp::Or),
        (GenericOp::Select, GenericOp::Select),
    ] {
        let conjuncts = logical_pairs(sx, x, name, true);
        for (maybe_not, b) in conjuncts {
            let a = not_operand(sx, &maybe_not, false);
            let (Some(a), Some(negated)) = (a, &negated) else {
                continue;
            };
            let disjuncts = logical_pairs(sx, negated, other, false);
            if disjuncts.iter().any(|(p, q)| {
                (same(sx, p, &a) && same(sx, q, &b)) || (same(sx, p, &b) && same(sx, q, &a))
            }) {
                return Some(maybe_not);
            }
        }
    }
    // ~(A ^ B) | (A & B)
    if let Some((a, b)) = &inverted_xor
        && either_order(sx, y, GenericOp::And, a, b)
    {
        return Some(x.clone());
    }
    // ~(A & B) | (A ^ B)
    let inverted_and = inverted
        .as_ref()
        .and_then(|inverted| binary_operands(sx, inverted, GenericOp::And));
    if let Some((a, b)) = &inverted_and
        && either_order(sx, y, GenericOp::Xor, a, b)
    {
        return Some(x.clone());
    }
    None
}

/// The operands of an `and`/`or`, or of the select spelling of a logical and (`select A, B,
/// false`) or or (`select A, true, B`), in both orders.
fn logical_pairs(
    sx: &Sx<'_>,
    term: &Term,
    name: GenericOp,
    conjunction: bool,
) -> Vec<(Term, Term)> {
    if name != GenericOp::Select {
        return pairs(sx, term, name);
    }
    let Some((condition, true_value, false_value)) = select_operands(sx, term) else {
        return Vec::new();
    };
    let ty = term_type(sx, term);
    let Some(ty) = ty else {
        return Vec::new();
    };
    if term_type(sx, &condition).as_ref() != Some(&ty) || !is_boolean(&ty) {
        return Vec::new();
    }
    if conjunction && is_zero(sx, &false_value) {
        return vec![
            (condition.clone(), true_value.clone()),
            (true_value, condition),
        ];
    }
    if !conjunction && splat(sx, &true_value).is_some_and(|v| v.is_one()) {
        return vec![
            (condition.clone(), false_value.clone()),
            (false_value, condition),
        ];
    }
    Vec::new()
}

/// bitops.or.masked-add: `((V + N) & ~C) | (V & C)` is V + N for a low mask C if N has no bits
/// in C.
fn masked_add(sx: &Sx<'_>, left: &Term, right: &Term) -> Option<Simplified> {
    let (a, c1_term) = binary_operands(sx, left, GenericOp::And)?;
    let (b, c2_term) = binary_operands(sx, right, GenericOp::And)?;
    let (c1, c2) = (splat(sx, &c1_term), splat(sx, &c2_term));
    let bits = term_type(sx, left).and_then(|ty| element_bits(&ty));
    let (Some(c1), Some(c2), Some(bits)) = (c1, c2, bits) else {
        return None;
    };
    let full = mask(bits);
    if c1 != (&full ^ &c2) {
        return None;
    }
    for (addition, base, low) in [(&a, &b, &c2), (&b, &a, &c1)] {
        if low.is_zero() || !(low & (low + 1u8)).is_zero() {
            continue;
        }
        for (v, n) in pairs(sx, addition, GenericOp::Add) {
            if same(sx, &v, base) {
                let known = known_bits(sx, &n, 0);
                if let Some(known) = known
                    && (BigInt::from(known.maximum()) & low).is_zero()
                {
                    return Some(addition.clone());
                }
            }
        }
    }
    None
}

/// bitops.or.rotate-ones: `(-1 << X) | (-1 >> (C - X))` with C at most the width is all ones.
fn rotated_ones(sx: &Sx<'_>, left: &Term, right: &Term, ty: &LlvmType) -> Option<Simplified> {
    let bits = integer_bits(sx, left)?;
    for (first, second) in [(left, right), (right, left)] {
        let high = producer(sx, first, GenericOp::Shl);
        let low = producer(sx, second, GenericOp::Lshr);
        let (Some(high), Some(low)) = (high, low) else {
            continue;
        };
        if !is_all_ones(sx, &operand(sx, high, 0)) || !is_all_ones(sx, &operand(sx, low, 0)) {
            continue;
        }
        let (x, y) = (operand(sx, high, 1), operand(sx, low, 1));
        for (amount, other) in [(&x, &y), (&y, &x)] {
            if let Some((constant, subtrahend)) = binary_operands(sx, amount, GenericOp::Sub)
                && same(sx, &subtrahend, other)
                && splat(sx, &constant).is_some_and(|c| c <= BigInt::from(bits))
            {
                return Some(Term::Const(all_ones(ty)));
            }
        }
    }
    None
}

/// bitops.or.funnel-shift: `(fshl X, ?, S) | (X << S)` is the funnel shift, as is `(fshr ?, X,
/// S) | (X >> S)`.
fn funnel_part(sx: &Sx<'_>, left: &Term, right: &Term) -> Option<Simplified> {
    for (funnel, shift) in [(left, right), (right, left)] {
        let Some((name, arguments)) = intrinsic(sx, funnel) else {
            continue;
        };
        if arguments.len() < 3 {
            continue;
        }
        let (a, b, amount) = (
            Term::Value(arguments[0]),
            Term::Value(arguments[1]),
            Term::Value(arguments[2]),
        );
        let (plain, value) = match name.as_str() {
            "llvm.fshl" => (producer(sx, shift, GenericOp::Shl), a),
            "llvm.fshr" => (producer(sx, shift, GenericOp::Lshr), b),
            _ => continue,
        };
        if let Some(plain) = plain
            && same(sx, &operand(sx, plain, 0), &value)
            && same(sx, &operand(sx, plain, 1), &amount)
        {
            return Some(funnel.clone());
        }
    }
    None
}

/// bitops.md for OR, in the order of LLVM's simplifyOrInst.
pub fn simplify_or(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::Or, operands, ty);
    if folded.is_some() {
        return folded;
    }
    let (left, right) = (&left, &right);
    // bitops.basic
    if is_poison(sx, right) {
        return Some(right.clone());
    }
    if undef(sx, right) || is_all_ones(sx, right) {
        return Some(Term::Const(all_ones(ty)));
    }
    if same(sx, left, right) || is_zero(sx, right) {
        return Some(left.clone());
    }
    let result = or_logic(sx, left, right, ty)
        .or_else(|| or_logic(sx, right, left, ty))
        .or_else(|| logic_of_add_sub(sx, left, right, GenericOp::Or, ty))
        .or_else(|| rotated_ones(sx, left, right, ty))
        .or_else(|| funnel_part(sx, left, right))
        .or_else(|| with_equality(sx, GenericOp::Or, left, right, ty))
        .or_else(|| with_equality(sx, GenericOp::Or, right, left, ty))
        .or_else(|| and_or_of_comparisons(sx, left, right, false));
    if result.is_some() {
        return result;
    }
    if overflow_check(sx, left, right, false) {
        return Some(right.clone());
    }
    if overflow_check(sx, right, left, false) {
        return Some(left.clone());
    }
    let result = simplify_associative(sx, GenericOp::Or, left, right, ty);
    if result.is_some() {
        return result;
    }
    let result = expand_commutative(sx, GenericOp::Or, left, right, GenericOp::And, ty);
    if result.is_some() {
        return result;
    }
    if producer(sx, left, GenericOp::Select).is_some()
        || producer(sx, right, GenericOp::Select).is_some()
    {
        // bitops.select-absorb: A | (A || B)
        if is_boolean(ty) {
            for (this, other) in [(left, right), (right, left)] {
                if let Some((condition, true_value, _)) = select_operands(sx, other)
                    && same(sx, &condition, this)
                    && splat(sx, &true_value).is_some_and(|v| v.is_one())
                {
                    return Some(other.clone());
                }
            }
        }
        let result = thread_over_select(sx, GenericOp::Or, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    let result = masked_add(sx, left, right);
    if result.is_some() {
        return result;
    }
    if phi_block(sx, left).is_some() || phi_block(sx, right).is_some() {
        let result = thread_over_phi(sx, GenericOp::Or, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    // (A ^ C) | (A ^ ~C)
    if complementary_xors(sx, left, right, ty) {
        return Some(Term::Const(all_ones(ty)));
    }
    let result = implication(sx, left, right, ty, false);
    if result.is_some() {
        return result;
    }
    if dominating_equal(sx, left, right) {
        return Some(right.clone());
    }
    None
}

/// bitops.xor.logic: `(~X & Y) ^ (X | Y)` is X and `((N := ~X) | Y) ^ (X & Y)` is N, with the
/// inner operations commuted either way.
fn and_or_not(sx: &Sx<'_>, left: &Term, right: &Term) -> Option<Simplified> {
    for (maybe_not, y) in pairs(sx, left, GenericOp::And) {
        if let Some(x) = not_operand(sx, &maybe_not, false)
            && either_order(sx, right, GenericOp::Or, &x, &y)
        {
            return Some(x);
        }
    }
    for (maybe_not, y) in pairs(sx, left, GenericOp::Or) {
        // The NOT is returned, so its all-ones operand must be complete.
        if let Some(x) = not_operand(sx, &maybe_not, true)
            && either_order(sx, right, GenericOp::And, &x, &y)
        {
            return Some(maybe_not);
        }
    }
    None
}

/// `bitops.constant`, `bitops.basic`, `bitops.xor.logic`, `bitops.addsub-complement`,
/// `bitops.reassociate`, `bitops.dominating-equality` and `bitops.xor.masked-sub` for XOR.
pub fn simplify_xor(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::Xor, operands, ty);
    if folded.is_some() {
        return folded;
    }
    let (left, right) = (&left, &right);
    // bitops.basic: X ^ poison, X ^ undef, X ^ 0, X ^ X
    if is_poison(sx, right) || undef(sx, right) {
        return Some(right.clone());
    }
    if is_zero(sx, right) {
        return Some(left.clone());
    }
    if same(sx, left, right) {
        return Some(Term::Const(zero(ty)));
    }
    // bitops.xor.logic: X ^ ~X
    if is_not_of(sx, left, right) || is_not_of(sx, right, left) {
        return Some(Term::Const(all_ones(ty)));
    }
    let result = and_or_not(sx, left, right).or_else(|| and_or_not(sx, right, left));
    if result.is_some() {
        return result;
    }
    let result = logic_of_add_sub(sx, left, right, GenericOp::Xor, ty);
    if result.is_some() {
        return result;
    }
    let result = simplify_associative(sx, GenericOp::Xor, left, right, ty);
    if result.is_some() {
        return result;
    }
    if dominating_equal(sx, left, right) {
        return Some(Term::Const(zero(ty)));
    }
    // bitops.xor.masked-sub: (sub nuw C, X) ^ C for a low-bit mask C
    if let Some(difference) = producer(sx, left, GenericOp::Sub)
        && property_flags(sx, Props::Op(difference)) & FLAG_NUW != 0
        && same(sx, &operand(sx, difference, 0), right)
        && let Some(mask_value) = splat(sx, right)
        && !mask_value.is_zero()
        && (&mask_value & (&mask_value + 1u8)).is_zero()
    {
        return Some(operand(sx, difference, 1));
    }
    None
}
