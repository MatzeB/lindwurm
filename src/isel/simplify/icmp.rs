//! icmp.md: the rules of integer and pointer comparisons (Python's `isel/simplify/icmp.py`).
//!
//! [`simplify_icmp`] is LLVM 23's simplifyICmpInst, its helpers called in its order: constant
//! folding, poison/undef/self, Boolean operands (simplifyICmpOfBools), comparisons with zero
//! and constants, annotated ranges, casts, known inequality, binary operations
//! (simplifyICmpWithBinOp), min/max, assumptions, intrinsics, monotonic values, dominating
//! conditions, pointers (computePointerICmp), and threading over selects and PHIs.
//! [`compare`] asks the same of a comparison that does not exist, for other rules.
use super::casts::fold_cast;
use super::conditions::{
    comparison, implied_by_assumption, implied_by_dominating_condition, implied_value,
};
use super::constant::{C, Const};
use super::constant_range::{annotated_range, constant_range, exact_icmp_region};
use super::context::{
    FLAG_EXACT, FLAG_NSW, FLAG_NUW, IntLane, Props, QueryProperties, Simplified, Sx, Term,
    all_ones, as_constant, binary_operands, dominates_phi, incoming, int_constant, int_lanes,
    intrinsic, is_all_ones, is_poison, is_zero, lane_count, not_operand, phi_block, producer,
    property_flags, property_predicate, query, query_in, same, scalar, splat, term_type, undef,
    zero,
};
use super::poison::implies_poison;
use super::predicates::{
    compare as compare_values, fp_swapped, inverse, is_equality, is_integer, is_relational,
    is_signed, is_unsigned, signed, swapped, true_when_equal, unsigned,
};
use super::value_tracking::{
    GlobalKind, global_value, is_alloc_disjoint, is_alloc_like_call, is_alloca, is_byval,
    is_dereferenceable_argument, is_known_non_equal, is_known_nonzero, is_noalias_call,
    null_is_valid, object_size, strip_offsets, underlying_objects,
};
use crate::ir::{OperandOwner, OperationId};
use crate::isel::generic_analysis::demanded_bits::signed_low_bits;
use crate::isel::generic_analysis::known_bits::known_bits;
use crate::llvm_ir::Linkage;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Signed, Zero};

/// The `i1` or `<N x i1>` constant true or false.
pub fn boolean(ty: &LlvmType, value: bool) -> C {
    int_constant(
        &vec![IntLane::Int(BigInt::from(u8::from(value))); lane_count(ty)],
        ty,
    )
}

/// The type of a comparison of `operand`s.
pub fn boolean_type(operand: &LlvmType) -> LlvmType {
    match operand {
        LlvmType::Vector {
            count, scalable, ..
        } => LlvmType::Vector {
            count: *count,
            scalable: *scalable,
            element: Box::new(LlvmType::Integer(1)),
        },
        _ => LlvmType::Integer(1),
    }
}

fn truth(ty: &LlvmType, value: bool) -> Option<Simplified> {
    Some(Term::Const(boolean(ty, value)))
}

