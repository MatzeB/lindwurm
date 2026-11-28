//! add_sub.md: the rules of integer `add` and `sub` (Python's `isel/simplify/add_sub.py`).
//!
//! [`simplify_add`] and [`simplify_sub`] follow LLVM 23's simplifyAddInst and simplifySubInst
//! branch by branch, so that the first applicable rule is the one LLVM takes. Recursive rules
//! query unflagged operations with the budget lowered by one ([`query`]). Dominating equality
//! needs the block of the operation and only applies at the top level.
use super::binary::{fold_or_commute, is_known_negation, simplify_associative};
use super::conditions::dominating_equal;
use super::constant::C;
use super::context::{
    FLAG_NSW, FLAG_NUW, IntLane, Props, Simplified, Sx, Term, all_ones, binary_operands,
    int_constant, is_all_ones, is_poison, is_zero, lane_count, mask, not_operand, producer,
    property_flags, query, same, scalar, splat, term_type, undef, zero,
};
use super::value_tracking::strip_offsets;
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Zero};

fn is_sign_mask(sx: &Sx<'_>, term: &Term, ty: &LlvmType) -> bool {
    let LlvmType::Integer(bits) = scalar(ty) else {
        return false;
    };
    splat(sx, term).is_some_and(|value| value == BigInt::one() << (bits - 1))
}

/// add_sub.boolean: an i1 addition or subtraction is an XOR.
fn boolean(sx: &mut Sx<'_>, left: &Term, right: &Term, ty: &LlvmType) -> Option<Simplified> {
    if sx.recurse == 0 || *scalar(ty) != LlvmType::Integer(1) {
        return None;
    }
    let recurse = sx.recurse - 1;
    query(
        sx,
        GenericOp::Xor,
        &[left.clone(), right.clone()],
        ty,
        recurse,
        Props::None,
    )
}

/// `add_sub.constant`, `add_sub.basic`, `add.negation`, `add.cancel`, `add.complement`,
/// `add.signmask`, `add.nuw-ones`, `add_sub.boolean` and `add.reassociate`.
pub fn simplify_add(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::Add, operands, ty);
    if folded.is_some() {
        return folded;
    }
    // add_sub.basic: X + poison, X + undef, X + 0
    if is_poison(sx, &right) || undef(sx, &right) {
        return Some(right);
    }
    if is_zero(sx, &right) {
        return Some(left);
    }
    if is_known_negation(sx, &left, &right, false) {
        return Some(Term::Const(zero(ty)));
    }
    // add.cancel: X + (Y - X) -> Y, (Y - X) + X -> Y
    for (difference, other) in [(&right, &left), (&left, &right)] {
        if let Some((minuend, subtrahend)) = binary_operands(sx, difference, GenericOp::Sub)
            && same(sx, &subtrahend, other)
        {
            return Some(minuend);
        }
    }
    // add.complement: X + ~X -> AllOne
    let (left_not, right_not) = (
        not_operand(sx, &left, false),
        not_operand(sx, &right, false),
    );
    if left_not.is_some_and(|n| same(sx, &n, &right))
        || right_not.is_some_and(|n| same(sx, &n, &left))
    {
        return Some(Term::Const(all_ones(ty)));
    }
    let flags = property_flags(sx, properties);
    // add.signmask: add nsw/nuw (xor Y, SignMask), SignMask -> Y
    if flags & (FLAG_NSW | FLAG_NUW) != 0
        && is_sign_mask(sx, &right, ty)
        && let Some((y, mask)) = binary_operands(sx, &left, GenericOp::Xor)
        && same(sx, &mask, &right)
    {
        return Some(y);
    }
    // add.nuw-ones: add nuw X, AllOne -> AllOne
    if flags & FLAG_NUW != 0 && is_all_ones(sx, &right) {
        return Some(right);
    }
    if let Some(result) = boolean(sx, &left, &right, ty) {
        return Some(result);
    }
    simplify_associative(sx, GenericOp::Add, &left, &right, ty)
}

/// sub.pointer-difference: `(ptrtoint P0) - (ptrtoint P1)` of pointers at constant offsets from
/// the same base is the difference of the offsets, at the index width and then cast with sign
/// to the result.
fn pointer_difference(sx: &Sx<'_>, left: &Term, right: &Term, ty: &LlvmType) -> Option<C> {
    let mut pointers = Vec::new();
    for term in [left, right] {
        let cast = producer(sx, term, GenericOp::Ptrtoint)
            .or_else(|| producer(sx, term, GenericOp::Ptrtoaddr))?;
        pointers.push(sx.operand(cast, 0));
    }
    let (left_base, left_offset) = strip_offsets(sx, pointers[0], false, false);
    let (right_base, right_offset) = strip_offsets(sx, pointers[1], false, false);
    if left_base != right_base {
        return None;
    }
    let pointer_type = term_type(sx, &Term::Value(pointers[0])).unwrap_or_else(|| ty.clone());
    let (LlvmType::Pointer { address_space }, LlvmType::Integer(bits)) =
        (scalar(&pointer_type), scalar(ty))
    else {
        return None;
    };
    // The difference at the index width, then sign-extended or truncated.
    let index_bits = sx.layout.index_size_bits(*address_space).ok()? as u32;
    let mut difference = (left_offset - right_offset) & mask(index_bits);
    if !(&difference >> (index_bits - 1)).is_zero() {
        difference -= BigInt::one() << index_bits;
    }
    let lane = IntLane::Int(difference & mask(*bits));
    Some(int_constant(&vec![lane; lane_count(ty)], ty))
}

