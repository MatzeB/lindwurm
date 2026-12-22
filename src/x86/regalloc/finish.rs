//! Allocating a block, the state kept at its edges, deferred spills and the allocator's driver
//! (Python `regalloc/regalloc.py`, `_fold_reload` to `allocate_registers`).

use super::alloc::*;
use super::edges::{
    block_arguments, edge_transfers, emit_restore, reconcile_from, reserved_registers, tracked,
};
use super::entry::{check_demoted_arguments, entry_state};
use super::flow::{FlowCursor, compute_flow};
use super::hooks;
use super::loop_invariants::carry_loop_invariants;
use super::operation::{allocate_operation, edge_weight};
use super::ordered::{OrderedMap, OrderedSet};
use super::support::compute_register_pressure;
use crate::graph::block_frequency::py_sum;
use crate::graph::dfs::postorder;
use crate::graph::dominance::DominatorTree;
use crate::graph::loops::{LoopId, Member};
use crate::hash::{HashMap, HashSet};
use crate::ir::{
    BlockId, EdgeId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer,
};
use crate::mir::emitted_blocks::never_reached;
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{block_of, operand_values, owner_of, value_block, value_of_operand};
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;
use crate::x86::schedule::pressure::compute_liveness;
use std::rc::Rc;

/// Read an operand straight from its stack slot rather than reloading it.
///
/// An operand whose value is in memory only, and which nothing else in the block reads, would
/// take a register -- and maybe turn another value out of it -- for this read alone. If the target
/// has a memory form for it, the operation takes that instead, as libfirm's memory-operand walker
/// does after spilling. Reads in later blocks are not considered: a value back in a register there
/// is reloaded there. Targets may fold repeated inputs together (such as TEST x,x); their fold hook
/// must reject a partial fold that still needs the same reload. Repeated inputs must die here:
/// otherwise folding merely moves their reload to a successor and can disturb boundary residency
/// and spilling.
///
/// A tied operand has no memory form, as the result overwrites it. Where the operation commutes it
/// with an untied operand whose value dies here, the two swap: the result overwrites that value
/// instead, which costs nothing, and the slot is read in the untied position.
pub fn fold_reload(
    env: &mut Env,
    state: &mut RegAllocState,
    last_uses: &mut OrderedSet<OperandId>,
    operation: OperationId,
    later_reads: &HashMap<ValueId, OperationId>,
) -> OperationId {
    if env.cx.has_trait(operation, &Trait::Unscheduled)
        || env.cx.opcode(operation) == crate::mir::GenericOp::Arbitrary.id()
    {
        return operation;
    }
    let constraints = constraints_of(env.cx, operation).to_vec();
    for (index, constraint) in constraints.iter().enumerate() {
        if !matches!(constraint, Some(Type::Class(_)))
            || tied_result_of(env.cx, operation, index).is_some()
        {
            continue;
        }
        if let Some(folded) =
            fold_operand_reload(env, state, last_uses, operation, index, later_reads)
        {
            return folded;
        }
    }
    for commutation in hooks::can_commute(env.cx, operation) {
        // Swapping back must restore the operation: only plain swaps.
        if commutation.kind != hooks::CommuteKind::Natural {
            continue;
        }
        for (tied, untied) in [
            (commutation.index0, commutation.index1),
            (commutation.index1, commutation.index0),
        ] {
            let operands = env.cx.operation(operation).operands().to_vec();
            if !matches!(constraints[tied], Some(Type::Class(_)))
                || tied_result_of(env.cx, operation, tied).is_none()
                || !matches!(constraints[untied], Some(Type::Class(_)))
                || tied_result_of(env.cx, operation, untied).is_some()
                || !last_uses.contains(&operands[untied])
            {
                continue;
            }
            commute_reload(env.cx, &commutation, operation, last_uses);
            if let Some(folded) =
                fold_operand_reload(env, state, last_uses, operation, untied, later_reads)
            {
                return folded;
            }
            commute_reload(env.cx, &commutation, operation, last_uses);
        }
    }
    operation
}

/// Swap the operands of `commutation`; whether an operand is a value's last use goes with the
/// value.
fn commute_reload(
    cx: &mut Context,
    commutation: &hooks::CommutationInfo,
    operation: OperationId,
    last_uses: &mut OrderedSet<OperandId>,
) {
    let operands = cx.operation(operation).operands().to_vec();
    let (first, second) = (operands[commutation.index0], operands[commutation.index1]);
    let first_dies = last_uses.contains(&first);
    let second_dies = last_uses.contains(&second);
    commutation.commute(cx, operation);
    if first_dies != second_dies {
        if first_dies {
            last_uses.remove(&first);
            last_uses.insert(second);
        } else {
            last_uses.remove(&second);
            last_uses.insert(first);
        }
    }
}

/// `operation` with operand `index` read from its slot, where its value is in memory only and
/// nothing later in the block reads it, and the target folds it; None otherwise.
fn fold_operand_reload(
    env: &mut Env,
    state: &mut RegAllocState,
    last_uses: &mut OrderedSet<OperandId>,
    operation: OperationId,
    index: usize,
    later_reads: &HashMap<ValueId, OperationId>,
) -> Option<OperationId> {
    let operands = env.cx.operation(operation).operands().to_vec();
    let value = value_of_operand(env.cx, operands[index]);
    if is_arbitrary(env.cx, value) {
        return None;
    }
    let original = origin(&env.ctx, value);
    if state.register.contains_key(&original)
        || !state.in_memory.contains(&original)
        || !env.ctx.spill_infos.contains_key(&original)
        || is_rematerializable(env.cx, original)
    {
        return None;
    }
    let same_value: Vec<OperandId> = operands
        .iter()
        .copied()
        .filter(|&o| origin(&env.ctx, value_of_operand(env.cx, o)) == original)
        .collect();
    if same_value
        .iter()
        .any(|&o| value_of_operand(env.cx, o) != value)
        || (same_value.len() > 1 && !same_value.iter().any(|o| last_uses.contains(o)))
    {
        return None;
    }
    if later_reads.contains_key(&original) {
        return None;
    }
    let dying: Vec<(usize, OperandId)> = operands
        .iter()
        .copied()
        .enumerate()
        .filter(|(_, o)| last_uses.contains(o))
        .collect();
    let dying_indices: HashSet<usize> = dying.iter().map(|(i, _)| *i).collect();
    let living = registers_living_on(env, state, operation, last_uses);
    let slot = env.ctx.spill_infos[&original];
    let (replacement, moved) = hooks::fold_reload_or_trap(
        env.cx,
        env.function,
        operation,
        index,
        slot,
        &dying_indices,
        &living,
    )?;
    // Reading the slot may have set up the frame in front of everything.
    state.instructions_inserted = true;
    // The operands that were last uses are the replacement's now.
    let new_operands = env.cx.operation(replacement).operands().to_vec();
    for (old, operand) in dying {
        last_uses.remove(&operand);
        if let Some(&new) = moved.get(&old) {
            last_uses.insert(new_operands[new]);
        }
    }
    Some(replacement)
}

/// The registers whose values live on past `operation`: everything in a register now but what
/// `operation` reads last. A value live into the block from a predecessor counts as well as one
/// defined in it, and a value read in a later block as well as one read later in this one.
fn registers_living_on(
    env: &Env,
    state: &RegAllocState,
    operation: OperationId,
    last_uses: &OrderedSet<OperandId>,
) -> HashSet<Register> {
    let dying: HashSet<ValueId> = env
        .cx
        .operation(operation)
        .operands()
        .iter()
        .filter(|o| last_uses.contains(o))
        .map(|&o| origin(&env.ctx, value_of_operand(env.cx, o)))
        .collect();
    state
        .register
        .iter()
        .filter(|(v, _)| !dying.contains(v))
        .map(|(_, r)| *r)
        .collect()
}

/// The most registers of `bank` that `block` needs at once for the values it defines and the
/// values of `read` (originals) it reads, from the top to their last read there; none if the block
/// clobbers registers, where calls decide what stays.
fn block_demand(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    bank: &crate::x86::schedule::pressure::PressureBank,
    read: &HashSet<ValueId>,
) -> Option<usize> {
    let mut live: HashSet<ValueId> = HashSet::default();
    let counted = |value: ValueId| {
        let original = origin(ctx, value);
        if read.contains(&original) {
            return Some(original);
        }
        let temporary = owner_of(cx, value)
            .is_some_and(|owner| cx.operation(owner).block == Some(block))
            && bank.domain(Some(&cx.value(value).ty)) != 0
            && !is_rematerializable(cx, value);
        temporary.then_some(value)
    };
    for value in ctx.liveness[&block].live_out.iter() {
        live.extend(counted(value));
    }
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            if let Some(value) = cx.operand(operand).value {
                live.extend(counted(value));
            }
        }
    }
    let mut peak = live.len();
    for &operation in cx.block(block).operations().iter().rev() {
        if cx.has_trait(operation, &crate::ir::Trait::Clobbers) {
            return None;
        }
        peak = peak.max(live.len());
        for result in cx.operation(operation).results() {
            live.remove(result);
        }
        for &operand in cx.operation(operation).operands() {
            if let Some(value) = cx.operand(operand).value {
                live.extend(counted(value));
            }
        }
    }
    Some(peak.max(live.len()))
}

/// Turn out, at the top of `block`, values that live through it unread, as many as the block's
/// own demand leaves no room for (the experiment unread-out-first). Values with a recipe or a
/// stack copy go first, then those needed latest. Blocks in loops are left to the loop-entry rules.
fn turn_out_unread(env: &mut Env, state: &mut RegAllocState, block: BlockId) {
    if let Some(flow) = env.ctx.flow.as_ref()
        && flow.loops.loops[flow.loops.node_to_loop[&block].0].depth > 0
    {
        return;
    }
    let mut reads: HashSet<ValueId> = HashSet::default();
    for &operation in env.cx.block(block).operations() {
        for &operand in env.cx.operation(operation).operands() {
            if let Some(value) = env.cx.operand(operand).value {
                reads.insert(origin(&env.ctx, value));
            }
        }
    }
    for index in 0..env.ctx.pressure_banks.len() {
        let (top, spills) = {
            let cx: &Context = env.cx;
            let bank = &env.ctx.pressure_banks[index];
            let residents: Vec<ValueId> = state
                .register
                .keys()
                .filter(|&value| {
                    bank.domain(Some(&cx.value(value).ty)) != 0 && value_block(cx, value) != block
                })
                .collect();
            let read: HashSet<ValueId> = residents
                .iter()
                .copied()
                .filter(|value| reads.contains(value))
                .collect();
            let mut unread: Vec<ValueId> = residents
                .iter()
                .copied()
                .filter(|value| {
                    !reads.contains(value)
                        && !reads.contains(state.current.get(value).unwrap_or(value))
                })
                .collect();
            if unread.is_empty() {
                continue;
            }
            let Some(demand) = block_demand(cx, &env.ctx, block, bank, &read) else {
                continue;
            };
            let excess = (demand + unread.len()).saturating_sub(bank.registers.len());
            if excess == 0 {
                continue;
            }
            unread.sort_by_key(|&value| {
                (
                    !is_rematerializable(cx, value),
                    !state.in_memory.contains(&value),
                    -next_use_distance(&state.next_uses, value),
                )
            });
            unread.truncate(excess);
            (top_of(cx, block), unread)
        };
        for value in spills {
            spill_value(env, state, value, top);
        }
    }
}

