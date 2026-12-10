//! Floating point constants and classes for the simplifier (Python's
//! `isel/simplify/floating.py`).
//!
//! LLVM's APFloat arithmetic on the exact encodings of `llvm_text::floating` ([`fp_binary`],
//! rounding to nearest even), the lane rules of its constant folder ([`fold_fp_binary`],
//! [`fold_fneg`]), the floating constant matchers (cstfp_pred_ty: every lane matches, poison
//! lanes aside, undef lanes do not) and as much of computeKnownFPClass as the rules ask
//! ([`fp_class`]). `ppc_fp128` has no format here; nothing about it folds.
use super::constant::{C, Const};
use super::context::{
    FLAG_NINF, FLAG_NNAN, Sx, Term, argument_attributes, as_constant, constant_elements,
    entry_argument, intrinsic, property_flags, scalar, term_type, vector_constant,
};
use crate::llvm_ir::floating::{BinaryFormat as Format, binary_format};
use crate::llvm_text::floating::{Value, decode, encode};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint, Sign};
use num_integer::Integer;
use num_traits::{One, Signed, Zero};
use std::cmp::Ordering;

/// An exact rational, Python's `Fraction` as the floating code uses it. The denominator is
/// positive; the fraction is not kept in lowest terms.
#[derive(Clone, Debug)]
pub struct Fraction {
    numerator: BigInt,
    denominator: BigInt,
}

impl Fraction {
    pub fn new(numerator: impl Into<BigInt>, denominator: impl Into<BigInt>) -> Self {
        let (numerator, denominator) = (numerator.into(), denominator.into());
        assert!(!denominator.is_zero(), "a zero denominator");
        if denominator.is_negative() {
            Self {
                numerator: -numerator,
                denominator: -denominator,
            }
        } else {
            Self {
                numerator,
                denominator,
            }
        }
    }
    pub fn integer(value: impl Into<BigInt>) -> Self {
        Self::new(value, 1)
    }
    pub fn zero() -> Self {
        Self::integer(0)
    }
    pub fn is_zero(&self) -> bool {
        self.numerator.is_zero()
    }
    pub fn is_negative(&self) -> bool {
        self.numerator.is_negative()
    }
    pub fn abs(&self) -> Self {
        Self {
            numerator: self.numerator.abs(),
            denominator: self.denominator.clone(),
        }
    }
    pub fn neg(&self) -> Self {
        Self {
            numerator: -&self.numerator,
            denominator: self.denominator.clone(),
        }
    }
    pub fn add(&self, other: &Self) -> Self {
        Self {
            numerator: &self.numerator * &other.denominator + &other.numerator * &self.denominator,
            denominator: &self.denominator * &other.denominator,
        }
    }
    pub fn sub(&self, other: &Self) -> Self {
        self.add(&other.neg())
    }
    pub fn mul(&self, other: &Self) -> Self {
        Self {
            numerator: &self.numerator * &other.numerator,
            denominator: &self.denominator * &other.denominator,
        }
    }
    pub fn div(&self, other: &Self) -> Self {
        Self::new(
            &self.numerator * &other.denominator,
            &self.denominator * &other.numerator,
        )
    }
    /// `numerator // denominator`.
    pub fn floor(&self) -> BigInt {
        self.numerator.div_floor(&self.denominator)
    }
    /// `int()`: rounded toward zero.
    pub fn truncate(&self) -> BigInt {
        &self.numerator / &self.denominator
    }
    /// The magnitude as a numerator and denominator.
    fn magnitude_parts(&self) -> (BigUint, BigUint) {
        (
            self.numerator.magnitude().clone(),
            self.denominator.magnitude().clone(),
        )
    }
    fn power_of_two(exponent: i64) -> Self {
        if exponent >= 0 {
            Self::integer(BigInt::one() << exponent as u64)
        } else {
            Self::new(1, BigInt::one() << exponent.unsigned_abs())
        }
    }
}

impl PartialEq for Fraction {
    fn eq(&self, other: &Self) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}
impl Eq for Fraction {}
impl PartialOrd for Fraction {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Fraction {
    fn cmp(&self, other: &Self) -> Ordering {
        (&self.numerator * &other.denominator).cmp(&(&other.numerator * &self.denominator))
    }
}

/// Python's `FloatClass`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FloatClass {
    Finite,
    Infinity,
    Nan,
}

