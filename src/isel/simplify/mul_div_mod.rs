//! mul_div_mod.md: the rules of `mul`, `udiv`, `sdiv`, `urem` and `srem` (Python's
//! `isel/simplify/mul_div_mod.py`).
//!
//! The functions follow LLVM 23's simplifyMulInst, simplifyDiv, simplifyRem and their shared
//! simplifyDivRem and isDivZero, branch by branch. Whether a comparison is true is asked of the
//! `icmp` rules ([`icmp_true`], LLVM's isICmpTrue).
use super::binary::{
    expand_commutative, fold_or_commute, is_known_negation, simplify_associative, thread_over_phi,
    thread_over_select,
};
use super::conditions::dominating_equal;
use super::constant::{C, Const};
use super::context::{
    FLAG_EXACT, FLAG_NSW, FLAG_NUW, IntLane, Props, QueryProperties, Simplified, Sx, Term,
    all_ones, as_constant, int_constant, int_lanes, is_all_ones, is_poison, is_zero, lane_count,
    mask, one, phi_block, producer, property_flags, query, same, scalar, splat, term_type, undef,
    zero,
};
use super::icmp::boolean_type;
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::{BigInt, BigUint};
use num_traits::{One, Signed, Zero};

const SIGNED: [GenericOp; 2] = [GenericOp::Sdiv, GenericOp::Srem];
const DIVISIONS: [GenericOp; 2] = [GenericOp::Udiv, GenericOp::Sdiv];

fn bits(ty: &LlvmType) -> u32 {
    let LlvmType::Integer(bits) = scalar(ty) else {
        panic!("AssertionError: not an integer type");
    };
    *bits
}

/// X if `term` is `div exact X, divisor`, signed or unsigned.
fn exact_division_of(sx: &Sx<'_>, term: &Term, divisor: &Term) -> Option<Term> {
    for name in DIVISIONS {
        if let Some(division) = producer(sx, term, name)
            && property_flags(sx, Props::Op(division)) & FLAG_EXACT != 0
            && same(sx, &Term::Value(sx.operand(division, 1)), divisor)
        {
            return Some(Term::Value(sx.operand(division, 0)));
        }
    }
    None
}

/// `mul_div_mod.constant`, `mul.basic`, `mul.exact-div`, `mul.boolean`, `mul.reassociate`,
/// `mul.distribute`, `mul_div_mod.select-thread` and `mul_div_mod.phi-thread` for MUL.
pub fn simplify_mul(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::Mul, operands, ty);
    if folded.is_some() {
        return folded;
    }
    // mul.basic: X * poison, X * undef, X * 0, X * 1
    if is_poison(sx, &right) {
        return Some(right);
    }
    if undef(sx, &right) || is_zero(sx, &right) {
        return Some(Term::Const(zero(ty)));
    }
    if splat(sx, &right).is_some_and(|v| v.is_one()) {
        return Some(left);
    }
    // mul.exact-div: (X / Y) * Y
    for (this, other) in [(&left, &right), (&right, &left)] {
        if let Some(x) = exact_division_of(sx, this, other) {
            return Some(x);
        }
    }
    // mul.boolean: i1 multiplication is AND, without signed overflow 0
    if bits(ty) == 1 {
        if property_flags(sx, properties) & FLAG_NSW != 0 {
            return Some(Term::Const(zero(ty)));
        }
        if sx.recurse != 0 {
            let recurse = sx.recurse - 1;
            let operands = [left.clone(), right.clone()];
            if let Some(result) = query(sx, GenericOp::And, &operands, ty, recurse, Props::None) {
                return Some(result);
            }
        }
    }
    if let Some(result) = simplify_associative(sx, GenericOp::Mul, &left, &right, ty) {
        return Some(result);
    }
    if let Some(result) = expand_commutative(sx, GenericOp::Mul, &left, &right, GenericOp::Add, ty)
    {
        return Some(result);
    }
    if let Some(result) = thread_over_select(sx, GenericOp::Mul, &left, &right, ty) {
        return Some(result);
    }
    if phi_block(sx, &left).is_some() || phi_block(sx, &right).is_some() {
        return thread_over_phi(sx, GenericOp::Mul, &left, &right, ty);
    }
    None
}

