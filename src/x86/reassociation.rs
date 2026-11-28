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
use crate::graph::loops::compute_loopinfo;
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::operands::{AddressTarget, Relocation};
use crate::x86::schedule::pressure::operand_tied_result;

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
    let Some(PropValue::Mem(lea)) = properties.machine.first() else {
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
pub fn reassociate_scheduled(cx: &mut Context, function: &MIFunction, enabled: bool) -> bool {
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
    for block in blocks {
        if info
            .node_to_loop
            .get(&block)
            .is_some_and(|id| info.loops[id.0].depth > 0)
        {
            changed |= reassociate_block(cx, block);
        }
    }
    changed
}

fn positions(cx: &Context, block: BlockId) -> HashMap<OperationId, usize> {
    cx.block(block)
        .operations()
        .iter()
        .enumerate()
        .map(|(index, &operation)| (operation, index))
        .collect()
}

fn reassociate_block(cx: &mut Context, block: BlockId) -> bool {
    let mut position = positions(cx, block);
    let mut depth: HashMap<ValueId, i64> = HashMap::default();
    let mut changed = false;
    for operation in cx.block(block).operations().to_vec() {
        if let Some(family) = family(cx, operation)
            && reassociate(cx, operation, family, block, &mut position, &mut depth)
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
/// shortens the chain to `outer`'s result.
fn reassociate(
    cx: &mut Context,
    outer: OperationId,
    (kind, first, second): Family,
    block: BlockId,
    position: &mut HashMap<OperationId, usize>,
    depth: &mut HashMap<ValueId, i64>,
) -> bool {
    if !only_first_result_read(cx, outer) {
        return false;
    }
    let step = latency(cx, outer);
    let depth_of = |value: ValueId| depth.get(&value).copied().unwrap_or(0);
    let mut best: Option<(i64, OperationId, usize, usize)> = None;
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
        // Keep the later of the inner operands outside, with c inside instead.
        let (late, early_depth) = if dy >= dx { (y, dx) } else { (x, dy) };
        let late_value = operand(cx, inner, late);
        if !replaceable(cx, inner, late)
            || !same_slots(cx, inner, late, outer, outside)
            || !(defined_before(cx, c, inner, block, position) || movable(cx, inner))
        {
            continue;
        }
        let before = (dx.max(dy) + step).max(dc) + step;
        let after = (early_depth.max(dc) + step).max(dx.max(dy)) + step;
        let early = operand(cx, inner, if late == y { x } else { y });
        if memory_reads(cx, early, c, late_value)
            < memory_reads(cx, operand(cx, inner, x), operand(cx, inner, y), c)
            || lengthens(cx, inner, outer, late_value, c, block, position)
        {
            continue;
        }
        if after < before && best.is_none_or(|(best_after, ..)| after < best_after) {
            best = Some((after, inner, late, outside));
        }
    }
    let Some((_, inner, late, outside)) = best else {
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
