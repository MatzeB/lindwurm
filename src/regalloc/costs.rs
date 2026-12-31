//! Spill and reload costs using block frequencies and the flow summaries.
//! Python `regalloc/costs.py`.

use super::context::{
    CallDemand, RegAllocContext, RegAllocState, is_rematerializable, operand_constraint_of,
    operation_clobbers, tied_result_of,
};
use super::flow::{LOOP_EXIT_PENALTY, NO_NEXT_USE};
use super::ordered::OrderedMap;
use crate::graph::loops::{LoopId, Member, loop_regions};
use crate::hash::HashMap;
use crate::ir::{BlockId, EdgeId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, Type};
use crate::x86::access::{block_of, operand_values, value_block, value_of_operand};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{ControlFlow, traits};
use crate::x86::regalloc::hooks;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits, SubRegIndex};

pub(super) fn weight(ctx: &RegAllocContext, block: BlockId) -> f64 {
    match &ctx.frequencies {
        None => 1.0,
        Some(frequencies) => frequencies.frequency(block).min(1_000_000.0),
    }
}

pub(super) fn loop_reads(ctx: &RegAllocContext, id: LoopId, value: ValueId) -> bool {
    ctx.loop_read_positions
        .get(&value)
        .is_some_and(|sites| ctx.loop_members[&id].has_occurrence(sites))
}

/// Cache loop regions, their peak register demand per bank, and the cost of rebuilding an
/// invariant at entry.
///
/// A spilled invariant expected in a register at the loop header must be recreated on backedges
/// even if its next instruction use is conditional. That register obligation can cost more than
/// the nearest actual use. It only exists for a value the loop reads where it could use the
/// register as it is (`reads_in_place`); the others are rebuilt where they are needed.
pub(super) fn prepare_loop_costs(
    cx: &Context,
    ctx: &mut RegAllocContext,
    pressure: Option<&HashMap<BlockId, Vec<i64>>>,
) {
    let flow = ctx.flow.clone().expect("lookahead");
    let root = flow.loops.root;
    ctx.loop_members = loop_regions(&flow.loops);
    // Each read position appears once per block, including reads on outgoing edges.
    // Union each block into its innermost loop as we visit it. Postorder
    // then propagates both summaries without a separate table per block.
    ctx.loop_clobbers = vec![RegisterUnits::EMPTY; flow.loops.loops.len()];
    ctx.calling_loops = vec![false; flow.loops.loops.len()];
    let mut calling_blocks = Vec::new();
    for (index, block) in ctx.loop_members[&root].iter().enumerate() {
        let mut clobbers = RegisterUnits::EMPTY;
        let mut calls = false;
        let mut record = |value| {
            let sites = ctx.loop_read_positions.entry(value).or_default();
            if sites.last() != Some(&index) {
                sites.push(index);
            }
        };
        for &operation in cx.block(block).operations() {
            clobbers.insert(&operation_clobbers(cx, operation));
            calls = calls || is_call(cx, operation);
            for value in operand_values(cx, operation) {
                record(value);
            }
        }
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                record(value_of_operand(cx, operand));
            }
        }
        let id = flow.loops.node_to_loop[&block].0;
        if calls && id != root.0 {
            calling_blocks.push((block, LoopId(id)));
        }
        ctx.loop_clobbers[id].insert(&clobbers);
        ctx.calling_loops[id] |= calls;
    }

    for &loop_id in &ctx.loop_members.postorder {
        let members = &flow.loops.loops[loop_id.0].members;
        if let Some(parent) = flow.loops.loops[loop_id.0].parent {
            let clobbers = ctx.loop_clobbers[loop_id.0];
            ctx.loop_clobbers[parent.0].insert(&clobbers);
            ctx.calling_loops[parent.0] |= ctx.calling_loops[loop_id.0];
        }
        if loop_id != root
            && let Some(pressure) = pressure
        {
            let peaks = (0..ctx.pressure_banks.len())
                .map(|bank| {
                    members
                        .iter()
                        .map(|member| match member {
                            Member::Node(block) => pressure[block][bank],
                            Member::Loop(child) => ctx.loop_pressure[child][bank],
                        })
                        .max()
                        .unwrap()
                })
                .collect();
            ctx.loop_pressure.insert(loop_id, peaks);
        }
    }
    if !calling_blocks.is_empty() {
        prepare_call_demand(cx, ctx, &calling_blocks);
    }
    // All outer summaries are available to has_room. Record rematerializations
    // innermost first, the order assign_results uses.
    for &loop_id in &ctx.loop_members.postorder {
        if loop_id == root {
            continue;
        }
        let header = flow.loops.header(loop_id);
        let live_in: Vec<ValueId> = ctx.liveness[&header].live_in.iter().collect();
        for value in live_in {
            if !is_rematerializable(cx, value)
                || ctx.loop_members[&loop_id].contains(&value_block(cx, value))
            {
                continue;
            }
            if reads_in_place(cx, ctx, value, loop_id) {
                let w = weight(ctx, header);
                ctx.loop_rematerialization
                    .get_or_insert_with(value, OrderedMap::new)
                    .insert(loop_id, w);
            }
        }
    }
}