/// LLVM's isICmpTrue: the comparison simplifies to true.
fn icmp_true(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    recurse: u32,
) -> bool {
    let Some(ty) = term_type(sx, left) else {
        return false;
    };
    let result_type = boolean_type(&ty);
    let result = query(
        sx,
        GenericOp::Icmp,
        &[left.clone(), right.clone()],
        &result_type,
        recurse,
        Props::Query(QueryProperties {
            flags: 0,
            predicate: Some(predicate),
        }),
    );
    result.is_some_and(|result| is_all_ones(sx, &result))
}

/// The signed value of a scalar or splat constant.
fn signed_constant(sx: &Sx<'_>, term: &Term, ty: &LlvmType) -> Option<BigInt> {
    splat(sx, term).map(|value| signed_low_bits(&value, bits(ty)))
}

fn constant_of(value: &BigInt, ty: &LlvmType) -> Term {
    let lane = IntLane::Int(value & mask(bits(ty)));
    Term::Const(int_constant(&vec![lane; lane_count(ty)], ty))
}

/// LLVM's isDivZero: the quotient is 0, the remainder the dividend.
fn is_div_zero(sx: &mut Sx<'_>, x: &Term, y: &Term, ty: &LlvmType, signed: bool) -> bool {
    if sx.recurse == 0 {
        return false;
    }
    let recurse = sx.recurse - 1;
    let width = bits(ty);
    let minimum = -(BigInt::one() << (width - 1));
    if signed {
        // (X srem Y) / Y
        if let Some(remainder) = producer(sx, x, GenericOp::Srem)
            && same(sx, &Term::Value(sx.operand(remainder, 1)), y)
        {
            return true;
        }
        // |X| < |Y| with one of them a constant
        if let Some(dividend) = signed_constant(sx, x, ty)
            && dividend != minimum
        {
            let magnitude = dividend.abs();
            if icmp_true(
                sx,
                Predicate::Slt,
                y,
                &constant_of(&-&magnitude, ty),
                recurse,
            ) || icmp_true(sx, Predicate::Sgt, y, &constant_of(&magnitude, ty), recurse)
            {
                return true;
            }
        }
        if let Some(divisor) = signed_constant(sx, y, ty) {
            if divisor == minimum {
                return icmp_true(sx, Predicate::Ne, x, y, recurse);
            }
            let magnitude = divisor.abs();
            if icmp_true(
                sx,
                Predicate::Sgt,
                x,
                &constant_of(&-&magnitude, ty),
                recurse,
            ) && icmp_true(sx, Predicate::Slt, x, &constant_of(&magnitude, ty), recurse)
            {
                return true;
            }
        }
        return false;
    }
    if let Some(divisor) = splat(sx, y)
        && let Some(known) = known_bits(sx, x, 0)
        && BigInt::from(known.maximum()) < divisor
    {
        return true;
    }
    icmp_true(sx, Predicate::Ult, x, y, recurse)
}