/// What an encoding stands for (Python's `FloatValue`). `magnitude` is exact for a finite
/// value; `payload` and `signaling` describe a NaN.
#[derive(Clone, Debug)]
pub struct FloatValue {
    pub float_class: FloatClass,
    pub negative: bool,
    pub magnitude: Fraction,
    pub payload: u128,
    pub signaling: bool,
}

/// Python's `float_format.decode`.
pub(crate) fn decode_value(fmt: Format, bits: u128) -> FloatValue {
    match decode(fmt, bits) {
        Value::Finite {
            negative,
            numerator,
            denominator,
        } => FloatValue {
            float_class: FloatClass::Finite,
            negative,
            magnitude: Fraction::new(
                BigInt::from_biguint(Sign::Plus, numerator),
                BigInt::from_biguint(Sign::Plus, denominator),
            ),
            payload: 0,
            signaling: false,
        },
        Value::Infinity { negative } => FloatValue {
            float_class: FloatClass::Infinity,
            negative,
            magnitude: Fraction::zero(),
            payload: 0,
            signaling: false,
        },
        Value::Nan {
            negative,
            payload,
            signaling,
        } => FloatValue {
            float_class: FloatClass::Nan,
            negative,
            magnitude: Fraction::zero(),
            payload,
            signaling,
        },
    }
}

/// Python's `float_format.encode`: a finite magnitude rounded to nearest even, and whether it
/// is exact.
pub(crate) fn encode_magnitude(fmt: Format, negative: bool, magnitude: &Fraction) -> (u128, bool) {
    assert!(!magnitude.is_negative());
    let (numerator, denominator) = magnitude.magnitude_parts();
    encode(fmt, negative, numerator, denominator)
}

/// The format of a floating scalar or vector type.
pub(crate) fn float_format(ty: &LlvmType) -> Option<Format> {
    binary_format(scalar(ty).to_llvm()?.get())
}

// Encodings

pub(crate) fn sign_bit(fmt: Format) -> u128 {
    1 << (fmt.bits() - 1)
}

/// The fraction bits of a format, Python's `FloatFormat.fraction_bits`.
fn fraction_bits(fmt: Format) -> u32 {
    fmt.precision - 1
}

/// APFloat::getNaN: positive, quiet, no payload.
pub(crate) fn canonical_nan(fmt: Format) -> u128 {
    fmt.nan(false, 0, false)
}

/// A NaN with its quiet bit set, sign and payload kept.
pub(crate) fn make_quiet(fmt: Format, bits: u128) -> u128 {
    bits | 1 << (fraction_bits(fmt) - 1)
}

pub(crate) fn is_nan_bits(fmt: Format, bits: u128) -> bool {
    decode_value(fmt, bits).float_class == FloatClass::Nan
}

fn encode_value(fmt: Format, negative: bool, value: &Fraction) -> u128 {
    encode_magnitude(fmt, negative, &value.abs()).0
}

fn signed_value(value: &FloatValue) -> Fraction {
    if value.negative {
        value.magnitude.neg()
    } else {
        value.magnitude.clone()
    }
}

/// The rounded sum of two finite values; an exact zero is negative only if both addends are
/// negative zeros.
fn sum(fmt: Format, left: &FloatValue, right: &FloatValue) -> u128 {
    let total = signed_value(left).add(&signed_value(right));
    if total.is_zero() {
        let negative = left.negative && right.negative && left.magnitude.is_zero();
        return encode_value(fmt, negative, &Fraction::zero());
    }
    encode_value(fmt, total.is_negative(), &total)
}

