//! Combine the two halves of a word that are computed apart into one computation on the word,
//! before scalar legalization (Python's `isel/combined_halves.py`).
//!
//! A two-field struct that SROA split and that is returned in one register ends in
//! `zext lo | zext hi << w`, each half loading its field and applying the same bitwise
//! operations. Where the halves are one tree of AND, OR and XOR whose leaves pair up, the tree
//! runs once, on words. A pair of leaves is
//!
//! - two loads of the halves' bytes, the low half's first in the layout's byte order: one load
//!   of the word;
//! - two constants: the constant word of both;
//! - the halves of one word, `trunc x` and `trunc (x >> w)`: `x`.
//!
//! [`combine_halves`] takes the join, an OR or ADD of the disjoint halves.
//! [`combine_half_test`] takes the zero and all-ones tests `(lo | hi) == 0` and
//! `(lo & hi) == -1`, and their negations, which hold for the word as they do for the pair. Both
//! need at least one pair of loads.
//!
//! A half has 8, 16 or 32 bits; the target allows the word's width with its largest profitable
//! unaligned access. Each node of the halves has no other user, so that nothing narrow survives.
//! The loads are neither volatile nor atomic and lie in the join's block. Two loads of one state
//! read the word there. Of loads at different states, the earlier one's bytes must be unchanged
//! at the later one's state (`memory_disambiguate`), and its state output must lead there alone,
//! each state on the way read by one operation: no write that only the earlier load ordered can
//! then come before the word's load.
//!
//! [`load_vector_as_integer`] loads a vector of 2, 4 or 8 bytes as the integer its users read,
//! when each user is a bitcast to that integer or a store of the vector, so that x86 loads into a
//! general register rather than into an XMM register and then moves it out.
use super::byte_combine::depends_on;
use super::memory_disambiguate::{
    address_difference, load_unchanged_at, memory_address, store_size, unordered_load,
};
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, ValueId};
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::state::{input_state, optional_input_state, state_result};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use std::collections::HashSet;

type Cx<'a, 'b, X> = &'a mut RewriteContext<'b, X>;

const LOGIC: [GenericOp; 3] = [GenericOp::And, GenericOp::Or, GenericOp::Xor];
/// Operations of both halves together.
const MAX_NODES: usize = 32;
/// Pairs a match may try, counting those it gives up: trying both orders of a commuted
/// operation's operands could otherwise grow exponentially.
const MAX_PAIRS: usize = 128;
/// State operations between two loads at different states.
const MAX_CHAIN: usize = 16;

/// Two loads of the low and the high half of a word.
#[derive(Clone, Copy)]
struct WordLoad {
    low: OperationId,
    high: OperationId,
    /// The load whose state the word is read at.
    later: OperationId,
}

enum Plan {
    Load(WordLoad),
    Constant(BigInt),
    /// A word whose halves were split apart.
    Word(ValueId),
    Logic(GenericOp, Box<Plan>, Box<Plan>),
}

struct Match {
    block: Option<BlockId>,
    /// The width of a half.
    bits: u32,
    /// The narrow operations that the word's tree replaces, users first.
    nodes: Vec<OperationId>,
    loads: Vec<WordLoad>,
    pairs: usize,
}

impl Match {
    /// The definition of a node that only the halves read.
    fn take<X>(&mut self, cx: &RewriteContext<'_, X>, value: ValueId) -> Option<OperationId> {
        let operation = matchers::defining_op(cx.context, value)?;
        if cx.context.operation(operation).block != self.block
            || uses(cx, value) != 1
            || self.nodes.len() >= MAX_NODES
        {
            return None;
        }
        self.nodes.push(operation);
        Some(operation)
    }

    fn undo(&mut self, nodes: usize, loads: usize) {
        self.nodes.truncate(nodes);
        self.loads.truncate(loads);
    }
}

fn uses<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> usize {
    cx.context.value(value).uses().len()
}

fn operation_of<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> OperationId {
    matchers::defining_op(cx.context, value).expect("the result of an operation")
}

fn generic_op<X>(cx: &RewriteContext<'_, X>, operation: OperationId, op: GenericOp) -> bool {
    cx.context.opcode(operation) == op.id()
}

fn half_bits<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<u32> {
    match cx.value_type(value) {
        LlvmType::Integer(bits @ (8 | 16 | 32)) => Some(bits),
        _ => None,
    }
}