/// Record each call in a loop, in loop-region order and backwards within a block.
/// A loop containing an indirect branch is excluded: dispatch joins can need
/// registers for the values crossing several different calls at once.
fn prepare_call_demand(
    cx: &Context,
    ctx: &mut RegAllocContext,
    calling_blocks: &[(BlockId, LoopId)],
) {
    let loops = &ctx.flow.as_ref().expect("flow").loops;
    let mut indirect = vec![false; loops.loops.len()];
    for block in ctx.loop_members[&loops.root].iter() {
        if cx
            .block(block)
            .operations()
            .last()
            .and_then(|&op| opcode_of(cx, op))
            .is_some_and(|op| op.info().control_flow == ControlFlow::Indirect)
        {
            let mut id = loops.node_to_loop[&block];
            while id != loops.root && !indirect[id.0] {
                indirect[id.0] = true;
                id = loops.loops[id.0].parent.unwrap();
            }
        }
    }

    let mut walk = DemandWalk::default();
    walk.demands.resize_with(loops.loops.len(), Vec::new);
    // With no register surviving even in part the bank cannot hold an unread
    // live-in to turn out. Keep only banks that can have candidates.
    assert!(ctx.pressure_banks.len() <= u64::BITS as usize);
    for &id in &ctx.loop_members.postorder {
        if id == loops.root || indirect[id.0] || !ctx.calling_loops[id.0] {
            continue;
        }
        let avoid = ctx.loop_clobbers[id.0].union(&ctx.unallocatable_units);
        for (bank, pressure) in ctx.pressure_banks.iter().enumerate() {
            if pressure
                .registers
                .iter()
                .any(|r| !r.units().without(&avoid).is_empty())
            {
                walk.demands[id.0].push(CallDemand {
                    bank,
                    ..CallDemand::default()
                });
                walk.banks |= 1 << bank;
            }
        }
    }
    if walk.banks == 0 {
        return;
    }
    for &(block, mut id) in calling_blocks {
        walk.chain.clear();
        while id != loops.root {
            if !walk.demands[id.0].is_empty() {
                walk.chain.push(id);
            }
            id = loops.loops[id.0].parent.unwrap();
        }
        if walk.chain.is_empty() {
            continue;
        }
        // Index roles from the outside, so inner blocks reuse the outer roles.
        walk.chain.reverse();
        walk.counts.clear();
        walk.counts.resize(
            walk.chain.iter().map(|id| walk.demands[id.0].len()).sum(),
            0,
        );
        for value in ctx.liveness[&block].live_out.iter() {
            walk.add(cx, ctx, value);
        }
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                walk.add(cx, ctx, value_of_operand(cx, operand));
            }
        }
        let w = weight(ctx, block);
        for &op in cx.block(block).operations().iter().rev() {
            for &result in cx.operation(op).results() {
                walk.remove(result);
            }
            if is_call(cx, op) {
                walk.call(w);
            }
            for &operand in cx.operation(op).operands() {
                walk.add(cx, ctx, value_of_operand(cx, operand));
            }
        }
        walk.finish();
    }
    ctx.loop_call_demand = walk.demands;
}

fn is_call(cx: &Context, op: OperationId) -> bool {
    opcode_of(cx, op).is_some_and(|op| op.info().has_trait(traits::IS_CALL))
}

