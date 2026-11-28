//! select.md: the rules of `select` (Python's `isel/simplify/select.py`).
//!
//! [`simplify_select`] is LLVM 23's simplifySelectInst: constant folding, constant conditions,
//! the Boolean tables, identical arms, poison and undef arms, partially defined vector
//! constants, then the helpers for an integer comparison condition (simplifySelectWithICmpCond:
//! min/max, limits, bit tests, funnel and abs guards, equivalence substitution), a
//! floating-point comparison condition (simplifySelectWithFCmp), dominating conditions and
//! identical loop PHIs. The operands are condition, true value, false value.
use super::binary::simplify_with_replaced;
use super::conditions::{comparison, dominating_condition, implied_value};
use super::constant::{C, Const};
use super::context::{
    FLAG_DISJOINT, FLAG_NNAN, FLAG_NSZ, IntLane, Props, Simplified, Sx, Term, as_constant,
    binary_operands, constant_elements, incoming, int_lanes, intrinsic, is_all_ones,
    is_float_format, is_poison, is_zero, mask, not_operand, phi_block, producer, property_flags,
    property_predicate, same, same_constant, scalar, splat, splat_of, term_type, undef,
    vector_constant,
};
use super::floating::{FloatClass, decode_value, float_format};
use super::icmp::boolean;
use super::poison::{guaranteed_not_poison, implies_poison};
use super::predicates::{inverse, strict, swapped};
use super::value_tracking::{global_value, underlying_object};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::llvm_ir::Linkage;
use crate::mir::generic::Predicate;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Zero};

fn operand(sx: &Sx<'_>, operation: OperationId, index: usize) -> Term {
    Term::Value(sx.operand(operation, index))
}

/// m_One: all lanes one, poison lanes aside.
fn is_true(sx: &Sx<'_>, term: &Term) -> bool {
    splat(sx, term).is_some_and(|v| v.is_one())
}

fn boolean_type(ty: &LlvmType) -> bool {
    matches!(scalar(ty), LlvmType::Integer(1))
}

/// The operands of the select `term` is: condition, true value, false value.
fn select_operands(sx: &Sx<'_>, term: &Term) -> Option<(Term, Term, Term)> {
    let select = producer(sx, term, GenericOp::Select)?;
    Some((
        operand(sx, select, 0),
        operand(sx, select, 1),
        operand(sx, select, 2),
    ))
}

/// land/lor: `and`/`or`, or `select X, Y, false`/`select X, true, Y`, all of the same Boolean
/// type.
fn logical(sx: &Sx<'_>, term: &Term, conjunction: bool) -> Option<(Term, Term)> {
    let ty = term_type(sx, term)?;
    if !boolean_type(&ty) {
        return None;
    }
    let name = if conjunction {
        GenericOp::And
    } else {
        GenericOp::Or
    };
    if let Some(operands) = binary_operands(sx, term, name) {
        return Some(operands);
    }
    let (condition, true_value, false_value) = select_operands(sx, term)?;
    if term_type(sx, &condition).as_ref() != Some(&ty) {
        return None;
    }
    if conjunction && null_value(sx, &false_value) {
        return Some((condition, true_value));
    }
    if !conjunction && one_value(sx, &true_value) {
        return Some((condition, false_value));
    }
    None
}

/// isNullValue: zero in every lane, no poison.
fn null_value(sx: &Sx<'_>, term: &Term) -> bool {
    as_constant(sx, term)
        .and_then(|c| int_lanes(&c))
        .is_some_and(|lanes| {
            lanes
                .iter()
                .all(|lane| lane.int().is_some_and(|v| v.is_zero()))
        })
}

/// isOneValue: one in every lane, no poison.
fn one_value(sx: &Sx<'_>, term: &Term) -> bool {
    as_constant(sx, term)
        .and_then(|c| int_lanes(&c))
        .is_some_and(|lanes| {
            lanes
                .iter()
                .all(|lane| lane.int().is_some_and(|v| v.is_one()))
        })
}

/// m_c_LogicalAnd/Or(first, second), second any value if None.
fn commuted_logical(
    sx: &Sx<'_>,
    term: &Term,
    conjunction: bool,
    first: &Term,
    second: Option<&Term>,
) -> bool {
    let Some((a, b)) = logical(sx, term, conjunction) else {
        return false;
    };
    let Some(second) = second else {
        return same(sx, &a, first) || same(sx, &b, first);
    };
    (same(sx, &a, first) && same(sx, &b, second)) || (same(sx, &a, second) && same(sx, &b, first))
}