pub fn allocate_block(env: &mut Env, state: &mut RegAllocState, block: BlockId) {
    let live_out: Vec<ValueId> = env.ctx.liveness[&block].live_out.iter().collect();
    let (mut last_uses, mut later_reads) = compute_last_uses(env.cx, block, &live_out);
    inherit_tied_preferences(env.cx, &env.ctx, state, &last_uses);

    // An argument nothing reads, such as an unused parameter or a landing pad's selector, would
    // hold its register to the end of the block and be spilled across calls on the way.
    let arguments = env.cx.block(block).arguments().to_vec();
    for argument in arguments {
        if let Some(&register) = state.register.get(&argument)
            && env.cx.value(argument).uses().is_empty()
            && !env.ctx.liveness[&block].live_out.contains(argument)
        {
            free_register(&env.ctx, state, argument, register);
        }
    }

    if env.ctx.experiments.iter().any(|e| e == "unread-out-first") {
        turn_out_unread(env, state, block);
    }

    let mut index = 0;
    let mut count = env.cx.block(block).operations().len();
    while index < count {
        let mut operation = env.cx.block(block).operations()[index];
        state.next_uses.move_to(operation);
        // Folds edit this operation and insert instructions before it. The untouched
        // suffix still reads the scheduled values, so consume this operation first.
        for &operand in env.cx.operation(operation).operands() {
            let value = value_of_operand(env.cx, operand);
            if later_reads.get(&value) == Some(&operation) {
                later_reads.remove(&value);
            }
        }
        // One operand at a time: a trap may read several from their slots.
        loop {
            let folded = fold_reload(env, state, &mut last_uses, operation, &later_reads);
            if folded == operation {
                break;
            }
            operation = folded;
        }
        allocate_operation(env, state, &mut last_uses, operation);
        if state.instructions_inserted {
            let operations = env.cx.block(block).operations();
            index = operations
                .iter()
                .position(|&o| o == operation)
                .expect("the operation");
            count = operations.len();
            state.instructions_inserted = false;
        }
        index += 1;
    }

    env.ctx.allocated_blocks.insert(block);
}

/// Start a block's allocation from the state its edges agreed on.
pub fn seed_state(
    env: &mut Env,
    block: BlockId,
    entry: &mut AllocState,
    next_uses: FlowCursor,
) -> RegAllocState {
    let mut state = RegAllocState {
        block,
        assigned_units: env.ctx.unallocatable_units,
        held_units: RegisterUnits::EMPTY,
        held_free: RegisterUnits::EMPTY,
        next_uses,
        regunit2value: HashMap::default(),
        register: OrderedMap::new(),
        current: OrderedMap::new(),
        in_memory: entry.in_memory.clone(),
        instructions_inserted: false,
        tied_preferences: OrderedMap::new(),
        preservation_points: OrderedMap::new(),
    };
    let registers: Vec<(ValueId, Register)> =
        entry.register.iter().map(|(v, r)| (*v, *r)).collect();
    for (value, register) in registers {
        let mut current = value;
        if value_block(env.cx, value) != block {
            let register_class = match &env.cx.value(value).ty {
                Type::Class(class) => Some(class.class),
                _ => hooks::copy_register_class(env.cx, value),
            };
            let constraint = match register_class {
                Some(class) => stand_in_type(env.cx, &env.ctx.moves, value, class),
                None => env.cx.value(value).ty.clone(),
            };
            current = env.cx.add_argument(block, constraint);
            for edge in env.cx.block(block).incoming().to_vec() {
                env.cx.add_operand(OperandOwner::Edge(edge), None);
            }
            stand_in(&mut env.ctx, current, value);
            env.ctx
                .boundary_parameters
                .get_or_insert_with(block, OrderedMap::new)
                .insert(value, current);
        }
        entry.current.insert(value, current);
        assign_register(env, &mut state, current, register);
    }
    state
}

/// The operation to insert in front of to land just after `value` is defined.
///
/// A block argument is defined by the block itself, so its store goes at the top; anything else is
/// defined by an operation and goes right behind it. Behind a terminator, which defines results
/// only for its first edge, such as the call of an invoke, is the top of that edge's block: split
/// critical edges make it the only way in.
fn after_definition(cx: &Context, value: ValueId) -> OperationId {
    match cx.value(value).owner {
        ValueProducer::Block(block) => top_of(cx, block),
        ValueProducer::Operation(operation) => {
            let block = block_of(cx, operation);
            let operations = cx.block(block).operations();
            let index = operations
                .iter()
                .position(|&o| o == operation)
                .expect("the operation")
                + 1;
            if index < operations.len() {
                return operations[index];
            }
            // Inline assembly that may jump has its results on every edge, which selection
            // passes straight on into its successors' arguments.
            assert!(
                !(crate::x86::extension_analysis::opcode_of(cx, operation).is_some_and(|opcode| {
                    opcode.info().control_flow == crate::x86::instructions::ControlFlow::AsmGoto
                }) && cx.block(block).outgoing().len() > 1),
                "a value would be stored behind the asm goto of {}",
                cx.block(block).label.escaped()
            );
            let successor = cx.edge(cx.block(block).outgoing()[0]).dest;
            assert_eq!(
                cx.block(successor).incoming().len(),
                1,
                "a value defined by a terminator has a unique successor"
            );
            top_of(cx, successor)
        }
    }
}

/// The least frequent block top that serves every point in `needs`.
///
/// Such a block dominates all of them, lies below the definition, and has `value` in its register
/// on entry, which the recorded entry state proves for every path into it: a store at its top reads
/// the right bits. Walk the dominator tree from the points' nearest common dominator up to the
/// definition's block, preferring the deepest block among equally frequent ones.
fn dominating_top(
    cx: &Context,
    ctx: &RegAllocContext,
    dominators: &DominatorTree<BlockId>,
    value: ValueId,
    needs: &[SpillPoint],
) -> Option<(OperationId, f64, ValueId)> {
    let definition = value_block(cx, value);
    let mut block = needs[0].block;
    for need in &needs[1..] {
        block = dominators.nearest_common_dominator(block, need.block);
    }
    let mut best: Option<(OperationId, f64, ValueId)> = None;
    while block != definition {
        if let Some(state) = ctx.entry_states.get(&block)
            && state.register.contains_key(&value)
            && !state.in_memory.contains(&value)
            && best.is_none_or(|b| weight(ctx, block) < b.1)
        {
            best = Some((
                top_of(cx, block),
                weight(ctx, block),
                state.representative(value),
            ));
        }
        let Some(parent) = dominators.immediate_dominator(block) else {
            break;
        };
        block = parent;
    }
    best
}

/// The needs whose block no other need's block strictly dominates: a store at the dominating one
/// has filled the slot on every path to the others.
fn first_needs(dominators: &DominatorTree<BlockId>, needs: &[SpillPoint]) -> Vec<SpillPoint> {
    needs
        .iter()
        .filter(|need| {
            !needs
                .iter()
                .any(|other| dominators.strictly_dominates(other.block, need.block))
        })
        .cloned()
        .collect()
}

