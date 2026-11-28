//! bitshifts.md: the rules of `shl`, `lshr` and `ashr` (Python's `isel/simplify/bitshifts.py`).
//!
//! [`simplify_shift`] and [`simplify_right_shift`] are LLVM 23's simplifyShift and
//! simplifyRightShift, shared by the three entry points below them, branch by branch in LLVM's
//! order.
use super::binary::{fold_or_commute, thread_over_phi, thread_over_select};
use super::constant::Const;
use super::context::{
    FLAG_EXACT, FLAG_NSW, FLAG_NUW, IntLane, Props, Simplified, Sx, Term, all_ones, as_constant,
    binary_operands, int_lanes, is_all_ones, is_poison, is_zero, phi_block, producer,
    property_flags, same, scalar, splat, splat_of, term_type, undef, zero,
};
use crate::isel::generic_analysis::known_bits::{
    KnownBits, known_bits, num_sign_bits, shift_known,
};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint};
use num_traits::{One, Zero};

/// LLVM's isPoisonShift: an undefined amount, one of at least the width, or a vector constant
/// all of whose lanes are such.
fn is_poison_shift(sx: &Sx<'_>, amount: &Term, bits: u32) -> bool {
    let Some(constant) = as_constant(sx, amount) else {
        return false;
    };
    if undef(sx, &Term::Const(constant.clone())) {
        return true;
    }
    if let Some(value) = splat_of(&constant) {
        return value >= BigInt::from(bits);
    }
    if let Const::Vector { .. } = &*constant {
        return int_lanes(&constant).is_some_and(|lanes| {
            lanes.iter().all(|lane| match lane {
                IntLane::Undef | IntLane::Poison => sx.use_undef,
                IntLane::Int(value) => *value >= BigInt::from(bits),
            })
        });
    }
    false
}

fn simplify_shift(
    sx: &mut Sx<'_>,
    name: GenericOp,
    value: &Term,
    amount: &Term,
    ty: &LlvmType,
    nsw: bool,
) -> Option<Simplified> {
    let (folded, _value, _amount) = fold_or_commute(sx, name, &[value.clone(), amount.clone()], ty);
    if folded.is_some() {
        return folded;
    }
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: a shift of a non-integer type");
    };
    let bits = *bits;
    // shift.basic: poison value, zero value, zero amount
    if is_poison(sx, value) {
        return Some(value.clone());
    }
    if is_zero(sx, value) {
        return Some(Term::Const(zero(ty)));
    }
    if is_zero(sx, amount) {
        return Some(value.clone());
    }
    // shift.sext-bool: an amount that is 0 or all ones is 0
    if let Some(extension) = producer(sx, amount, GenericOp::Sext) {
        let source = term_type(sx, &Term::Value(sx.operand(extension, 0)));
        if source.as_ref().map(scalar) == Some(&LlvmType::Integer(1)) {
            return Some(value.clone());
        }
    }
    // shift.poison-amount
    if is_poison_shift(sx, amount, bits) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    // shift.select-thread, shift.phi-thread
    if let Some(result) = thread_over_select(sx, name, value, amount, ty) {
        return Some(result);
    }
    if (phi_block(sx, value).is_some() || phi_block(sx, amount).is_some())
        && let Some(result) = thread_over_phi(sx, name, value, amount, ty)
    {
        return Some(result);
    }
    // shift.known-amount
    let known_amount = known_bits(sx, amount, 0).unwrap_or_else(|| KnownBits::unknown(bits));
    if known_amount.minimum() >= BigUint::from(bits) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    let valid_bits = u32::BITS - (bits - 1).leading_zeros();
    let valid_mask = (BigUint::one() << valid_bits) - 1u32;
    if &known_amount.zero & &valid_mask == valid_mask {
        return Some(value.clone());
    }
    // shl.nsw-poison: shifting must keep a known sign bit
    if nsw {
        let known_value = known_bits(sx, value, 0).unwrap_or_else(|| KnownBits::unknown(bits));
        let shifted = shift_known(GenericOp::Shl, &known_value, &known_amount);
        let sign = BigUint::one() << (bits - 1);
        let (mut zero_bits, mut one_bits) = (shifted.zero, shifted.one);
        if !(&known_value.zero & &sign).is_zero() {
            zero_bits |= &sign;
        }
        if !(&known_value.one & &sign).is_zero() {
            one_bits |= &sign;
        }
        if !(zero_bits & one_bits).is_zero() {
            return Some(Term::Const(Const::poison(ty.clone())));
        }
    }
    None
}

fn simplify_right_shift(
    sx: &mut Sx<'_>,
    name: GenericOp,
    value: &Term,
    amount: &Term,
    ty: &LlvmType,
    exact: bool,
) -> Option<Simplified> {
    if let Some(result) = simplify_shift(sx, name, value, amount, ty, false) {
        return Some(result);
    }
    // shift.right-self: X >> X
    if same(sx, value, amount) {
        return Some(Term::Const(zero(ty)));
    }
    // shift.undef-value
    if undef(sx, value) {
        return Some(if exact {
            value.clone()
        } else {
            Term::Const(zero(ty))
        });
    }
    // shift.exact-odd: an exact shift cannot drop a set low bit
    if exact
        && let Some(known) = known_bits(sx, value, 0)
        && known.one.bit(0)
    {
        return Some(value.clone());
    }
    None
}