/// Whether one of the `registers` a value may take (in their part `index`) survives `avoid` whole,
/// or none survives in part either. Where the calls keep only a part of each, such as the low half
/// of AArch64's Q8 to Q15 for a vector, the value crosses them in memory whatever the loop entry
/// turns out: it is no demand.
fn held_across(
    registers: impl IntoIterator<Item = Register>,
    index: Option<SubRegIndex>,
    avoid: &RegisterUnits,
) -> bool {
    let mut partial = false;
    for register in registers {
        // A value in a subregister needs only that part.
        let units = index
            .and_then(|index| register.sub_register(index))
            .unwrap_or(register)
            .units();
        if !units.intersects(avoid) {
            return true;
        }
        partial |= !units.without(avoid).is_empty();
    }
    !partial
}

/// The registers a value may take: its class or its fixed register, and the part of them.
type Holder = (Result<RegisterClass, Register>, Option<SubRegIndex>);

#[derive(Clone, Copy, PartialEq)]
enum Role {
    NoDemand,
    DefinedInside,
    Entering,
}

struct DemandValue {
    banks: u64,
    roles: Vec<(LoopId, Role)>,
    // Number of calls seen in this block when the value became live.
    first: Option<usize>,
}

/// Scratch shared across calling blocks. Keep only an index for values
/// outside the walk. A change of sibling replaces the cached role at
/// that depth, as loop regions are contiguous.
#[derive(Default)]
struct DemandWalk {
    demands: Vec<Vec<CallDemand>>,
    banks: u64,
    chain: Vec<LoopId>,
    counts: Vec<usize>,
    indices: crate::ir::IdMap<ValueId, usize>,
    values: Vec<DemandValue>,
    /// Whether a register the loop's calls leave can hold such a value (`held_across`).
    held: HashMap<(Holder, LoopId), bool>,
    opened: Vec<ValueId>,
    calls: usize,
}

fn held(
    cache: &mut HashMap<(Holder, LoopId), bool>,
    ctx: &RegAllocContext,
    ty: &Type,
    id: LoopId,
) -> bool {
    let holder: Holder = match ty {
        Type::Class(c) => (Ok(c.class), c.subregister),
        Type::Register(fixed) => (Err(fixed.register), fixed.subregister),
        _ => return true,
    };
    *cache.entry((holder, id)).or_insert_with(|| {
        let avoid = ctx.loop_clobbers[id.0].union(&ctx.unallocatable_units);
        match holder.0 {
            Ok(class) => held_across(class.members(), holder.1, &avoid),
            Err(register) => held_across([register], holder.1, &avoid),
        }
    })
}

impl DemandWalk {
    fn add(&mut self, cx: &Context, ctx: &RegAllocContext, value: ValueId) {
        let index = *self.indices.get_or_insert_with(value, || {
            let mut banks = 0;
            for (i, bank) in ctx.pressure_banks.iter().enumerate() {
                if self.banks & (1 << i) != 0 && bank.domain(Some(&cx.value(value).ty)) != 0 {
                    banks |= 1 << i;
                }
            }
            if banks != 0 && is_rematerializable(cx, value) {
                banks = 0;
            }
            self.values.push(DemandValue {
                banks,
                roles: Vec::new(),
                first: None,
            });
            self.values.len() - 1
        });
        let v = &mut self.values[index];
        if v.first.is_some() || v.banks == 0 {
            return;
        }
        v.first = Some(self.calls);
        self.opened.push(value);
        let mut slot = 0;
        for (depth, &id) in self.chain.iter().enumerate() {
            if v.roles.get(depth).is_none_or(|&(cached, _)| cached != id) {
                let members = &ctx.loop_members[&id];
                let header = ctx.flow.as_ref().unwrap().loops.header(id);
                let role = if cx.value(value).owner == ValueProducer::Block(header) {
                    Role::Entering
                } else if members.contains(&value_block(cx, value)) {
                    Role::DefinedInside
                } else if loop_reads(ctx, id, value) {
                    Role::Entering
                } else {
                    Role::NoDemand
                };
                let role = if role != Role::NoDemand
                    && !held(&mut self.held, ctx, &cx.value(value).ty, id)
                {
                    Role::NoDemand
                } else {
                    role
                };
                v.roles.truncate(depth);
                v.roles.push((id, role));
            }
            if v.roles[depth].1 == Role::DefinedInside {
                for (i, demand) in self.demands[id.0].iter().enumerate() {
                    if v.banks & (1 << demand.bank) != 0 {
                        self.counts[slot + i] += 1;
                    }
                }
            }
            slot += self.demands[id.0].len();
        }
    }