/// select.constant: LLVM's ConstantFoldSelectInstruction.
fn fold(sx: &Sx<'_>, condition: &C, true_value: &C, false_value: &C, ty: &LlvmType) -> Option<C> {
    let condition_term = Term::Const(condition.clone());
    if null_value(sx, &condition_term) {
        return Some(false_value.clone());
    }
    if is_all_ones(sx, &condition_term)
        && let Some(lanes) = int_lanes(condition)
        && !lanes.iter().any(IntLane::is_undef)
    {
        return Some(true_value.clone());
    }
    let condition_lanes = constant_elements(condition);
    if condition.ty().is_vector()
        && let Some(condition_lanes) = condition_lanes
    {
        let true_lanes = constant_elements(true_value);
        let false_lanes = constant_elements(false_value);
        if let (Some(true_lanes), Some(false_lanes)) = (true_lanes, false_lanes) {
            assert!(
                condition_lanes.len() == true_lanes.len() && true_lanes.len() == false_lanes.len(),
                "ValueError: zip() arguments of different lengths"
            );
            let mut result: Vec<C> = Vec::new();
            let mut complete = true;
            for ((lane, t), f) in condition_lanes.iter().zip(&true_lanes).zip(&false_lanes) {
                if lane.is_poison() {
                    result.push(Const::poison(t.ty().clone()));
                } else if same_constant(t, f) {
                    result.push(t.clone());
                } else if lane.is_undef_or_poison() {
                    result.push(if t.is_undef_or_poison() { t } else { f }.clone());
                } else {
                    let Some(value) = splat_of(lane) else {
                        complete = false;
                        break;
                    };
                    result.push(if value.is_zero() { f } else { t }.clone());
                }
            }
            if complete {
                return Some(vector_constant(result, ty));
            }
        }
    }
    if condition.is_poison() {
        return Some(Const::poison(ty.clone()));
    }
    if condition.is_undef_or_poison() {
        return Some(
            if true_value.is_undef_or_poison() {
                true_value
            } else {
                false_value
            }
            .clone(),
        );
    }
    if same_constant(true_value, false_value) {
        return Some(true_value.clone());
    }
    if true_value.is_poison() {
        return Some(false_value.clone());
    }
    if false_value.is_poison() {
        return Some(true_value.clone());
    }
    if true_value.is_undef_or_poison() && not_poison(false_value) {
        return Some(false_value.clone());
    }
    if false_value.is_undef_or_poison() && not_poison(true_value) {
        return Some(true_value.clone());
    }
    None
}

/// The NotPoison of ConstantFoldSelectInstruction: no poison lane, and not undef as a whole.
fn not_poison(constant: &C) -> bool {
    if constant.is_undef_or_poison() {
        return false;
    }
    constant_elements(constant).is_some_and(|lanes| !lanes.iter().any(|lane| lane.is_poison()))
}

/// select.boolean, select.logical-and and select.logical-or.
fn boolean_rules(
    sx: &Sx<'_>,
    condition: &Term,
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let ty = term_type(sx, true_value)?;
    if term_type(sx, condition).as_ref() != Some(&ty) {
        return None;
    }
    let falsehood = || Some(Term::Const(boolean(&ty, false)));
    let truth = || Some(Term::Const(boolean(&ty, true)));
    if is_true(sx, true_value) && is_zero(sx, false_value) {
        return Some(condition.clone());
    }
    if commuted_logical(sx, condition, true, true_value, Some(false_value)) {
        return Some(false_value.clone());
    }
    if commuted_logical(sx, condition, false, true_value, Some(false_value)) {
        return Some(true_value.clone());
    }
    if commuted_logical(sx, condition, false, false_value, None) && is_zero(sx, true_value) {
        return falsehood();
    }
    if is_zero(sx, false_value) {
        if let Some(negated) = not_operand(sx, condition, false)
            && commuted_logical(sx, &negated, false, true_value, None)
        {
            return falsehood();
        }
        if let Some(negated) = not_operand(sx, true_value, false)
            && commuted_logical(sx, &negated, false, condition, None)
        {
            return falsehood();
        }
        if commuted_logical(sx, condition, false, true_value, None) {
            return Some(true_value.clone());
        }
        if commuted_logical(sx, true_value, false, condition, None) {
            return Some(condition.clone());
        }
        for (first, second) in [(condition, true_value), (true_value, condition)] {
            let Some((a, b)) = logical(sx, first, false) else {
                continue;
            };
            for (x, maybe_not) in [(&a, &b), (&b, &a)] {
                if let Some(y) = not_operand(sx, maybe_not, false)
                    && commuted_logical(sx, second, false, x, Some(&y))
                {
                    return Some(x.clone());
                }
            }
        }
    }
    if is_true(sx, true_value) {
        if let Some(negated) = not_operand(sx, condition, false)
            && commuted_logical(sx, &negated, true, false_value, None)
        {
            return truth();
        }
        if let Some(negated) = not_operand(sx, false_value, false)
            && commuted_logical(sx, &negated, true, condition, None)
        {
            return truth();
        }
        if commuted_logical(sx, condition, true, false_value, None) {
            return Some(false_value.clone());
        }
        if commuted_logical(sx, false_value, true, condition, None) {
            return Some(condition.clone());
        }
    }
    None
}

