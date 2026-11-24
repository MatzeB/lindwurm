//! The call-exchange experiments (Python `regalloc/regalloc.py`: `_exchange_entry_value`,
//! `_save_block`, `_later_call_reloads`, `_call_reloads`, `_reads_before_call`,
//! `_exchanged_on_entry`, `_call_ahead`): at a call that leaves a value without a free surviving
//! register, spill the caller's value waiting in a callee-saved register for the return instead,
//! if that is cheaper than spilling the value.

use super::alloc::*;
use super::finish::cfg_rpo;
use super::ordered::OrderedMap;
use crate::graph::dominance::compute_dominator_tree;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::{Context, MIFunction};
use crate::x86::access::{block_of, operand_values, value_of_operand};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use std::collections::{HashMap, HashSet};

/// Under call-exchange, a surviving register for `original` at the call `before`, made by
/// spilling the caller's value that waits in it for the return, if that is cheaper than spilling
/// `original` (see Python's docstring for the costs).
pub fn exchange_entry_value(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
    register_class: RegisterClass,
    forbidden: &RegisterUnits,
) -> Option<Register> {
    let copy_weight = weight(&env.ctx, state.block);
    let by_bytes = env
        .ctx
        .experiments
        .iter()
        .any(|e| e == "call-exchange-bytes");
    let (access, mov, save) = if by_bytes {
        (5.0, 3.0, 1.5)
    } else {
        (1.0, 1.0, 1.0)
    };
    let has = |name: &str| env.ctx.experiments.iter().any(|e| e == name);
    let local = has("call-exchange-local") && !has("call-exchange") && !by_bytes;
    let mut benefit = access
        * (spill_store_cost(env.cx, &env.ctx, state, original)
            + later_call_reloads(&env.ctx, state, original, before, local));
    if local && env.function.stack_objects.is_empty() {
        // The spill would be the first stack slot: the frame then needs its adjustment,
        // `sub`/`add` or `push`/`pop %rax`, where the save lands; the push of an exchanged
        // register makes room by itself.
        benefit += 2.0 * weight(&env.ctx, save_block(env.cx, &env.ctx, state, original));
    }
    for register in register_class.members() {
        if clobbered(forbidden, register) {
            continue;
        }
        let Some(victim) = register_occupant(state, register) else {
            continue;
        };
        if !waits_for_return(env.cx, victim) {
            continue;
        }
        if !available(
            &state
                .assigned_units
                .without(&state.register[&victim].units()),
            register,
        ) {
            continue;
        }
        let save_weight = weight(&env.ctx, save_block(env.cx, &env.ctx, state, victim));
        let stored = state.in_memory.contains(&victim);
        let cost = mov * copy_weight + save * save_weight * if stored { 1.0 } else { 2.0 };
        if cost <= benefit {
            spill_value(env, state, victim, before);
            return Some(register);
        }
    }
    None
}

/// Where the save of the caller's value `victim` lands if it is spilled here: the nearest common
/// dominator of this block and its other spill points, outside every loop.
fn save_block(
    _cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    victim: ValueId,
) -> BlockId {
    let dominators = ctx.dominators.as_ref().expect("dominators");
    let flow = ctx.flow.as_ref().expect("flow");
    let mut block = state.block;
    if let Some(points) = ctx.spill_points.get(&victim) {
        for point in points {
            block = dominators.nearest_common_dominator(block, point.block);
        }
    }
    let mut loop_id = flow.loops.node_to_loop[&block];
    if flow.loops.loops[loop_id.0].depth == 0 {
        return block;
    }
    while let Some(parent) = flow.loops.loops[loop_id.0].parent {
        if flow.loops.loops[parent.0].depth == 0 {
            break;
        }
        loop_id = parent;
    }
    let header = flow.loops.header(loop_id);
    dominators.immediate_dominator(header).unwrap_or(header)
}

/// The weights of the calls from `before` on, in its block and the blocks reachable from it,
/// after which `value` would be reloaded; with `local`, in its block only, which every path
/// through the call runs.
fn later_call_reloads(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    before: OperationId,
    local: bool,
) -> f64 {
    let position = ctx.call_positions[&before];
    let reachable = &ctx.reachable[&state.block];
    let mut total = 0.0;
    if let Some(reloads) = ctx.call_reloads.get(&origin(ctx, value)) {
        for &(block, index, weight) in reloads {
            if (block == state.block && index >= position) || (!local && reachable.contains(&block))
            {
                total += weight;
            }
        }
    }
    total
}