    fn remove(&mut self, value: ValueId) {
        let Some(&index) = self.indices.get(&value) else {
            return;
        };
        let v = &mut self.values[index];
        let Some(first) = v.first.take() else { return };
        let mut slot = 0;
        for (depth, &id) in self.chain.iter().enumerate() {
            for demand in &mut self.demands[id.0] {
                let count = &mut self.counts[slot];
                slot += 1;
                if v.banks & (1 << demand.bank) == 0 {
                    continue;
                }
                match v.roles[depth].1 {
                    Role::DefinedInside => *count -= 1,
                    Role::Entering if first < self.calls => {
                        // Each bank and loop has seen the same number of
                        // calls in this block, but different prior blocks.
                        let end = demand.calls.len();
                        demand.runs.push((value, end - (self.calls - first), end));
                    }
                    _ => {}
                }
            }
        }
    }

    fn call(&mut self, weight: f64) {
        let mut counts = self.counts.iter();
        for &id in &self.chain {
            for demand in &mut self.demands[id.0] {
                demand.calls.push((weight, *counts.next().unwrap()));
            }
        }
        self.calls += 1;
    }

    fn finish(&mut self) {
        while let Some(value) = self.opened.pop() {
            self.remove(value);
        }
        self.calls = 0;
    }
}

/// Whether `loop` reads `value` where it could use its register as it is.
///
/// A read in a fixed register, a tied one that the instruction overwrites, and an edge operand
/// feeding a block argument need a copy anyway, which recreating the constant in their place costs
/// no more instructions than. Those do not make keeping it in a register through the loop
/// worthwhile, but for a tied read of a value whose copy is cheaper (`copy_cheaper`) where the
/// loop's peak demand leaves its bank a register for it: the saving is in bytes, too little to
/// spill another value for.
pub(super) fn reads_in_place(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    loop_id: LoopId,
) -> bool {
    let cheaper = hooks::copy_cheaper(cx, value) && has_room(cx, ctx, value, loop_id);
    let members = &ctx.loop_members[&loop_id];
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            continue;
        };
        if !members.contains(&block_of(cx, owner)) {
            continue;
        }
        let number = cx.operand(use_).number();
        if let Some(Type::Class(_)) = operand_constraint_of(cx, owner, number)
            && (tied_result_of(cx, owner, number).is_none() || cheaper)
        {
            return true;
        }
    }
    false
}

/// Whether the registers of `value`'s bank hold the peak demand of `loop`, which counts `value` if
/// it lives through the loop, but for the values that live through the outermost loop around it
/// unread: those give up a register for a store before it and a reload after, at most, such as the
/// callee-saved registers, pushed and popped once per call, and constants of later code.
fn has_room(cx: &Context, ctx: &RegAllocContext, value: ValueId, loop_id: LoopId) -> bool {
    let Some(peak) = ctx.loop_pressure.get(&loop_id) else {
        return false;
    };
    let flow = ctx.flow.as_ref().expect("lookahead");
    let outermost = ctx.outermost_loops[loop_id.0];
    let header = flow.loops.header(loop_id);
    let passing: Vec<ValueId> = ctx.liveness[&header]
        .live_in
        .iter()
        .filter(|live| !loop_reads(ctx, outermost, *live))
        .collect();
    ctx.pressure_banks
        .iter()
        .enumerate()
        .filter(|(_, bank)| bank.domain(Some(&cx.value(value).ty)) != 0)
        .all(|(index, bank)| {
            let crossing = passing
                .iter()
                .filter(|&&live| bank.domain(Some(&cx.value(live).ty)) != 0)
                .count() as i64;
            peak[index] - crossing <= bank.registers.len() as i64
        })
}

pub(super) fn rematerialization_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    let mut cost = state.next_uses.lookahead(value).use_weight;
    if let Some(loops) = ctx.loop_rematerialization.get(&value) {
        for (loop_id, &weight) in loops.iter() {
            if Some(state.block) == cx.value_block(value)
                || ctx.loop_members[loop_id].contains(&state.block)
            {
                cost = cost.max(weight);
            }
        }
    }
    cost
}