/// select.vector-constant.
fn partial_vectors(sx: &Sx<'_>, true_value: &Term, false_value: &Term, ty: &LlvmType) -> Option<C> {
    if !matches!(
        ty,
        LlvmType::Vector {
            scalable: false,
            ..
        }
    ) {
        return None;
    }
    let true_constant = as_constant(sx, true_value)?;
    let false_constant = as_constant(sx, false_value)?;
    let true_lanes = constant_elements(&true_constant)?;
    let false_lanes = constant_elements(&false_constant)?;
    assert_eq!(
        true_lanes.len(),
        false_lanes.len(),
        "ValueError: zip() arguments of different lengths"
    );
    let mut result = Vec::new();
    for (t, f) in true_lanes.iter().zip(&false_lanes) {
        let (t_term, f_term) = (Term::Const(t.clone()), Term::Const(f.clone()));
        if same_constant(t, f) {
            result.push(t.clone());
        } else if t.is_poison() || (undef(sx, &t_term) && guaranteed_not_poison(sx, &f_term, 0)) {
            result.push(f.clone());
        } else if f.is_poison() || (undef(sx, &f_term) && guaranteed_not_poison(sx, &t_term, 0)) {
            result.push(t.clone());
        } else {
            return None;
        }
    }
    Some(vector_constant(result, ty))
}

// simplifySelectWithICmpCond

fn min_max_predicate(name: &str) -> Option<Predicate> {
    match name {
        "llvm.smax" => Some(Predicate::Sgt),
        "llvm.smin" => Some(Predicate::Slt),
        "llvm.umax" => Some(Predicate::Ugt),
        "llvm.umin" => Some(Predicate::Ult),
        _ => None,
    }
}

/// Through a select-style shufflevector of `y` and another vector: the other vector.
fn select_shuffle(sx: &Sx<'_>, term: &Term, y: &Term) -> Option<Term> {
    let shuffle = producer(sx, term, GenericOp::ShuffleVector)?;
    let (first, second) = (operand(sx, shuffle, 0), operand(sx, shuffle, 1));
    let mask_constant = as_constant(sx, &operand(sx, shuffle, 2));
    let lanes = mask_constant.and_then(|c| int_lanes(&c));
    let ty = term_type(sx, &first);
    let (
        Some(lanes),
        Some(LlvmType::Vector {
            count,
            scalable: false,
            ..
        }),
    ) = (lanes, ty)
    else {
        return None;
    };
    let count = count as usize;
    if lanes.len() != count {
        return None;
    }
    for (index, lane) in lanes.iter().enumerate() {
        let Some(lane) = lane.int() else {
            continue;
        };
        if *lane != BigInt::from(index) && *lane != BigInt::from(index + count) {
            return None;
        }
    }
    if same(sx, &first, y) {
        return Some(second);
    }
    if same(sx, &second, y) {
        return Some(first);
    }
    None
}