/// The encoding of `left OP right`, as APFloat computes it: the first NaN operand quieted, a
/// canonical NaN for invalid operations.
pub(crate) fn fp_binary(name: GenericOp, fmt: Format, left: u128, right: u128) -> u128 {
    let a = decode_value(fmt, left);
    let mut b = decode_value(fmt, right);
    if a.float_class == FloatClass::Nan {
        return make_quiet(fmt, left);
    }
    if b.float_class == FloatClass::Nan {
        return make_quiet(fmt, right);
    }
    let nan = canonical_nan(fmt);
    let a_inf = a.float_class == FloatClass::Infinity;
    let b_inf = b.float_class == FloatClass::Infinity;
    let mut name = name;
    if name == GenericOp::Fsub {
        b.negative = !b.negative;
        name = GenericOp::Fadd;
    }
    if name == GenericOp::Fadd {
        if a_inf && b_inf {
            return if a.negative != b.negative {
                nan
            } else {
                fmt.infinity(a.negative)
            };
        }
        if a_inf || b_inf {
            return fmt.infinity(if a_inf { a.negative } else { b.negative });
        }
        return sum(fmt, &a, &b);
    }
    let negative = a.negative != b.negative;
    if name == GenericOp::Fmul {
        if a_inf || b_inf {
            if (a_inf && b.magnitude.is_zero() && !b_inf)
                || (b_inf && a.magnitude.is_zero() && !a_inf)
            {
                return nan;
            }
            return fmt.infinity(negative);
        }
        return encode_value(fmt, negative, &a.magnitude.mul(&b.magnitude));
    }
    if name == GenericOp::Fdiv {
        if a_inf {
            return if b_inf { nan } else { fmt.infinity(negative) };
        }
        if b_inf {
            return encode_value(fmt, negative, &Fraction::zero());
        }
        if b.magnitude.is_zero() {
            return if a.magnitude.is_zero() {
                nan
            } else {
                fmt.infinity(negative)
            };
        }
        return encode_value(fmt, negative, &a.magnitude.div(&b.magnitude));
    }
    assert_eq!(name, GenericOp::Frem);
    if a_inf || (!b_inf && b.magnitude.is_zero()) {
        return nan;
    }
    if b_inf {
        return left;
    }
    let quotient = a.magnitude.div(&b.magnitude);
    let remainder = a
        .magnitude
        .sub(&Fraction::integer(quotient.floor()).mul(&b.magnitude));
    encode_value(fmt, a.negative, &remainder)
}

/// The splat of the encoding `bits` of `ty`'s floating format.
pub fn fp_constant(ty: &LlvmType, bits: u128) -> C {
    let element = scalar(ty);
    let lane = Const::fp(element.clone(), bits);
    let LlvmType::Vector { count, .. } = ty else {
        return lane;
    };
    vector_constant(vec![lane; *count as usize], ty)
}

/// The splat of the small integer `value` as a floating constant.
pub fn fp_value(ty: &LlvmType, value: i64) -> Option<C> {
    let fmt = float_format(ty)?;
    Some(fp_constant(
        ty,
        encode_value(fmt, value < 0, &Fraction::integer(value)),
    ))
}

pub fn fp_zero(ty: &LlvmType, negative: bool) -> Option<C> {
    let fmt = float_format(ty)?;
    Some(fp_constant(ty, if negative { sign_bit(fmt) } else { 0 }))
}

pub fn fp_nan(ty: &LlvmType) -> Option<C> {
    let fmt = float_format(ty)?;
    Some(fp_constant(ty, canonical_nan(fmt)))
}

// Constant folding

/// getBinOpIdentity without nsz: on both sides, then on the right only. -1 stands for -0.0.
fn identity(name: GenericOp) -> Option<(bool, i64)> {
    match name {
        GenericOp::Fadd => Some((true, -1)),
        GenericOp::Fmul => Some((true, 1)),
        GenericOp::Fsub => Some((false, 0)),
        GenericOp::Fdiv => Some((false, 1)),
        _ => None,
    }
}

fn identity_bits(fmt: Format, value: i64) -> u128 {
    if value == -1 {
        // -0.0
        return sign_bit(fmt);
    }
    encode_value(fmt, false, &Fraction::integer(value))
}

fn is_identity(constant: &C, bits: u128) -> bool {
    constant_elements(constant).is_some_and(|lanes| {
        !lanes.is_empty()
            && lanes
                .iter()
                .all(|lane| matches!(**lane, Const::Fp { bits: b, .. } if b == bits))
    })
}

fn fp_bits(constant: &Const) -> Option<u128> {
    match constant {
        Const::Fp { bits, .. } => Some(*bits),
        _ => None,
    }
}

/// ConstantFoldBinaryInstruction of two scalars.
fn fold_lane(name: GenericOp, fmt: Format, left: &C, right: &C) -> Option<C> {
    if let Some((both, value)) = identity(name) {
        let bits = identity_bits(fmt, value);
        if both && fp_bits(left) == Some(bits) {
            return Some(right.clone());
        }
        if fp_bits(right) == Some(bits) {
            return Some(left.clone());
        }
    }
    if left.is_poison() || right.is_poison() {
        return Some(Const::poison(left.ty().clone()));
    }
    if left.is_undef_or_poison() || right.is_undef_or_poison() {
        if left.is_undef_or_poison() && right.is_undef_or_poison() {
            return Some(left.clone());
        }
        return Some(Const::fp(left.ty().clone(), canonical_nan(fmt)));
    }
    if let (Some(a), Some(b)) = (fp_bits(left), fp_bits(right)) {
        return Some(Const::fp(left.ty().clone(), fp_binary(name, fmt, a, b)));
    }
    None
}

