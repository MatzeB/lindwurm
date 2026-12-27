//! Preservation across calls and exchange with values saved for the return.
//! Compute reload costs from dominators and frequencies before walking blocks.
//! Use the current register state to preserve values during the walk.
//! Python `regalloc/calls.py`.

use super::context::{
    CallReloads, Env, RegAllocContext, RegAllocState, Reload, SpillPoint, ValueSet, available,
    cfg_rpo, clobbered, is_rematerializable, origin, stand_in, tied_result_of,
};
use super::costs::{
    edge_weight, rematerialization_cost, spill_restore_cost, spill_store_cost, waits_for_return,
    weight,
};
use super::hooks;
use super::state::{
    assign_register, available_from_class, copy_value, free_register, register_occupant,
    spill_value,
};
use super::support::{assigned_register, operand_constraints as constraints_of};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, IdMap, IdSet, OperationId, ValueId};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{block_of, value_block, value_of_operand};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;

/// Whether a rematerializable `original` is worth a register that the calls ahead leave, although
/// it could be recreated behind each: an address that the calls would have recreated often enough
/// to pay for saving and restoring that register, once per call of the function.
fn keeps_address(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    original: ValueId,
) -> bool {
    let Some(&saved) = ctx.address_recreations.get(&original) else {
        return false;
    };
    let entry = cx.region(cx.block(state.block).parent).blocks()[0];
    saved >= 2.0 * weight(ctx, entry)
}

/// A set of the values `prepare_address_recreations` follows, by their bits.
#[derive(Clone, PartialEq, Eq)]
struct Held(Vec<u64>);

impl Held {
    fn empty(count: usize) -> Self {
        Self(vec![0; count.div_ceil(64)])
    }
    fn everything(count: usize) -> Self {
        let mut held = Self::empty(count);
        for bit in 0..count {
            held.insert(bit);
        }
        held
    }
    fn insert(&mut self, bit: usize) {
        self.0[bit / 64] |= 1 << (bit % 64);
    }
    fn contains(&self, bit: usize) -> bool {
        self.0[bit / 64] & (1 << (bit % 64)) != 0
    }
    fn intersect(&mut self, other: &Self) {
        for (word, other) in self.0.iter_mut().zip(&other.0) {
            *word &= other;
        }
    }
    fn clear(&mut self) {
        self.0.iter_mut().for_each(|word| *word = 0);
    }
}

/// For each value with a long recreation that is read several times, how often it is recreated
/// when every call drops it: the weight of the reads that a call lies in front of on a path from
/// its definition or the read before (Python's `_prepare_address_recreations`). A forward walk
/// over the function finds them for all such values at once; a bit per value says whether a
/// register holds it.
pub(super) fn prepare_address_recreations(
    cx: &Context,
    ctx: &mut RegAllocContext,
    function: &crate::mir::MIFunction,
) {
    let mut bits: HashMap<ValueId, usize> = HashMap::default();
    let mut values = Vec::new();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            for &result in cx.operation(operation).results() {
                if cx.value(result).uses().len() >= 3
                    && is_rematerializable(cx, result)
                    && crate::x86::regalloc::hooks::long_recreation(cx, result)
                {
                    bits.insert(result, values.len());
                    values.push(result);
                }
            }
        }
    }
    if values.is_empty() {
        return;
    }
    let count = values.len();
    let everything = Held::everything(count);
    let entry = function.entry(cx).expect("an entry block");
    let order = cfg_rpo(cx, entry);
    let mut held_at_end: HashMap<BlockId, Held> = HashMap::default();
    let mut recreations = vec![0.0; count];
    let read =
        |value: Option<ValueId>, held: &mut Held, recreations: &mut Vec<f64>, weight: f64| {
            if let Some(&bit) = value.and_then(|v| bits.get(&v)) {
                if !held.contains(bit) {
                    recreations[bit] += weight;
                }
                held.insert(bit);
            }
        };
    let mut changed = true;
    while changed {
        // Loops start with the best case and lose what their calls drop.
        changed = false;
        recreations = vec![0.0; count];
        for &block in &order {
            let mut held = everything.clone();
            for &edge in cx.block(block).incoming() {
                if let Some(end) = held_at_end.get(&cx.edge(edge).source) {
                    held.intersect(end);
                }
            }
            let weight = weight(ctx, block);
            for &operation in cx.block(block).operations() {
                for &operand in cx.operation(operation).operands() {
                    read(
                        cx.operand(operand).value,
                        &mut held,
                        &mut recreations,
                        weight,
                    );
                }
                if crate::x86::extension_analysis::opcode_of(cx, operation).is_some_and(|o| {
                    o.info()
                        .has_trait(crate::x86::instructions::traits::IS_CALL)
                }) {
                    held.clear();
                }
                for &result in cx.operation(operation).results() {
                    if let Some(&bit) = bits.get(&result) {
                        held.insert(bit);
                    }
                }
            }
            for &edge in cx.block(block).outgoing() {
                for &operand in cx.edge(edge).operands() {
                    read(
                        cx.operand(operand).value,
                        &mut held,
                        &mut recreations,
                        weight,
                    );
                }
            }
            if held_at_end.get(&block) != Some(&held) {
                held_at_end.insert(block, held);
                changed = true;
            }
        }
    }
    ctx.address_recreations = values.into_iter().zip(recreations).collect();
}