fn is_low_mask(sx: &Sx<'_>, term: &Term) -> bool {
    splat(sx, term)
        .is_some_and(|value| !value.is_zero() && (&value & (&value + BigInt::one())).is_zero())
}

/// `add_sub.constant`, `add_sub.basic`, `sub.dominating-equality`, `sub.negation`,
/// `sub.reassociate`, `sub.trunc`, `sub.pointer-difference`, `add_sub.boolean` and
/// `sub.masked-xor`.
pub fn simplify_sub(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let (folded, left, right) = fold_or_commute(sx, GenericOp::Sub, operands, ty);
    if folded.is_some() {
        return folded;
    }
    // add_sub.basic: poison and undef on either side, X - 0, X - X
    if is_poison(sx, &left) || is_poison(sx, &right) {
        return Some(if is_poison(sx, &left) { left } else { right });
    }
    if undef(sx, &left) || undef(sx, &right) {
        return Some(if undef(sx, &left) { left } else { right });
    }
    if is_zero(sx, &right) {
        return Some(left);
    }
    if same(sx, &left, &right) {
        return Some(Term::Const(zero(ty)));
    }
    if dominating_equal(sx, &left, &right) {
        return Some(Term::Const(zero(ty)));
    }
    let flags = property_flags(sx, properties);
    // sub.negation: 0 - X
    if is_zero(sx, &left) {
        if flags & FLAG_NUW != 0 {
            return Some(Term::Const(zero(ty)));
        }
        if let Some(known) = known_bits(sx, &right, 0)
            && known.zero == known.mask() >> 1u32
        {
            // X is 0 or the minimum signed value, which nsw excludes.
            return Some(if flags & FLAG_NSW != 0 {
                Term::Const(zero(ty))
            } else {
                right
            });
        }
    }
    if sx.recurse != 0 {
        let recurse = sx.recurse - 1;
        let ask = |sx: &mut Sx<'_>, name: GenericOp, first: &Term, second: &Term, ty: &LlvmType| {
            query(
                sx,
                name,
                &[first.clone(), second.clone()],
                ty,
                recurse,
                Props::None,
            )
        };
        // sub.reassociate: (X + Y) - Z
        if let Some((x, y)) = binary_operands(sx, &left, GenericOp::Add) {
            for (first, second) in [(&y, &x), (&x, &y)] {
                if let Some(value) = ask(sx, GenericOp::Sub, first, &right, ty)
                    && let Some(result) = ask(sx, GenericOp::Add, second, &value, ty)
                {
                    return Some(result);
                }
            }
        }
        // X - (Y + Z)
        if let Some((y, z)) = binary_operands(sx, &right, GenericOp::Add) {
            for (first, second) in [(&y, &z), (&z, &y)] {
                if let Some(value) = ask(sx, GenericOp::Sub, &left, first, ty)
                    && let Some(result) = ask(sx, GenericOp::Sub, &value, second, ty)
                {
                    return Some(result);
                }
            }
        }
        // Z - (X - Y)
        if let Some((x, y)) = binary_operands(sx, &right, GenericOp::Sub)
            && let Some(value) = ask(sx, GenericOp::Sub, &left, &x, ty)
            && let Some(result) = ask(sx, GenericOp::Add, &value, &y, ty)
        {
            return Some(result);
        }
        // sub.trunc: trunc X - trunc Y -> trunc (X - Y)
        if let (Some(left_trunc), Some(right_trunc)) = (
            producer(sx, &left, GenericOp::Trunc),
            producer(sx, &right, GenericOp::Trunc),
        ) {
            let x = Term::Value(sx.operand(left_trunc, 0));
            let y = Term::Value(sx.operand(right_trunc, 0));
            if let Some(source) = term_type(sx, &x)
                && Some(&source) == term_type(sx, &y).as_ref()
                && let Some(value) = ask(sx, GenericOp::Sub, &x, &y, &source)
                && let Some(result) =
                    query(sx, GenericOp::Trunc, &[value], ty, recurse, Props::None)
            {
                return Some(result);
            }
        }
    }
    if let Some(difference) = pointer_difference(sx, &left, &right, ty) {
        return Some(Term::Const(difference));
    }
    if let Some(result) = boolean(sx, &left, &right, ty) {
        return Some(result);
    }
    // sub.masked-xor: sub nuw C, (xor X, C) -> X for a low-bit mask C
    if flags & FLAG_NUW != 0
        && let Some((x, mask)) = binary_operands(sx, &right, GenericOp::Xor)
        && same(sx, &mask, &left)
        && is_low_mask(sx, &left)
    {
        return Some(x);
    }
    None
}