/// The weighted store that spilling `value` adds: none for a value with a valid stack copy,
/// otherwise one at its definition or here, whichever is colder. Not for rematerializable values.
pub(super) fn spill_store_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    if state.in_memory.contains(&value) {
        return 0.0;
    }
    weight(ctx, value_block(cx, value)).min(weight(ctx, state.block))
}

/// Additional work until the next restore, in weighted instruction units.
pub(super) fn spill_restore_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> f64 {
    let ahead = state.next_uses.lookahead(value);
    if is_rematerializable(cx, value) {
        return rematerialization_cost(cx, ctx, state, value);
    }
    2.0 * (spill_store_cost(cx, ctx, state, value) + ahead.use_weight)
}

/// Eviction cost: the store in full, since it is paid once whatever comes next, and the restores
/// per instruction of distance to the next use, as LLVM divides a live range's spill weight by its
/// size: a nearer use wants the register back sooner, and another eviction follows.
///
/// A value with a valid stack copy thus costs only its restores' density, and a value without one
/// cannot become cheaper than its store by waiting long.
///
/// A constant's rematerialization, its loop weight included, is divided like a restore. A value
/// that only waits for the return, the caller's value in a callee-saved register, pays its store at
/// its definition, the entry, even where the evicting block is colder.
///
/// The distance divides without its loop exit penalties, the instructions alone: a use beyond a
/// loop exit is otherwise a million instructions off, and every value read next in the hot loop
/// after a cold block looks free to restore there.
pub(super) fn two_part_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    distance: i64,
) -> f64 {
    let mut distance = distance;
    if distance < NO_NEXT_USE {
        distance = distance.rem_euclid(LOOP_EXIT_PENALTY);
    }
    if is_rematerializable(cx, value) {
        return rematerialization_cost(cx, ctx, state, value) / distance.max(1) as f64;
    }
    let ahead = state.next_uses.lookahead(value);
    let store = if !state.in_memory.contains(&value) && waits_for_return(cx, value) {
        weight(ctx, value_block(cx, value))
    } else {
        spill_store_cost(cx, ctx, state, value)
    };
    2.0 * (store + ahead.use_weight / distance.max(1) as f64)
}

/// Whether `value` is an argument of the entry block that nothing reads but the edges into the
/// exit: the caller's value in a callee-saved register, which the function keeps or restores for
/// its return.
///
/// Turning it out costs a store on the way in and a restore on every way out, a push and a pop
/// once frame layout is done, however far away the return is, also on the paths that return early
/// without needing the register.
pub(super) fn waits_for_return(cx: &Context, value: ValueId) -> bool {
    let ValueProducer::Block(block) = cx.value(value).owner else {
        return false;
    };
    if !cx.block(block).incoming().is_empty() {
        return false;
    }
    cx.value(value)
        .uses()
        .iter()
        .all(|&u| match cx.operand(u).owner {
            OperandOwner::Edge(edge) => cx.block(cx.edge(edge).dest).outgoing().is_empty(),
            _ => false,
        })
}

/// How often `edge` runs, by block frequency and branch probability.
pub(super) fn edge_weight(cx: &Context, ctx: &RegAllocContext, edge: EdgeId) -> f64 {
    let source = cx.edge(edge).source;
    let mut w = weight(ctx, source);
    if ctx.frequencies.is_some() {
        let slot = cx
            .block(source)
            .outgoing()
            .iter()
            .position(|&e| e == edge)
            .expect("an edge of its source");
        w *= ctx
            .probabilities
            .get(&source)
            .and_then(|p| p.get(slot))
            .copied()
            .unwrap_or(0.0);
    }
    w
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::registers::sub_32bit;

    #[test]
    fn a_register_kept_in_part_holds_only_what_fits_in_the_part() {
        let register = |name| Register::by_name(name).unwrap();
        let (rbx, rcx) = (register("RBX"), register("RCX"));
        // An operation that writes BL leaves BH, but neither RBX nor EBX whole.
        let low = register("BL").units();
        assert!(!held_across([rbx], None, &low));
        assert!(!held_across([rbx], Some(sub_32bit), &low));
        assert!(held_across([register("BH")], None, &low));
        // Another register survives whole.
        assert!(held_across([rbx, rcx], None, &low));
        // No register survives, not even in part: the value is demand as before.
        assert!(held_across([rbx], None, &rbx.units()));
    }
}