/// The value as a signed integer of `bits` bits (Python's `signed_integer`).
fn signed_integer(value: BigInt, bits: u32) -> BigInt {
    let modulus = BigInt::from(1) << bits;
    let value = ((value % &modulus) + &modulus) % &modulus;
    if value >= (BigInt::from(1) << (bits - 1)) {
        value - modulus
    } else {
        value
    }
}

/// The plan of the word whose halves are `low` and `high`.
fn match_pair<X>(
    cx: &RewriteContext<'_, X>,
    found: &mut Match,
    low: ValueId,
    high: ValueId,
) -> Option<Plan> {
    found.pairs += 1;
    if found.pairs > MAX_PAIRS {
        return None;
    }
    let low_constant = matchers::int_constant(cx.context, low);
    let high_constant = matchers::int_constant(cx.context, high);
    if let (Some(low_constant), Some(high_constant)) = (low_constant, high_constant) {
        let bits = found.bits;
        let mask = (BigInt::from(1) << bits) - 1;
        let word = ((high_constant & &mask) << bits) | (low_constant & &mask);
        return Some(Plan::Constant(signed_integer(word, 2 * bits)));
    }
    if low_constant.is_some() || high_constant.is_some() {
        return None;
    }
    if let Some(split) = split_word(cx, found, low, high) {
        return Some(split);
    }
    let (nodes, loads) = (found.nodes.len(), found.loads.len());
    let low_op = found.take(cx, low);
    let high_op = found.take(cx, high);
    let mut plan = None;
    if let (Some(low_op), Some(high_op)) = (low_op, high_op)
        && cx.context.opcode(low_op) == cx.context.opcode(high_op)
    {
        if generic_op(cx, low_op, GenericOp::Load) {
            plan = match_loads(cx, found, low_op, high_op);
        } else if let Some(&op) = LOGIC.iter().find(|&&op| generic_op(cx, low_op, op)) {
            plan = match_logic(cx, found, op, low_op, high_op);
        }
    }
    if plan.is_none() {
        found.undo(nodes, loads);
    }
    plan
}

/// The same operation on pairs of operands, in either order.
fn match_logic<X>(
    cx: &RewriteContext<'_, X>,
    found: &mut Match,
    op: GenericOp,
    low: OperationId,
    high: OperationId,
) -> Option<Plan> {
    let first = matchers::data_inputs(cx.context, low);
    let second = matchers::data_inputs(cx.context, high);
    let (a, b) = (first[0], first[1]);
    let (c, d) = (second[0], second[1]);
    let (nodes, loads) = (found.nodes.len(), found.loads.len());
    for (x, y) in [(c, d), (d, c)] {
        if let Some(left) = match_pair(cx, found, a, x)
            && let Some(right) = match_pair(cx, found, b, y)
        {
            return Some(Plan::Logic(op, Box::new(left), Box::new(right)));
        }
        found.undo(nodes, loads);
    }
    None
}

/// `x` if the halves are `trunc x` and `trunc (x >> w)` of a word.
fn split_word<X>(
    cx: &RewriteContext<'_, X>,
    found: &mut Match,
    low: ValueId,
    high: ValueId,
) -> Option<Plan> {
    let bits = found.bits;
    if !matchers::matches(cx.context, low, &[GenericOp::Trunc])
        || !matchers::matches(cx.context, high, &[GenericOp::Trunc])
    {
        return None;
    }
    let word = cx.input(low, 0);
    let shifted = cx.input(high, 0);
    if uses(cx, low) != 1
        || uses(cx, high) != 1
        || cx.value_type(word) != LlvmType::Integer(2 * bits)
        || !matchers::matches(cx.context, shifted, &[GenericOp::Lshr, GenericOp::Ashr])
        || cx.input(shifted, 0) != word
        || matchers::int_constant(cx.context, cx.input(shifted, 1)) != Some(&BigInt::from(bits))
    {
        return None;
    }
    found.nodes.push(operation_of(cx, low));
    found.nodes.push(operation_of(cx, high));
    if uses(cx, shifted) == 1 {
        found.nodes.push(operation_of(cx, shifted));
    }
    Some(Plan::Word(word))
}

fn pointer<X>(cx: &RewriteContext<'_, X>, load: OperationId) -> ValueId {
    matchers::data_inputs(cx.context, load)[0]
}