/// select.minmax: LLVM's simplifyCmpSelOfMaxMin.
fn min_max_select(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let (mut predicate, mut left, mut right) = (predicate, left, right);
    let (mut true_value, mut false_value) = (true_value.clone(), false_value.clone());
    if same(sx, right, &true_value) || same(sx, right, &false_value) {
        (left, right) = (right, left);
        predicate = swapped(predicate);
    }
    if same(sx, left, &false_value) {
        (true_value, false_value) = (false_value, true_value);
        predicate = inverse(predicate);
    }
    let (x, y) = (left, right);
    let mut shuffled = false;
    if let Some(through) = select_shuffle(sx, &false_value, y) {
        false_value = through;
        shuffled = true;
    }
    let (name, arguments) = intrinsic(sx, &false_value)?;
    let ordering = min_max_predicate(&name)?;
    if !same(sx, &true_value, x) {
        return None;
    }
    let (a, b) = (Term::Value(arguments[0]), Term::Value(arguments[1]));
    if !((same(sx, &a, x) && same(sx, &b, y)) || (same(sx, &a, y) && same(sx, &b, x))) {
        return None;
    }
    if ordering == strict(predicate) {
        return Some(false_value);
    }
    if shuffled {
        return None;
    }
    if predicate == Predicate::Eq {
        return Some(false_value);
    }
    if predicate == Predicate::Ne {
        return Some(x.clone());
    }
    if ordering == strict(inverse(predicate)) {
        return Some(x.clone());
    }
    None
}

/// select.minmax-limit: `X > MIN ? X : MIN` and the like are X.
fn limit_select(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let ty = term_type(sx, true_value)?;
    let LlvmType::Integer(bits) = scalar(&ty) else {
        return None;
    };
    let bits = *bits;
    let (mut predicate, mut left, mut right) = (predicate, left, right);
    if as_constant(sx, left).is_some() {
        (left, right) = (right, left);
        predicate = swapped(predicate);
    }
    let limit = splat(sx, right)?;
    if !same(sx, right, false_value) || !same(sx, left, true_value) {
        return None;
    }
    let sign = BigInt::one() << (bits - 1);
    let expected = match predicate {
        Predicate::Sgt => sign,
        Predicate::Slt => sign - 1u8,
        Predicate::Ugt => BigInt::zero(),
        Predicate::Ult => mask(bits),
        _ => return None,
    };
    (limit == expected).then(|| left.clone())
}

/// select.bit-test: LLVM's simplifySelectBitTest.
fn bit_test(
    sx: &Sx<'_>,
    true_value: &Term,
    false_value: &Term,
    x: &Term,
    mask_value: &BigInt,
    bits: u32,
    unset: bool,
) -> Option<Simplified> {
    let full = mask(bits);
    let pick = |first: bool| Some(if first { true_value } else { false_value }.clone());
    for (arm, other) in [(true_value, false_value), (false_value, true_value)] {
        if let Some((value, constant)) = binary_operands(sx, arm, GenericOp::And)
            && same(sx, other, x)
            && same(sx, &value, x)
            && let Some(constant) = splat(sx, &constant)
            && *mask_value == (&full ^ (&constant & &full))
        {
            return pick(!unset);
        }
    }
    if !mask_value.is_zero() && (mask_value & (mask_value - 1u8)).is_zero() {
        let single = |disjunction: OperationId| {
            splat(sx, &operand(sx, disjunction, 1)).is_some_and(|v| v == *mask_value)
        };
        if let Some(disjunction) = producer(sx, true_value, GenericOp::Or)
            && same(sx, false_value, x)
            && same(sx, &operand(sx, disjunction, 0), x)
            && single(disjunction)
        {
            if unset && property_flags(sx, Props::Op(disjunction)) & FLAG_DISJOINT != 0 {
                return None;
            }
            return pick(unset);
        }
        if let Some(disjunction) = producer(sx, false_value, GenericOp::Or)
            && same(sx, true_value, x)
            && same(sx, &operand(sx, disjunction, 0), x)
            && single(disjunction)
        {
            if !unset && property_flags(sx, Props::Op(disjunction)) & FLAG_DISJOINT != 0 {
                return None;
            }
            return pick(unset);
        }
    }
    None
}

fn complete_constant(sx: &Sx<'_>, term: &Term) -> Option<BigInt> {
    let lanes = as_constant(sx, term).and_then(|c| int_lanes(&c))?;
    if lanes.iter().any(IntLane::is_undef) {
        return None;
    }
    splat(sx, term)
}