/// Fill the slot of every value that was evicted, now that all points known.
///
/// The definition and recorded eviction points each retain a valid SSA representative and its
/// physical location. Arbitrary intervening positions need a separate proof of register
/// availability, even though the SSA definition dominates them. Whatever point it takes, the store
/// has to come before every eviction point and before every edge that displaced the value at a
/// boundary while it was still in its register: those are all the places its slot is first needed.
/// The least frequent of these serves:
///
/// - The one eviction point, when that is all there is.
/// - A store at each eviction point and recorded edge, when there are several.
/// - For a value only boundaries displaced, the edges into those boundaries that still had it in
///   its register, which `reconcile_edge` recorded.
/// - A store at each eviction point and recorded edge together, when a value has both, leaving out
///   those another of them dominates (`first_needs`).
/// - The top of a block below the definition that dominates all of them, where the value is still
///   in its register (`dominating_top`).
/// - The definition, which dominates every point.
///
/// On ties the later point wins, which leaves the earlier paths alone.
///
/// An eviction point whose block `keep_unused_loop_values_in_memory` later took to memory has no
/// register to store from. Where every edge into that block brings the slot filled, from a
/// predecessor that has the value in memory or across an edge need of its own, the point needs no
/// store and drops out (`entered_filled`), and the stores below the definition remain choices,
/// then only where strictly cheaper. Otherwise only the definition and the dominating top remain:
/// Lua's dispatch stored its frame base every round that way, for handlers that call.
pub fn emit_deferred_spills(env: &mut Env, am: &mut crate::mir::analyses::Manager<'_>) {
    let dominators = am.get_analysis((env.cx, env.function), crate::mir::analyses::dominators);
    // Sorted, because `displaced` is a set of values.
    let mut displaced_only: Vec<ValueId> = env
        .ctx
        .displaced
        .iter()
        .filter(|v| !env.ctx.spill_points.contains_key(v) && !env.ctx.filled_on_entry.contains(v))
        .collect();
    displaced_only.sort_by_key(|v| env.ctx.value_order[v]);
    let values: Vec<ValueId> = env.ctx.spill_points.keys().chain(displaced_only).collect();
    for value in values {
        let (cx, ctx) = (&*env.cx, &env.ctx);
        let mut points: Vec<SpillPoint> = ctx.spill_points.get(&value).cloned().unwrap_or_default();
        let edges: Vec<SpillPoint> = if ctx.displaced.contains(&value) {
            ctx.displaced_edges.get(&value).cloned().unwrap_or_default()
        } else {
            Vec::new()
        };
        let mut unavailable: Vec<SpillPoint> = points
            .iter()
            .filter(|point| !point_available(cx, ctx, value, point))
            .cloned()
            .collect();
        let lifted = !unavailable.is_empty()
            && unavailable
                .iter()
                .all(|point| entered_filled(cx, ctx, value, point.block, &edges));
        if lifted {
            // Their blocks are entered with the slot filled: the needs on the way in stand for
            // them, and the store can still go where those arise rather than at a block that
            // dominates them all.
            points.retain(|point| !unavailable.contains(point));
            unavailable.clear();
        }
        let available_points = unavailable.is_empty();
        let definition = weight(ctx, value_block(cx, value));
        // Candidates as (weight, preference, insertion points); later positions prefer lower
        // numbers.
        // Python's list of tuples.
        #[allow(clippy::type_complexity)]
        let mut choices: Vec<(f64, i32, Vec<(OperationId, ValueId)>)> =
            vec![(definition, 3, vec![(after_definition(cx, value), value)])];
        // A carried argument and its entering value have identical bits. When slot coalescing
        // proved that they can share a home, filling it at the entering definition also serves
        // every eviction of the argument. Follow enclosing carried arguments as well: a nested
        // loop need not store an unchanged value on every outer iteration.
        let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
        let mut entering = value;
        while let Some(carried) = ctx.carried.get(&entering) {
            let source = carried.value;
            if leader(source) != leader(value) {
                break;
            }
            choices.push((
                weight(ctx, value_block(cx, source)),
                3,
                vec![(after_definition(cx, source), source)],
            ));
            entering = source;
        }
        if available_points && points.len() == 1 && !ctx.displaced.contains(&value) {
            choices.push((
                weight(ctx, points[0].block),
                0,
                vec![(points[0].insertion_point(cx), points[0].value)],
            ));
        }
        if points.is_empty() && !edges.is_empty() {
            choices.push((
                py_sum(edges.iter().map(|e| weight(ctx, e.block))),
                1,
                edges
                    .iter()
                    .map(|e| (e.insertion_point(cx), e.value))
                    .collect(),
            ));
        } else if available_points && !points.is_empty() && !edges.is_empty() {
            // Below the definition only when strictly less frequent: the factor keeps sums of
            // rounded weights from beating it on a tie.
            let all: Vec<SpillPoint> = points.iter().chain(edges.iter()).cloned().collect();
            let first = first_needs(&dominators, &all);
            choices.push((
                py_sum(first.iter().map(|n| weight(ctx, n.block))) * (1.0 + 1e-9),
                4,
                first
                    .iter()
                    .map(|n| (n.insertion_point(cx), n.value))
                    .collect(),
            ));
        } else if available_points && points.len() > 1 && edges.is_empty() {
            // A store where each need arises: the cases of a dispatch that evict a value only some
            // of them need otherwise pay for a store in the dispatch, every round.
            choices.push((
                py_sum(points.iter().map(|p| weight(ctx, p.block))),
                1,
                points
                    .iter()
                    .map(|p| (p.insertion_point(cx), p.value))
                    .collect(),
            ));
        }
        // Complete: a slot is first expected full after an eviction, or at a boundary that
        // displaced the value, where an edge either records that it still had the register or
        // brings it in memory already.
        let needs: Vec<SpillPoint> = points.iter().chain(edges.iter()).cloned().collect();
        if !needs.is_empty()
            && let Some(top) = dominating_top(cx, ctx, &dominators, value, &needs)
        {
            choices.push((top.1, 2, vec![(top.0, top.2)]));
        }
        if lifted {
            // Stores below the definition and the dominating top only where strictly cheaper: a
            // split of one block's weight into the needs it covers would add a store and save
            // none.
            for choice in &mut choices {
                if matches!(choice.1, 0 | 1 | 4) {
                    choice.0 *= 1.0 + 1e-9;
                }
            }
        }
        // The first of the minimal (weight, preference).
        let mut best = 0;
        for (index, choice) in choices.iter().enumerate().skip(1) {
            let key = (choice.0, choice.1);
            let current = (choices[best].0, choices[best].1);
            if key.0 < current.0 || (key.0 == current.0 && key.1 < current.1) {
                best = index;
            }
        }
        let positions = choices.swap_remove(best).2;
        let slot = env.ctx.spill_infos[&value];
        for (at, representative) in positions {
            hooks::spill(env.cx, env.function, at, representative, slot);
        }
    }
}

/// Whether `point`'s representative still holds `value` in a register: a block argument does only
/// while its block's entry has the value in one, which `keep_unused_loop_values_in_memory` may
/// have taken back after the walk recorded the point.
fn point_available(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    point: &SpillPoint,
) -> bool {
    let representative = point.value;
    match cx.value(representative).owner {
        ValueProducer::Block(block) if ctx.origin.contains_key(&representative) => {
            ctx.entry_states[&block].register.contains_key(&value)
        }
        _ => true,
    }
}

/// Whether every edge into `block` brings `value` with its slot filled: from a predecessor that
/// has it in memory, or across an edge whose need deferred placement serves (`edges`). Edge blocks
/// made after the walk stand for their one predecessor.
fn entered_filled(
    cx: &Context,
    ctx: &RegAllocContext,
    value: ValueId,
    block: BlockId,
    edges: &[SpillPoint],
) -> bool {
    let needs: HashSet<BlockId> = edges.iter().map(|need| need.block).collect();
    for &edge in cx.block(block).incoming() {
        let mut source = cx.edge(edge).source;
        if !ctx.exit_states.contains_key(&source) {
            let predecessors: Vec<BlockId> = cx
                .block(source)
                .incoming()
                .iter()
                .map(|&incoming| cx.edge(incoming).source)
                .collect();
            if predecessors.len() != 1 {
                return false;
            }
            if needs.contains(&source) {
                continue;
            }
            source = predecessors[0];
        }
        let Some(exit_state) = ctx.exit_states.get(&source) else {
            return false;
        };
        if exit_state.in_memory.contains(&value) || needs.contains(&source) {
            continue;
        }
        return false;
    }
    !cx.block(block).incoming().is_empty()
}

/// Retain both logical identities and their current SSA definitions.
pub fn snapshot(state: &RegAllocState) -> AllocState {
    AllocState {
        register: state.register.clone(),
        in_memory: state.in_memory.clone(),
        current: state.current.clone(),
    }
}

/// Note that `definitions` are made while `live`, themselves included, are live. No other point
/// needs a look: of two values live at once, one is defined where the other is live.
fn conflict_at_definition(
    conflicts: &mut HashMap<ValueId, HashSet<ValueId>>,
    definitions: &[ValueId],
    live: &HashSet<ValueId>,
) {
    for value in definitions {
        let others = conflicts.get_mut(value).expect("a candidate");
        others.extend(live.iter().copied().filter(|other| other != value));
    }
    for value in live {
        let others = conflicts.get_mut(value).expect("a candidate");
        others.extend(definitions.iter().copied().filter(|other| other != value));
    }
}

/// Share slots across phi transfers only for noninterfering live ranges.
///
/// Include definitions as well as reads: even a result unused locally can overwrite a slot when its
/// deferred store is placed at the definition. Check every member when merging groups, not only the
/// endpoints of an edge. This does not coalesce registers or change which values are spilled.
pub fn coalesce_spill_slots(cx: &Context, function: &MIFunction, ctx: &mut RegAllocContext) {
    // A carried argument goes first into the slot of the value it stands in for: it is the same
    // bits, and the slot is filled before the loop.
    let mut pairs: Vec<(ValueId, ValueId)> = ctx
        .carried
        .iter()
        .map(|(argument, carried)| (carried.value, *argument))
        .collect();
    for &block in function.blocks(cx) {
        for &edge in cx.block(block).outgoing() {
            for (&operand, &argument) in cx
                .edge(edge)
                .operands()
                .iter()
                .zip(cx.block(cx.edge(edge).dest).arguments())
            {
                let source = value_of_operand(cx, operand);
                if let (Type::Class(a), Type::Class(b)) =
                    (&cx.value(source).ty, &cx.value(argument).ty)
                    && source != argument
                    && !ctx.carried.contains_key(&argument)
                    && a.class == b.class
                    && !is_rematerializable(cx, source)
                {
                    pairs.push((source, argument));
                }
            }
        }
    }
    let mut candidates: OrderedSet<ValueId> = OrderedSet::new();
    for &(a, b) in &pairs {
        candidates.insert(a);
        candidates.insert(b);
    }
    let among = |values: &[ValueId], candidates: &OrderedSet<ValueId>| -> Vec<ValueId> {
        values
            .iter()
            .copied()
            .filter(|v| candidates.contains(v))
            .collect()
    };
    let mut conflicts: HashMap<ValueId, HashSet<ValueId>> =
        candidates.iter().map(|v| (v, HashSet::default())).collect();
    for &block in function.blocks(cx) {
        let mut live: HashSet<ValueId> = ctx.liveness[&block]
            .live_out
            .iter()
            .filter(|v| candidates.contains(v))
            .collect();
        for &operation in cx.block(block).operations().iter().rev() {
            let results = cx.operation(operation).results();
            let definitions = among(results, &candidates);
            if !definitions.is_empty() {
                live.extend(definitions.iter().copied());
                conflict_at_definition(&mut conflicts, &definitions, &live);
                for definition in &definitions {
                    live.remove(definition);
                }
            }
            live.extend(
                operand_values(cx, operation)
                    .into_iter()
                    .filter(|v| candidates.contains(v)),
            );
        }
        let definitions = among(cx.block(block).arguments(), &candidates);
        if !definitions.is_empty() {
            live.extend(definitions.iter().copied());
            conflict_at_definition(&mut conflicts, &definitions, &live);
        }
    }
    for (argument, carried) in ctx.carried.iter() {
        conflicts.get_mut(argument).unwrap().remove(&carried.value);
        conflicts.get_mut(&carried.value).unwrap().remove(argument);
    }

    let mut groups: OrderedMap<ValueId, Vec<ValueId>> =
        candidates.iter().map(|v| (v, vec![v])).collect();
    let mut leaders: HashMap<ValueId, ValueId> = candidates.iter().map(|v| (v, v)).collect();
    for &(first, second) in &pairs {
        let (left, right) = (leaders[&first], leaders[&second]);
        if left == right {
            continue;
        }
        let blocked = groups.get(&left).unwrap().iter().any(|v| {
            groups
                .get(&right)
                .unwrap()
                .iter()
                .any(|w| conflicts[v].contains(w))
        });
        if blocked {
            continue;
        }
        let moved = groups.remove(&right).unwrap();
        for &value in &moved {
            leaders.insert(value, left);
        }
        groups.get_mut(&left).unwrap().extend(moved);
    }
    // Members in the order of `pairs`, not of the merges: `stack_object()` makes the slot of the
    // first largest member.
    let mut spill_groups: OrderedMap<ValueId, Vec<ValueId>> = OrderedMap::new();
    let mut listed: HashSet<ValueId> = HashSet::default();
    for value in pairs.iter().flat_map(|&(a, b)| [a, b]) {
        if !listed.insert(value) {
            continue;
        }
        let leader = leaders[&value];
        if groups.get(&leader).is_some_and(|members| members.len() > 1) {
            spill_groups
                .get_or_insert_with(leader, Vec::new)
                .push(value);
        }
    }
    ctx.spill_leader = leaders;
    ctx.spill_groups = spill_groups;
}