fn match_loads<X>(
    cx: &RewriteContext<'_, X>,
    found: &mut Match,
    low: OperationId,
    high: OperationId,
) -> Option<Plan> {
    if !unordered_load(cx, low) || !unordered_load(cx, high) {
        return None;
    }
    let low_address = memory_address(cx, pointer(cx, low))?;
    let high_address = memory_address(cx, pointer(cx, high))?;
    let (first, second) = if cx.layout.little_endian() {
        (low_address, high_address)
    } else {
        (high_address, low_address)
    };
    if address_difference(cx, &first, &second) != Some(BigInt::from(found.bits / 8)) {
        return None;
    }
    let low_state = optional_input_state(cx.context, low)?;
    let high_state = optional_input_state(cx.context, high)?;
    let later = if low_state == high_state
        || (leads_to(cx, low, high_state) && load_unchanged_at(cx, low, high_state))
    {
        high
    } else if leads_to(cx, high, low_state) && load_unchanged_at(cx, high, low_state) {
        low
    } else {
        return None;
    };
    let plan = WordLoad { low, high, later };
    found.loads.push(plan);
    Some(Plan::Load(plan))
}

/// Whether the load's state output reaches `state` alone: each state on the way has one user, an
/// operation of the block with one state result.
fn leads_to<X>(cx: &RewriteContext<'_, X>, load: OperationId, state: ValueId) -> bool {
    let block = cx.context.operation(load).block;
    let mut current = state_result(cx.context, load);
    for _ in 0..MAX_CHAIN {
        if current == state {
            return true;
        }
        let &[use_] = cx.context.value(current).uses() else {
            return false;
        };
        let OperandOwner::Operation(owner) = cx.context.operand(use_).owner else {
            return false;
        };
        if cx.context.operation(owner).block != block {
            return false;
        }
        let mut results = cx
            .context
            .operation(owner)
            .results()
            .iter()
            .copied()
            .filter(|&result| cx.context.value(result).ty == Type::State);
        let (Some(result), None) = (results.next(), results.next()) else {
            return false;
        };
        current = result;
    }
    false
}

fn match_word<X>(
    cx: &RewriteContext<'_, X>,
    low: ValueId,
    high: ValueId,
    anchor: OperationId,
    max_bytes: u32,
) -> Option<(Match, Plan)> {
    let bits = half_bits(cx, low)?;
    if bits / 4 > max_bytes || cx.value_type(high) != cx.value_type(low) {
        return None;
    }
    let mut found = Match {
        block: cx.context.operation(anchor).block,
        bits,
        nodes: Vec::new(),
        loads: Vec::new(),
        pairs: 0,
    };
    let plan = match_pair(cx, &mut found, low, high)?;
    // Without a pair of loads there is no access to combine; other rules see the arithmetic as
    // such.
    if found.loads.is_empty() {
        return None;
    }
    // A word's load reads the address of the half at the lower one at the later load's state,
    // whose output it takes over. That address may not depend on the loads replaced, as through
    // a read of the later state. The state comes before the later load's, which the old loads
    // only read, and their values have no users but the halves.
    let replaced: HashSet<OperationId> = found
        .loads
        .iter()
        .flat_map(|pair| [pair.low, pair.high])
        .collect();
    let little = cx.layout.little_endian();
    for pair in &found.loads {
        let first = if little { pair.low } else { pair.high };
        if depends_on(cx, vec![pointer(cx, first)], &replaced) {
            return None;
        }
    }
    Some((found, plan))
}

/// A new operation before `anchor` with only the given fields: it copies no flags from an
/// operation of its opcode.
fn emit<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    op: GenericOp,
    ty: &LlvmType,
    operands: &[ValueId],
    fields: Fields,
) -> ValueId {
    let operation = cx
        .build(op)
        .before(anchor)
        .fresh()
        .ty(ty)
        .operands(operands.iter().copied())
        .fields(fields)
        .emit()
        .expect("a well-formed operation");
    cx.result(operation)
}

fn build<X>(cx: Cx<'_, '_, X>, found: &Match, plan: &Plan, anchor: OperationId) -> ValueId {
    let ty = LlvmType::Integer(2 * found.bits);
    match plan {
        Plan::Constant(value) => cx.constant_before(anchor, Const::Int(ty, value.clone())),
        Plan::Word(value) => *value,
        Plan::Load(load) => load_word(cx, load, &ty, anchor),
        Plan::Logic(op, left, right) => {
            let left = build(cx, found, left, anchor);
            let right = build(cx, found, right, anchor);
            emit(cx, anchor, *op, &ty, &[left, right], Fields::new())
        }
    }
}