/// The constant folder on a floating binary operation of constants.
pub fn fold_fp_binary(name: GenericOp, left: &C, right: &C, ty: &LlvmType) -> Option<C> {
    let fmt = float_format(ty)?;
    let LlvmType::Vector { scalable, .. } = ty else {
        return fold_lane(name, fmt, left, right);
    };
    if let Some((both, value)) = identity(name) {
        let bits = identity_bits(fmt, value);
        if both && is_identity(left, bits) {
            return Some(right.clone());
        }
        if is_identity(right, bits) {
            return Some(left.clone());
        }
    }
    if left.is_poison() || right.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if *scalable {
        return None;
    }
    let left_lanes = constant_elements(left)?;
    let right_lanes = constant_elements(right)?;
    assert_eq!(left_lanes.len(), right_lanes.len());
    let mut lanes = Vec::with_capacity(left_lanes.len());
    for (a, b) in left_lanes.iter().zip(&right_lanes) {
        lanes.push(fold_lane(name, fmt, a, b)?);
    }
    Some(vector_constant(lanes, ty))
}

/// The constant folder on `fneg`: the sign bit flipped, undef kept.
pub fn fold_fneg(constant: &C, ty: &LlvmType) -> Option<C> {
    let fmt = float_format(ty)?;
    if constant.is_undef_or_poison() {
        return Some(constant.clone());
    }
    let lanes = constant_elements(constant)?;
    let mut result = Vec::with_capacity(lanes.len());
    for lane in lanes {
        match &*lane {
            Const::Undef { .. } | Const::Poison { .. } => result.push(lane.clone()),
            Const::Fp { ty, bits } => result.push(Const::fp(ty.clone(), bits ^ sign_bit(fmt))),
            _ => return None,
        }
    }
    Some(vector_constant(result, ty))
}

/// LLVM's propagateNaN: NaN lanes quieted, poison lanes kept, a canonical NaN for the rest.
pub fn propagate_nan(constant: &C, ty: &LlvmType) -> Option<C> {
    let fmt = float_format(ty)?;
    let element = scalar(ty);
    let lanes = constant_elements(constant)?;
    let result = lanes
        .into_iter()
        .map(|lane| match &*lane {
            Const::Poison { .. } if ty.is_vector() => lane.clone(),
            Const::Fp { bits, .. } if is_nan_bits(fmt, *bits) => {
                Const::fp(element.clone(), make_quiet(fmt, *bits))
            }
            _ => Const::fp(element.clone(), canonical_nan(fmt)),
        })
        .collect();
    Some(vector_constant(result, ty))
}

// Matchers

/// cstfp_pred_ty: every lane a floating constant `predicate` holds for, poison lanes aside,
/// and at least one such lane.
pub(crate) fn fp_matches(sx: &Sx<'_>, term: &Term, predicate: fn(&FloatValue) -> bool) -> bool {
    let Some(constant) = as_constant(sx, term) else {
        return false;
    };
    let Some(fmt) = term_type(sx, term).and_then(|ty| float_format(&ty)) else {
        return false;
    };
    let Some(lanes) = constant_elements(&constant) else {
        return false;
    };
    let mut found = false;
    for lane in lanes {
        if lane.is_poison() {
            continue;
        }
        match fp_bits(&lane) {
            Some(bits) if predicate(&decode_value(fmt, bits)) => found = true,
            _ => return false,
        }
    }
    found
}

fn value_is_nan(value: &FloatValue) -> bool {
    value.float_class == FloatClass::Nan
}

fn value_is_inf(value: &FloatValue) -> bool {
    value.float_class == FloatClass::Infinity
}

fn value_is_zero(value: &FloatValue) -> bool {
    value.float_class == FloatClass::Finite && value.magnitude.is_zero()
}

fn value_is_positive_zero(value: &FloatValue) -> bool {
    value_is_zero(value) && !value.negative
}

fn value_is_negative_zero(value: &FloatValue) -> bool {
    value_is_zero(value) && value.negative
}

