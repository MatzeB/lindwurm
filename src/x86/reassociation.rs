//! Reassociate scheduled sums for the critical path, as LLVM's MachineCombiner does for
//! associative operations (Python's `ir_transform/reassociate.py` with the x86 parts of
//! `x86/reassociation.py`).
//!
//! [`reassociate_scheduled`] rewrites `t = a op b; s = t op c` into `t = a op c; s = t op b`
//! where `b` is ready later than `a` and `c` and the change shortens the chain to `s`: the inner
//! operation then runs while `b` is still being computed, and `b` waits for one operation instead
//! of two. BLAKE2b's `a = a + b + m` is the case, with `b` from the previous step's rotation and
//! `a` and the message word `m` long ready.
//!
//! It runs on the blocks of loops, in scheduled machine MIR before register allocation, and only
//! swaps two operands, so the schedule, the instructions and the register pressure stay as they
//! are. Depth is the longest path from the block's inputs through register operands, each
//! operation adding its latency (`instruction_latency`); state operands add nothing. Operations
//! are visited in schedule order, so a late value moves outwards along a chain one step per
//! operation.
//!
//! The families are the register forms of the associative and commutative integer operations by
//! width, with a LEA of base plus index counted as an addition. Conditions: the inner operation is
//! in the outer one's block, of the same family, and read by nothing else; neither operation's
//! other results (flags) are read; the swapped operands are not tied and take the same register
//! class; the two operations can read as many loads from memory as before, one each; and `b`
//! lives across nothing new. Where the schedule computes `c` between the two, the inner operation
//! moves down to the outer one if it writes nothing but its result.
//!
//! An explicit loop-carried chain (Python's `_carried_chain`), an accumulator updated by two
//! operations of one family from the loop argument to the backedge value, is rebalanced to put
//! the carried value last, so that each iteration waits for one operation instead of two. The
//! block is tried with that bias first; where it raises a register bank's demand above the
//! bank's size and by more than one over the original schedule, the block falls back to the
//! ordinary rewrites.
//!
//! With `lengthen` (`--reassociate-lengthen`, on by default) a block outside an accumulator
//! chain takes the swaps that keep a register busy longer as well, where its peak pressure
//! afterwards stays within the bank, or does not rise where it exceeded it already; else the block
//! is reassociated without them. CPython's `k_mul` is the case: `carry = (carry + z[i]) + a[i] *
//! f`, the product computed between the two sums, so that adding the carry last keeps `z[i]` and
//! the carry live across the multiply, and takes one sum off the carry's chain per digit, as LLVM's
//! MachineCombiner does.

use crate::graph::loops::compute_loopinfo;
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::operands::{AddressTarget, Relocation};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::support::block_pressure;
use crate::x86::schedule::pressure::operand_tied_result;
use crate::x86::schedule::pressure::{PressureBank, compute_liveness, x86_pressure_banks};

