//! The call-exchange experiments (Python `regalloc/regalloc.py`: `_exchange_entry_value`,
//! `_save_block`, `_later_call_reloads`, `_call_reloads`, `_reads_before_call`,
//! `_exchanged_on_entry`, `_call_ahead`): at a call that leaves a value without a free surviving
//! register, spill the caller's value waiting in a callee-saved register for the return instead,
//! if that is cheaper than spilling the value.

use super::alloc::*;
use super::finish::cfg_rpo;
use super::ordered::OrderedMap;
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
    let loop_id = flow.loops.node_to_loop[&block];
    if flow.loops.loops[loop_id.0].depth == 0 {
        return block;
    }
    let header = flow.loops.header(ctx.outermost_loops[loop_id.0]);
    dominators.immediate_dominator(header).unwrap_or(header)
}

/// Nonempty blocks in function order. Within a block, each value's list
/// occupies one contiguous run, from the last call back to the first.
/// The flat storage avoids allocating a map and lists for each switch arm.
#[derive(Default)]
pub struct CallReloads {
    blocks: OrderedMap<BlockId, std::ops::Range<usize>>,
    records: Vec<Reload>,
}

struct Reload {
    value: ValueId,
    index: u32,
    weight: f64,
    in_register: f64,
}

impl CallReloads {
    fn for_value(
        &self,
        range: &std::ops::Range<usize>,
        value: ValueId,
    ) -> impl Iterator<Item = &Reload> {
        let records = &self.records[range.clone()];
        let start = records.partition_point(|r| r.value < value);
        records[start..]
            .iter()
            .take_while(move |r| r.value == value)
    }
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
    let origin = origin(ctx, value);
    let reloads = &ctx.call_reloads;
    let mut total = 0.0;
    if local {
        if let Some(range) = reloads.blocks.get(&state.block) {
            for record in reloads.for_value(range, origin) {
                if (record.index as usize) < position {
                    break;
                }
                total += record.in_register;
            }
        }
        return total;
    }
    let reachable = &ctx.reachable[&state.block];
    for (block, range) in reloads.blocks.iter() {
        let follows = reachable.contains(block);
        if !follows && *block != state.block {
            continue;
        }
        for record in reloads.for_value(range, origin) {
            if follows || record.index as usize >= position {
                total += record.weight;
            }
        }
    }
    total
}