pub fn is_nan(sx: &Sx<'_>, term: &Term) -> bool {
    fp_matches(sx, term, value_is_nan)
}

pub fn is_inf(sx: &Sx<'_>, term: &Term) -> bool {
    fp_matches(sx, term, value_is_inf)
}

pub fn is_any_zero(sx: &Sx<'_>, term: &Term) -> bool {
    fp_matches(sx, term, value_is_zero)
}

pub fn is_positive_zero(sx: &Sx<'_>, term: &Term) -> bool {
    fp_matches(sx, term, value_is_positive_zero)
}

pub fn is_negative_zero(sx: &Sx<'_>, term: &Term) -> bool {
    fp_matches(sx, term, value_is_negative_zero)
}

/// The encoding of a fully specified floating splat (getSplatValue).
pub fn fp_splat(sx: &Sx<'_>, term: &Term) -> Option<u128> {
    let constant = as_constant(sx, term)?;
    let lanes = constant_elements(&constant)?;
    let mut values = Vec::new();
    for lane in &lanes {
        let bits = fp_bits(lane)?;
        if !values.contains(&bits) {
            values.push(bits);
        }
    }
    (values.len() == 1).then(|| values[0])
}

/// m_FPOne: a scalar or fully specified splat of +1.0.
pub fn is_fp_one(sx: &Sx<'_>, term: &Term) -> bool {
    let fmt = term_type(sx, term).and_then(|ty| float_format(&ty));
    let bits = fp_splat(sx, term);
    fmt.is_some_and(|fmt| bits == Some(encode_value(fmt, false, &Fraction::integer(1))))
}

/// A scalar or fully specified splat of +2.0, in its own format.
pub fn is_fp_two(sx: &Sx<'_>, term: &Term) -> bool {
    let fmt = term_type(sx, term).and_then(|ty| float_format(&ty));
    let bits = fp_splat(sx, term);
    fmt.is_some_and(|fmt| bits == Some(encode_value(fmt, false, &Fraction::integer(2))))
}

// Classes

// LLVM's FPClassTest bits.
pub const FC_SNAN: u32 = 1 << 0;
pub const FC_QNAN: u32 = 1 << 1;
pub const FC_NEG_INF: u32 = 1 << 2;
pub const FC_NEG_NORMAL: u32 = 1 << 3;
pub const FC_NEG_SUBNORMAL: u32 = 1 << 4;
pub const FC_NEG_ZERO: u32 = 1 << 5;
pub const FC_POS_ZERO: u32 = 1 << 6;
pub const FC_POS_SUBNORMAL: u32 = 1 << 7;
pub const FC_POS_NORMAL: u32 = 1 << 8;
pub const FC_POS_INF: u32 = 1 << 9;
pub const FC_ALL: u32 = (1 << 10) - 1;
pub const FC_NAN: u32 = FC_SNAN | FC_QNAN;
pub const FC_INF: u32 = FC_NEG_INF | FC_POS_INF;
pub const FC_ZERO: u32 = FC_NEG_ZERO | FC_POS_ZERO;
pub const FC_SUBNORMAL: u32 = FC_NEG_SUBNORMAL | FC_POS_SUBNORMAL;
pub const FC_NORMAL: u32 = FC_NEG_NORMAL | FC_POS_NORMAL;
pub const FC_NEGATIVE: u32 = FC_NEG_INF | FC_NEG_NORMAL | FC_NEG_SUBNORMAL | FC_NEG_ZERO;
pub const FC_POSITIVE: u32 = FC_POS_INF | FC_POS_NORMAL | FC_POS_SUBNORMAL | FC_POS_ZERO;
/// KnownFPClass::OrderedLessThanZeroMask
pub const FC_ORDERED_LESS_THAN_ZERO: u32 = FC_NEG_INF | FC_NEG_NORMAL | FC_NEG_SUBNORMAL;

/// The names of `nofpclass`.
const CLASS_NAMES: [(&str, u32); 16] = [
    ("all", FC_ALL),
    ("nan", FC_NAN),
    ("snan", FC_SNAN),
    ("qnan", FC_QNAN),
    ("inf", FC_INF),
    ("ninf", FC_NEG_INF),
    ("pinf", FC_POS_INF),
    ("norm", FC_NORMAL),
    ("nnorm", FC_NEG_NORMAL),
    ("pnorm", FC_POS_NORMAL),
    ("sub", FC_SUBNORMAL),
    ("nsub", FC_NEG_SUBNORMAL),
    ("psub", FC_POS_SUBNORMAL),
    ("zero", FC_ZERO),
    ("nzero", FC_NEG_ZERO),
    ("pzero", FC_POS_ZERO),
];