/// Record, for every value, the calls it lives across and is read after before any other call,
/// on some path, which a spilled value would be reloaded after.
pub fn call_reloads(env: &mut Env) {
    let cx = &*env.cx;
    let function: &MIFunction = &*env.function;
    let blocks: Vec<BlockId> = function.blocks(cx).to_vec();
    let mut entries: HashMap<BlockId, HashSet<ValueId>> =
        blocks.iter().map(|&b| (b, HashSet::new())).collect();
    let entry = function.entry(cx).expect("an entry block");
    let mut order = cfg_rpo(cx, entry);
    order.reverse();
    let mut changed = true;
    while changed {
        changed = false;
        for &block in &order {
            let reads = reads_before_call(cx, &env.ctx, block, &entries, None);
            if reads != entries[&block] {
                entries.insert(block, reads);
                changed = true;
            }
        }
    }
    let mut reloads: OrderedMap<ValueId, Vec<(BlockId, usize, f64)>> = OrderedMap::new();
    let mut positions: HashMap<OperationId, usize> = HashMap::new();
    for &block in &blocks {
        reads_before_call(
            cx,
            &env.ctx,
            block,
            &entries,
            Some((&mut reloads, &mut positions)),
        );
    }
    let mut reachable: HashMap<BlockId, HashSet<BlockId>> =
        blocks.iter().map(|&b| (b, HashSet::new())).collect();
    let mut changed = true;
    while changed {
        changed = false;
        for &block in &order {
            let mut bits = reachable[&block].clone();
            for &edge in cx.block(block).outgoing() {
                let dest = cx.edge(edge).dest;
                bits.insert(dest);
                bits.extend(reachable[&dest].iter().copied());
            }
            if bits.len() != reachable[&block].len() {
                reachable.insert(block, bits);
                changed = true;
            }
        }
    }
    let dominators = compute_dominator_tree(entry, |b| cx.predecessors(b), |b| cx.successors(b));
    env.ctx.call_reloads = reloads;
    env.ctx.call_positions = positions;
    env.ctx.reachable = reachable;
    env.ctx.dominators = Some(dominators);
}

/// The values read in `block`, or in a block after it, before any call, from the block's start;
/// with `record`, note each call's reloads.
fn reads_before_call(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &HashMap<BlockId, HashSet<ValueId>>,
    mut record: Option<(
        &mut OrderedMap<ValueId, Vec<(BlockId, usize, f64)>>,
        &mut HashMap<OperationId, usize>,
    )>,
) -> HashSet<ValueId> {
    let mut reads: HashSet<ValueId> = HashSet::new();
    for &edge in cx.block(block).outgoing() {
        let dest = cx.edge(edge).dest;
        reads.extend(entries[&dest].iter().copied());
        reads.extend(
            cx.edge(edge)
                .operands()
                .iter()
                .map(|&o| value_of_operand(cx, o)),
        );
    }
    let operations = cx.block(block).operations();
    let w = weight(ctx, block);
    for index in (0..operations.len()).rev() {
        let operation = operations[index];
        for r in cx.operation(operation).results() {
            reads.remove(r);
        }
        if opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL)) {
            if let Some((reloads, positions)) = record.as_mut() {
                positions.insert(operation, index);
                // Value order of Python's set iteration is irrelevant: only the totals are used.
                for &value in &reads {
                    reloads
                        .get_or_insert_with(value, Vec::new)
                        .push((block, index, w));
                }
            }
            reads.clear();
        }
        reads.extend(operand_values(cx, operation));
    }
    for argument in cx.block(block).arguments() {
        reads.remove(argument);
    }
    reads
}

/// Under call-exchange, whether a join outside loops had better take the caller's value `value`
/// waiting for the return in memory, since a predecessor brings it there only.
pub fn exchanged_on_entry(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    allocated: &[BlockId],
    value: ValueId,
) -> bool {
    let flow = ctx.flow.as_ref().expect("flow");
    if ctx.call_positions.is_empty()
        || allocated.len() < 2
        || flow.loops.loops[flow.loops.node_to_loop[&block].0].depth > 0
        || !waits_for_return(cx, value)
        || !call_ahead(cx, ctx, block)
    {
        return false;
    }
    let (mut in_memory, mut in_register) = (0.0, 0.0);
    for &edge in cx.block(block).incoming() {
        let source = cx.edge(edge).source;
        if !ctx.allocated_blocks.contains(&source) {
            continue;
        }
        let incoming = &ctx.exit_states[&source];
        if incoming.register.contains_key(&value) {
            in_register += super::operation::edge_weight(cx, ctx, edge);
        } else if incoming.in_memory.contains(&value) {
            in_memory += super::operation::edge_weight(cx, ctx, edge);
        }
    }
    in_memory > 0.0 && in_register <= in_memory
}

/// Whether `block` or a block reachable from it has a call.
fn call_ahead(cx: &Context, ctx: &RegAllocContext, block: BlockId) -> bool {
    let reachable = &ctx.reachable[&block];
    ctx.call_positions.keys().any(|&operation| {
        let b = block_of(cx, operation);
        b == block || reachable.contains(&b)
    })
}