/// LLVM's decomposeBitTest: a condition as `(X & Mask) == 0` (true) or `!= 0` (false): sign
/// checks, unsigned power-of-two bounds, a truncation to i1 or its negation, and `(X & M)
/// eq/ne 0`.
pub fn decompose_bit_test(sx: &Sx<'_>, term: &Term) -> Option<(Term, BigInt, bool)> {
    let negated = not_operand(sx, term, false);
    for (candidate, invert) in [(Some(term.clone()), false), (negated, true)] {
        let Some(candidate) = candidate else {
            continue;
        };
        let truncation = producer(sx, &candidate, GenericOp::Trunc);
        let ty = term_type(sx, &candidate);
        if let (Some(truncation), Some(ty)) = (truncation, ty)
            && boolean_type(&ty)
        {
            // trunc X to i1 is (X & 1) != 0.
            return Some((operand(sx, truncation, 0), BigInt::one(), invert));
        }
    }
    let (predicate, x, constant_term) = comparison(sx, term, GenericOp::Icmp)?;
    let value = complete_constant(sx, &constant_term);
    let ty = term_type(sx, &x);
    let (Some(value), Some(ty)) = (value, ty) else {
        return None;
    };
    let LlvmType::Integer(bits) = scalar(&ty) else {
        return None;
    };
    let bits = *bits;
    let full = mask(bits);
    let sign = BigInt::one() << (bits - 1);
    let power = !value.is_zero() && (&value & (&value - 1u8)).is_zero();
    let low_mask = ((&value + 1u8) & &value).is_zero() && value != full;
    use Predicate::*;
    match predicate {
        Slt if value.is_zero() => Some((x, sign, false)),
        Sgt if value == full => Some((x, sign, true)),
        Sle if value == full => Some((x, sign, false)),
        Sge if value.is_zero() => Some((x, sign, true)),
        Ult if power => Some((x, &full ^ (&value - 1u8), true)),
        Uge if power => Some((x, &full ^ (&value - 1u8), false)),
        Ule if low_mask => Some((x, &full ^ &value, true)),
        Ugt if low_mask => Some((x, &full ^ &value, false)),
        _ => None,
    }
}

/// select.equivalence: LLVM's simplifySelectWithEquivalence.
fn equivalence(
    sx: &mut Sx<'_>,
    replacements: &[(Term, Term)],
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let saved = sx.use_undef;
    sx.use_undef = false;
    let recurse = sx.recurse;
    let simplified_false = simplify_with_replaced(sx, false_value, replacements, recurse, false);
    sx.use_undef = saved;
    let simplified_false = simplified_false.unwrap_or_else(|| false_value.clone());
    let recurse = sx.recurse;
    let simplified_true = simplify_with_replaced(sx, true_value, replacements, recurse, true)
        .unwrap_or_else(|| true_value.clone());
    same(sx, &simplified_false, &simplified_true).then(|| false_value.clone())
}

fn dereferenceable_constant(sx: &Sx<'_>, term: &Term) -> bool {
    global_value(sx, term).is_some_and(|glob| glob.linkage != Linkage::ExternWeak)
}

/// LLVM's canReplacePointersIfEqual.
pub fn can_replace_pointers(sx: &Sx<'_>, from: &Term, to: &Term) -> bool {
    let Some(ty) = term_type(sx, to) else {
        return true;
    };
    if !matches!(scalar(&ty), LlvmType::Pointer { .. }) {
        return true;
    }
    let constant = as_constant(sx, to);
    if constant
        .as_ref()
        .is_some_and(|c| matches!(**c, Const::Null { .. }))
        && !ty.is_vector()
    {
        return true;
    }
    if constant.is_some() && dereferenceable_constant(sx, to) {
        return true;
    }
    underlying_object(sx, from).is(&underlying_object(sx, to))
}