/// The classes a `nofpclass` argument names.
pub fn class_names(text: &str) -> u32 {
    let mut mask = 0;
    for word in text.split_whitespace() {
        mask |= CLASS_NAMES
            .iter()
            .find(|(name, _)| *name == word)
            .map(|(_, bits)| *bits)
            .unwrap_or_else(|| {
                if word.bytes().all(|c| c.is_ascii_digit()) {
                    word.parse().unwrap_or(0)
                } else {
                    0
                }
            });
    }
    mask
}

/// The classes with their signs flipped (fneg).
fn negate_classes(mask: u32) -> u32 {
    let mut result = mask & FC_NAN;
    for bit in 2..10 {
        if mask >> bit & 1 != 0 {
            result |= 1 << (11 - bit);
        }
    }
    result
}

fn fabs_classes(mask: u32) -> u32 {
    mask & (FC_NAN | FC_POSITIVE) | negate_classes(mask & FC_NEGATIVE)
}

/// The class of an encoding.
pub(crate) fn value_class(fmt: Format, bits: u128) -> u32 {
    let value = decode_value(fmt, bits);
    let positive = match value.float_class {
        FloatClass::Nan => {
            return if value.signaling { FC_SNAN } else { FC_QNAN };
        }
        FloatClass::Infinity => FC_POS_INF,
        FloatClass::Finite if value.magnitude.is_zero() => FC_POS_ZERO,
        FloatClass::Finite
            if value.magnitude < Fraction::power_of_two(1 - i64::from(fmt.bias())) =>
        {
            FC_POS_SUBNORMAL
        }
        FloatClass::Finite => FC_POS_NORMAL,
    };
    if value.negative {
        negate_classes(positive)
    } else {
        positive
    }
}

/// KnownFPClass: the classes a floating value may be in, and its sign bit if known.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct FpClass {
    pub classes: u32,
    pub sign: Option<bool>,
}

impl Default for FpClass {
    fn default() -> Self {
        UNKNOWN
    }
}

impl FpClass {
    pub fn nan(&self) -> bool {
        self.classes & FC_NAN != 0
    }
    pub fn inf(&self) -> bool {
        self.classes & FC_INF != 0
    }
    pub fn negative_zero(&self) -> bool {
        self.classes & FC_NEG_ZERO != 0
    }
    pub fn never(&self, mask: u32) -> bool {
        self.classes & mask == 0
    }
    pub fn always_nan(&self) -> bool {
        self.classes & !FC_NAN == 0
    }
    pub fn cannot_be_ordered_less_than_zero(&self) -> bool {
        self.never(FC_ORDERED_LESS_THAN_ZERO)
    }
    pub fn without(&self, mask: u32) -> FpClass {
        FpClass {
            classes: self.classes & !mask,
            sign: self.sign,
        }
    }
    pub fn negated(&self) -> FpClass {
        FpClass {
            classes: negate_classes(self.classes),
            sign: self.sign.map(|sign| !sign),
        }
    }
    pub fn absolute(&self) -> FpClass {
        FpClass {
            classes: fabs_classes(self.classes),
            sign: Some(false),
        }
    }
    pub fn union(&self, other: &FpClass) -> FpClass {
        FpClass {
            classes: self.classes | other.classes,
            sign: if self.sign == other.sign {
                self.sign
            } else {
                None
            },
        }
    }
}

const UNKNOWN: FpClass = FpClass {
    classes: FC_ALL,
    sign: None,
};

fn constant_class(constant: &C, fmt: Format) -> FpClass {
    let Some(lanes) = constant_elements(constant) else {
        return UNKNOWN;
    };
    let mut result: Option<FpClass> = None;
    for lane in &lanes {
        if lane.is_poison() {
            continue;
        }
        let Some(bits) = fp_bits(lane) else {
            return UNKNOWN;
        };
        let lane_class = FpClass {
            classes: value_class(fmt, bits),
            sign: Some(bits & sign_bit(fmt) != 0),
        };
        result = Some(match result {
            None => lane_class,
            Some(result) => result.union(&lane_class),
        });
    }
    result.unwrap_or(UNKNOWN)
}