/// Number every value by where it appears, for use as a tiebreak.
pub fn value_order(cx: &Context, function: &MIFunction) -> HashMap<ValueId, usize> {
    let mut order: HashMap<ValueId, usize> = HashMap::default();
    for &block in function.blocks(cx) {
        for &argument in cx.block(block).arguments() {
            let n = order.len();
            order.insert(argument, n);
        }
        for &operation in cx.block(block).operations() {
            for &result in cx.operation(operation).results() {
                let n = order.len();
                order.insert(result, n);
            }
        }
    }
    order
}

/// Remove trivial allocator arguments after all incoming edges are wired.
/// Fold adjacent single-read restores after actual residency is known.
///
/// The early fold keeps a restore when a later instruction reads the same original value.
/// Allocation may evict that register before the later read, leaving this particular restore with
/// only one user after all. No lookahead estimate is needed now. Folds are restricted to adjacent
/// operations, after spill stores and edge transfers have been emitted: nothing can overwrite the
/// shared stack slot between the load and its user.
///
/// The hook must not write a register that holds a value living on. Where another input of the
/// user has the register of one of its results, that input dies there, and the hook hears so with
/// the registers live after the user, from a walk back over its block that takes every register
/// as live at the block's end: a LEA adding the restore to such an input becomes an addition from
/// memory into that register (`fold_lea`). Elsewhere every assigned register counts as living on,
/// and no input as dying, which prohibits reties that would require choosing registers again.
/// Existing untied memory forms keep their results and assignments. Edge and multiple-user
/// restores stay put.
fn fold_allocated_reloads(env: &mut Env) {
    if env.ctx.local_reloads.is_empty() {
        return;
    }
    let mut assigned: HashSet<Register> = HashSet::default();
    for &block in env.function.blocks(env.cx) {
        let data = env.cx.block(block);
        let mut values: Vec<ValueId> = data.arguments().to_vec();
        for &operation in data.operations() {
            values.extend(env.cx.operation(operation).results().iter().copied());
        }
        assigned.extend(
            values
                .into_iter()
                .filter_map(|value| super::support::assigned_register(env.cx, value)),
        );
    }
    let mut live_after: HashMap<BlockId, HashMap<OperationId, RegisterUnits>> = HashMap::default();
    let reloads: Vec<(ValueId, hooks::SlotId)> = env
        .ctx
        .local_reloads
        .iter()
        .map(|(&value, &slot)| (value, slot))
        .collect();
    for (reloaded, slot) in reloads {
        let ValueProducer::Operation(load) = env.cx.value(reloaded).owner else {
            continue;
        };
        if !env.cx.operation_exists(load) {
            continue;
        }
        let uses = env.cx.value(reloaded).uses();
        if uses.len() != 1 {
            continue;
        }
        let operand = env.cx.operand(uses[0]);
        let OperandOwner::Operation(operation) = operand.owner else {
            continue;
        };
        let number = operand.number();
        let Some(block) = env.cx.operation(operation).block else {
            continue;
        };
        if env.cx.operation(load).block != Some(block) {
            continue;
        }
        let operations = env.cx.block(block).operations();
        let position = operations
            .iter()
            .position(|&o| o == operation)
            .expect("the operation");
        // Python's `operations[index - 1]` wraps around to the last operation for the first.
        let previous = operations[(position + operations.len() - 1) % operations.len()];
        if previous != load {
            continue;
        }
        if !matches!(
            constraints_of(env.cx, operation).get(number),
            Some(Some(Type::Class(_)))
        ) || tied_result_of(env.cx, operation, number).is_some()
        {
            continue;
        }
        let mut dying = inputs_dying_into_results(env.cx, operation, number);
        let mut living_on = assigned.clone();
        if !dying.is_empty() {
            let after = live_after
                .entry(block)
                .or_insert_with(|| registers_live_after(env.cx, block, &assigned));
            match after.get(&operation) {
                // An earlier fold replaced the user after the walk.
                None => dying.clear(),
                Some(units) => living_on.retain(|register| register.units().intersects(units)),
            }
        }
        hooks::fold_reload_or_trap(
            env.cx,
            env.function,
            operation,
            number,
            slot,
            &dying,
            &living_on,
        );
    }
}

/// The inputs other than `skip` whose register a result of `operation` takes: they cannot live on
/// past it.
fn inputs_dying_into_results(cx: &Context, operation: OperationId, skip: usize) -> HashSet<usize> {
    let results: HashSet<Register> = cx
        .operation(operation)
        .results()
        .iter()
        .filter_map(|&result| super::support::assigned_register(cx, result))
        .collect();
    cx.operation(operation)
        .operands()
        .iter()
        .enumerate()
        .filter(|&(index, &operand)| {
            index != skip
                && cx
                    .operand(operand)
                    .value
                    .and_then(|value| super::support::assigned_register(cx, value))
                    .is_some_and(|register| results.contains(&register))
        })
        .map(|(index, _)| index)
        .collect()
}

/// The units of `assigned` live after each operation of `block`, with all of them live at its end.
fn registers_live_after(
    cx: &Context,
    block: BlockId,
    assigned: &HashSet<Register>,
) -> HashMap<OperationId, RegisterUnits> {
    let mut live = RegisterUnits::EMPTY;
    for register in assigned {
        live.insert(&register.units());
    }
    let mut after = HashMap::default();
    for &operation in cx.block(block).operations().iter().rev() {
        after.insert(operation, live);
        live = crate::x86::edge_moves::step_backward(cx, operation, live);
    }
    after
}

/// Counts at a boundary usually have just one distinct key. Keep promoted
/// maps out of line so even the outer table's empty buckets stay small.
#[derive(Default)]
enum Counts<K, M> {
    #[default]
    Empty,
    One(K, usize),
    Many(Box<M>),
}

type Incoming = Counts<Option<ValueId>, HashMap<Option<ValueId>, usize>>;
type Feeds = Counts<ValueId, OrderedMap<ValueId, usize>>;

const _: () = {
    assert!(size_of::<Incoming>() <= size_of::<HashMap<Option<ValueId>, usize>>());
    assert!(size_of::<Feeds>() <= size_of::<OrderedMap<ValueId, usize>>());
};

impl Incoming {
    fn add(&mut self, key: Option<ValueId>, count: usize) {
        match self {
            Self::Empty => *self = Self::One(key, count),
            Self::One(old, n) if *old == key => *n += count,
            Self::One(old, n) => {
                let mut map = HashMap::default();
                map.insert(*old, *n);
                map.insert(key, count);
                *self = Self::Many(Box::new(map));
            }
            Self::Many(map) => *map.entry(key).or_default() += count,
        }
    }

    fn subtract(&mut self, key: ValueId, count: usize) {
        match self {
            Self::Empty => unreachable!("counted"),
            Self::One(old, n) => {
                assert_eq!(*old, Some(key));
                *n -= count;
                if *n == 0 {
                    *self = Self::Empty;
                }
            }
            Self::Many(map) => {
                let n = map.get_mut(&Some(key)).expect("counted");
                *n -= count;
                if *n == 0 {
                    map.remove(&Some(key));
                }
            }
        }
    }

    fn replacement(&self) -> Option<ValueId> {
        let only = match self {
            Self::One(value, _) => *value,
            Self::Many(map) if map.len() == 1 => *map.keys().next().unwrap(),
            _ => return None,
        };
        Some(only.expect("a resolved operand"))
    }
}

impl Feeds {
    /// Move a repeated key to the end, the position of its last use.
    fn append(&mut self, key: ValueId, count: usize) {
        match self {
            Self::Empty => *self = Self::One(key, count),
            Self::One(old, n) if *old == key => *n += count,
            Self::One(old, n) => {
                let mut map = OrderedMap::new();
                map.insert(*old, *n);
                map.insert(key, count);
                *self = Self::Many(Box::new(map));
            }
            Self::Many(map) => {
                let before = map.remove(&key).unwrap_or(0);
                map.insert(key, before + count);
            }
        }
    }

    fn iter(&self) -> impl Iterator<Item = (ValueId, usize)> + '_ {
        let (one, many) = match self {
            Self::Empty => (None, None),
            Self::One(key, count) => (Some((*key, *count)), None),
            Self::Many(map) => (None, Some(map)),
        };
        one.into_iter().chain(
            many.into_iter()
                .flat_map(|m| m.iter().map(|(&k, &n)| (k, n))),
        )
    }
}

pub fn simplify_boundary_parameters(env: &mut Env) {
    let mut pending: Vec<ValueId> = Vec::new();
    for (block, values) in env.ctx.boundary_parameters.iter() {
        for (value, parameter) in values.iter() {
            if env.ctx.entry_states[block].register.contains_key(value) {
                pending.push(*parameter);
            }
        }
    }
    let mut parameters: HashSet<ValueId> = pending.iter().copied().collect();
    // Python replaces a parameter whose incoming values other than itself are one value, and
    // looks again at each parameter that one of its uses feeds; it finds the incoming values
    // with a pass over the block's edges, which stops at a second distinct value. On a chain of parameters, replaced from its end, each
    // replacement moves all the uses gathered so far and looks at the parameters they feed:
    // quadratic, as for a cleanup that many calls unwind to. Here the same replacements are
    // made in the same order, from summaries kept up to date:
    // - `incoming`: per parameter, its incoming values other than itself, with the number of
    //   edges that pass each;
    // - `feeds`: per parameter, the parameters its uses on edges feed, with the number of
    //   uses, in the order of the last such use in its use list: the order in which Python
    //   pushes them, of which only the last push of each matters (an earlier one is popped
    //   after it, when the parameter has not changed since);
    // - the replacements are made at the end (`replace_block_arguments`), with the use lists kept
    //   aside.
    let mut incoming: HashMap<ValueId, Incoming> = HashMap::default();
    let mut feeds: HashMap<ValueId, Feeds> = HashMap::default();
    for &parameter in &parameters {
        let ValueProducer::Block(block) = env.cx.value(parameter).owner else {
            panic!("a block parameter")
        };
        let number = env.cx.value(parameter).number();
        let counts = incoming.entry(parameter).or_default();
        for &edge in env.cx.block(block).incoming() {
            let value = env.cx.operand(env.cx.edge(edge).operands()[number]).value;
            if value != Some(parameter) {
                counts.add(value, 1);
            }
        }
        let mut fed = Feeds::default();
        for &use_ in env.cx.value(parameter).uses() {
            if let OperandOwner::Edge(edge) = env.cx.operand(use_).owner {
                let other =
                    env.cx.block(env.cx.edge(edge).dest).arguments()[env.cx.operand(use_).number()];
                if parameters.contains(&other) {
                    fed.append(other, 1);
                }
            }
        }
        feeds.insert(parameter, fed);
    }
    let mut steps: Vec<(ValueId, ValueId)> = Vec::new();
    // Parameters whose incoming values changed since they were last found to have several.
    // Popping one that did not change finds what it found before, and is skipped.
    let mut changed: HashSet<ValueId> = parameters.clone();
    while let Some(parameter) = pending.pop() {
        if !parameters.contains(&parameter) || !changed.remove(&parameter) {
            continue;
        }
        let Some(replacement) = incoming[&parameter].replacement() else {
            continue;
        };
        let fed = feeds.remove(&parameter).unwrap_or_default();
        for (other, count) in fed.iter() {
            if !parameters.contains(&other) {
                continue;
            }
            pending.push(other);
            changed.insert(other);
            if other == parameter {
                continue;
            }
            let counts = incoming.get_mut(&other).expect("counted");
            counts.subtract(parameter, count);
            if replacement != other {
                counts.add(Some(replacement), count);
            }
        }
        // The uses of the parameter go behind those of its replacement.
        if let Some(into) = feeds.get_mut(&replacement) {
            // Ignore replaced parameters when reading each map, so a chain
            // never has to scan the entire destination for obsolete entries.
            for (other, count) in fed.iter() {
                if other == parameter || other == replacement || !parameters.contains(&other) {
                    continue;
                }
                into.append(other, count);
            }
        }
        steps.push((parameter, replacement));
        parameters.remove(&parameter);
        incoming.remove(&parameter);
    }
    crate::ir::deferred_uses::replace_block_arguments(env.cx, &steps);
}