/// LLVM's simplifySelectWithICmpCond.
fn with_icmp_condition(
    sx: &mut Sx<'_>,
    condition: &Term,
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let (mut predicate, left, right) = comparison(sx, condition, GenericOp::Icmp)?;
    let result = min_max_select(sx, predicate, &left, &right, true_value, false_value);
    if result.is_some() {
        return result;
    }
    let (mut true_value, mut false_value) = (true_value, false_value);
    if predicate == Predicate::Ne {
        predicate = Predicate::Eq;
        (true_value, false_value) = (false_value, true_value);
    }
    let result = limit_select(sx, predicate, &left, &right, true_value, false_value);
    if result.is_some() {
        return result;
    }
    if predicate == Predicate::Eq && is_zero(sx, &right) {
        let conjunction = binary_operands(sx, &left, GenericOp::And);
        let bits = term_type(sx, &left).and_then(|ty| match scalar(&ty) {
            LlvmType::Integer(bits) => Some(*bits),
            _ => None,
        });
        if let (Some((value, constant)), Some(bits)) = (&conjunction, bits)
            && let Some(mask_value) = complete_constant(sx, constant)
        {
            let result = bit_test(sx, true_value, false_value, value, &mask_value, bits, true);
            if result.is_some() {
                return result;
            }
        }
        // select.funnel-guard and select.rotate-guard
        for (funnel, other, guard) in [
            (true_value, false_value, true),
            (false_value, true_value, false),
        ] {
            let Some((name, arguments)) = intrinsic(sx, funnel) else {
                continue;
            };
            if name != "llvm.fshl" && name != "llvm.fshr" {
                continue;
            }
            let [a, b, amount] = arguments[..3] else {
                unreachable!()
            };
            let (a, b, amount) = (Term::Value(a), Term::Value(b), Term::Value(amount));
            if !same(sx, &amount, &left) {
                continue;
            }
            let kept = if name == "llvm.fshl" { &a } else { &b };
            if guard && same(sx, other, kept) {
                return Some(other.clone());
            }
            if !guard && same(sx, &a, &b) && same(sx, other, &a) {
                return Some(funnel.clone());
            }
        }
        // select.abs-guard
        for (arm, negated_arm) in [(true_value, false_value), (false_value, true_value)] {
            let absolute = intrinsic(sx, arm);
            let negation = producer(sx, negated_arm, GenericOp::Sub);
            if let (Some((name, arguments)), Some(negation)) = (absolute, negation)
                && name == "llvm.abs"
                && same(sx, &Term::Value(arguments[0]), &left)
                && is_zero(sx, &operand(sx, negation, 0))
                && let Some((inner, inner_arguments)) = intrinsic(sx, &operand(sx, negation, 1))
                && inner == "llvm.abs"
                && same(sx, &Term::Value(inner_arguments[0]), &left)
            {
                return Some(false_value.clone());
            }
        }
    }
    if predicate == Predicate::Eq {
        let integer =
            term_type(sx, &left).is_some_and(|ty| matches!(scalar(&ty), LlvmType::Integer(_)));
        if integer || can_replace_pointers(sx, &left, &right) {
            let result = equivalence(
                sx,
                &[(left.clone(), right.clone())],
                true_value,
                false_value,
            );
            if result.is_some() {
                return result;
            }
        }
        if integer || can_replace_pointers(sx, &right, &left) {
            let result = equivalence(
                sx,
                &[(right.clone(), left.clone())],
                true_value,
                false_value,
            );
            if result.is_some() {
                return result;
            }
        }
        if let Some((first, second)) = binary_operands(sx, &left, GenericOp::Or)
            && is_zero(sx, &right)
        {
            let result = equivalence(
                sx,
                &[(first, right.clone()), (second, right.clone())],
                true_value,
                false_value,
            );
            if result.is_some() {
                return result;
            }
        }
        if let Some((first, second)) = binary_operands(sx, &left, GenericOp::And)
            && is_all_ones(sx, &right)
        {
            let result = equivalence(
                sx,
                &[(first, right.clone()), (second, right.clone())],
                true_value,
                false_value,
            );
            if result.is_some() {
                return result;
            }
        }
    }
    None
}

/// select.bit-test through decomposeBitTest (simplifySelectWithBitTest).
fn bit_test_condition(
    sx: &Sx<'_>,
    condition: &Term,
    true_value: &Term,
    false_value: &Term,
) -> Option<Simplified> {
    let (x, mask_value, unset) = decompose_bit_test(sx, condition)?;
    let ty = term_type(sx, &x)?;
    let LlvmType::Integer(bits) = scalar(&ty) else {
        return None;
    };
    bit_test(sx, true_value, false_value, &x, &mask_value, *bits, unset)
}

// simplifySelectWithFCmp

