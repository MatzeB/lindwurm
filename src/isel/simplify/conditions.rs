//! Conditions: what one comparison or Boolean implies of another, and what dominating branches
//! and assumptions imply where an operation is (Python's `isel/simplify/conditions.py`).
//!
//! [`implied_comparison`] and [`implied_value`] are LLVM's isImpliedCondition for a comparison
//! and for a Boolean value; they return true if the premise (true, or false) implies the
//! conclusion, false if it implies its inverse, None if neither. [`dominating_condition`] is
//! getDomPredecessorCondition, [`implied_by_dominating_condition`] isImpliedByDomCondition, and
//! [`implied_by_assumption`] what simplifyICmpWithDominatingAssume finds in an `llvm.assume`
//! that dominates the operation.
use super::constant_range::{allowed_icmp_region, constant_range};
use super::context::{
    FLAG_NSW, FLAG_NUW, Props, RECURSION_LIMIT, Sx, Term, as_constant, dominator_tree, intrinsic,
    intrinsic_base, is_zero, not_operand, producer, property_flags, property_predicate, same,
    scalar, splat, term_type,
};
use super::predicates::{implied_by_matching, inverse, is_signed, swapped, true_when_equal};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;
use num_traits::{One, Zero};

pub const MAX_DEPTH: usize = 6;

/// The condition the only way into the context block branched on, and whether it was true
/// there; None without such a branch.
pub fn dominating_condition(sx: &Sx<'_>) -> Option<(ValueId, bool)> {
    let block = sx.block?;
    let ins = sx.mir.block(block).incoming();
    if ins.len() != 1 {
        return None;
    }
    let edge = ins[0];
    let source = sx.mir.edge(edge).source;
    let branch = sx.mir.block(source).terminator()?;
    let outs = sx.mir.block(source).outgoing();
    if sx.opcode(branch) != GenericOp::Br.id() || outs.len() != 2 {
        return None;
    }
    let (true_edge, false_edge) = (outs[0], outs[1]);
    if sx.mir.edge(true_edge).dest == sx.mir.edge(false_edge).dest {
        return None;
    }
    Some((sx.operand(branch, 0), edge == true_edge))
}