/// Drop register obligations for spilled values not read inside a loop.
///
/// Run before edge transfers are emitted, when all local spills are known. Allocation may have
/// reserved their registers, but no instruction in the loop depends on their contents. The deferred
/// store must dominate every loop path, and reconciliation restores them on the way to an outside
/// use.
pub fn keep_unused_loop_values_in_memory(env: &mut Env) {
    let flow = env.ctx.flow.clone().expect("lookahead");
    let root = flow.loops.root;
    let demoted: HashSet<_> = env.ctx.demoted_arguments.iter().copied().collect();
    let spilled: HashSet<_> = env
        .ctx
        .spill_infos
        .keys()
        .filter(|value| !demoted.contains(value))
        .collect();
    if env.ctx.loop_members.postorder.len() == 1 || spilled.is_empty() {
        return;
    }
    let mut reads: HashMap<BlockId, HashSet<ValueId>> = HashMap::default();
    for &block in env.ctx.entry_states.keys().collect::<Vec<_>>() {
        let (cx, ctx) = (&*env.cx, &env.ctx);
        let mut set: HashSet<ValueId> = HashSet::default();
        for &operation in cx.block(block).operations() {
            set.extend(
                operand_values(cx, operation)
                    .into_iter()
                    .map(|v| origin(ctx, v)),
            );
        }
        for &edge in cx.block(block).outgoing() {
            // (An edge operand for an allocator-added parameter has no value yet.)
            set.extend(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .filter_map(|&o| cx.operand(o).value)
                    .map(|v| origin(ctx, v)),
            );
            if let Some(transfers) = ctx.pending_transfers.get(&edge) {
                set.extend(transfers.iter().map(|t| origin(ctx, t.source)));
            }
        }
        reads.insert(block, set);
    }
    // The register sites include all initial obligations. An outer loop can
    // drop one before an inner loop sees it, so forget checks the live states.
    let mut read_sites: HashMap<ValueId, Vec<usize>> = HashMap::default();
    let mut register_sites: HashMap<ValueId, Vec<usize>> = HashMap::default();
    for (index, block) in env.ctx.loop_members[&root].iter().enumerate() {
        if flow.loops.node_to_loop[&block] == root {
            continue;
        }
        for &value in reads[&block].intersection(&spilled) {
            read_sites.entry(value).or_default().push(index);
        }
        let entry = &env.ctx.entry_states[&block].register;
        let exit = &env.ctx.exit_states[&block].register;
        let exiting = exit.keys().filter(|value| !entry.contains_key(value));
        for value in entry.keys().chain(exiting) {
            if spilled.contains(&value) {
                register_sites.entry(value).or_default().push(index);
            }
        }
    }
    let mut propagated: Vec<(BlockId, ValueId)> = Vec::new();
    // The unresolved predecessors (by edge) of the joins with a register to drop. An absent value,
    // which can never acquire a slot during this walk, blocks for good: `None`.
    type Blocked = HashMap<BlockId, HashMap<ValueId, Option<usize>>>;
    let mut blocked: Blocked = HashMap::default();

    fn forget(
        env: &mut Env,
        propagated: &mut Vec<(BlockId, ValueId)>,
        blocked: &mut Blocked,
        block: BlockId,
        value: ValueId,
    ) -> bool {
        let drop_register = |boundary: &mut AllocState| {
            let held = boundary.register.contains_key(&value);
            if held {
                boundary.register.remove(&value);
                boundary.in_memory.insert(value);
            }
            held
        };
        let entered = drop_register(env.ctx.entry_states.get_mut(&block).unwrap());
        let exited = drop_register(env.ctx.exit_states.get_mut(&block).unwrap());
        if entered || exited {
            for &edge in env.cx.block(block).outgoing() {
                let dest = env.cx.edge(edge).dest;
                if exited
                    && let Some(Some(missing)) = blocked
                        .get_mut(&dest)
                        .and_then(|waiting| waiting.get_mut(&value))
                    && *missing > 0
                {
                    *missing -= 1;
                }
                propagated.push((dest, value));
            }
        }
        entered || exited
    }

    // Slot creation order decides the order in which we forget registers.
    let infos: Vec<_> = env.ctx.spill_infos.keys().collect();
    let mut pending = vec![root];
    while let Some(loop_id) = pending.pop() {
        pending.extend(
            flow.loops.loops[loop_id.0]
                .members
                .iter()
                .filter_map(|m| match m {
                    Member::Loop(l) => Some(*l),
                    _ => None,
                }),
        );
        if flow.loops.loops[loop_id.0].depth == 0 {
            continue;
        }
        let region = env.ctx.loop_members[&loop_id].clone();
        let members = region.blocks();
        let mut entry_weight = None;
        for &value in &infos {
            let Some(sites) = register_sites.get(&value) else {
                continue;
            };
            if region.contains(&value_block(env.cx, value)) {
                continue;
            }
            let retaining = region.occurrences(sites);
            if retaining.is_empty()
                || read_sites
                    .get(&value)
                    .is_some_and(|sites| region.has_occurrence(sites))
            {
                continue;
            }
            if !members
                .iter()
                .any(|b| env.ctx.exit_states[b].in_memory.contains(&value))
            {
                continue;
            }
            let points: Vec<SpillPoint> = env
                .ctx
                .spill_points
                .get(&value)
                .map(|p| {
                    p.iter()
                        .filter(|p| region.contains(&p.block))
                        .cloned()
                        .collect()
                })
                .unwrap_or_default();
            if !points.is_empty() {
                let entry = entry_weight.get_or_insert_with(|| {
                    let (cx, ctx, region) = (&*env.cx, &env.ctx, &region);
                    py_sum(members.iter().flat_map(|&member| {
                        cx.block(member)
                            .incoming()
                            .iter()
                            .filter(move |&&edge| !region.contains(&cx.edge(edge).source))
                            .map(move |&edge| edge_weight(cx, ctx, edge))
                    }))
                });
                if py_sum(points.iter().map(|p| weight(&env.ctx, p.block))) < *entry {
                    // Evicted only on paths rarer than the loop's entry.
                    continue;
                }
            }
            if retaining.len() == members.len()
                && members.iter().all(|b| {
                    env.ctx.entry_states[b].register.contains_key(&value)
                        && env.ctx.exit_states[b].register.contains_key(&value)
                })
            {
                // Nothing in this loop took its register, so there is nothing to restore on the
                // back edges, and forgetting it would only add a reload after the loop.
                continue;
            }
            let mut changed = false;
            for &index in retaining {
                let block = region.block_at(index);
                changed |= forget(env, &mut propagated, &mut blocked, block, value);
            }
            if changed {
                env.ctx.displaced.insert(value);
            }
        }
    }

    // Continue through unused exit blocks so restores belong near the first real use, not on the
    // loop's conditional exit branch. Keep paths that bypass the loop in registers if any
    // predecessor still supplies one. The block that reads the value gets its reload at its top
    // when it has one predecessor whose branch has another successor that does not want the value
    // in a register: the edge from that predecessor has no block of its own, so the reload would
    // otherwise sit in front of the branch, where every round of a loop exited there executes it.
    // Siblings that all want it share the one reload in front of the branch as before.
    let mut parameter_users: Option<ParameterUsers> = None;
    while let Some((block, value)) = propagated.pop() {
        if value_block(env.cx, value) == block {
            continue;
        }
        match *env.cx.block(block).incoming() {
            [] => {
                if reads[&block].contains(&value) {
                    continue;
                }
            }
            [edge] => {
                let exit = &env.ctx.exit_states[&env.cx.edge(edge).source];
                if !exit.in_memory.contains(&value) || exit.register.contains_key(&value) {
                    continue;
                }
                if reads[&block].contains(&value) {
                    if sibling_edge_lacks(env.cx, &env.ctx, edge, value) {
                        restore_at_entry(env, block, value, &mut parameter_users);
                    }
                    continue;
                }
            }
            ref edges => {
                let ctx = &env.ctx;
                if reads[&block].contains(&value)
                    || !ctx.entry_states[&block].register.contains_key(&value)
                        && !ctx.exit_states[&block].register.contains_key(&value)
                {
                    continue;
                }
                let waiting = blocked.entry(block).or_default();
                let missing = *waiting.entry(value).or_insert_with(|| {
                    let mut missing = 0;
                    for &edge in edges {
                        let exit = &ctx.exit_states[&env.cx.edge(edge).source];
                        if exit.register.contains_key(&value) {
                            missing += 1;
                        } else if !exit.in_memory.contains(&value) {
                            return None;
                        }
                    }
                    Some(missing)
                });
                if missing != Some(0) {
                    continue;
                }
            }
        }
        forget(env, &mut propagated, &mut blocked, block, value);
    }
}