/// m_NonZeroNotDenormalFP of a constant, in every lane.
fn nonzero_normal(sx: &Sx<'_>, term: &Term) -> bool {
    let Some(constant) = as_constant(sx, term) else {
        return false;
    };
    let Some(lanes) = constant_elements(&constant) else {
        return false;
    };
    if lanes.is_empty() {
        return false;
    }
    for lane in &lanes {
        let Const::Fp { ty, bits } = &**lane else {
            return false;
        };
        if !is_float_format(ty) {
            return false;
        }
        let Some(fmt) = float_format(ty) else {
            return false;
        };
        let value = decode_value(fmt, *bits);
        if value.float_class == FloatClass::Finite {
            if value.magnitude.is_zero() {
                return false;
            }
            // Subnormal: the biased exponent is zero.
            if (bits >> fmt.field_bits()) & fmt.max_exponent() == 0 {
                return false;
            }
        }
    }
    true
}

/// CmpInst::isEquivalence for floating comparisons.
fn is_equivalence(
    sx: &Sx<'_>,
    predicate: Predicate,
    flags: u32,
    left: &Term,
    right: &Term,
) -> bool {
    let constant = if as_constant(sx, left).is_some() {
        left
    } else {
        right
    };
    match predicate {
        Predicate::Ueq => flags & FLAG_NNAN != 0 && nonzero_normal(sx, constant),
        Predicate::Oeq => nonzero_normal(sx, constant),
        _ => false,
    }
}

fn fp_inverse(predicate: Predicate) -> Option<Predicate> {
    match predicate {
        Predicate::Oeq => Some(Predicate::Une),
        Predicate::Une => Some(Predicate::Oeq),
        Predicate::Ueq => Some(Predicate::One),
        Predicate::One => Some(Predicate::Ueq),
        _ => None,
    }
}

/// select.fp-equivalence and select.fp-nsz: LLVM's simplifySelectWithFCmp.
fn with_fcmp_condition(
    sx: &mut Sx<'_>,
    condition: &Term,
    true_value: &Term,
    false_value: &Term,
    properties: Props,
) -> Option<Simplified> {
    let compare = producer(sx, condition, GenericOp::Fcmp)?;
    let mut predicate = property_predicate(sx, Props::Op(compare))?;
    let flags = property_flags(sx, Props::Op(compare));
    let (mut left, mut right) = (operand(sx, compare, 0), operand(sx, compare, 1));
    let (mut true_value, mut false_value) = (true_value, false_value);
    let mut equivalent = is_equivalence(sx, predicate, flags, &left, &right);
    if let Some(inverse_predicate) = fp_inverse(predicate)
        && is_equivalence(sx, inverse_predicate, flags, &left, &right)
    {
        (true_value, false_value) = (false_value, true_value);
        predicate = inverse_predicate;
        equivalent = true;
    }
    if equivalent {
        for replacement in [
            [(left.clone(), right.clone())],
            [(right.clone(), left.clone())],
        ] {
            let result = equivalence(sx, &replacement, true_value, false_value);
            if result.is_some() {
                return result;
            }
        }
    }
    if same(sx, &left, false_value) && same(sx, &right, true_value) {
        (left, right) = (right, left);
    }
    if !(same(sx, &left, true_value) && same(sx, &right, false_value)) {
        return None;
    }
    if property_flags(sx, properties) & FLAG_NSZ != 0 {
        if predicate == Predicate::Oeq {
            return Some(false_value.clone());
        }
        if predicate == Predicate::Une {
            return Some(true_value.clone());
        }
    }
    None
}

// isSelectWithIdenticalPHI

fn incoming_for(sx: &Sx<'_>, phi: ValueId, block: BlockId) -> Option<ValueId> {
    let values: Vec<ValueId> = incoming(sx, phi)
        .into_iter()
        .filter(|(source, _)| *source == block)
        .map(|(_, value)| value)
        .collect();
    (values.len() == 1).then(|| values[0])
}