/// shift rules for `shl`, then `shift.undef-value`, `shift.reverse`, `shl.nuw-negative` and
/// `shl.maximum-nowrap`.
pub fn simplify_shl(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let [value, amount] = operands else {
        panic!("ValueError: a shift takes two operands");
    };
    let flags = property_flags(sx, properties);
    let (nsw, nuw) = (flags & FLAG_NSW != 0, flags & FLAG_NUW != 0);
    if let Some(result) = simplify_shift(sx, GenericOp::Shl, value, amount, ty, nsw) {
        return Some(result);
    }
    // shift.undef-value: undef << X
    if undef(sx, value) {
        return Some(if nsw || nuw {
            value.clone()
        } else {
            Term::Const(zero(ty))
        });
    }
    // shift.reverse: (X >> A) << A with an exact right shift
    for right in [GenericOp::Lshr, GenericOp::Ashr] {
        if let Some(inner) = producer(sx, value, right)
            && property_flags(sx, Props::Op(inner)) & FLAG_EXACT != 0
            && same(sx, &Term::Value(sx.operand(inner, 1)), amount)
        {
            return Some(Term::Value(sx.operand(inner, 0)));
        }
    }
    // shl.nuw-negative: the sign bit of C would be shifted out
    if nuw && is_negative(sx, value) {
        return Some(value.clone());
    }
    // shl.maximum-nowrap: shl nuw nsw X, W - 1
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: a shift of a non-integer type");
    };
    if nsw && nuw && splat(sx, amount) == Some(BigInt::from(*bits - 1)) {
        return Some(Term::Const(zero(ty)));
    }
    None
}

/// A constant whose every lane, poison aside, has the sign bit set.
fn is_negative(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(constant) = as_constant(sx, term) else {
        return false;
    };
    let (Some(lanes), LlvmType::Integer(bits)) = (int_lanes(&constant), scalar(constant.ty()))
    else {
        return false;
    };
    let sign = BigInt::one() << (bits - 1);
    let defined: Vec<&IntLane> = lanes.iter().filter(|l| **l != IntLane::Poison).collect();
    !defined.is_empty()
        && defined
            .iter()
            .all(|lane| lane.int().is_some_and(|v| !(v & &sign).is_zero()))
}

/// shift rules for `lshr`, then `shift.reverse` and `lshr.extract-field`.
pub fn simplify_lshr(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let [value, amount] = operands else {
        panic!("ValueError: a shift takes two operands");
    };
    let exact = property_flags(sx, properties) & FLAG_EXACT != 0;
    if let Some(result) = simplify_right_shift(sx, GenericOp::Lshr, value, amount, ty, exact) {
        return Some(result);
    }
    // shift.reverse: (shl nuw X, A) >> A
    if let Some(inner) = producer(sx, value, GenericOp::Shl)
        && property_flags(sx, Props::Op(inner)) & FLAG_NUW != 0
        && same(sx, &Term::Value(sx.operand(inner, 1)), amount)
    {
        return Some(Term::Value(sx.operand(inner, 0)));
    }
    // lshr.extract-field: ((shl nuw X, C) | Y) >> C, Y narrower than C
    let count = splat(sx, amount);
    let disjunction = binary_operands(sx, value, GenericOp::Or);
    if let (Some(count), Some((first, second))) = (count, disjunction) {
        for (shifted, other) in [(&first, &second), (&second, &first)] {
            if let Some(shl) = producer(sx, shifted, GenericOp::Shl)
                && property_flags(sx, Props::Op(shl)) & FLAG_NUW != 0
                && splat(sx, &Term::Value(sx.operand(shl, 1))).as_ref() == Some(&count)
                && let Some(known) = known_bits(sx, other, 0)
                && count >= BigInt::from(known.count_max_active_bits())
            {
                return Some(Term::Value(sx.operand(shl, 0)));
            }
        }
    }
    None
}

/// shift rules for `ashr`, then `ashr.allones`, `shift.reverse` and `ashr.signbits`.
pub fn simplify_ashr(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let [value, amount] = operands else {
        panic!("ValueError: a shift takes two operands");
    };
    let exact = property_flags(sx, properties) & FLAG_EXACT != 0;
    if let Some(result) = simplify_right_shift(sx, GenericOp::Ashr, value, amount, ty, exact) {
        return Some(result);
    }
    // ashr.allones: -1 >> A, (-1 << A) >> A
    let shl = producer(sx, value, GenericOp::Shl);
    if is_all_ones(sx, value)
        || shl.is_some_and(|shl| {
            is_all_ones(sx, &Term::Value(sx.operand(shl, 0)))
                && same(sx, &Term::Value(sx.operand(shl, 1)), amount)
        })
    {
        return Some(Term::Const(all_ones(ty)));
    }
    // shift.reverse: (shl nsw X, A) >> A
    if let Some(shl) = shl
        && property_flags(sx, Props::Op(shl)) & FLAG_NSW != 0
        && same(sx, &Term::Value(sx.operand(shl, 1)), amount)
    {
        return Some(Term::Value(sx.operand(shl, 0)));
    }
    // ashr.signbits: every bit a copy of the sign
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: a shift of a non-integer type");
    };
    if num_sign_bits(sx, value, 0) == *bits {
        return Some(value.clone());
    }
    None
}
