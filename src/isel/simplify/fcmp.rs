//! fcmp.md: the rules of `fcmp`, and the floating comparisons of bitops.md (Python's
//! `isel/simplify/fcmp.py`).
//!
//! [`simplify_fcmp`] is LLVM 23's simplifyFCmpInst: constant folding, the trivial predicates,
//! poison and undef operands, self comparisons, known NaN facts, dominating conditions, class
//! tests against a constant (fcmpToClassTest without looking through `fabs`), negative and zero
//! bounds, numeric min/max against a bound, and threading over selects and PHIs.
//! [`and_or_of_fcmps`] is simplifyAndOrOfFCmps for the `and`/`or` rules. Predicates use LLVM's
//! encoding ([`fp_mask`]).
use super::conditions::{comparison, dominating_condition};
use super::constant::{C, Const};
use super::context::{
    FLAG_NNAN, IntLane, Props, Simplified, Sx, Term, as_constant, constant_elements, int_constant,
    intrinsic, phi_block, producer, property_flags, property_predicate, same, term_type, undef,
};
use super::floating::{
    FC_ALL, FC_NAN, FC_NEG_INF, FC_NEG_NORMAL, FC_NEG_SUBNORMAL, FC_POS_INF, FC_POS_NORMAL,
    FC_POS_SUBNORMAL, FC_ZERO, FloatClass, Fraction, decode_value, float_format, fp_class,
    fp_splat, is_any_zero, is_positive_zero, sign_bit,
};
use super::icmp::{boolean, thread_over_phi, thread_over_select};
use super::predicates::{
    FP_EQUAL, FP_GREATER, FP_LESS, FP_UNORDERED, fp_inverse, fp_mask, fp_swapped, fp_unordered,
};
use crate::llvm_ir::floating::BinaryFormat as Format;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use std::cmp::Ordering;

use Predicate::*;

const ORDERED: [Predicate; 7] = [Oeq, Ogt, Oge, Olt, Ole, One, Ord];
const UNORDERED: [Predicate; 7] = [Uno, Ueq, Ugt, Uge, Ult, Ule, Une];

/// Python's `predicate in FP_MASK`.
fn is_fp_predicate(predicate: Predicate) -> bool {
    !matches!(predicate, Eq | Ne | Slt | Sgt | Sle | Sge)
}

fn truth(ty: &LlvmType, value: bool) -> Option<Simplified> {
    Some(Term::Const(boolean(ty, value)))
}

// Constant folding

/// How two encodings compare, as one of the FP_* outcome bits.
fn outcome(fmt: Format, left: u128, right: u128) -> u8 {
    let a = decode_value(fmt, left);
    let b = decode_value(fmt, right);
    if a.float_class == FloatClass::Nan || b.float_class == FloatClass::Nan {
        return FP_UNORDERED;
    }
    let x = extended(a.float_class, a.negative, &a.magnitude);
    let y = extended(b.float_class, b.negative, &b.magnitude);
    match x.cmp(&y) {
        Ordering::Equal => FP_EQUAL,
        Ordering::Greater => FP_GREATER,
        Ordering::Less => FP_LESS,
    }
}

/// An ordering key over the extended reals; zeros of both signs equal.
fn extended(kind: FloatClass, negative: bool, magnitude: &Fraction) -> (i8, Fraction) {
    if kind == FloatClass::Infinity {
        return (if negative { -1 } else { 1 }, Fraction::zero());
    }
    (
        0,
        if negative {
            magnitude.neg()
        } else {
            magnitude.clone()
        },
    )
}

pub(crate) fn holds(predicate: Predicate, fmt: Format, left: u128, right: u128) -> bool {
    fp_mask(predicate) & outcome(fmt, left, right) != 0
}

fn fold_lane(predicate: Predicate, fmt: Format, left: &C, right: &C) -> Option<IntLane> {
    if left.is_poison() || right.is_poison() {
        return Some(IntLane::Poison);
    }
    if left.is_undef_or_poison() || right.is_undef_or_poison() {
        return Some(IntLane::Int(BigInt::from(u8::from(fp_unordered(
            predicate,
        )))));
    }
    if let (Const::Fp { bits: a, .. }, Const::Fp { bits: b, .. }) = (&**left, &**right) {
        return Some(IntLane::Int(BigInt::from(u8::from(holds(
            predicate, fmt, *a, *b,
        )))));
    }
    None
}