/// Whether another edge out of `edge.source` leads to a block that does not expect `value` in a
/// register.
fn sibling_edge_lacks(cx: &Context, ctx: &RegAllocContext, edge: EdgeId, value: ValueId) -> bool {
    cx.block(cx.edge(edge).source)
        .outgoing()
        .iter()
        .any(|&other| {
            other != edge
                && ctx
                    .entry_states
                    .get(&cx.edge(other).dest)
                    .is_some_and(|state| !state.register.contains_key(&value))
        })
}

/// Which state of a block.
#[derive(Clone, Copy)]
enum Boundary {
    Entry,
    Exit,
}

/// The states whose `current` has a boundary parameter for a value, by the two.
type ParameterUsers = HashMap<(ValueId, ValueId), Vec<(Boundary, BlockId)>>;

/// Index references by original value and its boundary parameter.
fn index_boundary_parameter_users(ctx: &RegAllocContext) -> ParameterUsers {
    let parameters: HashSet<ValueId> = ctx
        .boundary_parameters
        .values()
        .flat_map(|originals| originals.iter().map(|(_, &parameter)| parameter))
        .collect();
    let mut users = ParameterUsers::default();
    for (side, states) in [
        (Boundary::Entry, &ctx.entry_states),
        (Boundary::Exit, &ctx.exit_states),
    ] {
        for (&block, boundary) in states {
            for (&original, &representative) in boundary.current.iter() {
                if parameters.contains(&representative) {
                    let of_pair = users.entry((original, representative)).or_default();
                    of_pair.push((side, block));
                }
            }
        }
    }
    users
}

/// Reload `value` at the top of `block` rather than on its one incoming edge, which holds it only
/// in memory.
///
/// The block's reads were allocated against the parameter that carries the value in from the edge;
/// they read the reload instead, which takes the parameter's register, and the parameter goes with
/// the edge's register obligation. Later blocks that inherited the parameter as the value's
/// representative read the reload too.
fn restore_at_entry(
    env: &mut Env,
    block: BlockId,
    value: ValueId,
    parameter_users: &mut Option<ParameterUsers>,
) {
    let register = env.ctx.entry_states[&block].register.get(&value).copied();
    let parameter = env
        .ctx
        .boundary_parameters
        .get(&block)
        .and_then(|m| m.get(&value))
        .copied();
    let (Some(register), Some(parameter)) = (register, parameter) else {
        return;
    };
    if never_reached(env.cx, block)
        && let Some(&slot) = env.ctx.spill_infos.get(&value)
    {
        // The synthetic trap reads this value only to keep its unwind home live. Read the slot in
        // the trap's metadata without adding code.
        let mut terminator = env.cx.block(block).terminator().expect("a trap");
        while let Some(&use_) = env.cx.value(parameter).uses().first() {
            let operand = env.cx.operand(use_);
            assert_eq!(operand.owner, OperandOwner::Operation(terminator));
            let index = operand.number();
            (terminator, _) = hooks::fold_reload_or_trap(
                env.cx,
                env.function,
                terminator,
                index,
                slot,
                &HashSet::default(),
                &HashSet::default(),
            )
            .expect("a trap reads its values from their slots");
        }
        let entry = env.ctx.entry_states.get_mut(&block).unwrap();
        entry.register.remove(&value);
        entry.in_memory.insert(value);
        entry.current.remove(&value);
        return;
    }
    let top = top_of(env.cx, block);
    let reloaded = emit_restore(env, top, value, register);
    stand_in(&mut env.ctx, reloaded, value);
    env.cx.replace_uses_with(parameter, Some(reloaded));
    let entry = env.ctx.entry_states.get_mut(&block).unwrap();
    entry.register.remove(&value);
    entry.in_memory.insert(value);
    entry.current.remove(&value);
    // Restores only remove parameter references or replace one with a reload. A trap or the entry
    // above may have dropped an indexed one.
    let users = parameter_users.get_or_insert_with(|| index_boundary_parameter_users(&env.ctx));
    for (side, block) in users.remove(&(value, parameter)).unwrap_or_default() {
        let states = match side {
            Boundary::Entry => &mut env.ctx.entry_states,
            Boundary::Exit => &mut env.ctx.exit_states,
        };
        let boundary = states.get_mut(&block).unwrap();
        if boundary.current.get(&value) == Some(&parameter) {
            boundary.current.insert(value, reloaded);
        }
    }
}

/// `postorder` reversed from the entry.
pub fn cfg_rpo(cx: &Context, entry: BlockId) -> Vec<BlockId> {
    let mut result = postorder([entry], |b| cx.successors_iter(b));
    result.reverse();
    result
}

/// Small if regions whose only exit is their join.
///
/// Include nested conditionals, split edges and whole loops inside an arm, such as patternCompare's
/// loop over a multibyte character's continuation bytes. The region is what the head dominates on
/// the way to the join: every edge goes to the join or to a block the head strictly dominates, and
/// an edge back in RPO is a loop's own back edge to a header inside the region. A side exit, an
/// edge back to the head or a block without successors rejects the join, as does a join that is a
/// loop header itself; its back edges are not allocated when its arguments are. The walk is
/// bounded to 32 blocks.
pub fn hammock_joins(
    cx: &Context,
    entry: BlockId,
    dominators: &DominatorTree<BlockId>,
) -> HashSet<BlockId> {
    let order = cfg_rpo(cx, entry);
    let positions: HashMap<BlockId, usize> =
        order.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    let mut joins: HashSet<BlockId> = HashSet::default();
    for &join in &order {
        let ins = cx.block(join).incoming().len();
        if !(2..=8).contains(&ins) {
            continue;
        }
        let Some(head) = dominators.immediate_dominator(join) else {
            continue;
        };
        if cx.block(head).outgoing().len() != 2 {
            continue;
        }
        if cx
            .block(join)
            .incoming()
            .iter()
            .any(|&e| dominators.dominates(join, cx.edge(e).source))
        {
            continue;
        }
        let mut pending = vec![head];
        let mut seen: HashSet<BlockId> = HashSet::default();
        let mut valid = true;
        while !pending.is_empty() && valid {
            let block = pending.pop().unwrap();
            if block == join || seen.contains(&block) {
                continue;
            }
            seen.insert(block);
            if seen.len() > 32 || cx.block(block).outgoing().is_empty() {
                valid = false;
                break;
            }
            for &edge in cx.block(block).outgoing() {
                let dest = cx.edge(edge).dest;
                if dest == join {
                    if positions[&block] < positions[&join] {
                        continue;
                    }
                    valid = false;
                    break;
                }
                if dest == head
                    || !dominators.dominates(head, dest)
                    || (positions[&dest] <= positions[&block] && !dominators.dominates(dest, block))
                {
                    valid = false;
                    break;
                }
                pending.push(dest);
            }
        }
        if valid {
            joins.insert(join);
        }
    }
    joins
}

/// The first allocated incoming edge establishes a shared soft home.
///
/// Later definitions consult this home before selecting their result registers, including non-tied
/// instructions whose inputs die at the definition. Entry allocation remains authoritative if
/// pressure prevents coalescing an edge.
pub fn record_join_preferences(env: &mut Env, block: BlockId, joins: &HashSet<BlockId>) {
    let boundary = env.ctx.exit_states[&block].clone();
    for outgoing in env.cx.block(block).outgoing().to_vec() {
        let mut edge = outgoing;
        // A split bypass edge need not be allocated before the other arm. Its jump changes no
        // registers; consult the head's exit directly.
        let bypass = env.cx.edge(edge).dest;
        let is_jump = |cx: &Context, b: BlockId| {
            cx.block(b).terminator().is_some_and(|t| {
                crate::x86::extension_analysis::opcode_of(cx, t).is_some_and(|o| {
                    o.info().control_flow == crate::x86::instructions::ControlFlow::Jump
                })
            })
        };
        if !joins.contains(&bypass)
            && env.cx.block(bypass).incoming().len() == 1
            && env.cx.block(bypass).outgoing().len() == 1
            && env.cx.block(bypass).operations().len() == 1
            && env
                .cx
                .operation(env.cx.block(bypass).terminator().unwrap())
                .results()
                .is_empty()
            && is_jump(env.cx, bypass)
        {
            edge = env.cx.block(bypass).outgoing()[0];
        }
        let dest = env.cx.edge(edge).dest;
        if !joins.contains(&dest) {
            continue;
        }
        let operands = env.cx.edge(edge).operands().to_vec();
        let arguments = env.cx.block(dest).arguments().to_vec();
        for (operand, argument) in operands.into_iter().zip(arguments) {
            let mut value = value_of_operand(env.cx, operand);
            if edge != outgoing && env.cx.value(value).owner == ValueProducer::Block(bypass) {
                let number = env.cx.value(value).number();
                value = value_of_operand(env.cx, env.cx.edge(outgoing).operands()[number]);
            }
            // A fixed-register argument, such as a return value at the exit, is at home in its
            // own register, wherever the arm happened to hold the value.
            let register = match &env.cx.value(argument).ty {
                Type::Register(fixed) => Some(fixed.register),
                _ => boundary.register.get(&origin(&env.ctx, value)).copied(),
            };
            if let Some(register) = register
                && !env.ctx.join_preferences.contains_key(&argument)
            {
                env.ctx.join_preferences.insert(argument, register);
            }
        }
    }
}

fn untied_read_classes(cx: &Context, reads: &[OperandId]) -> Option<Vec<RegisterClass>> {
    let mut classes = Vec::new();
    for &use_ in reads {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            return None;
        };
        let number = cx.operand(use_).number();
        let Some(Type::Class(required)) = operand_constraint_of(cx, owner, number) else {
            return None;
        };
        if tied_result_of(cx, owner, number).is_some() {
            return None;
        }
        classes.push(required.class);
    }
    Some(classes)
}