/// The associative kind of an operation (name and width) with the indices of its operand pair.
type Family = ((&'static str, u32), usize, usize);

const REGISTER_FORMS: [(Opcode, (&str, u32)); 10] = [
    (ADD64rr, ("add", 64)),
    (ADD32rr, ("add", 32)),
    (AND64rr, ("and", 64)),
    (AND32rr, ("and", 32)),
    (OR64rr, ("or", 64)),
    (OR32rr, ("or", 32)),
    (XOR64rr, ("xor", 64)),
    (XOR32rr, ("xor", 32)),
    (IMUL64rr, ("mul", 64)),
    (IMUL32rr, ("mul", 32)),
];
const LEAS: [(Opcode, (&str, u32)); 2] = [(LEA64r, ("add", 64)), (LEA64_32r, ("add", 32))];

/// The associative kind of `operation` with its operand pair, or none (Python's `x86_family`).
fn family(cx: &Context, operation: OperationId) -> Option<Family> {
    let opcode = opcode_of(cx, operation)?;
    let operands = cx.operation(operation).operands().len();
    if let Some(&(_, kind)) = REGISTER_FORMS.iter().find(|(n, _)| *n == opcode) {
        return (operands == 2).then_some((kind, 0, 1));
    }
    let &(_, kind) = LEAS.iter().find(|(n, _)| *n == opcode)?;
    if operands != 2 {
        return None;
    }
    let properties = cx
        .operation(operation)
        .properties::<crate::mir::OperationProperties>()?;
    let Some(PropValue::Mem(lea)) = properties.fields().first() else {
        return None;
    };
    if lea.base < 0
        || lea.index < 0
        || lea.base == lea.index
        || lea.scale != 0
        || lea.segment.is_some()
        || lea.address.as_ref().is_some_and(|constant| {
            constant.offset != 0
                || constant.relocation != Relocation::Absolute
                || constant.target != AddressTarget::None
        })
    {
        return None;
    }
    Some((kind, lea.base as usize, lea.index as usize))
}

fn latency(cx: &Context, operation: OperationId) -> i64 {
    i64::from(crate::x86::cmov_conversion::instruction_latency(
        cx, operation,
    ))
}

/// A plain load with one reader, which can read the memory itself (Python's `x86_folded_load`).
fn folded_load(cx: &Context, value: ValueId) -> bool {
    let ValueProducer::Operation(owner) = cx.value(value).owner else {
        return false;
    };
    opcode_of(cx, owner).is_some_and(|op| matches!(op, MOV64rm | MOV32rm))
        && cx.value(value).uses().len() == 1
}

fn operand(cx: &Context, operation: OperationId, index: usize) -> ValueId {
    cx.operand(cx.operation(operation).operands()[index])
        .value
        .expect("an operand value")
}

/// Reassociate the sums of every block of a loop; return whether any changed.
pub fn reassociate_scheduled(
    cx: &mut Context,
    function: &MIFunction,
    enabled: bool,
    lengthen: bool,
    policy: &X86Policy,
) -> bool {
    if !enabled {
        return false;
    }
    let blocks = function.blocks(cx).to_vec();
    let predecessors = |block: BlockId| -> Vec<BlockId> {
        cx.block(block)
            .incoming()
            .iter()
            .map(|&e| cx.edge(e).source)
            .collect()
    };
    let successors = |block: BlockId| -> Vec<BlockId> {
        cx.block(block)
            .outgoing()
            .iter()
            .map(|&e| cx.edge(e).dest)
            .collect()
    };
    let info = compute_loopinfo(blocks[0], predecessors, successors);
    let mut changed = false;
    let mut liveness = None;
    let mut banks: Option<Vec<PressureBank>> = None;
    for block in blocks {
        if info
            .node_to_loop
            .get(&block)
            .is_none_or(|id| info.loops[id.0].depth == 0)
        {
            continue;
        }
        let mut chain = carried_chain(cx, block);
        if chain.is_empty() && lengthen {
            let liveness = liveness.get_or_insert_with(|| compute_liveness(cx, function));
            let banks = banks.get_or_insert_with(|| x86_pressure_banks(cx, function, policy));
            let live_out = &liveness[&block].live_out;
            let before = block_pressure(cx, block, banks, live_out);
            let original_order = cx.block(block).operations().to_vec();
            let original_values = operand_values(cx, &original_order);
            if !reassociate_block(cx, block, &mut chain, true) {
                continue;
            }
            // Busy registers may rise to the bank's size, or not at all in a block whose
            // pressure exceeds it already.
            let peaks = block_pressure(cx, block, banks, live_out);
            if banks
                .iter()
                .zip(peaks.iter().zip(&before))
                .all(|(bank, (peak, before))| {
                    peak.count <= (bank.registers.len() as i64).max(before.count)
                })
            {
                changed = true;
                continue;
            }
            restore(cx, block, original_order, &original_values);
        }
        if chain.is_empty() {
            changed |= reassociate_block(cx, block, &mut chain, false);
            continue;
        }
        // Try the recurrence-biased schedule as a block. All operands stay in the same block, so
        // its change in order preserves edge liveness.
        let original_order = cx.block(block).operations().to_vec();
        let original_values = operand_values(cx, &original_order);
        let length = chain.len();
        let trial_changed = reassociate_block(cx, block, &mut chain, false);
        if chain.len() == length {
            changed |= trial_changed;
            continue;
        }
        let liveness = liveness.get_or_insert_with(|| compute_liveness(cx, function));
        let banks = banks.get_or_insert_with(|| x86_pressure_banks(cx, function, policy));
        let live_out = &liveness[&block].live_out;
        let peaks = block_pressure(cx, block, banks, live_out);
        if banks
            .iter()
            .zip(&peaks)
            .all(|(bank, peak)| peak.count <= bank.registers.len() as i64)
        {
            changed = true;
            continue;
        }
        let new_order = cx.block(block).operations().to_vec();
        let new_values: Vec<(OperandId, Option<ValueId>)> = original_values
            .iter()
            .map(|&(operand, _)| (operand, cx.operand(operand).value))
            .collect();
        restore(cx, block, original_order, &original_values);
        let before = block_pressure(cx, block, banks, live_out);
        // Moving a sum to its late input keeps its two inputs live briefly in place of its
        // single result. Bound that increase even when the block already exceeds the bank's
        // estimated capacity.
        if banks
            .iter()
            .zip(peaks.iter().zip(&before))
            .all(|(bank, (peak, before))| {
                peak.count <= (bank.registers.len() as i64).max(before.count + 1)
            })
        {
            restore(cx, block, new_order, &new_values);
            changed = true;
            continue;
        }
        changed |= reassociate_block(cx, block, &mut HashMap::default(), false);
    }
    changed
}

/// The operands of the associative operations of `operations` with their values, which
/// reassociation may swap.
fn operand_values(cx: &Context, operations: &[OperationId]) -> Vec<(OperandId, Option<ValueId>)> {
    operations
        .iter()
        .filter(|&&operation| family(cx, operation).is_some())
        .flat_map(|&operation| cx.operation(operation).operands().to_vec())
        .map(|operand| (operand, cx.operand(operand).value))
        .collect()
}

/// Put back an order of `block`'s operations and the values of operands.
fn restore(
    cx: &mut Context,
    block: BlockId,
    order: Vec<OperationId>,
    values: &[(OperandId, Option<ValueId>)],
) {
    cx.reorder_operations(block, order);
    for &(operand, value) in values {
        if cx.operand(operand).value != value {
            cx.set_operand(operand, value);
        }
    }
}

/// Sets of loop arguments a value depends on, as bits.
#[derive(Clone, PartialEq, Eq)]
struct Bits(Vec<u64>);

impl Bits {
    fn single(index: usize, count: usize) -> Self {
        let mut words = vec![0; count.div_ceil(64)];
        words[index / 64] |= 1 << (index % 64);
        Self(words)
    }

    fn is_empty(&self) -> bool {
        self.0.iter().all(|&w| w == 0)
    }

    fn union(&mut self, other: &Bits) {
        for (word, other) in self.0.iter_mut().zip(&other.0) {
            *word |= other;
        }
    }

    fn intersects(&self, other: &Bits) -> bool {
        self.0.iter().zip(&other.0).any(|(a, b)| a & b != 0)
    }
}

/// The carried operand for each two-operation accumulator update (Python's `_carried_chain`).
///
/// Follow a direct backedge or a single-entry latch. Only associative operations of the same
/// family may link the loop argument to its update. Track all local data dependencies to reject
/// a pair whose other operand depends on that argument as well.
fn carried_chain(cx: &Context, block: BlockId) -> HashMap<ValueId, ValueId> {
    let value_of = |operand: OperandId| cx.operand(operand).value.expect("an edge operand value");
    let mut updates: Vec<Vec<ValueId>> = Vec::new();
    for &edge in cx.block(block).outgoing() {
        let latch = cx.edge(edge).dest;
        if latch == block {
            updates.push(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .map(|&o| value_of(o))
                    .collect(),
            );
        } else if cx.block(latch).incoming().len() == 1
            && cx.block(latch).outgoing().len() == 1
            && cx.edge(cx.block(latch).outgoing()[0]).dest == block
        {
            let back = cx.block(latch).outgoing()[0];
            updates.push(
                cx.edge(back)
                    .operands()
                    .iter()
                    .map(|&operand| {
                        let value = value_of(operand);
                        if cx.value(value).owner == ValueProducer::Block(latch) {
                            value_of(cx.edge(edge).operands()[cx.value(value).number()])
                        } else {
                            value
                        }
                    })
                    .collect(),
            );
        }
    }
    if updates.len() != 1 {
        return HashMap::default();
    }
    let arguments = cx.block(block).arguments();
    assert_eq!(arguments.len(), updates[0].len(), "an update per argument");
    let roots: Vec<(ValueId, ValueId, (&'static str, u32))> = arguments
        .iter()
        .zip(&updates[0])
        .filter_map(|(&argument, &result)| {
            let ValueProducer::Operation(owner) = cx.value(result).owner else {
                return None;
            };
            if cx.operation(owner).block != Some(block)
                || cx.operation(owner).results()[0] != result
            {
                return None;
            }
            family(cx, owner).map(|family| (argument, result, family.0))
        })
        .collect();
    if roots.is_empty() {
        return HashMap::default();
    }
    let count = roots.len();
    let mut dependencies: HashMap<ValueId, Bits> = roots
        .iter()
        .enumerate()
        .map(|(i, &(root, _, _))| (root, Bits::single(i, count)))
        .collect();
    let empty = Bits(vec![0; count.div_ceil(64)]);
    for &operation in cx.block(block).operations() {
        let mut bits = empty.clone();
        for &operand in cx.operation(operation).operands() {
            if let Some(value) = cx.operand(operand).value
                && cx.value(value).ty != Type::State
                && let Some(found) = dependencies.get(&value)
            {
                bits.union(found);
            }
        }
        if !bits.is_empty() {
            for &result in cx.operation(operation).results() {
                if cx.value(result).ty != Type::State {
                    dependencies.insert(result, bits.clone());
                }
            }
        }
    }
    let depends = |value: ValueId, bit: &Bits| {
        dependencies
            .get(&value)
            .is_some_and(|found| found.intersects(bit))
    };
    let mut chain: HashMap<ValueId, ValueId> = HashMap::default();
    for &(root, update, kind) in &roots {
        let bit = dependencies[&root].clone();
        let mut path: HashMap<ValueId, ValueId> = HashMap::default();
        let mut value = update;
        while value != root && dependencies.get(&value) == Some(&bit) {
            let ValueProducer::Operation(operation) = cx.value(value).owner else {
                break;
            };
            if cx.operation(operation).block != Some(block) {
                break;
            }
            let Some((family_kind, i, j)) = family(cx, operation) else {
                break;
            };
            if family_kind != kind || value != cx.operation(operation).results()[0] {
                break;
            }
            let (first, second) = (operand(cx, operation, i), operand(cx, operation, j));
            let first_dep = depends(first, &bit);
            if first_dep == depends(second, &bit) {
                break;
            }
            let carried = if first_dep { first } else { second };
            path.insert(value, carried);
            value = carried;
        }
        if value == root {
            for (&result, &intermediate) in &path {
                let Some(&carried) = path.get(&intermediate) else {
                    continue;
                };
                // Each interior sum already has one reader on the path. Another use observes a
                // partial accumulator. Rebalance one two-operation update, leaving unobserved
                // runs of many sums in their established accumulator register.
                let begins_update = carried == root || cx.value(carried).uses().len() > 1;
                let ends_update = result == update || cx.value(result).uses().len() > 1;
                if begins_update && ends_update {
                    chain.insert(result, carried);
                }
            }
        }
    }
    chain
}

fn positions(cx: &Context, block: BlockId) -> HashMap<OperationId, usize> {
    cx.block(block)
        .operations()
        .iter()
        .enumerate()
        .map(|(index, &operation)| (operation, index))
        .collect()
}

fn reassociate_block(
    cx: &mut Context,
    block: BlockId,
    chain: &mut HashMap<ValueId, ValueId>,
    lengthen: bool,
) -> bool {
    let mut position = positions(cx, block);
    let mut depth: HashMap<ValueId, i64> = HashMap::default();
    let mut changed = false;
    for operation in cx.block(block).operations().to_vec() {
        if let Some(family) = family(cx, operation)
            && reassociate(
                cx,
                operation,
                family,
                block,
                &mut position,
                &mut depth,
                chain,
                lengthen,
            )
        {
            changed = true;
        }
        let ready = cx
            .operation(operation)
            .operands()
            .iter()
            .filter_map(|&o| cx.operand(o).value)
            .filter(|&v| cx.value(v).ty != Type::State)
            .map(|v| depth.get(&v).copied().unwrap_or(0))
            .max()
            .unwrap_or(0);
        let own = ready + latency(cx, operation);
        for &result in cx.operation(operation).results() {
            depth.insert(result, own);
        }
    }
    changed
}

/// Swap an operand of `outer` with one of the operation computing its other operand where that
/// shortens the chain to `outer`'s result; with `lengthen` also where a register is then busy
/// longer.
// The parameters of Python's `_reassociate`.
#[allow(clippy::too_many_arguments)]
fn reassociate(
    cx: &mut Context,
    outer: OperationId,
    (kind, first, second): Family,
    block: BlockId,
    position: &mut HashMap<OperationId, usize>,
    depth: &mut HashMap<ValueId, i64>,
    chain: &mut HashMap<ValueId, ValueId>,
    lengthen: bool,
) -> bool {
    if !only_first_result_read(cx, outer) {
        return false;
    }
    let step = latency(cx, outer);
    let depth_of = |value: ValueId| depth.get(&value).copied().unwrap_or(0);
    let mut best: Option<((bool, i64), OperationId, usize, usize)> = None;
    for (inside, outside) in [(first, second), (second, first)] {
        let Some(inner) = inner(cx, outer, inside, kind, block, position) else {
            continue;
        };
        if !replaceable(cx, outer, outside) {
            continue;
        }
        let (_, x, y) = family(cx, inner).expect("an inner operation of the family");
        let c = operand(cx, outer, outside);
        let (dx, dy, dc) = (
            depth_of(operand(cx, inner, x)),
            depth_of(operand(cx, inner, y)),
            depth_of(c),
        );
        let carried = chain.get(&cx.operation(outer).results()[0]).copied();
        let (late, early) = if carried == Some(operand(cx, inner, x)) {
            (x, y)
        } else if carried == Some(operand(cx, inner, y)) || dy >= dx {
            (y, x)
        } else {
            (x, y)
        };
        let late_value = operand(cx, inner, late);
        let early_value = operand(cx, inner, early);
        let recurrence = Some(late_value) == carried;
        let moves = !defined_before(cx, c, inner, block, position);
        if !replaceable(cx, inner, late)
            || !same_slots(cx, inner, late, outer, outside)
            || (moves && !movable(cx, inner))
        {
            continue;
        }
        let before = (dx.max(dy) + step).max(dc) + step;
        let after = (depth_of(early_value).max(dc) + step).max(depth_of(late_value)) + step;
        if memory_reads(cx, early_value, c, late_value)
            < memory_reads(cx, operand(cx, inner, x), operand(cx, inner, y), c)
        {
            continue;
        }
        if recurrence {
            // Pure address sums can move down to a late operand, within a bank-checked block.
            // Avoid extending the accumulator across a clobber (which may require extra saves
            // even below peak demand).
            let operations = cx.block(block).operations();
            if operations[position[&inner] + 1..position[&outer]]
                .iter()
                .any(|&operation| cx.has_trait(operation, &Trait::Clobbers))
            {
                continue;
            }
        } else if after >= before
            || (!lengthen && lengthens(cx, inner, outer, late_value, c, block, position))
        {
            continue;
        }
        let score = (!recurrence, after);
        if best.is_none_or(|(best_score, ..)| score < best_score) {
            best = Some((score, inner, late, outside));
        }
    }
    let Some(((ordinary, _), inner, late, outside)) = best else {
        return false;
    };
    let c = operand(cx, outer, outside);
    if !defined_before(cx, c, inner, block, position) {
        // The schedule computes c between the two: the inner operation, which only the outer one
        // reads, follows it to the outer one.
        let index = position[&outer] - 1;
        cx.move_operation(inner, block, index);
        *position = positions(cx, block);
    }
    let late_value = operand(cx, inner, late);
    let inner_operand = cx.operation(inner).operands()[late];
    cx.set_operand(inner_operand, Some(c));
    let outer_operand = cx.operation(outer).operands()[outside];
    cx.set_operand(outer_operand, Some(late_value));
    if !ordinary {
        // Prefer the previous accumulator as the destination where the target can use either
        // operand in place.
        if outside == second
            && replaceable(cx, outer, first)
            && same_slots(cx, outer, first, outer, second)
        {
            let value = operand(cx, outer, first);
            let first_operand = cx.operation(outer).operands()[first];
            cx.set_operand(first_operand, Some(late_value));
            let second_operand = cx.operation(outer).operands()[second];
            cx.set_operand(second_operand, Some(value));
        }
        chain.remove(&cx.operation(outer).results()[0]);
    }
    let (_, x, y) = family(cx, inner).expect("an inner operation of the family");
    let own = depth
        .get(&operand(cx, inner, x))
        .copied()
        .unwrap_or(0)
        .max(depth.get(&operand(cx, inner, y)).copied().unwrap_or(0))
        + latency(cx, inner);
    for &result in cx.operation(inner).results() {
        depth.insert(result, own);
    }
    true
}

/// The operation of the same family that only `outer` reads, at operand `index`.
fn inner(
    cx: &Context,
    outer: OperationId,
    index: usize,
    kind: (&'static str, u32),
    block: BlockId,
    position: &HashMap<OperationId, usize>,
) -> Option<OperationId> {
    let value = operand(cx, outer, index);
    let ValueProducer::Operation(inner) = cx.value(value).owner else {
        return None;
    };
    if cx.operation(inner).block != Some(block)
        || cx.operation(inner).results().first() != Some(&value)
        || cx.value(value).uses().len() != 1
        || !only_first_result_read(cx, inner)
        || position[&inner] > position[&outer]
    {
        return None;
    }
    family(cx, inner).filter(|f| f.0 == kind).map(|_| inner)
}

/// Whether the swap keeps a register busy longer: `late`, read at the outer operation instead of
/// the inner one, lives across what the schedule puts between them, unless it lives on anyway, or
/// `c`, read at the inner operation instead, stops living there. Where the inner operation moves
/// down, its other input takes over the lifetime of its result.
fn lengthens(
    cx: &Context,
    inner: OperationId,
    outer: OperationId,
    late: ValueId,
    c: ValueId,
    block: BlockId,
    position: &HashMap<OperationId, usize>,
) -> bool {
    if position[&outer] - position[&inner] <= 1 || lives_past(cx, late, outer, block, position) {
        return false;
    }
    if !defined_before(cx, c, inner, block, position) {
        return true;
    }
    lives_past(cx, c, outer, block, position)
        || cx
            .value(c)
            .uses()
            .iter()
            .any(|&use_| match cx.operand(use_).owner {
                OperandOwner::Operation(user) => {
                    user != outer && position[&user] > position[&inner]
                }
                OperandOwner::Edge(_) => false,
            })
}

/// Whether `value` lives on after `operation`: something after it or outside its block reads it,
/// or another block defines it, which in a loop keeps it for every iteration.
fn lives_past(
    cx: &Context,
    value: ValueId,
    operation: OperationId,
    block: BlockId,
    position: &HashMap<OperationId, usize>,
) -> bool {
    if cx.value_block(value) != Some(block) {
        return true;
    }
    cx.value(value)
        .uses()
        .iter()
        .any(|&use_| match cx.operand(use_).owner {
            OperandOwner::Edge(_) => true,
            OperandOwner::Operation(user) => {
                cx.operation(user).block != Some(block) || position[&user] > position[&operation]
            }
        })
}

/// The loads that `inner = first op second; outer = inner op outside` can read from memory, one
/// per operation.
fn memory_reads(cx: &Context, first: ValueId, second: ValueId, outside: ValueId) -> i64 {
    (i64::from(folded_load(cx, first)) + i64::from(folded_load(cx, second))).min(1)
        + i64::from(folded_load(cx, outside))
}

/// Whether `operation` may move down to its reader: it writes nothing but its one result, no
/// flags another value might hold in between.
fn movable(cx: &Context, operation: OperationId) -> bool {
    cx.operation(operation).results().len() == 1 && !cx.has_trait(operation, &Trait::Clobbers)
}

fn only_first_result_read(cx: &Context, operation: OperationId) -> bool {
    let results = cx.operation(operation).results();
    !results.is_empty()
        && results[1..]
            .iter()
            .all(|&result| cx.value(result).uses().is_empty())
}

fn class_constraint(
    cx: &Context,
    operation: OperationId,
    index: usize,
) -> Option<crate::mir::ClassConstraint> {
    match crate::x86::regalloc::support::operand_constraints(cx, operation).get(index) {
        Some(Some(Type::Class(class))) => Some(*class),
        _ => None,
    }
}

fn replaceable(cx: &Context, operation: OperationId, index: usize) -> bool {
    class_constraint(cx, operation, index).is_some()
        && operand_tied_result(cx, operation, index).is_none()
}

/// Whether the two operands take values of the same register class, so that their values can
/// trade places.
fn same_slots(
    cx: &Context,
    inner: OperationId,
    late: usize,
    outer: OperationId,
    outside: usize,
) -> bool {
    let one = class_constraint(cx, inner, late).expect("a register class operand");
    let other = class_constraint(cx, outer, outside).expect("a register class operand");
    one.class == other.class && one.subregister == other.subregister && one.outer == other.outer
}

fn defined_before(
    cx: &Context,
    value: ValueId,
    operation: OperationId,
    block: BlockId,
    position: &HashMap<OperationId, usize>,
) -> bool {
    let ValueProducer::Operation(owner) = cx.value(value).owner else {
        return true;
    };
    if cx.operation(owner).block != Some(block) {
        return true;
    }
    position[&owner] < position[&operation]
}