/// ConstantFoldCompareInstruction of a floating comparison.
pub fn fold_fcmp(predicate: Predicate, left: &C, right: &C, ty: &LlvmType) -> Option<C> {
    if predicate == FcmpFalse {
        return Some(boolean(ty, false));
    }
    if predicate == FcmpTrue {
        return Some(boolean(ty, true));
    }
    let fmt = float_format(left.ty())?;
    if left.is_poison() || right.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    let LlvmType::Vector { scalable, .. } = left.ty() else {
        let lane = fold_lane(predicate, fmt, left, right)?;
        return Some(int_constant(&[lane], ty));
    };
    if *scalable {
        return None;
    }
    if left.is_undef_or_poison() || right.is_undef_or_poison() {
        return Some(boolean(ty, fp_unordered(predicate)));
    }
    let left_lanes = constant_elements(left)?;
    let right_lanes = constant_elements(right)?;
    assert_eq!(
        left_lanes.len(),
        right_lanes.len(),
        "ValueError: zip() arguments differ in length"
    );
    let mut lanes = Vec::new();
    for (a, b) in left_lanes.iter().zip(&right_lanes) {
        lanes.push(fold_lane(predicate, fmt, a, b)?);
    }
    Some(int_constant(&lanes, ty))
}

// Class tests

/// The classes `fcmp predicate X, 0.0` holds for, in IEEE mode.
fn zero_test(predicate: Predicate) -> u32 {
    let negative = FC_NEG_INF | FC_NEG_NORMAL | FC_NEG_SUBNORMAL;
    let positive = FC_POS_INF | FC_POS_NORMAL | FC_POS_SUBNORMAL;
    let ordered = [
        (FP_EQUAL, FC_ZERO),
        (FP_LESS, negative),
        (FP_GREATER, positive),
    ];
    let mask = fp_mask(predicate);
    let mut result = if mask & FP_UNORDERED != 0 { FC_NAN } else { 0 };
    for (outcome, classes) in ordered {
        if mask & outcome != 0 {
            result |= classes;
        }
    }
    result
}

/// The classes `fcmp predicate X, +-inf` holds for.
fn infinity_test(predicate: Predicate, negative: bool) -> u32 {
    let infinity = if negative { FC_NEG_INF } else { FC_POS_INF };
    let rest = FC_ALL & !FC_NAN & !infinity;
    let mask = fp_mask(predicate);
    let mut result = if mask & FP_UNORDERED != 0 { FC_NAN } else { 0 };
    if mask & FP_EQUAL != 0 {
        result |= infinity;
    }
    // Everything else is greater than -inf, less than +inf.
    if mask & (if negative { FP_GREATER } else { FP_LESS }) != 0 {
        result |= rest;
    }
    result
}

/// fcmpToClassTest without looking through `fabs`: the classes of X for which `fcmp predicate
/// X, C` holds, if they decide it exactly.
pub(crate) fn class_test(predicate: Predicate, fmt: Format, bits: u128) -> Option<u32> {
    let value = decode_value(fmt, bits);
    if matches!(predicate, Ord | Uno) {
        if value.float_class == FloatClass::Nan {
            return Some(if predicate == Ord { 0 } else { FC_ALL });
        }
        return Some(if predicate == Ord {
            FC_ALL & !FC_NAN
        } else {
            FC_NAN
        });
    }
    if value.float_class == FloatClass::Nan {
        return Some(if fp_unordered(predicate) { FC_ALL } else { 0 });
    }
    if value.float_class == FloatClass::Infinity {
        return Some(infinity_test(predicate, value.negative));
    }
    if value.magnitude.is_zero() {
        return Some(zero_test(predicate));
    }
    None
}

/// m_APFloatAllowPoison: a scalar or a splat but for poison lanes.
fn splat_allowing_poison(sx: &Sx<'_>, term: &Term) -> Option<u128> {
    let constant = as_constant(sx, term)?;
    let lanes = constant_elements(&constant)?;
    if lanes.is_empty() {
        return None;
    }
    let mut values: Vec<u128> = Vec::new();
    for lane in &lanes {
        if lane.is_poison() {
            continue;
        }
        let Const::Fp { bits, .. } = &**lane else {
            return None;
        };
        if !values.contains(bits) {
            values.push(*bits);
        }
    }
    (values.len() == 1).then(|| values[0])
}

// Implied conditions