/// Whether every integer of `source` bits is finite in `fmt`.
fn fits(source: u32, fmt: Format, signed: bool) -> bool {
    i64::from(fmt.bias()) >= i64::from(source) - i64::from(signed)
}

/// computeKnownFPClass for constants, `nofpclass` arguments (with `ctx`, where Python passes
/// the context), fneg, fabs, copysign, integer conversions, fpext, select and the nnan/ninf
/// flags of the operation and of the query (`flags`).
pub fn fp_class(sx: &Sx<'_>, term: &Term, flags: u32, depth: u32, ctx: bool) -> FpClass {
    let mut result = fp_class_of(sx, term, depth, ctx);
    if flags & FLAG_NNAN != 0 {
        result = result.without(FC_NAN);
    }
    if flags & FLAG_NINF != 0 {
        result = result.without(FC_INF);
    }
    result
}

fn argument_class(sx: &Sx<'_>, term: &Term, ctx: bool) -> FpClass {
    let Some(index) = ctx.then(|| entry_argument(sx, term)).flatten() else {
        return UNKNOWN;
    };
    let mut excluded = 0;
    for attribute in argument_attributes(sx, index).unwrap_or(&[]) {
        if let crate::llvm_ir::Attribute::NoFpClass(mask) = attribute {
            excluded |= u32::from(mask.bits());
        }
    }
    FpClass {
        classes: FC_ALL & !excluded,
        sign: None,
    }
}

fn fp_class_of(sx: &Sx<'_>, term: &Term, depth: u32, ctx: bool) -> FpClass {
    let Some(ty) = term_type(sx, term) else {
        return UNKNOWN;
    };
    let Some(fmt) = float_format(&ty) else {
        return UNKNOWN;
    };
    if let Some(constant) = as_constant(sx, term) {
        return constant_class(&constant, fmt);
    }
    let Term::Value(value) = term else {
        return UNKNOWN;
    };
    if depth >= 6 {
        return UNKNOWN;
    }
    let Some(operation) = sx.op(*value) else {
        return argument_class(sx, term, ctx);
    };
    let name = GenericOp::from_id(sx.opcode(operation));
    let own = property_flags(sx, super::context::Props::Op(operation));
    let operand = |index: usize| Term::Value(sx.operand(operation, index));
    let mut result =
        match name {
            Some(GenericOp::Fneg) => fp_class(sx, &operand(0), 0, depth + 1, ctx).negated(),
            Some(GenericOp::Fpext) => {
                let inner = fp_class(sx, &operand(0), 0, depth + 1, ctx);
                // A subnormal of the narrower format may be normal in the wider one.
                let mut widened = inner.classes | (inner.classes & FC_POS_SUBNORMAL) << 1;
                widened |= (inner.classes & FC_NEG_SUBNORMAL) >> 1;
                FpClass {
                    classes: widened,
                    sign: inner.sign,
                }
            }
            Some(GenericOp::Uitofp | GenericOp::Sitofp) => {
                let source = term_type(sx, &operand(0));
                let signed = name == Some(GenericOp::Sitofp);
                let element = source.as_ref().map(scalar);
                let mut classes = FC_ALL & !(FC_NAN | FC_SUBNORMAL | FC_NEG_ZERO);
                if !matches!(element, Some(LlvmType::Integer(bits)) if !fits(*bits, fmt, signed)) {
                    classes &= !FC_INF;
                }
                if signed {
                    FpClass {
                        classes,
                        sign: None,
                    }
                } else {
                    FpClass {
                        classes: classes & (FC_POSITIVE | FC_NAN),
                        sign: Some(false),
                    }
                }
            }
            Some(GenericOp::Select) => fp_class(sx, &operand(1), 0, depth + 1, ctx)
                .union(&fp_class(sx, &operand(2), 0, depth + 1, ctx)),
            _ => intrinsic_class(sx, term, depth, ctx),
        };
    if own & FLAG_NNAN != 0 {
        result = result.without(FC_NAN);
    }
    if own & FLAG_NINF != 0 {
        result = result.without(FC_INF);
    }
    result
}