fn bits_of(sx: &Sx<'_>, term: &Term) -> Option<u32> {
    match scalar(&term_type(sx, term)?) {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

fn is_pointer(sx: &Sx<'_>, term: &Term) -> bool {
    term_type(sx, term).is_some_and(|ty| matches!(scalar(&ty), LlvmType::Pointer { .. }))
}

/// Operand `index` of an operation as a term.
fn operand(sx: &Sx<'_>, operation: OperationId, index: usize) -> Term {
    Term::Value(sx.operand(operation, index))
}

/// The two operands of an operation, as Python unpacks them.
fn two_operands(sx: &Sx<'_>, operation: OperationId) -> (Term, Term) {
    let operands = sx.operands(operation);
    let [first, second] = operands[..] else {
        panic!(
            "ValueError: too many values to unpack (expected 2, got {})",
            operands.len()
        );
    };
    (Term::Value(first), Term::Value(second))
}

/// Simplify `icmp predicate left, right` (or the `name` comparison, Python's default
/// `I_ICmp`), which does not exist, with `recurse` levels below it (LLVM's simplifyCmpInst).
pub fn compare(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    recurse: u32,
    name: GenericOp,
) -> Option<Simplified> {
    query(
        sx,
        name,
        &[left.clone(), right.clone()],
        ty,
        recurse,
        Props::Query(QueryProperties {
            flags: 0,
            predicate: Some(predicate),
        }),
    )
}

// Constant folding

fn fold_lane(predicate: Predicate, left: &IntLane, right: &IntLane, bits: u32) -> IntLane {
    if *left == IntLane::Poison || *right == IntLane::Poison {
        return IntLane::Poison;
    }
    if left.is_undef() || right.is_undef() {
        let both = left.is_undef() && right.is_undef();
        if is_equality(predicate) || both {
            return IntLane::Undef;
        }
        return IntLane::Int(BigInt::from(u8::from(true_when_equal(predicate))));
    }
    let (Some(a), Some(b)) = (left.int(), right.int()) else {
        unreachable!("defined lanes");
    };
    IntLane::Int(BigInt::from(u8::from(compare_values(
        predicate, a, b, bits,
    ))))
}

/// Null and global pointer constants: null equals null, a global is not null, distinct global
/// variables are apart.
fn pointer_fold(sx: &Sx<'_>, predicate: Predicate, left: &C, right: &C) -> Option<bool> {
    let left_null = matches!(**left, Const::Null { .. });
    let right_null = matches!(**right, Const::Null { .. });
    if left_null && right_null {
        return Some(true_when_equal(predicate));
    }
    if !is_equality(predicate) {
        return None;
    }
    let global = |constant: &C| match &**constant {
        Const::Global { .. } => global_value(sx, &Term::Const(constant.clone())),
        _ => None,
    };
    let left_global = global(left);
    let right_global = global(right);
    for (glob, other_null) in [(&left_global, right_null), (&right_global, left_null)] {
        if let Some(glob) = glob
            && other_null
            && glob.linkage != Linkage::ExternWeak
            && !null_is_valid(sx, Some(left.ty()))
        {
            return Some(predicate == Predicate::Ne);
        }
    }
    if let (Some(left_global), Some(right_global)) = (&left_global, &right_global) {
        // Python's `is`: the module's one object of each global.
        if left_global.name == right_global.name {
            return Some(predicate == Predicate::Eq);
        }
        if left_global.linkage != Linkage::ExternWeak
            && right_global.linkage != Linkage::ExternWeak
            && matches!(left_global.kind, GlobalKind::Variable(_))
            && matches!(right_global.kind, GlobalKind::Variable(_))
        {
            return Some(predicate == Predicate::Ne);
        }
    }
    None
}

/// icmp.constant: LLVM's ConstantFoldCompareInstOperands.
pub fn fold_comparison(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &C,
    right: &C,
    ty: &LlvmType,
) -> Option<C> {
    if left.is_poison() || right.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if left.is_undef_or_poison() || right.is_undef_or_poison() {
        let both = left.is_undef_or_poison() && right.is_undef_or_poison();
        if is_equality(predicate) || both {
            return Some(Const::undef(ty.clone()));
        }
        return Some(boolean(ty, true_when_equal(predicate)));
    }
    let Some(bits) = bits_of(sx, &Term::Const(left.clone())) else {
        let result = pointer_fold(sx, predicate, left, right)?;
        return Some(boolean(ty, result));
    };
    let (Some(left_lanes), Some(right_lanes)) = (int_lanes(left), int_lanes(right)) else {
        return None;
    };
    if left_lanes.len() != right_lanes.len() {
        return None;
    }
    let lanes: Vec<IntLane> = left_lanes
        .iter()
        .zip(&right_lanes)
        .map(|(a, b)| fold_lane(predicate, a, b, bits))
        .collect();
    Some(int_constant(&lanes, ty))
}

// simplifyICmpOfBools

/// icmp.boolean and icmp.boolean-implication.
fn of_bools(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    if bits_of(sx, left) != Some(1) {
        return None;
    }
    if is_zero(sx, right) {
        if matches!(predicate, Ne | Ugt | Slt) {
            return Some(left.clone());
        }
        if matches!(predicate, Eq | Ule | Sge) {
            if let Some(negated) = not_operand(sx, left, false) {
                return Some(negated);
            }
        } else if matches!(predicate, Ult | Sgt) {
            return truth(ty, false);
        } else if matches!(predicate, Uge | Sle) {
            return truth(ty, true);
        }
    } else if splat(sx, right).is_some_and(|v| v.is_one()) {
        if matches!(predicate, Eq | Uge | Sle) {
            return Some(left.clone());
        }
        if matches!(predicate, Ne | Ult | Sgt) {
            if let Some(negated) = not_operand(sx, left, false) {
                return Some(negated);
            }
        } else if matches!(predicate, Ugt | Slt) {
            return truth(ty, false);
        } else if matches!(predicate, Ule | Sge) {
            return truth(ty, true);
        }
    }
    // icmp.boolean-implication
    if matches!(predicate, Uge | Sle) {
        if implied_value(sx, right, left, true, 0) == Some(true) {
            return truth(ty, true);
        }
    } else if matches!(predicate, Ule | Sge)
        && implied_value(sx, left, right, true, 0) == Some(true)
    {
        return truth(ty, true);
    }
    None
}

// simplifyICmpWithZero and simplifyICmpWithConstant

/// icmp.zero: the predicate against zero that is equivalent to comparing with `right`, or
/// None. AllOne goes before one, which matters for i1.
fn normalize_zero(sx: &Sx<'_>, predicate: Predicate, right: &Term) -> Option<Predicate> {
    use Predicate::*;
    if is_zero(sx, right) {
        return Some(predicate);
    }
    if is_all_ones(sx, right) {
        return match predicate {
            Sgt => Some(Sge),
            Sle => Some(Slt),
            _ => None,
        };
    }
    if splat(sx, right).is_some_and(|v| v.is_one()) {
        return match predicate {
            Sge => Some(Sgt),
            Uge => Some(Ugt),
            Slt => Some(Sle),
            Ult => Some(Ule),
            _ => None,
        };
    }
    None
}

/// The sign bit of known bits: (known negative, known nonnegative).
fn known_sign_bits(sx: &Sx<'_>, term: &Term) -> Option<(bool, bool)> {
    let known = known_bits(sx, term, 0)?;
    let sign = num_bigint::BigUint::one() << (known.bits - 1);
    let negative = !(&known.one & &sign).is_zero();
    let nonnegative = !(&known.zero & &sign).is_zero();
    Some((negative, nonnegative))
}

/// icmp.zero: LLVM's simplifyICmpWithZero.
fn with_zero(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    let normalized = if is_pointer(sx, left) {
        is_zero(sx, right).then_some(predicate)
    } else {
        normalize_zero(sx, predicate, right)
    }?;
    match normalized {
        Ult => return truth(ty, false),
        Uge => return truth(ty, true),
        Eq | Ule => {
            return if is_known_nonzero(sx, left, 0) {
                truth(ty, false)
            } else {
                None
            };
        }
        Ne | Ugt => {
            return if is_known_nonzero(sx, left, 0) {
                truth(ty, true)
            } else {
                None
            };
        }
        _ => {}
    }
    let (negative, nonnegative) = known_sign_bits(sx, left)?;
    match normalized {
        Slt if negative || nonnegative => return truth(ty, negative),
        Sle => {
            if negative {
                return truth(ty, true);
            }
            if nonnegative && is_known_nonzero(sx, left, 0) {
                return truth(ty, false);
            }
        }
        Sge if negative || nonnegative => return truth(ty, nonnegative),
        Sgt => {
            if negative {
                return truth(ty, false);
            }
            if nonnegative && is_known_nonzero(sx, left, 0) {
                return truth(ty, true);
            }
        }
        _ => {}
    }
    None
}

/// LLVM's isSignBitCheck: whether `X predicate value` tests the sign bit, and then whether it
/// holds for negative X.
fn sign_bit_check(predicate: Predicate, value: &BigInt, bits: u32) -> Option<bool> {
    use Predicate::*;
    let sign = BigInt::one() << (bits - 1);
    let mask: BigInt = (BigInt::one() << bits) - 1;
    let checks = [
        (Slt, BigInt::zero(), true),
        (Sle, mask.clone(), true),
        (Sgt, mask, false),
        (Sge, BigInt::zero(), false),
        (Ugt, &sign - 1, true),
        (Uge, sign.clone(), true),
        (Ult, sign.clone(), false),
        (Ule, &sign - 1, false),
    ];
    checks
        .into_iter()
        .find(|(p, v, _)| *p == predicate && v == value)
        .map(|(_, _, negative)| negative)
}

fn elementwise(source: &LlvmType, result: &LlvmType) -> bool {
    if source.is_vector() != result.is_vector() {
        return false;
    }
    !matches!(
        (source, result),
        (LlvmType::Vector { count: a, .. }, LlvmType::Vector { count: b, .. }) if a != b
    )
}

/// icmp.uitofp-sign, icmp.constant-range and icmp.mul-residue: LLVM's
/// simplifyICmpWithConstant.
fn with_constant(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let value = splat(sx, right)?;
    let bits = bits_of(sx, right)?;
    // icmp.uitofp-sign: the sign of an unsigned conversion is clear
    if let Some(cast) = producer(sx, left, GenericOp::Bitcast)
        && producer(sx, &operand(sx, cast, 0), GenericOp::Uitofp).is_some()
    {
        let source = term_type(sx, &operand(sx, cast, 0));
        let result = term_type(sx, left);
        if let (Some(source), Some(result)) = (source, result)
            && elementwise(&source, &result)
            && let Some(negative) = sign_bit_check(predicate, &value, bits)
        {
            return truth(ty, !negative);
        }
    }
    // icmp.constant-range
    let region = exact_icmp_region(predicate, bits, &value);
    if region.is_empty() {
        return truth(ty, false);
    }
    if region.is_full() {
        return truth(ty, true);
    }
    let left_range = constant_range(sx, left, is_signed(predicate), 0);
    if !left_range.is_full() {
        if region.contains(&left_range) {
            return truth(ty, true);
        }
        if region.inverse().contains(&left_range) {
            return truth(ty, false);
        }
    }
    // icmp.mul-residue
    let multiplication = producer(sx, left, GenericOp::Mul);
    if is_equality(predicate)
        && let Some(multiplication) = multiplication
    {
        let factor = splat(sx, &operand(sx, multiplication, 1));
        let flags = property_flags(sx, Props::Op(multiplication));
        if let Some(factor) = factor
            && !factor.is_zero()
        {
            if flags & FLAG_NUW != 0 && !(&value % &factor).is_zero() {
                return truth(ty, predicate == Predicate::Ne);
            }
            let dividend = signed_low_bits(&value, bits);
            let divisor = signed_low_bits(&factor, bits);
            if flags & FLAG_NSW != 0 && !(dividend.abs() % divisor.abs()).is_zero() {
                return truth(ty, predicate == Predicate::Ne);
            }
        }
    }
    None
}

// Casts

/// icmp.address-cast: compare the pointers of address-wide casts.
fn address_cast(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    recurse: u32,
) -> Option<Simplified> {
    for name in [GenericOp::Ptrtoint, GenericOp::Ptrtoaddr] {
        let Some(cast) = producer(sx, left, name) else {
            continue;
        };
        let pointer = operand(sx, cast, 0);
        let pointer_type = term_type(sx, &pointer);
        let Some(pointer_type @ LlvmType::Pointer { address_space }) = pointer_type else {
            continue;
        };
        let address = sx
            .layout
            .index_size_bits(address_space)
            .expect("LayoutError");
        if bits_of(sx, left).map(u64::from) != Some(address) {
            continue;
        }
        if let Some(right_constant) = as_constant(sx, right) {
            if let Some(other) = fold_cast(GenericOp::Inttoptr, &right_constant, &pointer_type) {
                return compare(
                    sx,
                    predicate,
                    &pointer,
                    &Term::Const(other),
                    ty,
                    recurse,
                    GenericOp::Icmp,
                );
            }
            continue;
        }
        for other_name in [GenericOp::Ptrtoint, GenericOp::Ptrtoaddr] {
            if let Some(other_cast) = producer(sx, right, other_name) {
                let other_pointer = operand(sx, other_cast, 0);
                if term_type(sx, &other_pointer).as_ref() == Some(&pointer_type) {
                    return compare(
                        sx,
                        predicate,
                        &pointer,
                        &other_pointer,
                        ty,
                        recurse,
                        GenericOp::Icmp,
                    );
                }
            }
        }
    }
    None
}

/// icmp.extension against an immediate: compare the source with the truncated constant if it
/// extends back unchanged, otherwise decide by where the constant lies.
#[allow(clippy::too_many_arguments)] // Python's _extension_constant()
fn extension_constant(
    sx: &mut Sx<'_>,
    name: GenericOp,
    predicate: Predicate,
    source: &Term,
    source_type: &LlvmType,
    constant: &C,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    let truncated = fold_cast(GenericOp::Trunc, constant, source_type)?;
    let extended = fold_cast(name, &truncated, constant.ty())?;
    let equal = fold_comparison(sx, Eq, &extended, constant, ty)?;
    let equal = Term::Const(equal);
    if is_all_ones(sx, &equal) {
        if sx.recurse != 0 {
            let recurse = sx.recurse - 1;
            return compare(
                sx,
                if name == GenericOp::Zext {
                    unsigned(predicate)
                } else {
                    predicate
                },
                source,
                &Term::Const(truncated),
                ty,
                recurse,
                GenericOp::Icmp,
            );
        }
        return None;
    }
    if !is_zero(sx, &equal) {
        return None;
    }
    if predicate == Eq {
        return truth(ty, false);
    }
    if predicate == Ne {
        return truth(ty, true);
    }
    if name == GenericOp::Zext {
        if matches!(predicate, Ugt | Uge) {
            return truth(ty, false);
        }
        if matches!(predicate, Ult | Ule) {
            return truth(ty, true);
        }
    }
    let zero_constant = zero(constant.ty());
    if matches!(predicate, Sgt | Sge) {
        return fold_comparison(sx, Slt, constant, &zero_constant, ty).map(Term::Const);
    }
    if matches!(predicate, Slt | Sle) {
        return fold_comparison(sx, Sge, constant, &zero_constant, ty).map(Term::Const);
    }
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let source_zero = Term::Const(zero(source_type));
    if matches!(predicate, Ugt | Uge) {
        return compare(sx, Slt, source, &source_zero, ty, recurse, GenericOp::Icmp);
    }
    compare(sx, Sge, source, &source_zero, ty, recurse, GenericOp::Icmp)
}

/// icmp.address-cast and icmp.extension.
fn with_cast(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    if sx.recurse != 0 {
        let recurse = sx.recurse - 1;
        let result = address_cast(sx, predicate, left, right, ty, recurse);
        if result.is_some() {
            return result;
        }
    }
    for (name, other_name) in [
        (GenericOp::Zext, GenericOp::Sext),
        (GenericOp::Sext, GenericOp::Zext),
    ] {
        let Some(cast) = producer(sx, left, name) else {
            continue;
        };
        let source = operand(sx, cast, 0);
        let source_type = term_type(sx, &source)?;
        let same_kind = producer(sx, right, name);
        let other_kind = producer(sx, right, other_name);
        if let Some(same_kind) = same_kind {
            let other_source = operand(sx, same_kind, 0);
            if sx.recurse != 0 && term_type(sx, &other_source).as_ref() == Some(&source_type) {
                let recurse = sx.recurse - 1;
                return compare(
                    sx,
                    if name == GenericOp::Zext {
                        unsigned(predicate)
                    } else {
                        predicate
                    },
                    &source,
                    &other_source,
                    ty,
                    recurse,
                    GenericOp::Icmp,
                );
            }
            return None;
        }
        if let Some(other_kind) = other_kind {
            if same(sx, &operand(sx, other_kind, 0), &source) {
                let (trues, falses) = if name == GenericOp::Zext {
                    ([Ule, Sge], [Ugt, Slt])
                } else {
                    ([Uge, Sle], [Ult, Sgt])
                };
                if trues.contains(&predicate) {
                    return truth(ty, true);
                }
                if falses.contains(&predicate) {
                    return truth(ty, false);
                }
            }
            return None;
        }
        if let Some(constant) = as_constant(sx, right)
            && int_lanes(&constant).is_some()
        {
            return extension_constant(sx, name, predicate, &source, &source_type, &constant, ty);
        }
    }
    None
}

// simplifyICmpWithBinOp

fn wrap_free(predicate: Predicate, flags: u32) -> bool {
    is_equality(predicate)
        || (is_unsigned(predicate) && flags & FLAG_NUW != 0)
        || (is_signed(predicate) && flags & FLAG_NSW != 0)
}

/// LLVM's trySimplifyICmpWithAdds: a signed comparison of `X + C1` and `X +nsw C2` cancels if
/// C1 lies between 0 and C2.
fn adds_cancel(sx: &Sx<'_>, predicate: Predicate, left: OperationId, right: OperationId) -> bool {
    if !is_signed(predicate) {
        return false;
    }
    for (first, second) in [(left, right), (right, left)] {
        if property_flags(sx, Props::Op(second)) & FLAG_NSW == 0 {
            continue;
        }
        let (x1, c1) = two_operands(sx, first);
        let (x2, c2) = two_operands(sx, second);
        let constant1 = splat(sx, &c1);
        let constant2 = splat(sx, &c2);
        let bits = bits_of(sx, &c1);
        let (Some(constant1), Some(constant2), Some(bits)) = (constant1, constant2, bits) else {
            continue;
        };
        if !same(sx, &x1, &x2) {
            continue;
        }
        let a = signed_low_bits(&constant1, bits);
        let b = signed_low_bits(&constant2, bits);
        let zero = BigInt::zero();
        if (zero <= a && a <= b) || (b <= a && a <= zero) {
            return true;
        }
    }
    false
}

/// icmp.add-cancel.
fn add_cancellation(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    let recurse = sx.recurse - 1;
    let left_add = producer(sx, left, GenericOp::Add);
    let right_add = producer(sx, right, GenericOp::Add);
    let mut ab: Option<(Term, Term)> = None;
    let mut cd: Option<(Term, Term)> = None;
    let mut left_free = false;
    let mut right_free = false;
    if let Some(left_add) = left_add {
        ab = Some(two_operands(sx, left_add));
        left_free = wrap_free(predicate, property_flags(sx, Props::Op(left_add)));
    }
    if let Some(right_add) = right_add {
        cd = Some(two_operands(sx, right_add));
        right_free = wrap_free(predicate, property_flags(sx, Props::Op(right_add)));
    }
    let operand_type = term_type(sx, left)?;
    if let Some((a, b)) = &ab
        && left_free
        && (same(sx, a, right) || same(sx, b, right))
    {
        let other = if same(sx, a, right) { b } else { a };
        let result = compare(
            sx,
            predicate,
            other,
            &Term::Const(zero(&operand_type)),
            ty,
            recurse,
            GenericOp::Icmp,
        );
        if result.is_some() {
            return result;
        }
    }
    if let Some((c, d)) = &cd
        && right_free
        && (same(sx, c, left) || same(sx, d, left))
    {
        let other = if same(sx, c, left) { d } else { c };
        let result = compare(
            sx,
            predicate,
            &Term::Const(zero(&operand_type)),
            other,
            ty,
            recurse,
            GenericOp::Icmp,
        );
        if result.is_some() {
            return result;
        }
    }
    let ((a, b), (c, d)) = (ab?, cd?);
    let (left_add, right_add) = (left_add?, right_add?);
    if !((left_free && right_free) || adds_cancel(sx, predicate, left_add, right_add)) {
        return None;
    }
    let pair = if same(sx, &a, &c) {
        (b, d)
    } else if same(sx, &a, &d) {
        (b, c)
    } else if same(sx, &b, &c) {
        (a, d)
    } else if same(sx, &b, &d) {
        (a, c)
    } else {
        return None;
    };
    compare(
        sx,
        predicate,
        &pair.0,
        &pair.1,
        ty,
        recurse,
        GenericOp::Icmp,
    )
}

/// True if known negative, False if known nonnegative.
fn known_sign(sx: &Sx<'_>, term: &Term) -> Option<bool> {
    let (negative, nonnegative) = known_sign_bits(sx, term)?;
    if negative {
        return Some(true);
    }
    if nonnegative {
        return Some(false);
    }
    None
}

/// LLVM's simplifyICmpWithBinOpOnLHS: icmp.or-sign, icmp.urem-bound, icmp.strict-decrease,
/// icmp.scaled-bound, icmp.odd-sub and the unsigned bounds of `or` and `and`.
fn binop_on_left(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    // icmp pred (X | Y), X
    if let Some((first, second)) = binary_operands(sx, left, GenericOp::Or) {
        let y = if same(sx, &first, right) {
            Some(second)
        } else if same(sx, &second, right) {
            Some(first)
        } else {
            None
        };
        if let Some(y) = y {
            if predicate == Ult {
                return truth(ty, false);
            }
            if predicate == Uge {
                return truth(ty, true);
            }
            if matches!(predicate, Slt | Sge) {
                let right_sign = known_sign(sx, right);
                let y_sign = known_sign(sx, &y);
                if right_sign == Some(false) && y_sign == Some(true) {
                    return truth(ty, predicate == Slt);
                }
                if right_sign == Some(true) || y_sign == Some(false) {
                    return truth(ty, predicate == Sge);
                }
            }
        }
    }
    // icmp pred (X & Y), X
    if let Some((first, second)) = binary_operands(sx, left, GenericOp::And)
        && (same(sx, &first, right) || same(sx, &second, right))
    {
        if predicate == Ugt {
            return truth(ty, false);
        }
        if predicate == Ule {
            return truth(ty, true);
        }
    }
    // icmp.urem-bound: icmp pred (urem X, Y), Y
    if let Some(remainder) = producer(sx, left, GenericOp::Urem)
        && same(sx, &operand(sx, remainder, 1), right)
    {
        let nonnegative = known_sign(sx, right) == Some(false);
        if matches!(predicate, Eq | Ugt | Uge) || (matches!(predicate, Sgt | Sge) && nonnegative) {
            return truth(ty, false);
        }
        if matches!(predicate, Ne | Ult | Ule) || (matches!(predicate, Slt | Sle) && nonnegative) {
            return truth(ty, true);
        }
    }
    // icmp.strict-decrease: x >>u C or x /u C against nonzero x
    for (name, excluded) in [(GenericOp::Lshr, 0u8), (GenericOp::Udiv, 1u8)] {
        let Some(operation) = producer(sx, left, name) else {
            continue;
        };
        if !same(sx, &operand(sx, operation, 0), right) {
            continue;
        }
        let amount_term = operand(sx, operation, 1);
        let constant = as_constant(sx, &amount_term);
        let lanes = constant.and_then(|c| int_lanes(&c));
        let amount = splat(sx, &amount_term);
        let Some(amount) = amount else {
            continue;
        };
        let Some(lanes) = lanes else {
            continue;
        };
        if amount == BigInt::from(excluded) || lanes.iter().any(IntLane::is_undef) {
            continue;
        }
        if is_known_nonzero(sx, right, 0) {
            if matches!(predicate, Eq | Uge | Ugt) {
                return truth(ty, false);
            }
            if matches!(predicate, Ne | Ult | Ule) {
                return truth(ty, true);
            }
        }
    }
    // icmp.scaled-bound: (x*C1)/C2, (x*C1)>>C2, (x<<C1)/C2 <=u x
    if scaled_bound(sx, left, right) {
        if predicate == Ugt {
            return truth(ty, false);
        }
        if predicate == Ule {
            return truth(ty, true);
        }
    }
    // icmp.odd-sub: (C - X) == X for odd C
    if let Some(difference) = producer(sx, left, GenericOp::Sub)
        && is_equality(predicate)
    {
        let constant = splat(sx, &operand(sx, difference, 0));
        if let Some(constant) = constant
            && constant.bit(0)
            && same(sx, &operand(sx, difference, 1), right)
        {
            return truth(ty, predicate == Ne);
        }
    }
    None
}

/// A scalar or splat constant without poison lanes.
fn complete_splat(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let lanes = as_constant(sx, term).and_then(|c| int_lanes(&c))?;
    if lanes.iter().any(IntLane::is_undef) {
        return None;
    }
    splat(sx, term)
}

fn scaled_bound(sx: &Sx<'_>, left: &Term, right: &Term) -> bool {
    let Some(bits) = bits_of(sx, right) else {
        return false;
    };
    let bits_big = BigInt::from(bits);
    for outer in [GenericOp::Udiv, GenericOp::Lshr] {
        let Some(operation) = producer(sx, left, outer) else {
            continue;
        };
        let inner = operand(sx, operation, 0);
        let c2_term = operand(sx, operation, 1);
        let Some(c2) = complete_splat(sx, &c2_term) else {
            continue;
        };
        if let Some(multiplication) = producer(sx, &inner, GenericOp::Mul)
            && same(sx, &operand(sx, multiplication, 0), right)
            && let Some(c1) = complete_splat(sx, &operand(sx, multiplication, 1))
        {
            if outer == GenericOp::Udiv && c1 <= c2 {
                return true;
            }
            if outer == GenericOp::Lshr && c2 < bits_big && c1 <= BigInt::one() << shift_of(&c2) {
                return true;
            }
        }
        if let Some(shift) = producer(sx, &inner, GenericOp::Shl)
            && outer == GenericOp::Udiv
            && same(sx, &operand(sx, shift, 0), right)
            && let Some(c1) = complete_splat(sx, &operand(sx, shift, 1))
            && c1 < bits_big
            && BigInt::one() << shift_of(&c1) <= c2
        {
            return true;
        }
    }
    false
}

/// A shift amount below the width, as a shift count.
fn shift_of(value: &BigInt) -> u32 {
    u32::try_from(value).expect("a shift below the width")
}

fn is_power_of_two_constant(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let value = splat(sx, term)?;
    (!value.is_zero() && (&value & (&value - 1u8)).is_zero()).then_some(value)
}

/// LLVM's simplifyICmpWithBinOp.
fn with_binop(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    if sx.recurse != 0 {
        let result = add_cancellation(sx, predicate, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    let result = binop_on_left(sx, predicate, left, right, ty);
    if result.is_some() {
        return result;
    }
    let result = binop_on_left(sx, swapped(predicate), right, left, ty);
    if result.is_some() {
        return result;
    }
    // icmp.neg-zext: 0 - (zext X) pred C
    if !is_unsigned(predicate) {
        let negation = producer(sx, left, GenericOp::Sub);
        let constant = if negation.is_some() {
            complete_splat(sx, right)
        } else {
            None
        };
        let bits = bits_of(sx, right);
        if let (Some(negation), Some(constant), Some(bits)) = (negation, constant, bits)
            && is_zero(sx, &operand(sx, negation, 0))
            && producer(sx, &operand(sx, negation, 1), GenericOp::Zext).is_some()
        {
            let value = signed_low_bits(&constant, bits);
            if value.is_positive() {
                if matches!(predicate, Slt | Ne) {
                    return truth(ty, true);
                }
                if matches!(predicate, Sge | Eq) {
                    return truth(ty, false);
                }
            }
            if !value.is_negative() {
                if predicate == Sle {
                    return truth(ty, true);
                }
                if predicate == Sgt {
                    return truth(ty, false);
                }
            }
        }
    }
    // icmp.power2-shift
    if let Some(shift) = producer(sx, left, GenericOp::Shl) {
        let base = is_power_of_two_constant(sx, &operand(sx, shift, 0));
        let value = splat(sx, right);
        let bits = bits_of(sx, right);
        if let (Some(base), Some(value), Some(bits)) = (base, value, bits) {
            let flags = property_flags(sx, Props::Op(shift));
            if is_equality(predicate)
                && (value.is_zero() || !(&value & (&value - 1u8)).is_zero())
                && (!value.is_zero() || base.is_one() || flags & (FLAG_NSW | FLAG_NUW) != 0)
            {
                return truth(ty, predicate == Ne);
            }
            if value == BigInt::one() << (bits - 1) {
                if predicate == Ugt {
                    return truth(ty, false);
                }
                if predicate == Ule {
                    return truth(ty, true);
                }
            }
        }
    }
    common_binop(sx, predicate, left, right, ty)
}

/// icmp.common-binop: the same operation on both sides.
fn common_binop(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    if sx.recurse == 0 {
        return None;
    }
    let (Term::Value(left_value), Term::Value(right_value)) = (left, right) else {
        return None;
    };
    let left_operation = sx.op(*left_value)?;
    let right_operation = sx.op(*right_value)?;
    if sx.opcode(left_operation) != sx.opcode(right_operation)
        || sx.mir.operation(left_operation).operands().len() < 2
        || sx.mir.operation(right_operation).operands().len() < 2
        || sx.mir.operation(left_operation).results().len() > 2
    {
        return None;
    }
    let name = GenericOp::from_id(sx.opcode(left_operation));
    let recurse = sx.recurse - 1;
    let left_flags = property_flags(sx, Props::Op(left_operation));
    let right_flags = property_flags(sx, Props::Op(right_operation));
    let both = left_flags & right_flags;
    let l0 = operand(sx, left_operation, 0);
    let l1 = operand(sx, left_operation, 1);
    let r0 = operand(sx, right_operation, 0);
    let r1 = operand(sx, right_operation, 1);
    if same(sx, &l0, &r0) {
        if name == Some(GenericOp::Shl) {
            if both & FLAG_NUW != 0
                && (!is_signed(predicate) || both & FLAG_NSW != 0)
                && is_known_nonzero(sx, &l0, 0)
            {
                let result = compare(sx, predicate, &l1, &r1, ty, recurse, GenericOp::Icmp);
                if result.is_some() {
                    return result;
                }
            }
        } else if matches!(name, Some(GenericOp::And | GenericOp::Or)) && is_relational(predicate) {
            let first = complete_splat(sx, &l1);
            let second = complete_splat(sx, &r1);
            let bits = bits_of(sx, &l1);
            if let (Some(mut first), Some(mut second), Some(bits)) = (first, second, bits) {
                let mut relation = predicate;
                // `first & ~second`: bits of first that second lacks.
                if (&first & &second) != first {
                    std::mem::swap(&mut first, &mut second);
                    relation = swapped(relation);
                }
                if (&first & &second) == first {
                    if relation == Ule {
                        return truth(ty, true);
                    }
                    if relation == Ugt {
                        return truth(ty, false);
                    }
                    let sign = BigInt::one() << (bits - 1);
                    if (&first & &sign).is_zero() == (&second & &sign).is_zero() {
                        if relation == Sle {
                            return truth(ty, true);
                        }
                        if relation == Sgt {
                            return truth(ty, false);
                        }
                    }
                }
            }
        }
    }
    if same(sx, &l1, &r1) {
        let allowed = match name {
            Some(GenericOp::Udiv | GenericOp::Lshr) => {
                !is_signed(predicate) && both & FLAG_EXACT != 0
            }
            Some(GenericOp::Sdiv) => is_equality(predicate) && both & FLAG_EXACT != 0,
            Some(GenericOp::Ashr) => both & FLAG_EXACT != 0,
            Some(GenericOp::Shl) => {
                both & (FLAG_NUW | FLAG_NSW) != 0 && (both & FLAG_NSW != 0 || !is_signed(predicate))
            }
            _ => false,
        };
        if allowed {
            return compare(sx, predicate, &l0, &r0, ty, recurse, GenericOp::Icmp);
        }
    }
    None
}

// Min/max, intrinsics and monotonic values

/// Python's `_MIN_MAX`: the predicate that holds between min/max and its operands.
fn min_max_predicate(name: &str) -> Predicate {
    match name {
        "llvm.smax" => Predicate::Sge,
        "llvm.smin" => Predicate::Sle,
        "llvm.umax" => Predicate::Uge,
        "llvm.umin" => Predicate::Ule,
        other => panic!("KeyError: {other}"),
    }
}

fn min_max_operands(sx: &Sx<'_>, term: &Term, names: &[&str]) -> Option<(String, Term, Term)> {
    let (name, arguments) = intrinsic(sx, term)?;
    if !names.contains(&name.as_str()) {
        return None;
    }
    Some((name, Term::Value(arguments[0]), Term::Value(arguments[1])))
}

/// LLVM's extractEquivalentCondition: the condition of a select spelling of min/max, if it is
/// `icmp predicate a, b` (or swapped).
fn equivalent_condition(
    sx: &Sx<'_>,
    term: &Term,
    predicate: Predicate,
    a: &Term,
    b: &Term,
) -> Option<Simplified> {
    let select = producer(sx, term, GenericOp::Select)?;
    let condition = operand(sx, select, 0);
    let (found_predicate, x, y) = comparison(sx, &condition, GenericOp::Icmp)?;
    if found_predicate == predicate && same(sx, &x, a) && same(sx, &y, b) {
        return Some(condition);
    }
    if found_predicate == swapped(predicate) && same(sx, &x, b) && same(sx, &y, a) {
        return Some(condition);
    }
    None
}

/// icmp.minmax and icmp.minmax-common: LLVM's simplifyICmpWithMinMax.
fn with_min_max(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    for group in [["llvm.smax", "llvm.smin"], ["llvm.umax", "llvm.umin"]] {
        let [maximum, minimum] = group;
        let greater_equal = min_max_predicate(maximum);
        let less_equal = min_max_predicate(minimum);
        let mut found_case: Option<(Predicate, Predicate, Term, Term)> = None;
        for (this, other, on_left) in [(left, right, true), (right, left, false)] {
            let Some((name, x, y)) = min_max_operands(sx, this, &group) else {
                continue;
            };
            if !(same(sx, &x, other) || same(sx, &y, other)) {
                continue;
            }
            let (a, b) = if same(sx, &x, other) { (x, y) } else { (y, x) };
            let (equal, relation) = if name == maximum {
                (
                    greater_equal,
                    if on_left {
                        predicate
                    } else {
                        swapped(predicate)
                    },
                )
            } else {
                (
                    less_equal,
                    if on_left {
                        swapped(predicate)
                    } else {
                        predicate
                    },
                )
            };
            found_case = Some((relation, equal, a, b));
            break;
        }
        let Some((relation, equal, a, b)) = found_case else {
            continue;
        };
        // Analysed as `max(A, B) relation A`, in the ordering of the group.
        let signed_group = maximum == "llvm.smax";
        let strict_greater = if signed_group { Sgt } else { Ugt };
        let less = if signed_group { Sle } else { Ule };
        let greater = if signed_group { Sge } else { Uge };
        let smaller = if signed_group { Slt } else { Ult };
        if relation == Eq || relation == less {
            for side in [left, right] {
                let result = equivalent_condition(sx, side, equal, &a, &b);
                if result.is_some() {
                    return result;
                }
            }
            if sx.recurse != 0 {
                let recurse = sx.recurse - 1;
                let result = compare(sx, equal, &a, &b, ty, recurse, GenericOp::Icmp);
                if result.is_some() {
                    return result;
                }
            }
        } else if relation == Ne || relation == strict_greater {
            let unequal = inverse(equal);
            for side in [left, right] {
                let result = equivalent_condition(sx, side, unequal, &a, &b);
                if result.is_some() {
                    return result;
                }
            }
            if sx.recurse != 0 {
                let recurse = sx.recurse - 1;
                let result = compare(sx, unequal, &a, &b, ty, recurse, GenericOp::Icmp);
                if result.is_some() {
                    return result;
                }
            }
        } else if relation == greater {
            return truth(ty, true);
        } else if relation == smaller {
            return truth(ty, false);
        }
    }
    // icmp.minmax-common: max(A, B) against min(A, C)
    for (this, other, relation) in [(left, right, predicate), (right, left, swapped(predicate))] {
        for (maximum, minimum, at_least, below) in [
            ("llvm.smax", "llvm.smin", Sge, Slt),
            ("llvm.umax", "llvm.umin", Uge, Ult),
        ] {
            let high = min_max_operands(sx, this, &[maximum]);
            let low = min_max_operands(sx, other, &[minimum]);
            let (Some(high), Some(low)) = (high, low) else {
                continue;
            };
            let highs = [&high.1, &high.2];
            let lows = [&low.1, &low.2];
            if highs.iter().any(|x| lows.iter().any(|y| same(sx, x, y))) {
                if relation == at_least {
                    return truth(ty, true);
                }
                if relation == below {
                    return truth(ty, false);
                }
            }
        }
    }
    None
}

/// icmp.saturation: LLVM's simplifyICmpWithIntrinsicOnLHS.
fn intrinsic_on_left(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    use Predicate::*;
    let (name, arguments) = intrinsic(sx, left)?;
    if arguments.len() < 2 {
        return None;
    }
    let x = Term::Value(arguments[0]);
    let y = Term::Value(arguments[1]);
    if name == "llvm.uadd.sat" {
        if let Some((first, second)) = binary_operands(sx, right, GenericOp::Add)
            && ((same(sx, &first, &x) && same(sx, &second, &y))
                || (same(sx, &first, &y) && same(sx, &second, &x)))
        {
            if predicate == Uge {
                return truth(ty, true);
            }
            if predicate == Ult {
                return truth(ty, false);
            }
        }
    } else if name == "llvm.usub.sat"
        && let Some((first, second)) = binary_operands(sx, right, GenericOp::Sub)
        && same(sx, &first, &x)
        && same(sx, &second, &y)
    {
        if predicate == Ule {
            return truth(ty, true);
        }
        if predicate == Ugt {
            return truth(ty, false);
        }
    }
    None
}

/// LLVM's getUnsignedMonotonicValues, one level deep.
fn monotonic_values(sx: &Sx<'_>, term: &Term, greater: bool) -> Vec<Term> {
    let mut result = vec![term.clone()];
    if matches!(term, Term::Const(_)) {
        return result;
    }
    if greater {
        if let Some((first, second)) = binary_operands(sx, term, GenericOp::Or) {
            result.extend([first, second]);
        }
        if let Some((name, arguments)) = intrinsic(sx, term)
            && name == "llvm.uadd.sat"
        {
            result.extend(arguments.iter().take(2).map(|&v| Term::Value(v)));
        }
        if let Some(multiplication) = producer(sx, term, GenericOp::Mul)
            && property_flags(sx, Props::Op(multiplication)) & FLAG_NUW != 0
        {
            let (x, y) = two_operands(sx, multiplication);
            if is_known_nonzero(sx, &x, 0) {
                result.push(y.clone());
            }
            if is_known_nonzero(sx, &y, 0) {
                result.push(x);
            }
        }
    } else {
        if let Some((first, second)) = binary_operands(sx, term, GenericOp::And) {
            result.extend([first, second]);
        }
        for name in [GenericOp::Urem, GenericOp::Udiv, GenericOp::Lshr] {
            if let Some(operation) = producer(sx, term, name) {
                result.push(operand(sx, operation, 0));
            }
        }
        if let Some((name, arguments)) = intrinsic(sx, term)
            && name == "llvm.usub.sat"
        {
            result.push(Term::Value(arguments[0]));
        }
    }
    result
}

/// icmp.monotonic: LLVM's simplifyICmpUsingMonotonicValues.
fn monotonic(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    if !matches!(predicate, Predicate::Uge | Predicate::Ult) {
        return None;
    }
    let greater = monotonic_values(sx, left, true);
    let lower = monotonic_values(sx, right, false);
    if greater
        .iter()
        .any(|g| lower.iter().any(|value| same(sx, g, value)))
    {
        return truth(ty, predicate == Predicate::Uge);
    }
    None
}

// Pointers

#[derive(Clone, Copy, PartialEq, Eq)]
enum StorageKind {
    Byval,
    Alloca,
    Global,
    Dereferenceable,
}

fn storage_kind(sx: &Sx<'_>, term: &Term) -> Option<StorageKind> {
    if is_byval(sx, term) {
        return Some(StorageKind::Byval);
    }
    if is_alloca(sx, term).is_some() {
        return Some(StorageKind::Alloca);
    }
    if global_value(sx, term).is_some_and(|glob| matches!(glob.kind, GlobalKind::Variable(_))) {
        return Some(StorageKind::Global);
    }
    if is_dereferenceable_argument(sx, term) {
        return Some(StorageKind::Dereferenceable);
    }
    None
}

/// LLVM's haveNonOverlappingStorage.
fn non_overlapping(sx: &Sx<'_>, first: &Term, second: &Term) -> bool {
    use StorageKind::*;
    let left = storage_kind(sx, first);
    let right = storage_kind(sx, second);
    if left == Some(Byval) {
        return right.is_some();
    }
    if right == Some(Byval) {
        return left.is_some();
    }
    if left == Some(Dereferenceable) {
        return right == Some(Alloca);
    }
    if right == Some(Dereferenceable) {
        return left == Some(Alloca);
    }
    left == Some(Alloca) && matches!(right, Some(Alloca | Global))
}

/// The custom capture walk of computePointerICmp: any use but a comparison against a value
/// loaded from a global captures.
fn captured(sx: &Sx<'_>, allocation: &Term) -> bool {
    let Term::Value(value) = allocation else {
        return true;
    };
    let uses = sx.mir.value(*value).uses();
    if uses.len() > 20 {
        return true;
    }
    for &use_ in uses {
        let use_ = sx.mir.operand(use_);
        let OperandOwner::Operation(user) = use_.owner else {
            return true;
        };
        if sx.opcode(user) != GenericOp::Icmp.id() {
            return true;
        }
        let other = operand(sx, user, 1 - use_.number());
        let Some(load) = producer(sx, &other, GenericOp::Load) else {
            return true;
        };
        if global_value(sx, &operand(sx, load, 0)).is_none() {
            return true;
        }
    }
    false
}

/// icmp.pointer-offset, icmp.pointer-disjoint, icmp.pointer-noalias and
/// icmp.pointer-nonescaping: LLVM's computePointerICmp.
fn pointer_compare(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
) -> Option<Simplified> {
    if is_signed(predicate) {
        return None;
    }
    let (Term::Value(left_value), Term::Value(right_value)) = (left, right) else {
        return None;
    };
    if as_constant(sx, left).is_some() && as_constant(sx, right).is_some() {
        return None;
    }
    let pointer = term_type(sx, left)?;
    let LlvmType::Pointer { address_space } = pointer else {
        return None;
    };
    let signed_predicate = signed(predicate);
    let inbounds_only = !is_equality(predicate);
    let (left_base, left_offset) = strip_offsets(sx, *left_value, inbounds_only, false);
    let (right_base, right_offset) = strip_offsets(sx, *right_value, inbounds_only, false);
    let index_bits = u32::try_from(
        sx.layout
            .index_size_bits(address_space)
            .expect("LayoutError"),
    )
    .expect("an index width");
    if left_base == right_base {
        return truth(
            ty,
            compare_values(signed_predicate, &left_offset, &right_offset, index_bits),
        );
    }
    if !is_equality(predicate) {
        return None;
    }
    let unequal = truth(ty, predicate == Predicate::Ne);
    let left_base = Term::Value(left_base);
    let right_base = Term::Value(right_base);
    if non_overlapping(sx, &left_base, &right_base) {
        let left_size = object_size(sx, &left_base);
        let right_size = object_size(sx, &right_base);
        if let (Some(left_size), Some(right_size)) = (left_size, right_size)
            && !left_size.is_zero()
            && !right_size.is_zero()
        {
            let index_mask = (BigInt::one() << index_bits) - 1;
            let distance =
                signed_low_bits(&((&left_offset - &right_offset) & index_mask), index_bits);
            if (!distance.is_negative() && distance < left_size)
                || (distance.is_negative() && -&distance < right_size)
            {
                return unequal;
            }
        }
    }
    let left_objects = underlying_objects(sx, &left_base);
    let right_objects = underlying_objects(sx, &right_base);
    if (left_objects.iter().all(|o| is_noalias_call(sx, o))
        && right_objects.iter().all(|o| is_alloc_disjoint(sx, o)))
        || (right_objects.iter().all(|o| is_noalias_call(sx, o))
            && left_objects.iter().all(|o| is_alloc_disjoint(sx, o)))
    {
        return unequal;
    }
    let allocation = if is_alloc_like_call(sx, &left_base) && is_known_nonzero(sx, &right_base, 0) {
        Some(&left_base)
    } else if is_alloc_like_call(sx, &right_base) && is_known_nonzero(sx, &left_base, 0) {
        Some(&right_base)
    } else {
        None
    };
    if let Some(allocation) = allocation
        && !captured(sx, allocation)
    {
        return unequal;
    }
    None
}

// Threading

/// LLVM's simplifyCmpSelCase.
#[allow(clippy::too_many_arguments)] // Python's _select_case()
fn select_case(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    value: &Term,
    other: &Term,
    condition: &Term,
    ty: &LlvmType,
    recurse: u32,
    outcome: bool,
    name: GenericOp,
) -> Option<Simplified> {
    let result = compare(sx, predicate, value, other, ty, recurse, name);
    if let Some(result) = &result
        && same(sx, result, condition)
    {
        return truth(ty, outcome);
    }
    if result.is_none()
        && let Some((found_predicate, x, y)) = comparison(sx, condition, name)
    {
        let exchanged = if name == GenericOp::Fcmp {
            fp_swapped(predicate)
        } else {
            swapped(predicate)
        };
        if (found_predicate == predicate && same(sx, &x, value) && same(sx, &y, other))
            || (found_predicate == exchanged && same(sx, &x, other) && same(sx, &y, value))
        {
            return truth(ty, outcome);
        }
    }
    result
}

/// icmp.select and fcmp.select: LLVM's threadCmpOverSelect for the comparison `name`
/// (Python's default `I_ICmp`).
///
/// As in Python, a select on the right swaps the predicate as an integer one, which raises
/// KeyError (panics) for a floating predicate without an integer meaning.
pub fn thread_over_select(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    name: GenericOp,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let (mut left, mut right, mut predicate) = (left, right, predicate);
    if producer(sx, left, GenericOp::Select).is_none() {
        (left, right) = (right, left);
        predicate = if name == GenericOp::Fcmp {
            fp_swapped(predicate)
        } else {
            swapped(predicate)
        };
    }
    let select = producer(sx, left, GenericOp::Select)?;
    let condition = operand(sx, select, 0);
    let true_value = operand(sx, select, 1);
    let false_value = operand(sx, select, 2);
    let true_result = select_case(
        sx,
        predicate,
        &true_value,
        right,
        &condition,
        ty,
        recurse,
        true,
        name,
    )?;
    let false_result = select_case(
        sx,
        predicate,
        &false_value,
        right,
        &condition,
        ty,
        recurse,
        false,
        name,
    )?;
    if same(sx, &true_result, &false_result) {
        return Some(true_result);
    }
    let condition_vector = term_type(sx, &condition).is_some_and(|t| t.is_vector());
    let right_vector = term_type(sx, right).is_some_and(|t| t.is_vector());
    if condition_vector != right_vector {
        return None;
    }
    if is_zero(sx, &false_result) && implies_poison(sx, &true_result, &condition, 0) {
        let result = query(
            sx,
            GenericOp::And,
            &[condition.clone(), true_result.clone()],
            ty,
            recurse,
            Props::None,
        );
        if result.is_some() {
            return result;
        }
    }
    if splat(sx, &true_result).is_some_and(|v| v.is_one())
        && implies_poison(sx, &false_result, &condition, 0)
    {
        let result = query(
            sx,
            GenericOp::Or,
            &[condition.clone(), false_result.clone()],
            ty,
            recurse,
            Props::None,
        );
        if result.is_some() {
            return result;
        }
    }
    if splat(sx, &false_result).is_some_and(|v| v.is_one()) && is_zero(sx, &true_result) {
        let result = query(
            sx,
            GenericOp::Xor,
            &[condition, Term::Const(all_ones(ty))],
            ty,
            recurse,
            Props::None,
        );
        if result.is_some() {
            return result;
        }
    }
    None
}

/// icmp.phi and fcmp.phi: LLVM's threadCmpOverPHI for the comparison `name` (Python's default
/// `I_ICmp`).
pub fn thread_over_phi(
    sx: &mut Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    ty: &LlvmType,
    name: GenericOp,
) -> Option<Simplified> {
    if sx.recurse == 0 {
        return None;
    }
    let recurse = sx.recurse - 1;
    let (mut left, mut right, mut predicate) = (left, right, predicate);
    if phi_block(sx, left).is_none() {
        (left, right) = (right, left);
        predicate = if name == GenericOp::Fcmp {
            fp_swapped(predicate)
        } else {
            swapped(predicate)
        };
    }
    phi_block(sx, left)?;
    let phi = left.value().expect("a PHI is a value");
    if !dominates_phi(sx, right, phi) {
        return None;
    }
    let mut common: Option<Simplified> = None;
    for (source, value) in incoming(sx, phi) {
        if value == phi {
            continue;
        }
        let result = query_in(
            sx,
            name,
            &[Term::Value(value), right.clone()],
            ty,
            recurse,
            Props::Query(QueryProperties {
                flags: 0,
                predicate: Some(predicate),
            }),
            Some(source),
            true,
        )?;
        if let Some(common) = &common
            && !same(sx, &result, common)
        {
            return None;
        }
        common = Some(result);
    }
    common
}

/// icmp.md in the order of LLVM's simplifyICmpInst.
pub fn simplify_icmp(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    use Predicate::*;
    let mut predicate = property_predicate(sx, properties)?;
    if !is_integer(predicate) {
        return None;
    }
    let mut left = operands[0].clone();
    let mut right = operands[1].clone();
    let left_constant = as_constant(sx, &left);
    let right_constant = as_constant(sx, &right);
    if let Some(left_constant) = left_constant {
        if let Some(right_constant) = right_constant {
            return fold_comparison(sx, predicate, &left_constant, &right_constant, ty)
                .map(Term::Const);
        }
        std::mem::swap(&mut left, &mut right);
        predicate = swapped(predicate);
    }
    let (left, right) = (&left, &right);
    // icmp.basic
    if is_poison(sx, right) {
        return Some(Term::Const(Const::poison(ty.clone())));
    }
    if undef(sx, right) && is_equality(predicate) {
        return Some(Term::Const(Const::undef(ty.clone())));
    }
    if same(sx, left, right) || undef(sx, right) {
        return truth(ty, true_when_equal(predicate));
    }
    type Rule = fn(&mut Sx<'_>, Predicate, &Term, &Term, &LlvmType) -> Option<Simplified>;
    let rules: [Rule; 3] = [of_bools, with_zero, with_constant];
    for rule in rules {
        let result = rule(sx, predicate, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    // icmp.annotated-ranges
    let right_range = annotated_range(sx, right);
    let left_range = if right_range.is_some() {
        annotated_range(sx, left)
    } else {
        None
    };
    if let (Some(right_range), Some(left_range)) = (&right_range, &left_range) {
        if left_range.icmp(predicate, right_range) {
            return truth(ty, true);
        }
        if left_range.icmp(inverse(predicate), right_range) {
            return truth(ty, false);
        }
    }
    let result = with_cast(sx, predicate, left, right, ty);
    if result.is_some() {
        return result;
    }
    // icmp.known-unequal
    if is_equality(predicate) && !is_zero(sx, right) && is_known_non_equal(sx, left, right, 0) {
        return truth(ty, predicate == Ne);
    }
    let rules: [Rule; 2] = [with_binop, with_min_max];
    for rule in rules {
        let result = rule(sx, predicate, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    // icmp.assume
    if let Some(implied) = implied_by_assumption(sx, predicate, left, right) {
        return truth(ty, implied);
    }
    let result = intrinsic_on_left(sx, predicate, left, right, ty)
        .or_else(|| intrinsic_on_left(sx, swapped(predicate), right, left, ty));
    if result.is_some() {
        return result;
    }
    let result = monotonic(sx, predicate, left, right, ty)
        .or_else(|| monotonic(sx, swapped(predicate), right, left, ty));
    if result.is_some() {
        return result;
    }
    // icmp.dominating-condition
    if let Some(implied) = implied_by_dominating_condition(sx, predicate, left, right) {
        return truth(ty, implied);
    }
    if is_pointer(sx, left) {
        let result = pointer_compare(sx, predicate, left, right, ty);
        if result.is_some() {
            return result;
        }
    }
    let left_cast = producer(sx, left, GenericOp::Ptrtoint);
    let right_cast = producer(sx, right, GenericOp::Ptrtoint);
    if let (Some(left_cast), Some(right_cast)) = (left_cast, right_cast) {
        let pointer = operand(sx, left_cast, 0);
        let other = operand(sx, right_cast, 0);
        let pointer_type = term_type(sx, &pointer);
        if let Some(pointer_type @ LlvmType::Pointer { address_space }) = &pointer_type
            && term_type(sx, &other).as_ref() == Some(pointer_type)
            && Some(
                sx.layout
                    .pointer_size_bits(*address_space)
                    .expect("LayoutError"),
            ) == bits_of(sx, left).map(u64::from)
        {
            let result = pointer_compare(sx, predicate, &pointer, &other, ty);
            if result.is_some() {
                return result;
            }
        }
    }
    if producer(sx, left, GenericOp::Select).is_some()
        || producer(sx, right, GenericOp::Select).is_some()
    {
        let result = thread_over_select(sx, predicate, left, right, ty, GenericOp::Icmp);
        if result.is_some() {
            return result;
        }
    }
    if phi_block(sx, left).is_some() || phi_block(sx, right).is_some() {
        return thread_over_phi(sx, predicate, left, right, ty, GenericOp::Icmp);
    }
    None
}