/// Record, for every value, the calls it lives across and is read after before any other call,
/// on some path, which a spilled value would be reloaded after.
pub fn call_reloads(
    env: &mut Env,
    tree: std::rc::Rc<crate::graph::dominance::DominatorTree<BlockId>>,
) {
    let cx = &*env.cx;
    let function: &MIFunction = &*env.function;
    let entry = function.entry(cx).expect("an entry block");
    env.ctx.dominators = Some(tree);
    let is_call = |operation: OperationId| {
        opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
    };
    let blocks: Vec<BlockId> = function.blocks(cx).to_vec();
    if !blocks
        .iter()
        .flat_map(|&block| cx.block(block).operations())
        .any(|&operation| is_call(operation))
    {
        return;
    }
    let mut entries: IdMap<BlockId, Reads> = blocks.iter().map(|&b| (b, Vec::new())).collect();
    let mut table = ReadTable::new(cx);
    let mut order = cfg_rpo(cx, entry);
    order.reverse();
    let local_reads: IdMap<BlockId, Reads> = order
        .iter()
        .map(|&block| {
            let reads = reads_before_call(cx, &env.ctx, block, &entries, &mut table, None);
            (block, reads)
        })
        .collect();
    // A call cuts off every successor read. For the other blocks, successor reads survive unless
    // a definition in this block shadows them.
    let definitions: IdMap<BlockId, Option<Vec<ValueId>>> = order
        .iter()
        .map(|&block| {
            let operations = cx.block(block).operations();
            let defined = (!operations.iter().any(|&operation| is_call(operation))).then(|| {
                let mut defined = cx.block(block).arguments().to_vec();
                for &operation in operations {
                    defined.extend_from_slice(cx.operation(operation).results());
                }
                defined
            });
            (block, defined)
        })
        .collect();
    // The weights converge only in the limit around a loop; the sets of values do not depend on
    // them.
    for _ in 0..CALL_RELOAD_ROUNDS {
        let mut changed = false;
        for &block in &order {
            let local = &local_reads[&block];
            let reads = match &definitions[&block] {
                None => local.clone(),
                Some(defined) => {
                    successor_reload_reads(cx, &env.ctx, block, &entries, &mut table);
                    for &value in defined {
                        table.remove(value);
                    }
                    for &(value, weight) in local {
                        table.read(value);
                        if let Some(weight) = weight {
                            table.set_in_register(value, weight);
                        }
                    }
                    table.sorted_reads()
                }
            };
            if reads_changed(&entries[&block], &reads) {
                changed = true;
            }
            entries.insert(block, reads);
        }
        if !changed {
            break;
        }
    }
    let mut reloads = CallReloads::default();
    let mut positions: HashMap<OperationId, usize> = HashMap::default();
    for &block in &blocks {
        let start = reloads.records.len();
        reads_before_call(
            cx,
            &env.ctx,
            block,
            &entries,
            &mut table,
            Some((&mut reloads, &mut positions)),
        );
        if reloads.records.len() != start {
            // Each call contributes at most one record per value.
            reloads.records[start..]
                .sort_unstable_by_key(|r| (r.value, std::cmp::Reverse(r.index)));
            reloads.blocks.insert(block, start..reloads.records.len());
        }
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
}

/// Whether `new` reads other values than `old`, or a reload weight of `new` differs from the old
/// one (0 if none) by more than the tolerance. Both are sorted by value.
fn reads_changed(old: &Reads, new: &Reads) -> bool {
    if old.len() != new.len() || old.iter().zip(new).any(|(a, b)| a.0 != b.0) {
        return true;
    }
    old.iter().zip(new).any(|(&(_, old_weight), &(_, weight))| {
        weight.is_some_and(|weight| {
            (weight - old_weight.unwrap_or(0.0)).abs() > 1e-6 * (1.0 + weight)
        })
    })
}

/// Rounds of `call_reloads` at most, for the reload weights around loops.
const CALL_RELOAD_ROUNDS: usize = 16;

/// The values read before any call, by id, and for those with a read that needs the value in a
/// register, how often a reload for it would run.
type Reads = Vec<(ValueId, Option<f64>)>;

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
fn reads_before_call(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &IdMap<BlockId, Reads>,
    table: &mut ReadTable,
    mut record: Option<(&mut CallReloads, &mut HashMap<OperationId, usize>)>,
) -> Reads {
    successor_reload_reads(cx, ctx, block, entries, table);
    let w = weight(ctx, block);
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            table.read(value_of_operand(cx, operand));
        }
    }
    let operations = cx.block(block).operations();
    for index in (0..operations.len()).rev() {
        let operation = operations[index];
        for &r in cx.operation(operation).results() {
            table.remove(r);
        }
        if opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL)) {
            if let Some((reloads, positions)) = record.as_mut() {
                positions.insert(operation, index);
                // Value order of Python's set iteration is irrelevant: only the totals are used.
                for (value, in_register) in table.reads() {
                    reloads.records.push(Reload {
                        value,
                        index: u32::try_from(index)
                            .expect("MIR call position exceeds 32-bit limit"),
                        weight: w,
                        in_register: in_register.unwrap_or(0.0),
                    });
                }
            }
            table.clear();
        }
        let constraints = &cx
            .operation(operation)
            .properties::<crate::mir::OperationProperties>()
            .expect("MIR properties")
            .operand_constraints;
        for &operand in cx.operation(operation).operands() {
            let value = value_of_operand(cx, operand);
            table.read(value);
            let number = cx.operand(operand).number();
            if matches!(
                constraints.get(number),
                Some(Some(crate::mir::Type::Class(_)))
            ) && tied_result_of(cx, operation, number).is_none()
                && !super::hooks::folds_reload(cx, operation, number)
            {
                table.set_in_register(value, w);
            }
        }
    }
    for &argument in cx.block(block).arguments() {
        table.remove(argument);
    }
    table.sorted_reads()
}