/// isImpliedCondFCmps for matching operands: whether the comparison `premise` (true if
/// `premise_true`) decides `fcmp predicate left, right`.
pub fn implied_fcmp(
    sx: &Sx<'_>,
    premise: &Term,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    premise_true: bool,
) -> Option<bool> {
    let (mut premise_predicate, l0, l1) = comparison(sx, premise, GenericOp::Fcmp)?;
    if !premise_true {
        premise_predicate = fp_inverse(premise_predicate);
    }
    if same(sx, &l0, right) && same(sx, &l1, left) {
        premise_predicate = fp_swapped(premise_predicate);
    } else if !(same(sx, &l0, left) && same(sx, &l1, right)) {
        return None;
    }
    let premise_mask = fp_mask(premise_predicate);
    let mask = fp_mask(predicate);
    if premise_mask & mask == premise_mask {
        return Some(true);
    }
    if premise_mask & !mask == premise_mask {
        return Some(false);
    }
    None
}

/// isImpliedByDomCondition.
fn dominating(sx: &Sx<'_>, predicate: Predicate, left: &Term, right: &Term) -> Option<bool> {
    let (value, is_true) = dominating_condition(sx)?;
    implied_fcmp(sx, &Term::Value(value), predicate, left, right, is_true)
}

// The rules

/// fcmp.minmax-bound.
fn min_max_bound(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    fmt: Format,
    bound: u128,
) -> Option<bool> {
    let (name, arguments) = intrinsic(sx, left)?;
    if arguments.len() != 2 {
        return None;
    }
    let maximum = matches!(name.as_str(), "llvm.maxnum" | "llvm.maximumnum");
    if !maximum && !matches!(name.as_str(), "llvm.minnum" | "llvm.minimumnum") {
        return None;
    }
    let inner = fp_splat(sx, &Term::Value(arguments[1]))?;
    if !holds(if maximum { Ogt } else { Olt }, fmt, inner, bound) {
        return None;
    }
    let mask = fp_mask(predicate) & 7;
    if mask == 0 || mask == FP_EQUAL {
        return Some(false);
    }
    if mask == 7 || mask == FP_LESS | FP_GREATER {
        return Some(true);
    }
    if mask & FP_GREATER != 0 {
        return Some(maximum);
    }
    Some(!maximum)
}

/// fcmp.class-test, fcmp.negative-constant, fcmp.minmax-bound.
fn with_constant(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    flags: u32,
) -> Option<Simplified> {
    let fmt = term_type(sx, left).and_then(|t| float_format(&t));
    let bits = splat_allowing_poison(sx, right);
    let (Some(fmt), Some(bits)) = (fmt, bits) else {
        return None;
    };
    let test = class_test(predicate, fmt, bits);
    if let Some(test) = test
        && sx.function.is_some()
    {
        let known = fp_class(sx, left, flags, 0, true).classes;
        if known & test == 0 {
            return truth(ty, false);
        }
        if known & !test == 0 {
            return truth(ty, true);
        }
    }
    let value = decode_value(fmt, bits);
    if value.float_class == FloatClass::Nan {
        return truth(ty, fp_unordered(predicate));
    }
    if value.negative && !(value.float_class == FloatClass::Finite && value.magnitude.is_zero()) {
        let known = fp_class(sx, left, flags, 0, true);
        if known.cannot_be_ordered_less_than_zero() {
            if matches!(predicate, Uge | Ugt | Une) {
                return truth(ty, true);
            }
            if matches!(predicate, Oeq | Ole | Olt) {
                return truth(ty, false);
            }
        }
    }
    let result = min_max_bound(sx, predicate, left, fmt, bits)?;
    truth(ty, result)
}

/// fcmp.zero-bound.
fn with_zero(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    ty: &LlvmType,
    flags: u32,
) -> Option<Simplified> {
    let known = fp_class(sx, left, flags, 0, true);
    if !known.cannot_be_ordered_less_than_zero() {
        return None;
    }
    if matches!(predicate, Oge | Ult) {
        if flags & FLAG_NNAN != 0 || !known.nan() {
            return truth(ty, predicate == Oge);
        }
    } else if matches!(predicate, Uge | Olt) {
        return truth(ty, predicate == Uge);
    }
    None
}