/// Whether a dominating condition proves `left == right`, at the top level only: as LLVM's
/// simplifyByDomEq, a recursive query gains nothing from it.
pub fn dominating_equal(sx: &Sx<'_>, left: &Term, right: &Term) -> bool {
    if sx.recurse != RECURSION_LIMIT {
        return false;
    }
    implied_by_dominating_condition(sx, Predicate::Eq, left, right) == Some(true)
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

/// The predicate and operands of an `icmp` (or of the comparison `name`, Python's default
/// `I_ICmp`).
pub fn comparison(sx: &Sx<'_>, term: &Term, name: GenericOp) -> Option<(Predicate, Term, Term)> {
    let operation = producer(sx, term, name)?;
    let predicate = property_predicate(sx, Props::Op(operation))?;
    let (first, second) = two_operands(sx, operation);
    Some((predicate, first, second))
}

/// The operands of an `and`/`or`, or of its select spelling.
fn logical(sx: &Sx<'_>, term: &Term, conjunction: bool) -> Option<(Term, Term)> {
    let name = if conjunction {
        GenericOp::And
    } else {
        GenericOp::Or
    };
    if let Some(operation) = producer(sx, term, name) {
        return Some(two_operands(sx, operation));
    }
    let select = producer(sx, term, GenericOp::Select)?;
    let condition = Term::Value(sx.operand(select, 0));
    let true_value = Term::Value(sx.operand(select, 1));
    let false_value = Term::Value(sx.operand(select, 2));
    let ty = term_type(sx, term);
    if !matches!(ty.as_ref().map(scalar), Some(LlvmType::Integer(1))) {
        return None;
    }
    if conjunction && is_zero(sx, &false_value) {
        return Some((condition, true_value));
    }
    if !conjunction && splat(sx, &true_value).is_some_and(|v| v.is_one()) {
        return Some((condition, false_value));
    }
    None
}

/// The first argument of the intrinsic call `name` defining `term`.
fn intrinsic_argument(sx: &Sx<'_>, term: &Term, name: &str) -> Option<Term> {
    let (base, arguments) = intrinsic(sx, term)?;
    // Python indexes the arguments: an IndexError for a call without any.
    (base == name).then(|| Term::Value(arguments[0]))
}

/// LLVM's isTruePredicate for SLE and ULE: structural facts.
fn is_true_predicate(sx: &Sx<'_>, predicate: Predicate, left: &Term, right: &Term) -> bool {
    if term_type(sx, left) != term_type(sx, right) {
        return false;
    }
    if same(sx, left, right) {
        return true_when_equal(predicate);
    }
    let operand = |operation: OperationId, index: usize| Term::Value(sx.operand(operation, index));
    if predicate == Predicate::Sle {
        for name in [GenericOp::Add, GenericOp::Or] {
            if let Some(operation) = producer(sx, right, name)
                && same(sx, &operand(operation, 0), left)
            {
                let constant = splat(sx, &operand(operation, 1));
                let bits = match term_type(sx, left).as_ref().map(scalar) {
                    Some(LlvmType::Integer(bits)) => Some(*bits),
                    _ => None,
                };
                let (Some(constant), Some(bits)) = (constant, bits) else {
                    continue;
                };
                if name == GenericOp::Add
                    && property_flags(sx, Props::Op(operation)) & FLAG_NSW == 0
                {
                    continue;
                }
                return (constant >> (bits - 1)).is_zero();
            }
        }
        if intrinsic_argument(sx, right, "llvm.smax").is_some_and(|a| same(sx, &a, left)) {
            return true;
        }
        return intrinsic_argument(sx, left, "llvm.smin").is_some_and(|a| same(sx, &a, right));
    }
    assert_eq!(predicate, Predicate::Ule, "AssertionError");
    let has_operand = |operation: OperationId, term: &Term| {
        sx.operands(operation)
            .into_iter()
            .any(|v| same(sx, &Term::Value(v), term))
    };
    if let Some(addition) = producer(sx, right, GenericOp::Add)
        && property_flags(sx, Props::Op(addition)) & FLAG_NUW != 0
        && has_operand(addition, left)
    {
        return true;
    }
    if let Some(disjunction) = producer(sx, right, GenericOp::Or)
        && has_operand(disjunction, left)
    {
        return true;
    }
    if intrinsic_argument(sx, right, "llvm.umax").is_some_and(|a| same(sx, &a, left)) {
        return true;
    }
    if let Some(shift) = producer(sx, left, GenericOp::Lshr)
        && same(sx, &operand(shift, 0), right)
    {
        return true;
    }
    if let Some(division) = producer(sx, left, GenericOp::Udiv)
        && same(sx, &operand(division, 0), right)
        && splat(sx, &operand(division, 1)).is_some_and(|divisor| divisor > BigInt::one())
    {
        return true;
    }
    if let Some(conjunction) = producer(sx, left, GenericOp::And)
        && has_operand(conjunction, right)
    {
        return true;
    }
    if intrinsic_argument(sx, left, "llvm.umin").is_some_and(|a| same(sx, &a, right)) {
        return true;
    }
    if let (Some(left_add), Some(right_add)) = (
        producer(sx, left, GenericOp::Add),
        producer(sx, right, GenericOp::Add),
    ) && property_flags(sx, Props::Op(left_add)) & FLAG_NUW != 0
        && property_flags(sx, Props::Op(right_add)) & FLAG_NUW != 0
        && same(sx, &operand(left_add, 0), &operand(right_add, 0))
    {
        let (first, second) = (
            splat(sx, &operand(left_add, 1)),
            splat(sx, &operand(right_add, 1)),
        );
        return matches!((first, second), (Some(first), Some(second)) if first <= second);
    }
    false
}

/// LLVM's isImpliedCondOperands: `predicate left right` implies `predicate other_left
/// other_right`.
fn implied_operands(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    other_left: &Term,
    other_right: &Term,
) -> Option<bool> {
    use Predicate::*;
    let holds = match predicate {
        Slt | Sle => {
            is_true_predicate(sx, Sle, other_left, left)
                && is_true_predicate(sx, Sle, right, other_right)
        }
        Sgt | Sge => {
            is_true_predicate(sx, Sle, left, other_left)
                && is_true_predicate(sx, Sle, other_right, right)
        }
        Ult | Ule => {
            is_true_predicate(sx, Ule, other_left, left)
                && is_true_predicate(sx, Ule, right, other_right)
        }
        Ugt | Uge => {
            is_true_predicate(sx, Ule, left, other_left)
                && is_true_predicate(sx, Ule, other_right, right)
        }
        _ => false,
    };
    holds.then_some(true)
}

/// LLVM's isImpliedCondICmps.
fn implied_comparisons(
    sx: &Sx<'_>,
    premise: (Predicate, Term, Term),
    conclusion: (Predicate, Term, Term),
    premise_true: bool,
) -> Option<bool> {
    let (mut left_predicate, mut l0, mut l1) = premise;
    let (mut right_predicate, mut r0, mut r1) = conclusion;
    if !premise_true {
        left_predicate = inverse(left_predicate);
    }
    // Normalize a common operand to l0/r0.
    if same(sx, &l0, &r1) {
        std::mem::swap(&mut r0, &mut r1);
        right_predicate = swapped(right_predicate);
    }
    if same(sx, &r0, &l1) {
        std::mem::swap(&mut l0, &mut l1);
        left_predicate = swapped(left_predicate);
    }
    if same(sx, &l1, &r1) && (!same(sx, &l0, &r0) || as_constant(sx, &l0).is_some()) {
        std::mem::swap(&mut l0, &mut l1);
        left_predicate = swapped(left_predicate);
        std::mem::swap(&mut r0, &mut r1);
        right_predicate = swapped(right_predicate);
    }
    if same(sx, &l0, &r0)
        && (splat(sx, &l1).is_some() || splat(sx, &r1).is_some())
        && matches!(
            term_type(sx, &l1).as_ref().map(scalar),
            Some(LlvmType::Integer(_))
        )
    {
        let left_range = constant_range(sx, &l1, is_signed(left_predicate), MAX_DEPTH - 1);
        let right_range = constant_range(sx, &r1, is_signed(right_predicate), MAX_DEPTH - 1);
        let region = allowed_icmp_region(left_predicate, &left_range);
        if region.icmp(right_predicate, &right_range) {
            return Some(true);
        }
        if region.icmp(inverse(right_predicate), &right_range) {
            return Some(false);
        }
        if splat(sx, &l1).is_some() && splat(sx, &r1).is_some() {
            return None;
        }
    }
    if same(sx, &l0, &r0) && same(sx, &l1, &r1) {
        return implied_by_matching(left_predicate, right_predicate);
    }
    // L0 = R0 = L1 + R1: L0 >=u L1 implies R0 >=u R1, L0 <u L1 R0 <u R1
    if same(sx, &l0, &r0)
        && matches!(left_predicate, Predicate::Ult | Predicate::Uge)
        && matches!(right_predicate, Predicate::Ult | Predicate::Uge)
        && let Some(addition) = producer(sx, &l0, GenericOp::Add)
    {
        let (first, second) = two_operands(sx, addition);
        if (same(sx, &first, &l1) && same(sx, &second, &r1))
            || (same(sx, &first, &r1) && same(sx, &second, &l1))
        {
            return Some(left_predicate == right_predicate);
        }
    }
    if left_predicate == right_predicate {
        return implied_operands(sx, left_predicate, &l0, &l1, &r0, &r1);
    }
    None
}

/// Whether `premise` (true if `premise_true`, else false) implies `icmp predicate left, right`;
/// LLVM's isImpliedCondition.
pub fn implied_comparison(
    sx: &Sx<'_>,
    premise: &Term,
    predicate: Predicate,
    left: &Term,
    right: &Term,
    premise_true: bool,
    depth: usize,
) -> Option<bool> {
    if depth >= MAX_DEPTH {
        return None;
    }
    if let Some(premise_comparison) = comparison(sx, premise, GenericOp::Icmp) {
        return implied_comparisons(
            sx,
            premise_comparison,
            (predicate, left.clone(), right.clone()),
            premise_true,
        );
    }
    // A true and, or a false or, has both of its operands so.
    if let Some((first, second)) = logical(sx, premise, premise_true) {
        for part in [first, second] {
            let result =
                implied_comparison(sx, &part, predicate, left, right, premise_true, depth + 1);
            if result.is_some() {
                return result;
            }
        }
    }
    None
}

/// Whether `premise` implies the Boolean `conclusion`; LLVM's isImpliedCondition of two values.
/// Python's defaults are `premise_true = True`, `depth = 0`.
pub fn implied_value(
    sx: &Sx<'_>,
    premise: &Term,
    conclusion: &Term,
    premise_true: bool,
    depth: usize,
) -> Option<bool> {
    if same(sx, premise, conclusion) {
        return Some(premise_true);
    }
    let mut conclusion = conclusion.clone();
    let mut invert = false;
    if let Some(negated) = not_operand(sx, &conclusion, false) {
        if same(sx, premise, &negated) {
            return Some(!premise_true);
        }
        conclusion = negated;
        invert = true;
    }
    if let Some((predicate, left, right)) = comparison(sx, &conclusion, GenericOp::Icmp) {
        let result = implied_comparison(sx, premise, predicate, &left, &right, premise_true, depth);
        return result.map(|result| result != invert);
    }
    if depth >= MAX_DEPTH {
        return None;
    }
    if let Some((first, second)) = logical(sx, &conclusion, false) {
        for part in [first, second] {
            if implied_value(sx, premise, &part, premise_true, depth + 1) == Some(true) {
                return Some(!invert);
            }
        }
    }
    if let Some((first, second)) = logical(sx, &conclusion, true) {
        for part in [first, second] {
            if implied_value(sx, premise, &part, premise_true, depth + 1) == Some(false) {
                return Some(invert);
            }
        }
    }
    None
}

/// LLVM's isImpliedByDomCondition.
pub fn implied_by_dominating_condition(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
) -> Option<bool> {
    let (value, is_true) = dominating_condition(sx)?;
    implied_comparison(sx, &Term::Value(value), predicate, left, right, is_true, 0)
}

/// The `llvm.assume` calls of the function.
fn assumptions(sx: &Sx<'_>) -> std::rc::Rc<Vec<OperationId>> {
    if let Some(known) = &*sx.state.assumptions.borrow() {
        if cfg!(debug_assertions) {
            assert_eq!(**known, find_assumptions(sx), "stale assumptions");
        }
        return known.clone();
    }
    let found = std::rc::Rc::new(find_assumptions(sx));
    *sx.state.assumptions.borrow_mut() = Some(found.clone());
    found
}

/// The `llvm.assume` calls of the function, in order.
fn find_assumptions(sx: &Sx<'_>) -> Vec<OperationId> {
    let Some(function) = sx.function else {
        return Vec::new();
    };
    let mut result = Vec::new();
    for &block in function.blocks(sx.mir) {
        for &operation in sx.mir.block(block).operations() {
            if sx.mir.operation(operation).results().is_empty()
                && intrinsic_call(sx, operation).as_deref() == Some("llvm.assume")
            {
                result.push(operation);
            }
        }
    }
    result
}

/// The base name of an intrinsic a call without results calls.
pub fn intrinsic_call(sx: &Sx<'_>, operation: OperationId) -> Option<String> {
    if sx.opcode(operation) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let GenericProps::BuiltinCall(record) = sx.generic(operation) else {
        panic!("a builtin call without its properties");
    };
    Some(intrinsic_base(&record.callee_name))
}

/// LLVM's isValidAssumeForContext, as far as the MIR knows positions: the assumption comes
/// before the operation in its block, or its block strictly dominates the operation's.
fn valid_for_context(sx: &Sx<'_>, assumption: OperationId) -> bool {
    let Some(block) = sx.block else {
        return false;
    };
    let assumption_block = sx
        .mir
        .operation(assumption)
        .block
        .expect("a placed operation");
    if assumption_block == block {
        let Some(position) = sx.position else {
            return false;
        };
        if sx.mir.operation(position).block != Some(block) {
            return false;
        }
        let operations = sx.mir.block(block).operations();
        let index = |operation| {
            operations
                .iter()
                .position(|&o| o == operation)
                .expect("ValueError: not in its block")
        };
        return index(assumption) < index(position);
    }
    let Some(tree) = dominator_tree(sx) else {
        return false;
    };
    if !tree.is_reachable(block) {
        return false;
    }
    tree.strictly_dominates(assumption_block, block)
}

/// What a dominating `llvm.assume` implies of `icmp predicate left, right`
/// (simplifyICmpWithDominatingAssume).
pub fn implied_by_assumption(
    sx: &Sx<'_>,
    predicate: Predicate,
    left: &Term,
    right: &Term,
) -> Option<bool> {
    if as_constant(sx, left).is_some() && as_constant(sx, right).is_some() {
        return None;
    }
    for &assumption in assumptions(sx).iter() {
        // The condition; the call may thread state or not.
        let condition = sx
            .operands(assumption)
            .into_iter()
            .find(|&v| !sx.is_state(v))
            .expect("StopIteration: an assumption without a condition");
        let result =
            implied_comparison(sx, &Term::Value(condition), predicate, left, right, true, 0);
        if result.is_some() && valid_for_context(sx, assumption) {
            return result;
        }
    }
    None
}