/// LLVM's isSelectWithIdenticalPHI.
fn identical_phi(sx: &Sx<'_>, phi: &Term, identical: &Term) -> bool {
    let (block, other_block) = (phi_block(sx, phi), phi_block(sx, identical));
    if block.is_none() || block != other_block {
        return false;
    }
    let (Term::Value(phi_value), Term::Value(identical_value)) = (phi, identical) else {
        panic!("AssertionError: PHIs are values");
    };
    let (phi_value, identical_value) = (*phi_value, *identical_value);
    let edges = incoming(sx, phi_value);
    if edges.len() != 2 {
        return false;
    }
    let mut differing = Vec::new();
    for (source, value) in &edges {
        let other = incoming_for(sx, identical_value, *source);
        if other.is_none_or(|other| !same(sx, &Term::Value(*value), &Term::Value(other))) {
            differing.push(*source);
        }
    }
    if differing.len() != 1 {
        return false;
    }
    let first = incoming_for(sx, phi_value, differing[0]).unwrap_or(phi_value);
    let second = incoming_for(sx, identical_value, differing[0]).unwrap_or(identical_value);
    let (Some(first), Some(second)) = (
        select_operands(sx, &Term::Value(first)),
        select_operands(sx, &Term::Value(second)),
    ) else {
        return false;
    };
    if !same(sx, &first.0, &second.0) {
        return false;
    }
    let (other_value, identical_other) = if same(sx, &first.1, &second.1) {
        (first.2, second.2)
    } else if same(sx, &first.2, &second.2) {
        (first.1, second.1)
    } else {
        return false;
    };
    let inner = select_operands(sx, &other_value);
    let Some((_, a, b)) = inner else {
        return false;
    };
    if !same(sx, &identical_other, identical) {
        return false;
    }
    (same(sx, &a, identical) && same(sx, &b, phi)) || (same(sx, &a, phi) && same(sx, &b, identical))
}

/// select.md in the order of LLVM's simplifySelectInst.
pub fn simplify_select(
    sx: &mut Sx<'_>,
    operands: &[Term],
    ty: &LlvmType,
    properties: Props,
) -> Option<Simplified> {
    let (condition, true_value, false_value) = (&operands[0], &operands[1], &operands[2]);
    if let Some(condition_constant) = as_constant(sx, condition) {
        let (true_constant, false_constant) =
            (as_constant(sx, true_value), as_constant(sx, false_value));
        if let (Some(true_constant), Some(false_constant)) = (true_constant, false_constant)
            && let Some(folded) = fold(sx, &condition_constant, &true_constant, &false_constant, ty)
        {
            return Some(Term::Const(folded));
        }
        if condition_constant.is_poison() {
            return Some(Term::Const(Const::poison(ty.clone())));
        }
        if undef(sx, condition) {
            return Some(
                if as_constant(sx, false_value).is_some() {
                    false_value
                } else {
                    true_value
                }
                .clone(),
            );
        }
        if is_true(sx, condition) {
            return Some(true_value.clone());
        }
        if is_zero(sx, condition) {
            return Some(false_value.clone());
        }
    }
    let result = boolean_rules(sx, condition, true_value, false_value);
    if result.is_some() {
        return result;
    }
    if same(sx, true_value, false_value) {
        return Some(true_value.clone());
    }
    if same(sx, condition, true_value) {
        if is_zero(sx, false_value) {
            return Some(condition.clone());
        }
        if is_true(sx, false_value) {
            return Some(Term::Const(boolean(ty, true)));
        }
    }
    if same(sx, condition, false_value) {
        if is_true(sx, true_value) {
            return Some(condition.clone());
        }
        if is_zero(sx, true_value) {
            return Some(Term::Const(boolean(ty, false)));
        }
    }
    if is_poison(sx, true_value)
        || (undef(sx, true_value) && implies_poison(sx, false_value, condition, 0))
    {
        return Some(false_value.clone());
    }
    if is_poison(sx, false_value)
        || (undef(sx, false_value) && implies_poison(sx, true_value, condition, 0))
    {
        return Some(true_value.clone());
    }
    if let Some(result) = partial_vectors(sx, true_value, false_value, ty) {
        return Some(Term::Const(result));
    }
    let result = with_icmp_condition(sx, condition, true_value, false_value)
        .or_else(|| bit_test_condition(sx, condition, true_value, false_value))
        .or_else(|| with_fcmp_condition(sx, condition, true_value, false_value, properties));
    if result.is_some() {
        return result;
    }
    if let Some((premise, premise_true)) = dominating_condition(sx)
        && let Some(implied) = implied_value(sx, &Term::Value(premise), condition, premise_true, 0)
    {
        return Some(if implied { true_value } else { false_value }.clone());
    }
    if phi_block(sx, true_value).is_some() && phi_block(sx, false_value).is_some() {
        if identical_phi(sx, true_value, false_value) {
            return Some(false_value.clone());
        }
        if identical_phi(sx, false_value, true_value) {
            return Some(true_value.clone());
        }
    }
    None
}