pub(super) fn avoid_units(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> RegisterUnits {
    // Most constants are cheap to recreate. A repeated loop-entry recreation can cost more than a
    // store/reload pair around their definition, though.
    let original = origin(ctx, value);
    let rematerializable = is_rematerializable(cx, original);
    if rematerializable
        && (!ctx.loop_rematerialization.contains_key(&original)
            || rematerialization_cost(cx, ctx, state, original)
                <= 4.0 * weight(ctx, value_block(cx, original)))
        && !keeps_address(cx, ctx, state, original)
    {
        return RegisterUnits::EMPTY;
    }
    let ahead = state.next_uses.lookahead(original);
    // A phi can change the value's register, but choosing a surviving register at the definition
    // can avoid that edge copy. This is a preference only; actual preservation checks still use
    // this SSA lifetime's may_clobber.
    if rematerializable {
        ahead.may_clobber
    } else {
        ahead.affinity_clobbers
    }
}

/// A surviving register for `original` at the call `before`, made by
/// spilling the caller's value that waits in it for the return, if that is cheaper than spilling
/// `original` (see Python's docstring for the costs).
fn exchange_entry_value(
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
pub(super) fn call_reloads(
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
            let reads =
                reads_before_call(cx, function, &env.ctx, block, &entries, &mut table, None);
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
            function,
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
    function: &MIFunction,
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
            .properties::<crate::mir::OperationProperties>(operation)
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
                && !super::hooks::folds_reload(cx, function, operation, number)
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
            edge_weight(cx, ctx, edge) / dest_weight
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

/// Move a live value to a surviving register at an actual conflict.
///
/// Only free registers are candidates. The new representative can cross blocks. Operand locations
/// remain intact for this instruction; future uses remap through `current`. Include dead inputs
/// and unused outputs in the exclusion mask: they can have been freed in the allocation state
/// already.
pub(super) fn try_preserve(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
    preferred: Option<Register>,
) -> bool {
    if is_rematerializable(env.cx, original) {
        return false;
    }
    let current = state.current[&original];
    let Some(register_class) = hooks::copy_register_class(env.cx, current) else {
        return false;
    };
    if weight(&env.ctx, state.block) >= spill_restore_cost(env.cx, &env.ctx, state, original) {
        return false;
    }
    let mut forbidden = env.ctx.unallocatable_units;
    forbidden.insert(&clobbered_register_units(env.cx, before));
    for constraint in constraints_of(env.cx, before) {
        if let Some(Type::Register(fixed)) = constraint {
            forbidden.insert(&fixed.register.units());
        }
    }
    let values = env
        .cx
        .operation(before)
        .operands()
        .iter()
        .filter_map(|&o| env.cx.operand(o).value)
        .chain(env.cx.operation(before).results().iter().copied());
    for value in values {
        if let Some(register) = assigned_register(env.cx, value) {
            forbidden.insert(&register.units());
        }
    }
    let blocked = forbidden.union(&state.assigned_units);
    let register = match preferred {
        Some(register) => {
            if !register_class.contains(register) || !available(&blocked, register) {
                return false;
            }
            register
        }
        None => {
            let avoid = avoid_units(env.cx, &env.ctx, state, original);
            match available_from_class(
                &blocked,
                register_class,
                &avoid,
                env.ctx.cheaper_registers.get(&register_class).copied(),
            ) {
                Some(register) => register,
                None => {
                    // call_reloads recorded every call before the walk. An operation that
                    // replaces a call, such as a reload folded into its target, must take
                    // over its entry in call_positions.
                    let known = env.ctx.call_positions.contains_key(&before);
                    debug_assert!(
                        known
                            || !opcode_of(env.cx, before)
                                .is_some_and(|op| op.info().has_trait(traits::IS_CALL)),
                        "{} is a call unknown to the call exchange",
                        env.cx.operation_name(before).name
                    );
                    // In release, skip the exchange if the entry is missing. Otherwise
                    // exchange_entry_value would panic when indexing call_positions.
                    if !known {
                        return false;
                    }
                    match exchange_entry_value(
                        env,
                        state,
                        original,
                        before,
                        register_class,
                        &forbidden,
                    ) {
                        Some(register) => register,
                        None => return false,
                    }
                }
            }
        }
    };
    // Later stores must not read the original register after it has been reused. Remember the
    // point before inserting the copy, without yet requiring a slot.
    if !state.in_memory.contains(&original) {
        let block = block_of(env.cx, before);
        let operations = env.cx.block(block).operations();
        let index = operations
            .iter()
            .position(|&o| o == before)
            .expect("the operation");
        if !state.preservation_points.contains_key(&original) {
            let after = if index > 0 {
                Some(operations[index - 1])
            } else {
                None
            };
            state.preservation_points.insert(
                original,
                SpillPoint {
                    block,
                    after,
                    value: current,
                },
            );
        }
    }
    let saved = copy_value(env, state, current, before, None);
    stand_in(&mut env.ctx, saved, original);
    let old_register = state.register[&original];
    free_register(&env.ctx, state, current, old_register);
    assign_register(env, state, saved, register);
    true
}

/// Empty `register`, whatever is in it, because something needs exactly it.
pub(super) fn displace_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register: Register,
    before: OperationId,
    pinned: &ValueSet,
) {
    for unit in register.units().iter_units() {
        let Some(value) = state.regunit2value[unit] else {
            continue;
        };
        assert!(
            !pinned.contains(&value),
            "${} is needed by this operation and holds a value, which it also reads",
            register.name()
        );
        if !try_preserve(env, state, value, before, None) {
            spill_value(env, state, value, before);
        }
    }
}

pub(super) fn maybe_free_unused_value(env: &mut Env, state: &mut RegAllocState, value: ValueId) {
    if !env.cx.value(value).uses().is_empty() {
        return;
    }
    if env.ctx.liveness[&state.block].live_out.contains(value) {
        // No uses left in the IR, but the value still has to reach a successor: the operand that
        // fed a block argument is removed when the argument is demoted to memory, and the store
        // happens at the edge.
        return;
    }
    let register = match &env.cx.value(value).ty {
        Type::Register(fixed) => {
            if env.ctx.unallocatable_modeled.contains(&fixed.register) {
                return;
            }
            fixed.register
        }
        Type::Class(class) => class.assigned.expect("an assigned register"),
        _ => return,
    };
    free_register(&env.ctx, state, value, register);
}

/// Get everything that outlives a call out of the registers it trashes.
///
/// `avoid_units` keeps such values in callee-saved registers to begin with, and that is much the
/// better answer, but it cannot always win: there may be no callee-saved register left, and a value
/// the calling convention pinned -- an incoming argument in RSI, say -- was never free to move.
/// Storing it before the call and restoring it at its next use always works.
pub(super) fn spill_across_call(env: &mut Env, state: &mut RegAllocState, operation: OperationId) {
    let clobbered_units = clobbered_register_units(env.cx, operation);
    // What the operation defines is not at risk from it, and everything else still holding a
    // register here is live past it -- a dead value's register was freed at its last use.
    let defined: Vec<ValueId> = env
        .cx
        .operation(operation)
        .results()
        .iter()
        .map(|&r| origin(&env.ctx, r))
        .collect();
    let at_risk: Vec<ValueId> = state
        .register
        .iter()
        .filter(|(value, register)| {
            !defined.contains(value) && clobbered(&clobbered_units, **register)
        })
        .map(|(value, _)| *value)
        .collect();
    for value in at_risk {
        // The store goes in front of the call, so an operand of the call itself still reads the
        // register it was put in.
        if !try_preserve(env, state, value, operation, None) {
            spill_value(env, state, value, operation);
        }
    }
}