/// Share a spare register between disjoint header and backedge lifetimes.
///
/// A header-local argument dies before its incoming next-round value is defined. An otherwise
/// unused register can hold both, avoiding the hot backedge copy at the cost of a copy on entry.
/// Other assignments stay put.
pub fn coalesce_header_registers(env: &mut Env, state: &mut RegAllocState, block: BlockId) {
    let flow = env.ctx.flow.clone().expect("lookahead");
    let loop_id: LoopId = flow.loops.node_to_loop[&block];
    if flow.loops.loops[loop_id.0].depth == 0 || flow.loops.header(loop_id) != block {
        return;
    }
    let incoming = env.cx.block(block).incoming().to_vec();
    let (backedges, forward): (Vec<EdgeId>, Vec<EdgeId>) = incoming
        .iter()
        .partition(|&&e| env.ctx.loop_members[&loop_id].contains(&env.cx.edge(e).source));
    let back_weight = py_sum(backedges.iter().map(|&e| edge_weight(env.cx, &env.ctx, e)));
    let forward_weight = py_sum(forward.iter().map(|&e| edge_weight(env.cx, &env.ctx, e)));
    if back_weight <= forward_weight {
        return;
    }
    let operations = env.cx.block(block).operations().to_vec();
    let positions: HashMap<OperationId, usize> = operations
        .iter()
        .enumerate()
        .map(|(i, &o)| (o, i))
        .collect();
    let entry_register = env.ctx.entry_states[&block].register.clone();
    let mut occupied = env.ctx.entry_states[&block]
        .assigned_units()
        .union(&env.ctx.unallocatable_units);
    for &operation in &operations {
        occupied.insert(&clobbered_register_units(env.cx, operation));
        for required in constraints_of(env.cx, operation) {
            if let Some(Type::Register(fixed)) = required {
                occupied.insert(&fixed.register.units());
            }
        }
        let mut values: Vec<ValueId> = env.cx.operation(operation).results().to_vec();
        values.extend(operand_values(env.cx, operation));
        for value in values {
            if let Some(location) = assigned_register(env.cx, value) {
                occupied.insert(&location.units());
            }
        }
    }
    let mut moved_sources: HashSet<ValueId> = HashSet::default();
    for argument in block_arguments(env.cx, &env.ctx, block) {
        let Type::Class(constraint) = env.cx.value(argument).ty.clone() else {
            continue;
        };
        if !entry_register.contains_key(&argument)
            || env.ctx.spill_infos.contains_key(&argument)
            || state.register.contains_key(&argument)
        {
            continue;
        }
        let uses: Vec<OperandId> = env.cx.value(argument).uses().to_vec();
        let reads: Vec<OperandId> = uses
            .iter()
            .copied()
            .filter(|&u| matches!(env.cx.operand(u).owner, OperandOwner::Operation(o) if block_of(env.cx, o) == block))
            .collect();
        if reads.is_empty() || reads.len() != uses.len() {
            continue;
        }
        let Some(classes) = untied_read_classes(env.cx, &reads) else {
            continue;
        };
        let number = env.cx.value(argument).number();
        let mut sources: Vec<ValueId> = Vec::new();
        for &edge in &backedges {
            let value = value_of_operand(env.cx, env.cx.edge(edge).operands()[number]);
            if !sources.contains(&value) {
                sources.push(value);
            }
        }
        if sources.len() != 1 {
            continue;
        }
        let source = sources[0];
        let Type::Class(source_type) = env.cx.value(source).ty.clone() else {
            continue;
        };
        let Some(source_owner) = owner_of(env.cx, source) else {
            continue;
        };
        let max_read = reads
            .iter()
            .map(|&u| match env.cx.operand(u).owner {
                OperandOwner::Operation(o) => positions[&o],
                _ => 0,
            })
            .max()
            .unwrap();
        let source_result = env.cx.value(source).number();
        if moved_sources.contains(&source)
            || block_of(env.cx, source_owner) != block
            || positions[&source_owner] <= max_read
            || tied_operand_of(env.cx, source_owner, source_result).is_some()
            || env.ctx.spill_infos.contains_key(&source)
            || state.current.get(&source) != Some(&source)
            || state.register[&source] == entry_register[&argument]
        {
            continue;
        }
        let source_reads: Vec<OperandId> = env
            .cx
            .value(source)
            .uses()
            .iter()
            .copied()
            .filter(|&u| matches!(env.cx.operand(u).owner, OperandOwner::Operation(o) if block_of(env.cx, o) == block))
            .collect();
        let Some(source_classes) = untied_read_classes(env.cx, &source_reads) else {
            continue;
        };
        for register in constraint.class.members() {
            if !available(&occupied, register)
                || !source_type.class.contains(register)
                || classes
                    .iter()
                    .chain(source_classes.iter())
                    .any(|c| !c.contains(register))
            {
                continue;
            }
            let old = state.register[&source];
            free_register(&env.ctx, state, source, old);
            let mut argument_type = constraint;
            argument_type.assigned = Some(register);
            env.cx.set_value_type(argument, Type::Class(argument_type));
            env.ctx
                .entry_states
                .get_mut(&block)
                .unwrap()
                .register
                .insert(argument, register);
            let mut new_source_type = source_type;
            new_source_type.assigned = Some(register);
            env.cx.set_value_type(source, Type::Class(new_source_type));
            assign_register(env, state, source, register);
            occupied.insert(&register.units());
            moved_sources.insert(source);
            break;
        }
    }
}

/// A live-through reload may precede the branch if every edge agrees.
///
/// Include homes of values not resident at the branch: two successors can otherwise both fill
/// the same previously free register with different bits.
fn can_share_restore(env: &mut Env, edge: EdgeId, value: ValueId, register: Register) -> bool {
    if reserved_registers(env.cx, &mut env.ctx, edge)
        .iter()
        .any(|reserved| register.units().intersects(&reserved.units()))
    {
        return false;
    }
    let source = env.cx.edge(edge).source;
    for &other in env.cx.block(source).outgoing() {
        let target = &env.ctx.entry_states[&env.cx.edge(other).dest];
        for transfer in edge_transfers(env.cx, &env.ctx, other) {
            if let Some(wanted) = target.register.get(&transfer.target)
                && register.units().intersects(&wanted.units())
                && transfer.source != value
            {
                return false;
            }
        }
    }
    true
}

/// Whether this edge needs transfers that cannot share its source branch.
///
/// Identity bindings and compatible live-through restores need no private block. Matching
/// registers still need a store if the target promises a stack copy. A rematerializable
/// live-through value can stay without either location; a displaced value without a register has
/// an earlier spill point already. Do not allocate slots merely to test whether their contents
/// already agree.
fn edge_needs_private_block(env: &mut Env, source: &AllocState, edge: EdgeId) -> bool {
    let dest = env.cx.edge(edge).dest;
    for transfer in edge_transfers(env.cx, &env.ctx, edge) {
        let (value, argument) = (transfer.source, transfer.target);
        let incoming = source.register.get(&value).copied();
        let wanted = env.ctx.entry_states[&dest].register.get(&argument).copied();
        if let Some(wanted_register) = wanted
            && wanted != incoming
            && !(value == argument
                && incoming.is_none()
                && can_share_restore(env, edge, value, wanted_register))
        {
            return true;
        }
        if wanted.is_some() && !env.ctx.entry_states[&dest].in_memory.contains(&argument) {
            continue;
        }
        let leader = |v: ValueId| env.ctx.spill_leader.get(&v).copied().unwrap_or(v);
        if source.in_memory.contains(&value) && leader(value) == leader(argument) {
            continue;
        }
        if value == argument
            && (is_rematerializable(env.cx, value)
                || (env.ctx.displaced.contains(&value) && incoming.is_none()))
        {
            continue;
        }
        return true;
    }
    false
}

/// Give shared-branch transfers a position after the branch.
///
/// Critical-edge splitting alone is insufficient: even a successor with one predecessor can
/// choose registers that its sibling needs for other values. Keep the original edge (and its
/// phi/checker identity), inserting an argument-free block whose boundary locations are the
/// source's snapshots. Allocation is complete, so immutable lookahead need not be rebuilt; only
/// the spill-placement frequencies and the added blocks' liveness are needed (Python
/// `_isolate_edge_moves`).
fn isolate_edge_moves(env: &mut Env, edges: &[EdgeId], am: &mut crate::mir::analyses::Manager<'_>) {
    let mut changed = false;
    for &edge in edges {
        let (source, dest) = (env.cx.edge(edge).source, env.cx.edge(edge).dest);
        if env.cx.block(source).outgoing().len() <= 1
            || env.cx.block(dest).properties.landing_pad
            || crate::mir::returns_twice::is_abnormal_edge(env.cx, source, dest)
        {
            continue;
        }
        let terminator = env.cx.block(source).terminator().expect("a terminator");
        let always =
            crate::mir::x86_instructions::instruction_of(env.cx, env.cx.operation(terminator).name)
                .is_some_and(|o| {
                    o.info().control_flow == crate::x86::instructions::ControlFlow::Always
                });
        if always && env.cx.block(source).outgoing()[1] == edge {
            // The synthetic never-taken successor must remain a trap-only block.
            continue;
        }
        let locations = env.ctx.exit_states[&source].clone();
        if !edge_needs_private_block(env, &locations, edge) {
            continue;
        }
        let mut live = env.ctx.liveness[&dest].live_in.clone();
        for &operand in env.cx.edge(edge).operands() {
            if let Some(value) = env.cx.operand(operand).value
                && tracked(env.cx, &env.ctx, value)
                && !is_arbitrary(env.cx, value)
            {
                live.insert(value);
            }
        }
        let mut reads = env.ctx.successor_reads.get_mut(&source);
        if let Some(reads) = reads.as_deref_mut() {
            reads.adjust_edge(env.cx, &env.ctx.liveness, edge, false);
        }
        let block = crate::x86::passes::split_edge(env.cx, env.function, edge);
        crate::x86::builder::MachineBuilder::new(crate::x86::instructions::JMP_1, block)
            .build(env.cx)
            .expect("a jump");
        env.ctx.entry_states.insert(block, locations.clone());
        env.ctx.exit_states.insert(block, locations);
        env.ctx.liveness.insert(
            block,
            crate::x86::schedule::pressure::BlockLiveness {
                live_in: live.clone(),
                live_out: live,
            },
        );
        if let Some(reads) = reads {
            reads.adjust_edge(
                env.cx,
                &env.ctx.liveness,
                env.cx.block(block).incoming()[0],
                true,
            );
        }
        env.ctx.allocated_blocks.insert(block);
        changed = true;
    }
    if changed {
        am.invalidate_all();
        env.ctx.frequencies =
            Some(am.get_analysis((env.cx, env.function), crate::mir::analyses::frequencies));
    }
}