/// Fill `table` with the reads of the successors of `block` and their reload weights through
/// the edges from it, at most the block's weight.
fn successor_reload_reads(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &IdMap<BlockId, Reads>,
    table: &mut ReadTable,
) {
    table.clear();
    let w = weight(ctx, block);
    for &edge in cx.block(block).outgoing() {
        let dest = cx.edge(edge).dest;
        for &(value, _) in &entries[&dest] {
            table.read(value);
        }
        let dest_weight = weight(ctx, dest);
        let share = if dest_weight > 0.0 {
            super::operation::edge_weight(cx, ctx, edge) / dest_weight
        } else {
            0.0
        };
        for &(value, reload_weight) in &entries[&dest] {
            if let Some(reload_weight) = reload_weight {
                table.add_in_register(value, reload_weight * share);
            }
        }
    }
    table.bound_in_register(w);
}

/// The working sets of `reads_before_call`, reused from block to block: for each value, by its
/// id, whether it is read and its reload weight if it needs a register, valid while its stamp is
/// the table's.
#[derive(Default)]
struct ReadTable {
    stamp: u32,
    entries: Vec<ReadEntry>,
    /// The values with the current stamp, each once, in the order of their first entry.
    touched: Vec<ValueId>,
}

#[derive(Clone, Copy, Default)]
struct ReadEntry {
    stamp: u32,
    read: bool,
    in_register: Option<f64>,
}

impl ReadTable {
    fn new(cx: &Context) -> Self {
        ReadTable {
            stamp: 1,
            entries: vec![ReadEntry::default(); cx.value_bound()],
            touched: Vec::new(),
        }
    }
    fn clear(&mut self) {
        self.stamp += 1;
        self.touched.clear();
    }
    fn entry(&mut self, value: ValueId) -> &mut ReadEntry {
        let entry = &mut self.entries[value.index()];
        if entry.stamp != self.stamp {
            *entry = ReadEntry {
                stamp: self.stamp,
                read: false,
                in_register: None,
            };
            self.touched.push(value);
        }
        entry
    }
    fn read(&mut self, value: ValueId) {
        self.entry(value).read = true;
    }
    /// Python's `in_register[value] = in_register.get(value, 0.0) + weight`.
    fn add_in_register(&mut self, value: ValueId, weight: f64) {
        let entry = self.entry(value);
        entry.in_register = Some(entry.in_register.unwrap_or(0.0) + weight);
    }
    fn set_in_register(&mut self, value: ValueId, weight: f64) {
        self.entry(value).in_register = Some(weight);
    }
    fn bound_in_register(&mut self, bound: f64) {
        for &value in &self.touched {
            let entry = &mut self.entries[value.index()];
            if let Some(weight) = &mut entry.in_register {
                *weight = weight.min(bound);
            }
        }
    }
    fn remove(&mut self, value: ValueId) {
        let entry = &mut self.entries[value.index()];
        if entry.stamp == self.stamp {
            entry.read = false;
            entry.in_register = None;
        }
    }
    /// The values read, with their reload weights, sorted by value.
    fn sorted_reads(&self) -> Reads {
        let mut reads: Reads = self.reads().collect();
        reads.sort_unstable_by_key(|&(value, _)| value);
        reads
    }
    /// The values read, with their reload weights.
    fn reads(&self) -> impl Iterator<Item = (ValueId, Option<f64>)> + '_ {
        self.touched.iter().filter_map(|&value| {
            let entry = &self.entries[value.index()];
            entry.read.then_some((value, entry.in_register))
        })
    }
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