/// fcmp.md in the order of LLVM's simplifyFCmpInst.
pub fn simplify_fcmp(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let mut predicate = property_predicate(sx, properties)?;
    if !is_fp_predicate(predicate) {
        return None;
    }
    let flags = property_flags(sx, properties);
    let mut left = operands[0].clone();
    let mut right = operands[1].clone();
    let left_constant = as_constant(sx, &left);
    let right_constant = as_constant(sx, &right);
    if let Some(left_constant) = left_constant {
        // fcmp.constant
        if let Some(right_constant) = right_constant {
            if let Some(folded) = fold_fcmp(predicate, &left_constant, &right_constant, ty) {
                return Some(Term::Const(folded));
            }
        } else {
            std::mem::swap(&mut left, &mut right);
            predicate = fp_swapped(predicate);
        }
    }
    let (left, right) = (&left, &right);
    // fcmp.trivial
    if predicate == FcmpFalse {
        return truth(ty, false);
    }
    if predicate == FcmpTrue {
        return truth(ty, true);
    }
    // fcmp.poison
    if as_constant(sx, left).is_some_and(|c| c.is_poison())
        || as_constant(sx, right).is_some_and(|c| c.is_poison())
    {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    // fcmp.undef
    if undef(sx, left) || undef(sx, right) {
        return truth(ty, fp_unordered(predicate));
    }
    // fcmp.self
    if same(sx, left, right) {
        if matches!(predicate, Ueq | Uge | Ule) {
            return truth(ty, true);
        }
        if matches!(predicate, One | Ogt | Olt) {
            return truth(ty, false);
        }
    }
    // fcmp.ordered
    if matches!(predicate, Ord | Uno) {
        let right_class = fp_class(sx, right, 0, 0, true);
        let left_class = fp_class(sx, left, 0, 0, true);
        if flags & FLAG_NNAN != 0 || (!right_class.nan() && !left_class.nan()) {
            return truth(ty, predicate == Ord);
        }
        if right_class.always_nan() || left_class.always_nan() {
            return truth(ty, predicate == Uno);
        }
    }
    // fcmp.dominating-condition
    if let Some(implied) = dominating(sx, predicate, left, right) {
        return truth(ty, implied);
    }
    let result = with_constant(sx, predicate, left, right, ty, flags);
    if result.is_some() {
        return result;
    }
    if is_any_zero(sx, right) {
        let result = with_zero(sx, predicate, left, ty, flags);
        if result.is_some() {
            return result;
        }
    }
    // fcmp.select, fcmp.phi
    if producer(sx, left, GenericOp::Select).is_some()
        || producer(sx, right, GenericOp::Select).is_some()
    {
        let result = thread_over_select(sx, predicate, left, right, ty, GenericOp::Fcmp);
        if result.is_some() {
            return result;
        }
    }
    if phi_block(sx, left).is_some() || phi_block(sx, right).is_some() {
        return thread_over_phi(sx, predicate, left, right, ty, GenericOp::Fcmp);
    }
    None
}

// And and or of comparisons (bitops.md)

fn is_or_fabs(sx: &Sx<'_>, term: &Term, value: &Term) -> bool {
    if same(sx, term, value) {
        return true;
    }
    intrinsic(sx, term).is_some_and(|(name, arguments)| {
        name == "llvm.fabs" && same(sx, &Term::Value(arguments[0]), value)
    })
}

/// bitops.fcmp.nan-test: `test` is `ord`/`uno` of X and +0.0.
fn nan_test(
    sx: &Sx<'_>,
    test: &(Predicate, Term, Term),
    other: &(Predicate, Term, Term),
    other_term: &Term,
    ty: &LlvmType,
    conjunction: bool,
) -> Option<Simplified> {
    let (predicate, x, zero) = test;
    let (other_predicate, a, b) = other;
    if !matches!(predicate, Ord | Uno) {
        return None;
    }
    if conjunction {
        if !ORDERED.contains(other_predicate) {
            return None;
        }
    } else if !UNORDERED.contains(other_predicate) {
        return None;
    }
    if !(is_or_fabs(sx, a, x) || is_or_fabs(sx, b, x)) || !is_positive_zero(sx, zero) {
        return None;
    }
    if ORDERED.contains(predicate) == ORDERED.contains(other_predicate) {
        return Some(other_term.clone());
    }
    truth(ty, !conjunction)
}

/// Encodings that meet every region of comparisons with `constants`: the constants, a value
/// between and beyond them, infinities, NaN.
fn region_points(fmt: Format, constants: &[u128]) -> Vec<u128> {
    let mut points = vec![
        fmt.infinity(false),
        fmt.infinity(true),
        fmt.nan(false, 0, false),
    ];
    for &bits in constants {
        points.push(bits);
        let value = decode_value(fmt, bits);
        if value.float_class != FloatClass::Finite {
            continue;
        }
        // The neighbours of a finite value, by encoding.
        if value.magnitude.is_zero() {
            points.extend([1, 1 | sign_bit(fmt)]);
        } else {
            // Python's ints do not wrap; a wrapped encoding falls outside the format and is
            // dropped as Python drops the negative one.
            points.extend([bits.wrapping_add(1), bits.wrapping_sub(1)]);
        }
    }
    points
}

/// bitops.fcmp.constant-ranges: simplifyAndOrOfFCmpsWithConstants on LLVM's exact regions
/// (makeExactFCmpRegion), compared at the points where they can differ.
fn constant_regions(
    sx: &Sx<'_>,
    first: &Term,
    second: &Term,
    conjunction: bool,
) -> Option<Simplified> {
    let left = comparison(sx, first, GenericOp::Fcmp)?;
    let right = comparison(sx, second, GenericOp::Fcmp)?;
    if !same(sx, &left.1, &right.1) {
        return None;
    }
    let fmt = term_type(sx, &left.1).and_then(|t| float_format(&t));
    let c0 = fp_splat(sx, &left.2);
    let c1 = fp_splat(sx, &right.2);
    let (Some(fmt), Some(c0), Some(c1)) = (fmt, c0, c1) else {
        return None;
    };
    let (mut p0, mut p1) = (left.0, right.0);
    if !conjunction {
        p0 = fp_inverse(p0);
        p1 = fp_inverse(p1);
    }
    for (predicate, bits) in [(p0, c0), (p1, c1)] {
        let nan = decode_value(fmt, bits).float_class == FloatClass::Nan;
        if matches!(predicate, One | Une) && !nan {
            return None;
        }
    }
    let points: Vec<u128> = region_points(fmt, &[c0, c1])
        .into_iter()
        .filter(|p| p.checked_shr(fmt.bits()).unwrap_or(0) == 0)
        .collect();
    let in0: Vec<bool> = points.iter().map(|&x| holds(p0, fmt, x, c0)).collect();
    let in1: Vec<bool> = points.iter().map(|&x| holds(p1, fmt, x, c1)).collect();
    let ty = term_type(sx, first)?;
    let pairs = || in0.iter().zip(&in1);
    if !pairs().any(|(a, b)| *a && *b) {
        return truth(&ty, !conjunction);
    }
    if pairs().all(|(a, b)| *a || !*b) {
        return Some(second.clone());
    }
    if pairs().all(|(a, b)| *b || !*a) {
        return Some(first.clone());
    }
    None
}

/// simplifyAndOrOfFCmps.
pub fn and_or_of_fcmps(
    sx: &mut Sx<'_>,
    first: &Term,
    second: &Term,
    conjunction: bool,
) -> Option<Simplified> {
    let sx = &*sx;
    let left = comparison(sx, first, GenericOp::Fcmp)?;
    let right = comparison(sx, second, GenericOp::Fcmp)?;
    if term_type(sx, &left.1) != term_type(sx, &right.1) {
        return None;
    }
    let ty = term_type(sx, first)?;
    let result = nan_test(sx, &left, &right, second, &ty, conjunction);
    if result.is_some() {
        return result;
    }
    let result = nan_test(sx, &right, &left, first, &ty, conjunction);
    if result.is_some() {
        return result;
    }
    constant_regions(sx, first, second, conjunction)
        .or_else(|| constant_regions(sx, second, first, conjunction))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_ir::floating::DOUBLE;

    #[test]
    fn folding_and_class_tests() {
        let one = 0x3ff0_0000_0000_0000u128;
        let two = 0x4000_0000_0000_0000u128;
        let nan = DOUBLE.nan(false, 0, false);
        assert!(holds(Olt, DOUBLE, one, two));
        assert!(!holds(Olt, DOUBLE, one, nan));
        assert!(holds(Ult, DOUBLE, one, nan));
        // -0.0 == +0.0
        assert!(holds(Oeq, DOUBLE, 0, 1 << 63));
        assert_eq!(class_test(Oeq, DOUBLE, 0), Some(FC_ZERO));
        assert_eq!(class_test(Uno, DOUBLE, one), Some(FC_NAN));
        assert_eq!(class_test(Olt, DOUBLE, one), None);
        assert_eq!(
            class_test(Oeq, DOUBLE, DOUBLE.infinity(true)),
            Some(FC_NEG_INF)
        );
    }
}