fn alignment<X>(cx: &RewriteContext<'_, X>, load: OperationId) -> i64 {
    match matchers::generic(cx.context, load) {
        GenericProps::Load(record) if record.align != 0 => record.align as i64,
        _ => 1,
    }
}

/// A load of `ty` from the pointer of `source` at the state `state`, before `anchor`.
fn emit_load<X>(
    cx: Cx<'_, '_, X>,
    anchor: OperationId,
    ty: &LlvmType,
    source: OperationId,
    state: ValueId,
) -> OperationId {
    let (pointer, align) = (pointer(cx, source), alignment(cx, source));
    cx.build(GenericOp::Load)
        .before(anchor)
        .fresh()
        .ty(ty)
        .operand(pointer)
        .state(state)
        .fields(Fields::new().align(align))
        .emit()
        .expect("a well-formed load")
}

/// Load the word at the later load's state. The later load's state output becomes the word
/// load's; the earlier one's, which leads there, is bypassed.
fn load_word<X>(cx: Cx<'_, '_, X>, plan: &WordLoad, ty: &LlvmType, anchor: OperationId) -> ValueId {
    let first = if cx.layout.little_endian() {
        plan.low
    } else {
        plan.high
    };
    let state = input_state(cx.context, plan.later);
    let load = emit_load(cx, anchor, ty, first, state);
    let output = state_result(cx.context, load);
    let earlier = if plan.later == plan.low {
        plan.high
    } else {
        plan.low
    };
    let later_output = state_result(cx.context, plan.later);
    cx.context.replace_uses_with(later_output, Some(output));
    let earlier_output = state_result(cx.context, earlier);
    let earlier_input = input_state(cx.context, earlier);
    if earlier_input == state {
        cx.context.replace_uses_with(earlier_output, Some(output));
    } else {
        cx.context
            .replace_uses_with(earlier_output, Some(earlier_input));
    }
    cx.result(load)
}

/// Replace `operation` by `value` and erase the narrow operations.
fn finish<X>(cx: Cx<'_, '_, X>, operation: OperationId, value: ValueId, nodes: &[OperationId]) {
    let old = cx.result(operation);
    cx.context.replace_uses_with(old, Some(value));
    cx.context.invalidate_operation(operation);
    for &node in nodes {
        cx.context.invalidate_operation(node);
    }
}

/// `(lo, hi, nodes)` of a join `zext lo | zext hi << w` of two w-bit halves; the nodes are the
/// extensions and the shift.
fn halves<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<(ValueId, ValueId, Vec<OperationId>)> {
    let LlvmType::Integer(width @ (16 | 32 | 64)) = cx.value_type(cx.result(operation)) else {
        return None;
    };
    let inputs = matchers::data_inputs(cx.context, operation);
    for (shifted, extended) in [(inputs[0], inputs[1]), (inputs[1], inputs[0])] {
        if !matchers::matches(cx.context, shifted, &[GenericOp::Shl])
            || !matchers::matches(cx.context, extended, &[GenericOp::Zext])
            || uses(cx, shifted) != 1
            || uses(cx, extended) != 1
        {
            continue;
        }
        let high_extended = cx.input(shifted, 0);
        if !matchers::matches(cx.context, high_extended, &[GenericOp::Zext])
            || uses(cx, high_extended) != 1
        {
            continue;
        }
        let low = cx.input(extended, 0);
        let high = cx.input(high_extended, 0);
        let bits = width / 2;
        if cx.value_type(low) != LlvmType::Integer(bits)
            || cx.value_type(high) != LlvmType::Integer(bits)
            || matchers::int_constant(cx.context, cx.input(shifted, 1)) != Some(&BigInt::from(bits))
        {
            continue;
        }
        let nodes = vec![
            operation_of(cx, shifted),
            operation_of(cx, extended),
            operation_of(cx, high_extended),
        ];
        return Some((low, high, nodes));
    }
    None
}

/// Compute a join of two halves on the word; see the module documentation.
pub fn combine_halves<X>(cx: Cx<'_, '_, X>, operation: OperationId, max_bytes: u32) -> bool {
    if !generic_op(cx, operation, GenericOp::Or) && !generic_op(cx, operation, GenericOp::Add) {
        return false;
    }
    let Some((low, high, mut nodes)) = halves(cx, operation) else {
        return false;
    };
    let Some((found, plan)) = match_word(cx, low, high, operation, max_bytes) else {
        return false;
    };
    let value = build(cx, &found, &plan, operation);
    nodes.extend(&found.nodes);
    finish(cx, operation, value, &nodes);
    true
}

