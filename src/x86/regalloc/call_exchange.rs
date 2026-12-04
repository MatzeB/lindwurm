//! The call-exchange experiments (Python `regalloc/regalloc.py`: `_exchange_entry_value`,
//! `_save_block`, `_later_call_reloads`, `_call_reloads`, `_reads_before_call`,
//! `_exchanged_on_entry`, `_call_ahead`): at a call that leaves a value without a free surviving
//! register, spill the caller's value waiting in a callee-saved register for the return instead,
//! if that is cheaper than spilling the value.

use super::alloc::*;
use super::finish::cfg_rpo;
use super::ordered::OrderedMap;
use crate::graph::dominance::compute_dominator_tree;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, IdMap, IdSet, OperationId, ValueId};
use crate::mir::{Context, MIFunction};
use crate::x86::access::{block_of, value_of_operand};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};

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
    let local = !has("call-exchange") && !by_bytes;
    let benefit = access
        * (spill_store_cost(env.cx, &env.ctx, state, original)
            + later_call_reloads(&env.ctx, state, original, before, local));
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
/// through the call runs, and as often as a read that needs the value in a register follows
/// them: a reload that folds into its reader, or one into a register that a copy from the
/// callee-saved register would fill as well, is no instruction the exchange saves, nor is one on
/// a path that seldom reads the value (`reads_before_call`).
fn later_call_reloads(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    before: OperationId,
    local: bool,
) -> f64 {
    let position = ctx.call_positions[&before];
    let mut total = 0.0;
    if let Some(reloads) = ctx.call_reloads.get(&origin(ctx, value)) {
        for &(block, index, weight, in_register) in reloads {
            if (block == state.block && index >= position)
                || (!local && ctx.reachable[&state.block].contains(&block))
            {
                total += if local { in_register } else { weight };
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
    let mut entries: IdMap<BlockId, Reads> = blocks
        .iter()
        .map(|&b| (b, (HashSet::default(), HashMap::default())))
        .collect();
    let entry = function.entry(cx).expect("an entry block");
    let mut order = cfg_rpo(cx, entry);
    order.reverse();
    // The weights converge only in the limit around a loop; the sets of values do not depend on
    // them.
    for _ in 0..CALL_RELOAD_ROUNDS {
        let mut changed = false;
        for &block in &order {
            let reads = reads_before_call(cx, &env.ctx, block, &entries, None);
            let (old_reads, old_weights) = &entries[&block];
            if reads.0 != *old_reads
                || reads.1.iter().any(|(value, &weight)| {
                    (weight - old_weights.get(value).copied().unwrap_or(0.0)).abs()
                        > 1e-6 * (1.0 + weight)
                })
            {
                changed = true;
            }
            entries.insert(block, reads);
        }
        if !changed {
            break;
        }
    }
    let mut reloads: OrderedMap<ValueId, Vec<(BlockId, usize, f64, f64)>> = OrderedMap::new();
    let mut positions: HashMap<OperationId, usize> = HashMap::default();
    for &block in &blocks {
        reads_before_call(
            cx,
            &env.ctx,
            block,
            &entries,
            Some((&mut reloads, &mut positions)),
        );
    }
    // The blocks with a call, and those a call follows on some path: back from the calls.
    let mut calls_ahead: HashSet<BlockId> = positions.keys().map(|&o| block_of(cx, o)).collect();
    let mut pending: Vec<BlockId> = calls_ahead.iter().copied().collect();
    let mut followed: HashSet<BlockId> = HashSet::default();
    while let Some(block) = pending.pop() {
        for &edge in cx.block(block).incoming() {
            let source = cx.edge(edge).source;
            if followed.insert(source) {
                pending.push(source);
            }
        }
    }
    calls_ahead.extend(followed);
    // Python's bit masks by block index: the blocks are numbered within the function. Only
    // `later_call_reloads` beyond the block at hand reads them (dev builds check `calls_ahead`
    // with them).
    let has = |name: &str| env.ctx.experiments.iter().any(|e| e == name);
    let wanted = has("call-exchange") || has("call-exchange-bytes") || cfg!(debug_assertions);
    let reachable = if wanted {
        reachable_blocks(cx, &blocks, &order)
    } else {
        IdMap::default()
    };
    let dominators = compute_dominator_tree(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    if wanted {
        for &block in &blocks {
            let ahead = positions.keys().any(|&operation| {
                let b = block_of(cx, operation);
                b == block || reachable[&block].contains(&b)
            });
            debug_assert_eq!(
                ahead,
                calls_ahead.contains(&block),
                "calls ahead of a block"
            );
        }
    }
    env.ctx.call_reloads = reloads;
    env.ctx.call_positions = positions;
    env.ctx.reachable = reachable;
    env.ctx.calls_ahead = calls_ahead;
    env.ctx.dominators = Some(dominators);
}

/// Rounds of `call_reloads` at most, for the reload weights around loops.
const CALL_RELOAD_ROUNDS: usize = 16;

/// The values read before any call, and for those with a read that needs the value in a
/// register, how often a reload for it would run.
type Reads = (HashSet<ValueId>, HashMap<ValueId, f64>);

/// The blocks reachable from each block, for `later_call_reloads` under the call-exchange
/// experiments (Python `_reachable_blocks`): a set as large as the function for each block,
/// iterated to a fixed point in postorder `order`.
fn reachable_blocks(
    cx: &Context,
    blocks: &[BlockId],
    order: &[BlockId],
) -> IdMap<BlockId, IdSet<BlockId>> {
    let bound = cx.block_bound();
    let mut reachable: IdMap<BlockId, IdSet<BlockId>> = blocks
        .iter()
        .map(|&b| (b, IdSet::with_bound(bound)))
        .collect();
    let mut changed = true;
    while changed {
        changed = false;
        for &block in order {
            let mut bits = reachable[&block].clone();
            for &edge in cx.block(block).outgoing() {
                let dest = cx.edge(edge).dest;
                bits.insert(dest);
                bits.union_with(&reachable[&dest]);
            }
            if bits.len() != reachable[&block].len() {
                reachable.insert(block, bits);
                changed = true;
            }
        }
    }
    reachable
}

/// The values read in `block`, or in a block after it, before any call, from the block's start,
/// and for those with a read that needs the value in a register, how often a reload for it would
/// run; with `record`, note each call's reloads.
///
/// A read needs the register unless it is an edge operand, a fixed-register or tied operand,
/// which take a copy where they do not take the reload, or an operand the target folds a reload
/// into (`folds_reload`). The reload runs at the first such read on each path: in this block at
/// its weight, after it as often as the successors' reloads run through the edges from here.
// The two optional outputs of Python's `record`.
#[allow(clippy::type_complexity)]
fn reads_before_call(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &IdMap<BlockId, Reads>,
    mut record: Option<(
        &mut OrderedMap<ValueId, Vec<(BlockId, usize, f64, f64)>>,
        &mut HashMap<OperationId, usize>,
    )>,
) -> Reads {
    let mut reads: HashSet<ValueId> = HashSet::default();
    let mut in_register: HashMap<ValueId, f64> = HashMap::default();
    let w = weight(ctx, block);
    for &edge in cx.block(block).outgoing() {
        let dest = cx.edge(edge).dest;
        let (later, later_in_register) = &entries[&dest];
        reads.extend(later.iter().copied());
        reads.extend(
            cx.edge(edge)
                .operands()
                .iter()
                .map(|&o| value_of_operand(cx, o)),
        );
        let dest_weight = weight(ctx, dest);
        let share = if dest_weight > 0.0 {
            super::operation::edge_weight(cx, ctx, edge) / dest_weight
        } else {
            0.0
        };
        for (&value, &reload_weight) in later_in_register {
            *in_register.entry(value).or_insert(0.0) += reload_weight * share;
        }
    }
    for reload_weight in in_register.values_mut() {
        *reload_weight = reload_weight.min(w);
    }
    let operations = cx.block(block).operations();
    for index in (0..operations.len()).rev() {
        let operation = operations[index];
        for r in cx.operation(operation).results() {
            reads.remove(r);
            in_register.remove(r);
        }
        if opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL)) {
            if let Some((reloads, positions)) = record.as_mut() {
                positions.insert(operation, index);
                // Value order of Python's set iteration is irrelevant: only the totals are used.
                for &value in &reads {
                    reloads.get_or_insert_with(value, Vec::new).push((
                        block,
                        index,
                        w,
                        in_register.get(&value).copied().unwrap_or(0.0),
                    ));
                }
            }
            reads.clear();
            in_register.clear();
        }
        let constraints = constraints_of(cx, operation);
        for &operand in cx.operation(operation).operands() {
            let value = value_of_operand(cx, operand);
            reads.insert(value);
            let number = cx.operand(operand).number;
            if matches!(
                constraints.get(number),
                Some(Some(crate::mir::Type::Class(_)))
            ) && tied_result_of(cx, operation, number).is_none()
                && !super::hooks::folds_reload(cx, operation, number)
            {
                in_register.insert(value, w);
            }
        }
    }
    for argument in cx.block(block).arguments() {
        reads.remove(argument);
        in_register.remove(argument);
    }
    (reads, in_register)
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
        || !ctx.calls_ahead.contains(&block)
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
