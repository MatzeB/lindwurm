//! Order the bodies of innermost one-block loops by earliest start, after register allocation
//! (Python `scheduler/loop_order.py` and `x86/loop_order.py`).
//!
//! `order_loop_bodies` reorders each block that branches to itself, its registers fixed: an
//! operation follows what it reads (its SSA operands, among them state), the last writer of a
//! register it reads, writes or clobbers, the readers of a register it writes, and in memory
//! every store or side effect before or after it; loads pass each other. The terminator stays
//! last, and a pair the target wants adjacent (macro fusion), adjacent already, stays so. Among
//! the ready operations the one whose inputs are ready earliest goes first, by the latency along
//! the longest path to it; ties keep the old order.
//!
//! For example, in a loop whose loads feed long chains of compares and blends, the loads of the
//! second half move up beside those of the first half, and the short arithmetic that waits for
//! nothing comes before the chains that wait for the loads:
//!
//! ```text
//! before: load a; chain(a); load b; chain(b); fade(x)
//! after:  load a; fade(x); load b; chain(a); chain(b)
//! ```
//!
//! A processor whose scheduler holds a limited number of waiting operations dispatches in program
//! order and stops when it is full; an order by earliest start fills it with fewer operations
//! that wait. Nothing changes in registers, copies or instruction count.
//!
//! `x86_order_loop_bodies` runs it where `X86Policy::loop_latency_order` asks for it (by default
//! when tuning for Zen 5), after layout and before `x86_break_false_dependencies`, which then sees
//! the final order. A block with a call, an unscheduled operation, a value without a register or
//! more than 1000 operations is left alone.

use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::mir::generic::{GenericOp, GenericTrait};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction};
use crate::x86::access::{owner_of, value_of_operand};
use crate::x86::cmov_conversion::instruction_latency;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::RegisterUnits;
use crate::x86::schedule::adjacency::MacroFusion;
use crate::x86::schedule::normal::{clobbered_register_units, is_state};

/// Whether the target wants two operations kept adjacent (macro fusion).
type Adjacent<'a> = Option<&'a dyn Fn(&Context, OperationId, OperationId) -> bool>;

/// Larger bodies stay as they are: the search is quadratic in their length.
const LIMIT: usize = 1000;

struct Node {
    operation: OperationId,
    index: usize,
    reads: RegisterUnits,
    writes: RegisterUnits,
    loads: bool,
    stores: bool,
    predecessors: Vec<usize>,
    earliest: i64,
}

fn has_x86_trait(cx: &Context, operation: OperationId, flag: u16) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(flag))
}

fn is_mi_operation(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some()
        || GenericOp::from_id(cx.opcode(operation))
            .is_some_and(|generic| generic.has_trait(GenericTrait::MiOperation))
}

/// The units of `value`'s register, none for a token or an undefined value, None where it has
/// no register.
fn units(cx: &Context, value: ValueId) -> Option<RegisterUnits> {
    if is_state(cx, value) {
        return Some(RegisterUnits::EMPTY);
    }
    if let Some(register) = assigned_register(cx, value) {
        return Some(register.units());
    }
    is_arbitrary(cx, value).then_some(RegisterUnits::EMPTY)
}

fn node(cx: &Context, operation: OperationId, index: usize) -> Option<Node> {
    if !is_mi_operation(cx, operation)
        || cx.has_trait(operation, &Trait::Unscheduled)
        || has_x86_trait(cx, operation, traits::IS_CALL)
    {
        return None;
    }
    let mut reads = RegisterUnits::EMPTY;
    for &operand in cx.operation(operation).operands() {
        reads.insert(&units(cx, value_of_operand(cx, operand))?);
    }
    let mut writes = RegisterUnits::EMPTY;
    for &result in cx.operation(operation).results() {
        writes.insert(&units(cx, result)?);
    }
    if cx.has_trait(operation, &Trait::Clobbers) {
        writes.insert(&clobbered_register_units(cx, operation));
    }
    Some(Node {
        operation,
        index,
        reads,
        writes,
        loads: has_x86_trait(cx, operation, traits::MAY_LOAD),
        stores: has_x86_trait(cx, operation, traits::MAY_STORE)
            || has_x86_trait(cx, operation, traits::HAS_SIDE_EFFECTS),
        predecessors: Vec::new(),
        earliest: 0,
    })
}

fn depends(later: &Node, earlier: &Node) -> bool {
    if later.reads.intersects(&earlier.writes)
        || later
            .writes
            .intersects(&earlier.reads.union(&earlier.writes))
    {
        return true;
    }
    if earlier.stores && (later.loads || later.stores) {
        return true;
    }
    later.stores && earlier.loads
}