/// Whether the halves' join answers the test for the word: `(lo | hi) == 0`, `(lo & hi) == -1`
/// and their negations.
fn half_test(predicate: Predicate, join: GenericOp, value: &BigInt) -> bool {
    matches!(predicate, Predicate::Eq | Predicate::Ne)
        && match join {
            GenericOp::Or => *value == BigInt::from(0),
            GenericOp::And => *value == BigInt::from(-1),
            _ => false,
        }
}

/// Test the word for zero or all ones instead of the join of its halves.
pub fn combine_half_test<X>(cx: Cx<'_, '_, X>, operation: OperationId, max_bytes: u32) -> bool {
    if !generic_op(cx, operation, GenericOp::Icmp) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let (joined, constant) = (inputs[0], inputs[1]);
    let GenericProps::Compare(compare) = matchers::generic(cx.context, operation) else {
        return false;
    };
    let predicate = compare.pred;
    let Some(value) = matchers::int_constant(cx.context, constant).cloned() else {
        return false;
    };
    let Some(join) = matchers::defining_op(cx.context, joined) else {
        return false;
    };
    let Some(&join_op) = [GenericOp::Or, GenericOp::And]
        .iter()
        .find(|&&op| generic_op(cx, join, op))
    else {
        return false;
    };
    if !half_test(predicate, join_op, &value)
        || uses(cx, joined) != 1
        || cx.context.operation(join).block != cx.context.operation(operation).block
    {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, join);
    let (a, b) = (inputs[0], inputs[1]);
    for (low, high) in [(a, b), (b, a)] {
        let Some((found, plan)) = match_word(cx, low, high, operation, max_bytes) else {
            continue;
        };
        let word = build(cx, &found, &plan, operation);
        let ty = LlvmType::Integer(2 * found.bits);
        let bound = cx.constant_before(operation, Const::Int(ty.clone(), value));
        let test = emit(
            cx,
            operation,
            GenericOp::Icmp,
            &LlvmType::Integer(1),
            &[word, bound],
            Fields::new().pred(predicate),
        );
        let mut nodes = vec![join];
        nodes.extend(&found.nodes);
        finish(cx, operation, test, &nodes);
        return true;
    }
    false
}

/// Load the vector a bitcast reads as its integer, if every user of the load is such a bitcast
/// or stores the vector.
pub fn load_vector_as_integer<X>(cx: Cx<'_, '_, X>, operation: OperationId) -> bool {
    if !generic_op(cx, operation, GenericOp::Bitcast) {
        return false;
    }
    let vector = cx.input(cx.result(operation), 0);
    let ty = cx.value_type(cx.result(operation));
    let Some(load) = matchers::defining_op(cx.context, vector) else {
        return false;
    };
    let vector_type = cx.value_type(vector);
    let LlvmType::Integer(bits @ (16 | 32 | 64)) = ty else {
        return false;
    };
    if !unordered_load(cx, load)
        || !matches!(
            vector_type,
            LlvmType::Vector {
                scalable: false,
                ..
            }
        )
        || store_size(cx, &vector_type) != Some(u64::from(bits / 8))
    {
        return false;
    }
    let mut casts: Vec<OperationId> = Vec::new();
    let mut stores: Vec<OperandId> = Vec::new();
    for &use_ in cx.context.value(vector).uses() {
        let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            return false;
        };
        if generic_op(cx, user, GenericOp::Bitcast) && cx.value_type(cx.result(user)) == ty {
            casts.push(user);
        } else if generic_op(cx, user, GenericOp::Store)
            && cx.context.operation(user).operands()[0] == use_
        {
            let GenericProps::Store(record) = matchers::generic(cx.context, user) else {
                return false;
            };
            if record.volatile || record.ordering.is_some() {
                return false;
            }
            stores.push(use_);
        } else {
            return false;
        }
    }
    let state = input_state(cx.context, load);
    let word = emit_load(cx, load, &ty, load, state);
    let (old_output, output) = (
        state_result(cx.context, load),
        state_result(cx.context, word),
    );
    cx.context.replace_uses_with(old_output, Some(output));
    let value = cx.result(word);
    for use_ in stores {
        cx.context.set_operand(use_, Some(value));
    }
    for cast in casts {
        let old = cx.result(cast);
        cx.context.replace_uses_with(old, Some(value));
        cx.context.invalidate_operation(cast);
    }
    cx.context.invalidate_operation(load);
    true
}