fn intrinsic_class(sx: &Sx<'_>, term: &Term, depth: u32, ctx: bool) -> FpClass {
    let Some((name, arguments)) = intrinsic(sx, term) else {
        return UNKNOWN;
    };
    if name == "llvm.fabs" && !arguments.is_empty() {
        return fp_class(sx, &Term::Value(arguments[0]), 0, depth + 1, ctx).absolute();
    }
    if name == "llvm.copysign" && arguments.len() == 2 {
        let magnitude = fp_class(sx, &Term::Value(arguments[0]), 0, depth + 1, ctx).absolute();
        let sign = fp_class(sx, &Term::Value(arguments[1]), 0, depth + 1, ctx).sign;
        return match sign {
            Some(true) => magnitude.negated(),
            Some(false) => magnitude,
            None => magnitude.union(&magnitude.negated()),
        };
    }
    UNKNOWN
}

pub fn cannot_be_negative_zero(sx: &Sx<'_>, term: &Term, flags: u32) -> bool {
    !fp_class(sx, term, flags, 0, false).negative_zero()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Python's test_fp_double: doubling by addition preserves IEEE encodings without
    /// fast-math flags.
    #[test]
    fn double_by_addition() {
        for ty in [
            LlvmType::Half,
            LlvmType::BFloat,
            LlvmType::Float,
            LlvmType::Double,
            LlvmType::X86Fp80,
            LlvmType::Fp128,
        ] {
            let fmt = float_format(&ty).unwrap();
            let two = encode_magnitude(fmt, false, &Fraction::integer(2)).0;
            let infinity = fmt.infinity(false);
            let field_bits = fmt.field_bits();
            let max_biased = fmt.max_exponent();
            // Zero, subnormal boundaries, rounding/overflow boundaries, infinities, and both
            // kinds of NaN, including their signs and payloads.
            let mut values = vec![
                0,
                1,
                (1u128 << fraction_bits(fmt)) - 1,
                1u128 << field_bits,
                ((max_biased - 1) << field_bits) | ((1u128 << field_bits) - 1),
                infinity,
                fmt.nan(false, 17, false),
                fmt.nan(false, 17, true),
            ];
            if fmt.explicit_integer_bit {
                // Canonical x87 normals store their integer bit explicitly.
                values[3] |= 1 << fraction_bits(fmt);
            }
            let sign = sign_bit(fmt);
            let signed: Vec<u128> = values.iter().map(|bits| bits | sign).collect();
            for bits in values.into_iter().chain(signed) {
                assert_eq!(
                    fp_binary(GenericOp::Fmul, fmt, bits, two),
                    fp_binary(GenericOp::Fadd, fmt, bits, bits),
                    "{ty:?} {bits:#x}"
                );
            }
        }
    }

    #[test]
    fn classes() {
        assert_eq!(class_names("nan ninf"), FC_NAN | FC_NEG_INF);
        assert_eq!(class_names("3 bogus"), 3);
        assert_eq!(negate_classes(FC_POS_ZERO | FC_QNAN), FC_NEG_ZERO | FC_QNAN);
        let fmt = float_format(&LlvmType::Float).unwrap();
        assert_eq!(value_class(fmt, 1), FC_POS_SUBNORMAL);
        assert_eq!(value_class(fmt, 0x0080_0000), FC_POS_NORMAL);
        assert_eq!(value_class(fmt, 0x8000_0000), FC_NEG_ZERO);
        assert_eq!(value_class(fmt, 0xff80_0000), FC_NEG_INF);
        assert_eq!(value_class(fmt, 0x7fa0_0000), FC_SNAN);
    }

    #[test]
    fn remainder_and_rounding() {
        let fmt = float_format(&LlvmType::Double).unwrap();
        let bits = |v: f64| u128::from(v.to_bits());
        for (a, b) in [(5.5, 2.0), (-7.25, 3.0), (1e300, 3.0), (0.1, 0.03)] {
            let rem = fp_binary(GenericOp::Frem, fmt, bits(a), bits(b));
            assert_eq!(rem, bits(a % b), "{a} % {b}");
            assert_eq!(
                fp_binary(GenericOp::Fadd, fmt, bits(a), bits(b)),
                bits(a + b)
            );
            assert_eq!(
                fp_binary(GenericOp::Fdiv, fmt, bits(a), bits(b)),
                bits(a / b)
            );
        }
        assert_eq!(
            fp_binary(GenericOp::Fsub, fmt, bits(1.0), bits(1.0)),
            bits(0.0)
        );
        assert_eq!(
            fp_binary(GenericOp::Fadd, fmt, bits(-0.0), bits(-0.0)),
            bits(-0.0)
        );
    }
}