/// Allocate registers for the scheduled function (Python `allocate_registers`).
pub fn allocate_registers(
    env: &mut Env,
    am: &mut crate::mir::analyses::Manager<'_>,
    check_liveness: bool,
) -> Result<(), String> {
    let entry = env
        .function
        .entry(env.cx)
        .ok_or("a function without blocks")?;
    let loop_info = am.get_analysis((env.cx, env.function), crate::mir::analyses::loops);
    let frequencies = am.get_analysis((env.cx, env.function), crate::mir::analyses::frequencies);
    let probabilities = am.get_analysis(
        (env.cx, env.function),
        crate::mir::analyses::branch_probabilities,
    );
    env.ctx.probabilities = probabilities.probabilities.clone();
    env.ctx.frequencies = Some(frequencies.clone());
    // Only loops ask for the pressure, of their own blocks; it stays valid until carrying
    // invariants changes the function.
    let in_loops: HashSet<BlockId> = loop_info
        .node_to_loop
        .iter()
        .filter(|(_, l)| loop_info.loops[l.0].depth > 0)
        .map(|(b, _)| *b)
        .collect();
    let mut pressure = None;
    if !env.ctx.pressure_banks.is_empty() && !in_loops.is_empty() {
        pressure = Some(compute_register_pressure(
            env.cx,
            env.function,
            &env.ctx.pressure_banks,
            Some(&in_loops),
            Some(&env.ctx.liveness),
        ));
    }
    if let Some(initial) = &mut pressure
        && env.ctx.carry_loop_invariants
    {
        let moves = &env.ctx.moves;
        let function = &*env.function;
        let (carried, changed) = carry_loop_invariants(
            env.cx,
            env.function,
            initial,
            &env.ctx.liveness,
            &loop_info,
            &frequencies,
            &|cx, v| hooks::copy_register_class(cx, v),
            &|cx, v, class| stand_in_type(cx, moves, v, class),
            &|cx, v| is_rematerializable(cx, v),
            &mut |cx, before, v| hooks::rematerialize(cx, before, v),
            &|cx, operation| hooks::is_constant_pool_load(cx, operation),
            Some(&|cx, operation, index, v| {
                hooks::fold_constant(cx, function, operation, index, v).is_some()
            }),
        );
        env.ctx.carried = carried;
        if !changed.is_empty() {
            let updated = compute_liveness(env.cx, env.function);
            initial.refresh(env.cx, &changed, &env.ctx.liveness, &updated);
            env.ctx.liveness = updated;
        }
        if check_liveness {
            // Block order is the function's. Discovery order within each block breaks ties.
            let fresh = compute_liveness(env.cx, env.function);
            assert_eq!(env.ctx.liveness.len(), fresh.len());
            for block in env.function.blocks(env.cx) {
                let (cached, actual) = (&env.ctx.liveness[block], &fresh[block]);
                assert_eq!(
                    cached.live_in.order, actual.live_in.order,
                    "live-in at {block:?}"
                );
                assert_eq!(
                    cached.live_out.order, actual.live_out.order,
                    "live-out at {block:?}"
                );
            }
            let full = compute_register_pressure(
                env.cx,
                env.function,
                &env.ctx.pressure_banks,
                Some(&in_loops),
                Some(&fresh),
            );
            assert_eq!(initial.blocks, full.blocks);
            assert_eq!(initial.maximum, full.maximum);
        }
    }
    let flow = compute_flow(
        env.cx,
        env.function,
        &env.ctx.liveness,
        loop_info.clone(),
        Some(frequencies.clone()),
        Some(&|cx, v| hooks::copy_register_class(cx, v)),
    );
    let flow = Rc::new(flow);
    env.ctx.flow = Some(flow.clone());
    env.ctx.outermost_loops = crate::graph::loops::outermost_loops(&loop_info);
    env.ctx.value_order = value_order(env.cx, env.function);
    let peaks: Option<HashMap<BlockId, Vec<i64>>> = pressure.as_ref().map(|p| {
        p.blocks
            .iter()
            .map(|(b, peaks)| (*b, peaks.iter().map(|peak| peak.count).collect()))
            .collect()
    });
    prepare_loop_costs(env.cx, &mut env.ctx, peaks.as_ref());
    if env.ctx.experiments.iter().any(|e| e == "keep-addresses") {
        super::alloc::prepare_address_recreations(env.cx, &mut env.ctx, env.function);
    }
    if !env.ctx.experiments.iter().any(|e| e == "no-call-exchange") {
        super::call_exchange::call_reloads(
            env,
            am.get_analysis((env.cx, env.function), crate::mir::analyses::dominators),
        );
    }
    let (cx, function) = (&*env.cx, &*env.function);
    coalesce_spill_slots(cx, function, &mut env.ctx);

    let mut edges: Vec<EdgeId> = Vec::new();
    let joins = hammock_joins(
        env.cx,
        entry,
        &am.get_analysis((env.cx, env.function), crate::mir::analyses::dominators),
    );
    for block in cfg_rpo(env.cx, entry) {
        let next_uses = flow.cursor(block);

        let state_entry = entry_state(env, block, &next_uses);
        env.ctx.entry_states.insert(block, state_entry);
        // Record each edge once, when both endpoint assignments are known. Emit transfers after
        // unused loop register obligations are removed.
        for &edge in env.cx.block(block).incoming() {
            if env.ctx.allocated_blocks.contains(&env.cx.edge(edge).source) {
                edges.push(edge);
            }
        }

        let mut entry_copy = env.ctx.entry_states[&block].clone();
        let mut state = seed_state(env, block, &mut entry_copy, next_uses);
        // `seed_state` records the representatives in the entry state.
        env.ctx.entry_states.insert(block, entry_copy);
        allocate_block(env, &mut state, block);
        debug_assert!(
            state
                .register
                .keys()
                .all(|v| env.ctx.liveness[&block].live_out.contains(v)),
            "a register holds a value that dies in {block:?}"
        );
        coalesce_header_registers(env, &mut state, block);

        let exit_state = snapshot(&state);
        env.ctx.exit_states.insert(block, exit_state);
        record_join_preferences(env, block, &joins);
        for &edge in env.cx.block(block).outgoing() {
            if env.ctx.allocated_blocks.contains(&env.cx.edge(edge).dest) {
                edges.push(edge);
            }
        }
    }

    // Exchange queries end with the block walk. Release the indexes before
    // edge reconciliation and boundary simplification.
    env.ctx.call_reloads = Default::default();
    env.ctx.outermost_loops = Vec::new();
    keep_unused_loop_values_in_memory(env);
    isolate_edge_moves(env, &edges, am);
    for edge in edges {
        reconcile_from(env, edge);
    }
    env.ctx.successor_reads.clear();
    // Nothing looks ahead any more. The analysis is among the largest things in memory here, and
    // the peak of a large function is in `simplify_boundary_parameters`.
    env.ctx.flow = None;
    drop(flow);

    // Last, so that every eviction point is on record before the stores that have to reach them
    // are placed.
    emit_deferred_spills(env, am);
    check_demoted_arguments(env.cx, &env.ctx);
    let parameters: Vec<(BlockId, ValueId, ValueId)> = env
        .ctx
        .boundary_parameters
        .iter()
        .flat_map(|(b, m)| m.iter().map(move |(v, p)| (*b, *v, *p)))
        .collect();
    for (block, value, parameter) in parameters {
        if !env.ctx.entry_states[&block].register.contains_key(&value) {
            assert!(env.cx.value(parameter).uses().is_empty());
            env.cx.remove_block_argument(parameter);
        }
    }
    // All edges are reconciled and all spills placed: only the entry states are still read.
    env.ctx.exit_states = HashMap::default();
    simplify_boundary_parameters(env);
    if !env
        .ctx
        .experiments
        .iter()
        .any(|e| e == "keep-filled-stores")
    {
        // Before the folds: a restore read once more than by the store that goes may fold into
        // that reader.
        let slots: HashMap<crate::bytes::ByteString, hooks::SlotId> = env
            .ctx
            .spill_infos
            .iter()
            .map(|(_, &slot)| (env.function.stack_objects[slot.0].name.clone(), slot))
            .collect();
        super::filled_stores::remove_filled_stores(env.cx, env.function, &|cx, operation| {
            hooks::classify_transfer(cx, operation, &slots)
        });
    }
    fold_allocated_reloads(env);
    // Allocation leaves values nobody reads: a preservation chain a later spill made unnecessary, a
    // definition every use of which got its own rematerialization, and block arguments that SSA
    // reconstruction for restored values created and the block then evicted before reading -- a
    // loop header's back edge recreating a constant for an argument it overwrites at once
    // (patternCompare) -- together with whatever only fed them.
    crate::mir::dead_code::remove_dead_code(env.cx, env.function);
    if fold_allocated_constants(env) {
        crate::mir::dead_code::remove_dead_code(env.cx, env.function);
    }
    Ok(())
}

/// Fold each rematerializable value that ended up with one untied reader in its block into that
/// reader, where the target can read it from memory as its definition does: from the constant
/// pool, whose contents never change, so the reader need not follow the definition at once. A
/// value that also feeds an edge or another read keeps its register. Runs once dead code is gone,
/// block arguments nothing reads included; returns whether anything folded (Python
/// `_fold_allocated_constants`, doc/regalloc.md, "Reading a constant from memory").
fn fold_allocated_constants(env: &mut Env) -> bool {
    let mut folded = false;
    for block in env.function.blocks(env.cx).to_vec() {
        for operation in env.cx.block(block).operations().to_vec() {
            if !env.cx.operation_exists(operation)
                || env.cx.operation(operation).block != Some(block)
            {
                continue;
            }
            let mut found = None;
            for &value in env.cx.operation(operation).results() {
                let uses = env.cx.value(value).uses();
                if uses.len() == 1
                    && let OperandOwner::Operation(owner) = env.cx.operand(uses[0]).owner
                    && env.cx.operation(owner).block == Some(block)
                    && is_rematerializable(env.cx, value)
                {
                    found = Some((value, owner, env.cx.operand(uses[0]).number()));
                    break;
                }
            }
            let Some((value, reader, number)) = found else {
                continue;
            };
            if matches!(
                constraints_of(env.cx, reader).get(number),
                Some(Some(Type::Class(_)))
            ) && tied_result_of(env.cx, reader, number).is_none()
            {
                folded |=
                    hooks::fold_constant(env.cx, env.function, reader, number, value).is_some();
            }
        }
    }
    folded
}

#[cfg(test)]
mod tests {
    use super::{Feeds, Incoming};
    use crate::mir::{MIFunction, Type, new_context};

    #[test]
    fn boundary_counts_promote_on_a_distinct_key_and_keep_last_use_order() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "counts");
        let block = cx.add_block(function.body, "entry", Default::default());
        let a = cx.add_argument(block, Type::State);
        let b = cx.add_argument(block, Type::State);
        let mut feeds = Feeds::default();
        feeds.append(a, 2);
        feeds.append(a, 1);
        assert!(matches!(feeds, Feeds::One(_, 3)));
        feeds.append(b, 4);
        feeds.append(a, 2);
        assert_eq!(feeds.iter().collect::<Vec<_>>(), [(b, 4), (a, 5)]);

        let mut counts = Incoming::default();
        counts.add(Some(a), 2);
        counts.add(Some(a), 3);
        counts.subtract(a, 4);
        assert_eq!(counts.replacement(), Some(a));
        counts.add(Some(b), 1);
        assert_eq!(counts.replacement(), None);
        counts.subtract(a, 1);
        assert_eq!(counts.replacement(), Some(b));
        counts.subtract(b, 1);
        assert_eq!(counts.replacement(), None);
    }
}