/// LLVM's simplifyDivRem: what division and remainder share.
fn simplify_div_rem(
    sx: &mut Sx<'_>,
    name: GenericOp,
    x: &Term,
    y: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let is_div = DIVISIONS.contains(&name);
    let signed = SIGNED.contains(&name);
    let poison = || Some(Term::Const(Const::poison(ty.clone())));
    // div_rem.basic
    if undef(sx, y) || is_poison(sx, y) || is_zero(sx, y) {
        return poison();
    }
    if is_poison(sx, x) {
        return Some(x.clone());
    }
    if undef(sx, x) || is_zero(sx, x) {
        return Some(Term::Const(zero(ty)));
    }
    let same_result = || Some(Term::Const(if is_div { one(ty) } else { zero(ty) }));
    if same(sx, x, y) {
        return same_result();
    }
    if dominating_equal(sx, x, y) {
        return same_result();
    }
    if let Some(known) = known_bits(sx, y, 0) {
        if known.zero == known.mask() {
            return poison();
        }
        // div_rem.unit-divisor: the divisor is 0 or 1, so 1
        if (&known.zero | BigUint::one()) == known.mask() {
            return Some(if is_div {
                x.clone()
            } else {
                Term::Const(zero(ty))
            });
        }
    }
    // div_rem.cancel-mul: (X * Y) / Y without overflow
    if let Some(multiplication) = producer(sx, x, GenericOp::Mul) {
        let first = Term::Value(sx.operand(multiplication, 0));
        let second = Term::Value(sx.operand(multiplication, 1));
        let factor = if same(sx, &second, y) {
            Some(first)
        } else if same(sx, &first, y) {
            Some(second)
        } else {
            None
        };
        if let Some(factor) = factor {
            let flags = property_flags(sx, Props::Op(multiplication));
            let quotient = producer(
                sx,
                &factor,
                if signed {
                    GenericOp::Sdiv
                } else {
                    GenericOp::Udiv
                },
            );
            if flags & (if signed { FLAG_NSW } else { FLAG_NUW }) != 0
                || quotient.is_some_and(|q| same(sx, &Term::Value(sx.operand(q, 1)), y))
            {
                return Some(if is_div {
                    factor
                } else {
                    Term::Const(zero(ty))
                });
            }
        }
    }
    // div_rem.small-dividend
    if is_div_zero(sx, x, y, ty, signed) {
        return Some(if is_div {
            Term::Const(zero(ty))
        } else {
            x.clone()
        });
    }
    if let Some(result) = thread_over_select(sx, name, x, y, ty) {
        return Some(result);
    }
    if phi_block(sx, x).is_some() || phi_block(sx, y).is_some() {
        return thread_over_phi(sx, name, x, y, ty);
    }
    None
}

/// The number of trailing zero bits of a nonzero value.
fn trailing_zeros(value: &BigUint) -> u64 {
    value.trailing_zeros().expect("a nonzero value")
}

fn simplify_div(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    // The data operands; a division that may trap also takes state.
    let (folded, x, y) = fold_or_commute(sx, name, &operands[..2.min(operands.len())], ty);
    if folded.is_some() {
        return folded;
    }
    if let Some(result) = simplify_div_rem(sx, name, &x, &y, ty) {
        return Some(result);
    }
    let divisor = splat(sx, &y);
    if property_flags(sx, properties) & FLAG_EXACT != 0
        && let Some(divisor) = divisor
        && !divisor.is_zero()
    {
        let divisor = divisor.to_biguint().expect("a lane modulo 2^bits");
        // div.exact-trailing: too few factors of two in the dividend
        let trailing = trailing_zeros(&divisor);
        if trailing != 0
            && let Some(known) = known_bits(sx, &x, 0)
        {
            let most = if known.one.is_zero() {
                u64::from(bits(ty))
            } else {
                trailing_zeros(&known.one)
            };
            if most < trailing {
                return Some(Term::Const(Const::poison(ty.clone())));
            }
        }
        // div.exact-opposite-nowrap
        if !(&divisor & (&divisor - 1u32)).is_zero()
            && let Some(multiplication) = producer(sx, &x, GenericOp::Mul)
        {
            let flag = if name == GenericOp::Udiv {
                FLAG_NSW
            } else {
                FLAG_NUW
            };
            if property_flags(sx, Props::Op(multiplication)) & flag != 0
                && same(sx, &Term::Value(sx.operand(multiplication, 1)), &y)
            {
                return Some(Term::Value(sx.operand(multiplication, 0)));
            }
        }
    }
    None
}