fn is_self_loop(cx: &Context, block: BlockId) -> bool {
    cx.block(block)
        .outgoing()
        .iter()
        .any(|&edge| cx.edge(edge).dest == block)
}

fn order_block(cx: &mut Context, block: BlockId, adjacent: Adjacent<'_>) -> bool {
    let operations = cx.block(block).operations().to_vec();
    let mut nodes = Vec::with_capacity(operations.len());
    for (index, &operation) in operations.iter().enumerate() {
        let Some(node) = node(cx, operation, index) else {
            return false;
        };
        nodes.push(node);
    }
    let count = nodes.len();
    if !(3..=LIMIT).contains(&count) {
        return false;
    }
    let position: HashMap<OperationId, usize> =
        nodes.iter().map(|n| (n.operation, n.index)).collect();
    let latency: Vec<i64> = nodes
        .iter()
        .map(|n| i64::from(instruction_latency(cx, n.operation)))
        .collect();
    for index in 0..count {
        let mut local = Vec::new();
        let mut register_sources = Vec::new();
        for &operand in cx.operation(nodes[index].operation).operands() {
            let value = value_of_operand(cx, operand);
            if let Some(owner) = owner_of(cx, value)
                && let Some(&source) = position.get(&owner)
            {
                local.push(source);
                if !is_state(cx, value) {
                    register_sources.push(source);
                }
            }
        }
        let mut predecessors: Vec<usize> = (0..index)
            .filter(|&earlier| local.contains(&earlier) || depends(&nodes[index], &nodes[earlier]))
            .collect();
        if index == count - 1 {
            predecessors = (0..count - 1).collect();
        }
        let earliest = predecessors
            .iter()
            .map(|&p| {
                nodes[p].earliest
                    + if register_sources.contains(&p) {
                        latency[p]
                    } else {
                        0
                    }
            })
            .max()
            .unwrap_or(0);
        nodes[index].predecessors = predecessors;
        nodes[index].earliest = earliest;
    }
    // A pair to keep together: the second goes right after the first.
    let mut follower: HashMap<usize, usize> = HashMap::default();
    if let Some(adjacent) = adjacent {
        for pair in nodes.windows(2) {
            if adjacent(cx, pair[0].operation, pair[1].operation) {
                follower.insert(pair[0].index, pair[1].index);
            }
        }
    }
    let mut is_follower = vec![false; count];
    for &second in follower.values() {
        is_follower[second] = true;
    }
    let mut done = vec![false; count];
    let mut order: Vec<usize> = Vec::with_capacity(count);
    while order.len() < count {
        let mut best: Option<usize> = None;
        for node in &nodes {
            let k = node.index;
            if done[k] || is_follower[k] {
                continue;
            }
            if !node.predecessors.iter().all(|&p| done[p]) {
                continue;
            }
            if let Some(&second) = follower.get(&k)
                && !nodes[second]
                    .predecessors
                    .iter()
                    .all(|&p| done[p] || p == k)
            {
                continue;
            }
            if best.is_none_or(|best| node.earliest < nodes[best].earliest) {
                best = Some(k);
            }
        }
        let best = best.expect("a loop body without a ready operation");
        order.push(best);
        done[best] = true;
        if let Some(&second) = follower.get(&best) {
            order.push(second);
            done[second] = true;
        }
    }
    if order.iter().copied().eq(0..count) {
        return false;
    }
    let operations = order.iter().map(|&k| nodes[k].operation).collect();
    cx.reorder_operations(block, operations);
    true
}

/// Order the one-block loops of `function`; the number of blocks changed. Requires assigned
/// registers.
pub fn order_loop_bodies(cx: &mut Context, function: &MIFunction, adjacent: Adjacent<'_>) -> usize {
    let mut changed = 0;
    for block in function.blocks(cx).to_vec() {
        if is_self_loop(cx, block) && order_block(cx, block, adjacent) {
            changed += 1;
        }
    }
    changed
}

/// `order_loop_bodies` with x86 macro fusion, where the policy asks for it.
pub fn x86_order_loop_bodies(cx: &mut Context, function: &MIFunction, policy: &X86Policy) -> usize {
    if !policy.loop_latency_order {
        return 0;
    }
    let fusion = MacroFusion {
        features: policy.features.clone(),
    };
    let fused = |cx: &Context, first: OperationId, second: OperationId| {
        fusion.should_schedule_adjacent(cx, first, second)
    };
    let adjacent: Adjacent<'_> = fusion.enabled().then_some(&fused as _);
    order_loop_bodies(cx, function, adjacent)
}