/// mul_div_mod.md for UDIV.
pub fn simplify_udiv(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    simplify_div(sx, GenericOp::Udiv, operands, ty, properties)
}

/// mul_div_mod.md for SDIV, first `sdiv.negation`.
pub fn simplify_sdiv(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let (left, right) = (&operands[0], &operands[1]);
    if is_known_negation(sx, left, right, true) {
        return Some(Term::Const(all_ones(ty)));
    }
    simplify_div(sx, GenericOp::Sdiv, operands, ty, properties)
}

fn simplify_rem(
    sx: &mut Sx<'_>,
    name: GenericOp,
    operands: &[Term],
    ty: &LlvmType,
) -> Option<Simplified> {
    let (folded, x, y) = fold_or_commute(sx, name, &operands[..2.min(operands.len())], ty);
    if folded.is_some() {
        return folded;
    }
    if let Some(result) = simplify_div_rem(sx, name, &x, &y, ty) {
        return Some(result);
    }
    let signed = name == GenericOp::Srem;
    // simplify_div_rem handles +1. Signed INT_MIN % -1 may refine to zero.
    if signed && is_all_ones(sx, &y) {
        return Some(Term::Const(zero(ty)));
    }
    let flag = if signed { FLAG_NSW } else { FLAG_NUW };
    // rem.shift: (X << A) % X
    if let Some(shift) = producer(sx, &x, GenericOp::Shl)
        && property_flags(sx, Props::Op(shift)) & flag != 0
        && same(sx, &Term::Value(sx.operand(shift, 0)), &y)
    {
        return Some(Term::Const(zero(ty)));
    }
    // rem.constant-multiple: (X * C1) % C0 with C1 a multiple of C0
    let divisor = splat(sx, &y);
    let multiplication = producer(sx, &x, GenericOp::Mul);
    if let (Some(divisor), Some(multiplication)) = (divisor, multiplication)
        && property_flags(sx, Props::Op(multiplication)) & flag != 0
    {
        let factor: Option<C> = as_constant(sx, &Term::Value(sx.operand(multiplication, 1)));
        if let Some(lanes) = factor.and_then(|factor| int_lanes(&factor))
            && all_multiples(&lanes, &divisor, bits(ty), signed)
        {
            return Some(Term::Const(zero(ty)));
        }
    }
    None
}

fn all_multiples(lanes: &[IntLane], divisor: &BigInt, bits: u32, signed: bool) -> bool {
    if divisor.is_zero() {
        return false;
    }
    let divisor = if signed {
        signed_low_bits(divisor, bits).abs()
    } else {
        divisor.clone()
    };
    let defined: Vec<&IntLane> = lanes.iter().filter(|l| **l != IntLane::Poison).collect();
    !defined.is_empty()
        && defined.iter().all(|lane| {
            lane.int().is_some_and(|lane| {
                let lane = if signed {
                    signed_low_bits(lane, bits).abs()
                } else {
                    lane.clone()
                };
                (lane % &divisor).is_zero()
            })
        })
}

/// mul_div_mod.md for UREM.
pub fn simplify_urem(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    simplify_rem(sx, GenericOp::Urem, operands, ty)
}

/// mul_div_mod.md for SREM, first `srem.sext-bool` and `srem.negation`.
pub fn simplify_srem(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    _properties: Props,
) -> Option<Simplified> {
    let (left, right) = (&operands[0], &operands[1]);
    if let Some(extension) = producer(sx, right, GenericOp::Sext)
        && let Some(source) = term_type(sx, &Term::Value(sx.operand(extension, 0)))
        && bits(&source) == 1
    {
        return Some(Term::Const(zero(ty)));
    }
    if is_known_negation(sx, left, right, false) {
        return Some(Term::Const(zero(ty)));
    }
    simplify_rem(sx, GenericOp::Srem, operands, ty)
}
