//! Choose a block entry state from its allocated predecessors and lookahead.
//! Python `regalloc/entry.py`.

use super::context::{
    AllocState, Env, RegAllocContext, Transfer, available, block_arguments, clobbered,
    edge_operand_values, experiment, is_rematerializable, next_use_distance, operation_clobbers,
    origin, terminator_registers, tracked,
};
use super::costs::{edge_weight, loop_reads, reads_in_place, waits_for_return, weight};
use super::flow::{FlowCursor, Hint, LOOP_EXIT_PENALTY};
use super::operation::{allocated_header_preferences, arrival_registers, arrivals, intersection};
use super::state::{available_from_class, stack_object};
use crate::graph::loops::{LoopId, Member};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperandOwner, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, Type};
use crate::x86::access::{block_of, owner_block, owner_of, value_block, value_of_operand};
use crate::x86::instructions::ControlFlow;
use crate::x86::regalloc::hooks;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};

/// Whether a join outside loops had better take the caller's value `value`
/// waiting for the return in memory, since a predecessor brings it there only.
fn exchanged_on_entry(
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
            in_register += edge_weight(cx, ctx, edge);
        } else if incoming.in_memory.contains(&value) {
            in_memory += edge_weight(cx, ctx, edge);
        }
    }
    in_memory > 0.0 && in_register <= in_memory
}

/// Decide a block argument lives in memory rather than a register.
///
/// A value in memory needs no block argument at all: the slot is the same one on every path into
/// the block, so there is nothing to merge, and a reload inside the block is a new value dominated
/// by it.
///
/// What each predecessor has to store is recorded before the IR changes, because removing the
/// argument takes the operand naming that value with it. Uses of the argument elsewhere turn into
/// reloads as those blocks are allocated, which is why the value keeps its identity as a key in
/// `spill_infos` long after it has left the IR.
fn demote_argument(env: &mut Env, block: BlockId, argument: ValueId) {
    stack_object(env, argument);
    let header = env.ctx.flow.as_ref().and_then(|flow| {
        let id = *flow.loops.node_to_loop.get(&block)?;
        (flow.loops.loops[id.0].depth != 0 && flow.loops.header(id) == block).then_some(id)
    });
    let index = env.cx.value(argument).number();
    let edges: Vec<EdgeId> = env.cx.block(block).incoming().to_vec();
    for edge in edges {
        let operand = env.cx.edge(edge).operands()[index];
        let operand_value = value_of_operand(env.cx, operand);
        if is_arbitrary(env.cx, operand_value) {
            continue;
        }
        env.ctx
            .pending_transfers
            .get_or_insert_with(edge, Vec::new)
            .push(Transfer {
                source: operand_value,
                target: argument,
                operand: None,
            });
        if let Some(id) = header
            && env.ctx.loop_members[&id].contains(&env.cx.edge(edge).source)
        {
            let leader = env
                .ctx
                .spill_leader
                .get(&argument)
                .copied()
                .unwrap_or(argument);
            let order = env.ctx.back_edge_order.len();
            env.ctx.back_edge_order.entry(edge).or_insert(order);
            env.ctx
                .slot_back_edges
                .entry(leader)
                .or_default()
                .push((id, edge, operand_value));
        }
    }
    env.cx.remove_block_argument(argument);
    env.ctx.demoted_arguments.push(argument);
    // Incoming transfers define this value in memory. A later boundary may drop a reloaded
    // register copy, but must not store from the removed phi.
    env.ctx.filled_on_entry.insert(argument);
}

/// Choose an existing complete location bundle by summed edge frequency.
///
/// Voting independently for each value can create register permutations that no predecessor has.
/// Keep registers and stack-copy promises together, and ignore dead values and SSA representatives
/// when matching bundles. A tie keeps the hottest individual edge, as before.
fn join_model_edge(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    live_ins: &[ValueId],
    next_uses: &super::flow::FlowCursor,
) -> EdgeId {
    let voted = voted_model_edge(cx, ctx, block, live_ins);
    let edges: Vec<EdgeId> = cx
        .block(block)
        .incoming()
        .iter()
        .copied()
        .filter(|&e| ctx.allocated_blocks.contains(&cx.edge(e).source))
        .collect();
    call_free_join_model(cx, ctx, block, live_ins, &edges, voted, next_uses).unwrap_or(voted)
}

/// Whether a call or a loop is reachable from the start of `block`: in it or in a block after
/// it. Tail calls count; unreachable blocks, which the loop forest leaves out, do not.
fn reaches_call_or_loop(cx: &Context, ctx: &RegAllocContext, block: BlockId) -> bool {
    let flow = ctx.flow.as_ref().expect("flow");
    let mut cache = ctx.reaching_calls.borrow_mut();
    let reaching = cache.get_or_insert_with(|| {
        let region = cx.block(block).parent;
        let mut reaching: HashSet<BlockId> =
            cx.region(region)
                .blocks()
                .iter()
                .copied()
                .filter(|&candidate| {
                    // The loop forest holds only the reachable blocks.
                    flow.loops.node_to_loop.get(&candidate).is_some_and(|l| {
                        flow.loops.loops[l.0].depth > 0
                            || cx.block(candidate).operations().iter().any(|&operation| {
                                crate::x86::extension_analysis::opcode_of(cx, operation)
                                    .is_some_and(|opcode| {
                                        opcode
                                            .info()
                                            .has_trait(crate::x86::instructions::traits::IS_CALL)
                                    })
                            })
                    })
                })
                .collect();
        let mut work: Vec<BlockId> = reaching.iter().copied().collect();
        while let Some(next) = work.pop() {
            for predecessor in cx.predecessors(next) {
                if reaching.insert(predecessor) {
                    work.push(predecessor);
                }
            }
        }
        reaching
    });
    reaching.contains(&block)
}

/// The edge whose location bundle `block`, a join outside loops from
/// which neither a call nor a loop is reachable, had better take: the one that costs the least
/// reconciliation, None to keep the vote's.
///
/// Without a call ahead every live value is read in a register before the function returns, or
/// folded as a memory operand. A bundle that keeps a value in a register costs a restore or a
/// copy on each edge that brings it elsewhere; one that keeps it in memory costs a store on each
/// edge that brings it only in a register, and a restore before its next use, which may run on
/// fewer paths than the join or fold into the reader. Voting by edge frequency counts neither.
/// Without a loop ahead the bundle decides only the join's own reconciliation: a loop after it
/// would take the registers the bundle leaves it, at a cost this one does not see.
///
/// A bundle may not keep in a register an ordinary value that the vote keeps only in memory; the
/// caller's values in callee-saved registers and values recreated rather than restored may move
/// either way (see Python's docstring for the cases).
fn call_free_join_model(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    live_ins: &[ValueId],
    edges: &[EdgeId],
    voted: EdgeId,
    next_uses: &super::flow::FlowCursor,
) -> Option<EdgeId> {
    if edges.len() < 2
        || edges.len() != cx.block(block).incoming().len()
        || live_ins.is_empty()
        || reaches_call_or_loop(cx, ctx, block)
    {
        return None;
    }
    let join_weight = weight(ctx, block);
    let restores: Vec<f64> = live_ins
        .iter()
        .map(|&value| join_weight.min(next_uses.lookahead(value).use_weight))
        .collect();
    let weights: Vec<f64> = edges
        .iter()
        .map(|&edge| edge_weight_of(cx, ctx, edge))
        .collect();
    let voted_bundle = &ctx.exit_states[&cx.edge(voted).source];
    let others: Vec<ValueId> = live_ins
        .iter()
        .copied()
        .filter(|&value| !waits_for_return(cx, value) && !is_rematerializable(cx, value))
        .collect();
    let candidates: Vec<usize> = (0..edges.len())
        .filter(|&index| {
            let bundle = &ctx.exit_states[&cx.edge(edges[index]).source];
            others.iter().all(|value| {
                voted_bundle.register.contains_key(value) || !bundle.register.contains_key(value)
            })
        })
        .collect();
    let cost = |index: usize| {
        join_bundle_cost(cx, ctx, edges[index], live_ins, edges, &weights, &restores)
    };
    // `min` keeps the first of equal keys.
    let mut cheapest: Option<(usize, f64)> = None;
    for &index in &candidates {
        let here = cost(index);
        if cheapest
            .is_none_or(|(best, best_cost)| (here, -weights[index]) < (best_cost, -weights[best]))
        {
            cheapest = Some((index, here));
        }
    }
    let (cheapest, cheapest_cost) = cheapest?;
    let voted_cost = cost(
        edges
            .iter()
            .position(|&e| e == voted)
            .expect("the voted edge"),
    );
    (cheapest_cost < voted_cost).then_some(edges[cheapest])
}

/// The reconciliation a join costs with `model`'s location bundle, as `call_free_join_model`
/// prices it; `restores` holds what restoring or recreating a value the bundle keeps in no
/// register costs.
fn join_bundle_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    model: EdgeId,
    live_ins: &[ValueId],
    edges: &[EdgeId],
    weights: &[f64],
    restores: &[f64],
) -> f64 {
    let bundle = &ctx.exit_states[&cx.edge(model).source];
    let mut total = 0.0;
    for (position, value) in live_ins.iter().enumerate() {
        let register = bundle.register.get(value).copied();
        let in_memory = bundle.in_memory.contains(value);
        if register.is_none() {
            total += restores[position];
        }
        for (index, &edge) in edges.iter().enumerate() {
            if edge == model {
                continue;
            }
            let incoming = &ctx.exit_states[&cx.edge(edge).source];
            if register.is_some() && incoming.register.get(value).copied() != register {
                total += weights[index];
            }
            if in_memory
                && !incoming.in_memory.contains(value)
                && incoming.register.contains_key(value)
            {
                total += weights[index];
            }
        }
    }
    total
}

/// The bundle of the most frequent edges, as `join_model_edge` says.
fn voted_model_edge(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    live_ins: &[ValueId],
) -> EdgeId {
    let mut edges: Vec<EdgeId> = cx
        .block(block)
        .incoming()
        .iter()
        .copied()
        .filter(|&e| ctx.allocated_blocks.contains(&cx.edge(e).source))
        .collect();
    // `max` keeps the first of equal weights.
    let mut hottest = edges[0];
    for &edge in &edges[1..] {
        if edge_weight_of(cx, ctx, edge) > edge_weight_of(cx, ctx, hottest) {
            hottest = edge;
        }
    }
    // With at most two edges the sum cannot change the chosen bundle. Keep loop entries' memory
    // promises unchanged until every edge is known.
    if edges.len() < 3 || edges.len() != cx.block(block).incoming().len() || live_ins.is_empty() {
        return hottest;
    }
    // Stable, by descending weight.
    edges.sort_by(|a, b| {
        edge_weight_of(cx, ctx, *b)
            .partial_cmp(&edge_weight_of(cx, ctx, *a))
            .unwrap()
    });
    type Bundle = Vec<(Option<Register>, bool)>;
    let mut bundles: Vec<(Bundle, f64, EdgeId)> = Vec::new();
    for edge in edges {
        let incoming = &ctx.exit_states[&cx.edge(edge).source];
        let locations: Bundle = live_ins
            .iter()
            .map(|v| {
                (
                    incoming.register.get(v).copied(),
                    incoming.in_memory.contains(v),
                )
            })
            .collect();
        let w = edge_weight_of(cx, ctx, edge);
        match bundles.iter_mut().find(|(l, _, _)| *l == locations) {
            Some(entry) => entry.1 += w,
            None => bundles.push((locations, w, edge)),
        }
    }
    let mut best = 0;
    for (index, entry) in bundles.iter().enumerate() {
        if entry.1 > bundles[best].1 {
            best = index;
        }
    }
    bundles[best].2
}

fn edge_weight_of(cx: &Context, ctx: &RegAllocContext, edge: EdgeId) -> f64 {
    edge_weight(cx, ctx, edge)
}

/// Where every live value is when `block` starts.
///
/// Live-ins inherit a complete location bundle, the cheapest at a join outside loops with
/// no call or loop ahead, the most frequent elsewhere. Block arguments inherit
/// incoming registers where available, without evicting live-ins or filling values that arrive
/// only in memory. Other edges reconcile both register and memory requirements using their own
/// actual representatives. Joins and loop-header PHIs avoid registers for rare uses likely to
/// require another spill or reload. Fixed-register arguments still enforce ABI constraints.
///
/// With an unallocated predecessor, rank arguments and live-through values together by next use.
/// The pressure budget limits only values needed after the loop. Body preferences take priority
/// over entry-edge locations. Single-predecessor blocks keep inherited locations until pressure or
/// an instruction constraint requires a change.
pub(super) fn entry_state(env: &mut Env, block: BlockId, next_uses: &FlowCursor) -> AllocState {
    let mut state = AllocState::default();
    let predecessors = env.cx.predecessors(block);
    if env.cx.block(block).properties.abnormal_entry {
        // Entered with every register clobbered: what lives in is in memory, fixed arguments in
        // their registers (doc/returns_twice.md).
        let live_ins: Vec<ValueId> = env.ctx.liveness[&block]
            .live_in
            .iter()
            .filter(|&v| {
                env.cx.value(v).owner != crate::ir::ValueProducer::Block(block)
                    && tracked(env.cx, &env.ctx, v)
            })
            .collect();
        for value in live_ins {
            // Stored at the definition, which dominates the block.
            yield_register(env, &mut state, value);
        }
        for argument in block_arguments(env.cx, &env.ctx, block) {
            let Type::Register(fixed) = &env.cx.value(argument).ty else {
                panic!("a fixed-register argument of an abnormal entry")
            };
            state.register.insert(argument, fixed.register);
        }
        return state;
    }
    if predecessors.is_empty() {
        for argument in block_arguments(env.cx, &env.ctx, block) {
            let Type::Register(fixed) = &env.cx.value(argument).ty else {
                panic!("a fixed-register entry argument")
            };
            state.register.insert(argument, fixed.register);
        }
        return state;
    }

    debug_assert!(
        predecessors
            .iter()
            .all(|p| env.ctx.allocated_blocks.contains(p) == env.ctx.exit_states.contains_key(p))
    );
    let allocated: Vec<BlockId> = predecessors
        .iter()
        .copied()
        .filter(|p| env.ctx.allocated_blocks.contains(p))
        .collect();
    assert!(
        !allocated.is_empty(),
        "{} is allocated before any of its predecessors",
        env.cx.block(block).label.escaped()
    );
    let live_ins: Vec<ValueId> = env.ctx.liveness[&block]
        .live_in
        .iter()
        .filter(|&v| tracked(env.cx, &env.ctx, v))
        .collect();
    let model_edge = join_model_edge(env.cx, &env.ctx, block, &live_ins, next_uses);
    let model = env.ctx.exit_states[&env.cx.edge(model_edge).source].clone();
    let loop_entry = allocated.len() < predecessors.len();
    // For irreducible loops the successor order shared by CFG RPO and
    // loop discovery determines which block is the header.
    debug_assert!(
        !loop_entry || {
            let loops = &env.ctx.flow.as_ref().expect("lookahead").loops;
            let id = loops.node_to_loop[&block];
            loops.loops[id.0].depth != 0 && loops.header(id) == block
        },
        "{block:?} is entered before its predecessors but does not head its loop"
    );
    let incoming_count = env.cx.block(block).incoming().len();
    for &value in &live_ins {
        assert!(
            model.register.contains_key(&value)
                || model.in_memory.contains(&value)
                || is_rematerializable(env.cx, value),
            "a value is live into {} but has no register, stack slot, or rematerialization recipe",
            env.cx.block(block).label.escaped()
        );
        if model.in_memory.contains(&value) {
            state.in_memory.insert(value);
        }

        if loop_entry {
            continue;
        }

        // Reserved before any argument is placed, so an argument only ever takes a register that
        // is free -- or takes one deliberately, below.
        let inherited = model.register.get(&value).copied();
        if let Some(inherited) = inherited
            && incoming_count > 1
            && lost_before_use(
                env.cx,
                &env.ctx,
                block,
                value,
                inherited,
                &next_uses.lookahead(value),
            )
        {
            if !state.in_memory.contains(&value) {
                yield_register(env, &mut state, value);
            }
        } else if inherited.is_some()
            && exchanged_on_entry(env.cx, &env.ctx, block, &allocated, value)
        {
            state.in_memory.insert(value);
        } else if let Some(inherited) = inherited {
            state.register.insert(value, inherited);
        }
    }

    // Nearest next use first, so what ends up in memory is what we need last.
    let arguments = block_arguments(env.cx, &env.ctx, block);
    let mut assigned_units = state.assigned_units().union(&env.ctx.unallocatable_units);
    let entries: Vec<ValueId> = if loop_entry {
        arguments.iter().chain(live_ins.iter()).copied().collect()
    } else {
        arguments.clone()
    };
    let mut budgets = if loop_entry {
        loop_entry_budgets(env.cx, &env.ctx, block, &entries)
    } else {
        LoopEntryBudget::default()
    };
    let mut pending_locations: OrderedMapOfUnits = if loop_entry {
        loop_entry_locations(env.cx, &env.ctx, block, &entries, next_uses)
    } else {
        OrderedMapOfUnits::new()
    };
    let mut claims: OrderedMapOfUnits = OrderedMapOfUnits::new();
    let mut wanted: OrderedMapOfUnits = OrderedMapOfUnits::new();
    let mut homes: super::ordered::OrderedMap<ValueId, Option<Register>> =
        super::ordered::OrderedMap::new();
    let mut resident: Vec<ValueId> = Vec::new();
    let mut others: Vec<ValueId> = Vec::new();
    if loop_entry {
        // Values that arrive in a register are placed before the arguments and anything restored
        // from memory: restoring a loop value into the register of an outer one costs a store and
        // a restore of the outer value around the loop as well as the restore itself, and pays
        // only with enough rounds. Arguments and memory values take what is left. A resident
        // value keeps its register where it can: moving it for a preference of another value
        // costs the move on every entry.
        resident = entries
            .iter()
            .copied()
            .filter(|&value| {
                owner_block(env.cx, value) != Some(block)
                    && allocated
                        .iter()
                        .any(|p| env.ctx.exit_states[p].register.contains_key(&value))
            })
            .collect();
        others = entries
            .iter()
            .copied()
            .filter(|v| !resident.contains(v))
            .collect();
        claims = loop_entry_claims(
            env.cx, &env.ctx, block, &entries, next_uses, &allocated, false,
        );
        wanted = loop_entry_claims(
            env.cx, &env.ctx, block, &entries, next_uses, &allocated, true,
        );
        for &value in &resident {
            homes.insert(
                value,
                incoming_home(&arrivals(env.cx, &env.ctx, block, value)),
            );
        }
    }
    let mut order = EntryOrder::new(loop_entry, entries.clone(), resident.clone(), others);
    if !loop_entry {
        let mut sorted = entries.clone();
        sorted.sort_by_key(|&v| (next_use_distance(next_uses, v), env.ctx.value_order[&v]));
        order = EntryOrder::new(false, sorted, Vec::new(), Vec::new());
    }

    while let Some(argument) = order.next(env, &state, next_uses, block) {
        pending_locations.remove(&argument);
        let mut reserved_units = RegisterUnits::EMPTY;
        for units in pending_locations.values() {
            reserved_units.insert(units);
        }
        let is_argument = owner_block(env.cx, argument) == Some(block);
        if loop_entry && is_argument {
            for (other, units) in wanted.iter() {
                if *other != argument {
                    reserved_units.insert(units);
                }
            }
        }
        if loop_entry && !is_argument {
            let mut claimed_units = RegisterUnits::EMPTY;
            for (other, units) in claims.iter() {
                if *other != argument {
                    claimed_units.insert(units);
                }
            }
            // A resident value that cannot keep its own register does not take another resident
            // value's: that would only move the cost.
            let mut reserved_homes = RegisterUnits::EMPTY;
            for (other, home) in homes.iter() {
                if *other != argument
                    && let Some(home) = home
                {
                    reserved_homes.insert(&home.units());
                }
            }
            place_loop_live_in(
                env,
                block,
                &mut state,
                argument,
                &allocated,
                next_uses,
                &mut budgets,
                reserved_units,
                claimed_units,
                reserved_homes,
            );
            homes.remove(&argument);
            assigned_units = state.assigned_units().union(&env.ctx.unallocatable_units);
            continue;
        }
        let carried = env.ctx.carried.get(&argument).cloned();
        if let Some(carried) = &carried {
            let leader = |v: ValueId| env.ctx.spill_leader.get(&v).copied();
            if model.in_memory.contains(&carried.value)
                && leader(argument).unwrap_or(argument)
                    == leader(carried.value).unwrap_or(carried.value)
            {
                // The slot it shares already holds its bits: losing the register inside the loop
                // needs no store.
                stack_object(env, argument);
                state.in_memory.insert(argument);
                env.ctx.filled_on_entry.insert(argument);
            }
        }
        if carried.is_none()
            && let Type::Class(class) = env.cx.value(argument).ty.clone()
        {
            let number = env.cx.value(argument).number();
            let operand = env.cx.edge(model_edge).operands()[number];
            let incoming = origin(
                &env.ctx,
                env.cx.operand(operand).value.expect("an incoming value"),
            );
            let ahead = next_uses.lookahead(argument);
            let leader = |v: ValueId| env.ctx.spill_leader.get(&v).copied().unwrap_or(v);
            if model.in_memory.contains(&incoming)
                && leader(argument) == leader(incoming)
                && class
                    .class
                    .members()
                    .all(|register| clobbered(&ahead.affinity_clobbers, register))
            {
                // Preserve the existing stack copy when no register can avoid a later clobber,
                // including across phi transfers. Other edges reconcile both the register and
                // stack copy.
                stack_object(env, argument);
                state.in_memory.insert(argument);
                env.ctx.filled_on_entry.insert(argument);
            }
        }
        if carried.is_none()
            && !loop_entry
            && !state.in_memory.contains(&argument)
            && matches!(env.cx.value(argument).ty, Type::Class(_))
            && join_keeps_slot(env.cx, &env.ctx, block, argument)
        {
            // The edges that bring the argument in its slot outweigh those that store it there,
            // and its bits reach that slot downstream anyway: keeping the copy saves the store
            // where it is due.
            stack_object(env, argument);
            state.in_memory.insert(argument);
            env.ctx.filled_on_entry.insert(argument);
        }
        let argument_type = env.cx.value(argument).ty.clone();
        if let Type::Register(fixed) = &argument_type {
            // Entry and exit arguments are pinned by the calling convention.
            let register = fixed.register;
            assert!(available(&assigned_units, register));
            state.register.insert(argument, register);
            assigned_units.insert(&register.units());
            continue;
        }
        let Type::Class(argument_class) = argument_type else {
            panic!("an argument in a register class")
        };
        let banks: Vec<usize> = (0..env.ctx.pressure_banks.len())
            .filter(|&b| env.ctx.pressure_banks[b].domain(Some(&env.cx.value(argument).ty)) != 0)
            .collect();
        if loop_entry
            && experiment(&env.ctx, "entry-unread-to-memory")
            && budgets.fits(&banks, next_uses, argument)
            && !budgets.header_fits(&banks)
            && owner_block(env.cx, argument) == Some(block)
            && !read_in_block(env.cx, &env.ctx, block, argument)
        {
            // The header has no register for it even with every dormant resident out: one of
            // theirs would be taken back as well.
            demote_argument(env, block, argument);
            state.in_memory.insert(argument);
            continue;
        }
        if loop_entry
            && !(budgets.fits(&banks, next_uses, argument)
                && (budgets.header_fits(&banks)
                    || owner_block(env.cx, argument) != Some(block)
                    || read_in_block(env.cx, &env.ctx, block, argument)))
        {
            // A dormant resident's register leaves the loop's pressure as it is: trade it where
            // turning that value out costs less.
            let exchanged = exchange_dormant_live_in(
                env,
                block,
                &mut state,
                next_uses,
                argument,
                argument_class.class,
                &assigned_units,
                &allocated,
            );
            match exchanged {
                None => {
                    demote_argument(env, block, argument);
                    state.in_memory.insert(argument);
                    continue;
                }
                Some(register) => {
                    state.register.insert(argument, register);
                    assigned_units = state.assigned_units().union(&env.ctx.unallocatable_units);
                    continue;
                }
            }
        }
        let mut register = argument_register(
            env,
            block,
            argument,
            &argument_class,
            &assigned_units,
            &allocated,
            &reserved_units,
            // Only ordinary joins have a plain suffix. Loop entry order depends
            // on assignments made in this walk and must stay lazy.
            order.plain.as_slice(),
        );
        let mut avoid = RegisterUnits::EMPTY;
        if loop_entry {
            let carried_units =
                carried_preferences(env.cx, &env.ctx, block, argument, &allocated).0;
            let affinity = next_uses.lookahead(argument).affinity_clobbers;
            avoid = loop_entry_clobbers(&env.ctx, block, &affinity.union(&carried_units));
        }
        if loop_entry && register.is_none_or(|r| clobbered(&avoid, r)) {
            let displaced = displaced_live_in(
                env,
                block,
                &state,
                next_uses,
                argument_class.class,
                &assigned_units,
                &avoid,
                next_use_distance(next_uses, argument),
                &incoming_units(env.cx, &env.ctx, block, argument),
            );
            if let Some(victim) = displaced {
                let freed = turn_out(env, &mut state, victim);
                assigned_units = assigned_units.without(&freed.units());
                register = argument_register(
                    env,
                    block,
                    argument,
                    &argument_class,
                    &assigned_units,
                    &allocated,
                    &reserved_units,
                    &[],
                );
            }
        } else if loop_entry
            && takes_pending_home(
                env.cx,
                &env.ctx,
                block,
                argument,
                register,
                &pending_locations,
                &allocated,
                next_uses,
                &assigned_units,
            )
        {
            let home = register.expect("a register");
            let distance = pending_locations
                .iter()
                .filter(|(_, units)| clobbered(units, home))
                .map(|(&other, _)| next_use_distance(next_uses, other))
                .fold(next_use_distance(next_uses, argument), i64::max);
            let displaced = displaced_live_in(
                env,
                block,
                &state,
                next_uses,
                argument_class.class,
                &assigned_units,
                &avoid.union(&reserved_units),
                distance,
                &incoming_units(env.cx, &env.ctx, block, argument),
            );
            if let Some(victim) = displaced {
                let freed = turn_out(env, &mut state, victim);
                assigned_units = assigned_units.without(&freed.units());
                register = Some(freed);
            }
        }
        if register.is_none()
            && !loop_entry
            && carried.is_none()
            && next_use_distance(next_uses, argument) < LOOP_EXIT_PENALTY
            && stored_on_some_edge(env.cx, &env.ctx, block, argument, &allocated)
        {
            // No edge brings the argument in a register, but it is read before the loop is left:
            // in memory, an edge stores it into its slot and the read reloads it. A free register
            // costs at most the edge's reload. Where every edge has its value in memory already,
            // the read folds or reloads it as cheaply. Failing a free register, Belady at a join
            // as at a loop entry: a value living through that is read later gives up its
            // register.
            register = available_from_class(
                &assigned_units.union(&reserved_units),
                argument_class.class,
                &RegisterUnits::EMPTY,
                None,
            );
            let displaced = if register.is_some() {
                None
            } else {
                displaced_live_in(
                    env,
                    block,
                    &state,
                    next_uses,
                    argument_class.class,
                    &assigned_units,
                    &reserved_units,
                    next_use_distance(next_uses, argument),
                    &incoming_units(env.cx, &env.ctx, block, argument),
                )
            };
            if let Some(victim) = displaced {
                let freed = turn_out(env, &mut state, victim);
                assigned_units = assigned_units.without(&freed.units());
                register = Some(freed);
            }
        }
        // An invariant read only by fixed/tied operands gains nothing from a header register that
        // the loop clobbers: it forces restoration on the fast backedges even when only the slow
        // call needs its bits.
        let demote = match register {
            None => true,
            Some(register) => {
                (loop_entry
                    && carried.is_some()
                    && clobbered(&avoid, register)
                    && !reads_in_place(
                        env.cx,
                        &env.ctx,
                        argument,
                        carried.as_ref().unwrap().loop_id,
                    ))
                    || (incoming_count > 1
                        && carried.is_none()
                        && lost_before_use(
                            env.cx,
                            &env.ctx,
                            block,
                            argument,
                            register,
                            &next_uses.lookahead(argument),
                        ))
                    || (!loop_entry
                        && carried.is_none()
                        && !experiment(&env.ctx, "join-skips-memory")
                        && memory_cheaper(env.cx, &env.ctx, block, argument))
            }
        };
        if demote {
            demote_argument(env, block, argument);
            // Every predecessor stores into the slot on its way here, so the argument arrives in
            // memory.
            state.in_memory.insert(argument);
            continue;
        }
        let register = register.unwrap();
        state.register.insert(argument, register);
        assigned_units.insert(&register.units());
        if loop_entry {
            budgets.consume(&banks);
            if owner_block(env.cx, argument) == Some(block)
                && !read_in_block(env.cx, &env.ctx, block, argument)
            {
                budgets.consume_header(&banks);
            }
        }
    }
    if loop_entry && !env.ctx.loop_call_demand.is_empty() {
        make_call_room(env, block, &mut state, next_uses);
    }
    state
}

type OrderedMapOfUnits = super::ordered::OrderedMap<ValueId, RegisterUnits>;

/// The order arguments and live-ins are placed in: by next use, and at a loop entry re-evaluated
/// as each equally urgent value is placed (`_loop_entry_order`).
struct EntryOrder {
    loop_entry: bool,
    plain: std::vec::IntoIter<ValueId>,
    /// The groups of equal distance still to place, resident values first.
    groups: std::collections::VecDeque<Vec<ValueId>>,
    pending: Vec<ValueId>,
    resident: Vec<ValueId>,
    others: Vec<ValueId>,
    started: bool,
}

impl EntryOrder {
    fn new(
        loop_entry: bool,
        plain: Vec<ValueId>,
        resident: Vec<ValueId>,
        others: Vec<ValueId>,
    ) -> Self {
        Self {
            loop_entry,
            plain: if loop_entry {
                Vec::new().into_iter()
            } else {
                plain.into_iter()
            },
            groups: Default::default(),
            pending: Vec::new(),
            resident,
            others,
            started: false,
        }
    }

    /// Sort by next-use distance (stable) and split into runs of equal distance.
    fn groups_of(mut values: Vec<ValueId>, next_uses: &FlowCursor) -> Vec<Vec<ValueId>> {
        values.sort_by_key(|&v| next_use_distance(next_uses, v));
        let mut groups: Vec<Vec<ValueId>> = Vec::new();
        for value in values {
            let distance = next_use_distance(next_uses, value);
            match groups.last_mut() {
                Some(group) if next_use_distance(next_uses, group[0]) == distance => {
                    group.push(value)
                }
                _ => groups.push(vec![value]),
            }
        }
        groups
    }

    fn next(
        &mut self,
        env: &mut Env,
        state: &AllocState,
        next_uses: &FlowCursor,
        block: BlockId,
    ) -> Option<ValueId> {
        if !self.loop_entry {
            return self.plain.next();
        }
        if !self.started {
            // Resident values are ordered before the others; each list is sorted when its turn
            // comes, but the distances do not change while placing.
            self.started = true;
            self.groups.extend(Self::groups_of(
                std::mem::take(&mut self.resident),
                next_uses,
            ));
            self.groups
                .extend(Self::groups_of(std::mem::take(&mut self.others), next_uses));
        }
        if self.pending.is_empty() {
            self.pending = self.groups.pop_front()?;
        }
        let assigned = state.assigned_units().union(&env.ctx.unallocatable_units);
        // `min` keeps the first of equal priorities.
        let mut best = 0;
        let mut best_key = loop_entry_priority(
            env.cx,
            &env.ctx,
            block,
            next_uses,
            &assigned,
            self.pending[0],
        );
        for index in 1..self.pending.len() {
            let key = loop_entry_priority(
                env.cx,
                &env.ctx,
                block,
                next_uses,
                &assigned,
                self.pending[index],
            );
            if key < best_key {
                best = index;
                best_key = key;
            }
        }
        Some(self.pending.remove(best))
    }
}

/// Whether a loop join's incoming register cannot profitably reach a use.
///
/// An unavoidable local clobber before its first read makes the register useless even for hot
/// later reads. Otherwise keep the cold-use policy: reject a register only when the next reads run
/// less than a quarter as often as the join and it may be clobbered, or arrives mostly in memory.
/// Keeping the stack home stores only where the value changes, rather than restoring it at a join
/// merely to spill it again before a call.
fn lost_before_use(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    value: ValueId,
    register: Register,
    ahead: &super::flow::Summary,
) -> bool {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let Some(&loop_id) = flow.loops.node_to_loop.get(&block) else {
        return false;
    };
    if flow.loops.loops[loop_id.0].depth == 0 || !matches!(cx.value(value).ty, Type::Class(_)) {
        return false;
    }
    // A clobber in this block before the first use destroys the incoming register on every path.
    // Restoring it at the join can only feed a spill, regardless of how often a later block is
    // expected to read the value.
    if clobbered(&ahead.local_before_use, register) {
        return true;
    }
    let mut use_weight = ahead.use_weight;
    if !experiment(ctx, "dispatch-nearest-reader")
        && cx.block(block).outgoing().len() >= DISPATCH_SUCCESSORS
    {
        // The nearest reader is one successor of many, and how often it runs says nothing of the
        // others: the rounds that read the value do (`dispatch_reads`).
        let share = dispatch_reads(cx, ctx, block)
            .get(&value)
            .copied()
            .unwrap_or(0.0);
        use_weight = use_weight.max(share * weight(ctx, block));
    }
    if 4.0 * use_weight >= weight(ctx, block) {
        return false;
    }
    if header_keeps(cx, ctx, block, loop_id, value, register) {
        return false;
    }
    clobbered(&ahead.may_clobber, register) || arrives_in_memory(cx, ctx, block, value)
}

/// Blocks `header_keeps` walks from a join to its loop's header at most.
const HEADER_WALK_BLOCKS: usize = 32;

/// Whether the header of `loop_id`, the innermost loop of join `block`, already holds
/// live-through `value` in `register` and nothing between the join and the back edges to the
/// header takes that register: for a value with a home in memory, in a loop that calls, where some
/// edge into the join has its stack copy; for a rematerializable value, in any loop, where every
/// edge into the join brings it in `register`.
///
/// The header then wants the value in `register` on every round. Turning it out at the join for a
/// rare read does not spare a restore: it moves the restore from the edges that bring the value
/// here in memory to the back edges, which run whenever the join does, or adds one there where
/// every edge brings it in `register`.
///
/// A rematerializable value turned out there is recreated in the header's register by the back
/// edges on every round.
fn header_keeps(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    loop_id: LoopId,
    value: ValueId,
    register: Register,
) -> bool {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let header = flow.loops.header(loop_id);
    let Some(boundary) = ctx.entry_states.get(&header) else {
        return false;
    };
    if boundary.register.get(&value) != Some(&register) {
        return false;
    }
    let recipe = is_rematerializable(cx, value);
    if !recipe && !ctx.calling_loops[loop_id.0] {
        return false;
    }
    if recipe
        && cx.block(block).incoming().iter().any(|&edge| {
            ctx.exit_states
                .get(&cx.edge(edge).source)
                .is_some_and(|incoming| incoming.register.get(&value) != Some(&register))
        })
    {
        // An edge that lost the register would recreate the value on its way back to the header
        // on every round that takes it.
        return false;
    }
    // No stack copy to fall back on: the join rule decides.
    if !recipe
        && !cx.block(block).incoming().iter().any(|&edge| {
            ctx.exit_states
                .get(&cx.edge(edge).source)
                .is_some_and(|incoming| incoming.in_memory.contains(&value))
        })
    {
        return false;
    }
    let members = &ctx.loop_members[&loop_id];
    let mut seen = crate::hash::HashSet::from_iter([block]);
    let mut work = vec![block];
    while let Some(current) = work.pop() {
        for &operation in cx.block(current).operations() {
            if clobbered(&operation_clobbers(cx, operation), register) {
                return false;
            }
        }
        for successor in cx.successors(current) {
            // Paths that leave the loop take the value along as it is.
            if successor == header || seen.contains(&successor) || !members.contains(&successor) {
                continue;
            }
            if seen.len() == HEADER_WALK_BLOCKS {
                return false;
            }
            seen.insert(successor);
            work.push(successor);
        }
    }
    true
}

fn arrives_in_memory(cx: &Context, ctx: &RegAllocContext, block: BlockId, value: ValueId) -> bool {
    if owner_block(cx, value) != Some(block) {
        return false;
    }
    let (mut in_memory, mut in_register) = (0.0, 0.0);
    for &edge in cx.block(block).incoming() {
        let Some(exit_state) = ctx.exit_states.get(&cx.edge(edge).source) else {
            continue;
        };
        let incoming = value_of_operand(cx, cx.edge(edge).operands()[cx.value(value).number()]);
        let w = weight(ctx, cx.edge(edge).source);
        if exit_state.register.contains_key(&incoming) {
            in_register += w;
        } else if exit_state.in_memory.contains(&incoming) {
            in_memory += w;
        }
    }
    in_memory > in_register
}

/// Prefer survival across hazards in the loop, not after its exits.
fn loop_entry_clobbers(
    ctx: &RegAllocContext,
    block: BlockId,
    clobbers: &RegisterUnits,
) -> RegisterUnits {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let loop_id = flow.loops.node_to_loop[&block];
    intersection(clobbers, &ctx.loop_clobbers[loop_id.0])
}

fn loop_entry_priority(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    next_uses: &FlowCursor,
    assigned: &RegisterUnits,
    value: ValueId,
) -> (i64, bool, usize) {
    let _ = cx;
    let ahead = next_uses.lookahead(value);
    let avoid = loop_entry_clobbers(ctx, block, &ahead.may_clobber);
    let preferred = ahead
        .hints
        .iter()
        .any(|hint| available(assigned, hint.register) && !clobbered(&avoid, hint.register));
    // Among equally urgent values, satisfy available use preferences before letting an unpreferred
    // choice consume one of those registers.
    (
        next_use_distance(next_uses, value),
        !preferred,
        ctx.value_order[&value],
    )
}

/// Whether loop entry `block` gives `argument`, for want of another, a register another loop
/// value still to be placed arrives in, while the loop calls, and more of the values that live
/// across its clobbers remain than free registers survive them, but no more than survive them at
/// all.
///
/// That value then has to move as well, and whatever it takes in turn, a chain of copies on every
/// entry into the loop. With registers short, some value goes out of its register for the loop
/// anyway; taking it out now leaves the arriving one where it is. A register `argument` arrives
/// in itself or wants for a use of its own is no such case.
#[allow(clippy::too_many_arguments)]
fn takes_pending_home(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    register: Option<Register>,
    pending_locations: &OrderedMapOfUnits,
    allocated: &[BlockId],
    next_uses: &FlowCursor,
    assigned_units: &RegisterUnits,
) -> bool {
    let Some(register) = register else {
        return false;
    };
    if clobbered(&incoming_units(cx, ctx, block, argument), register) {
        return false;
    }
    let Type::Class(argument_class) = &cx.value(argument).ty else {
        panic!("an argument in a register class")
    };
    let argument_class = argument_class.class;
    let carried = carried_preferences(cx, ctx, block, argument, allocated).1;
    if next_uses
        .lookahead(argument)
        .hints
        .iter()
        .chain(carried.iter())
        .any(|hint| hint.register == register)
    {
        return false;
    }
    let pending: Vec<ValueId> = pending_locations
        .keys()
        .filter(|&other| {
            other != argument
                && matches!(&cx.value(other).ty, Type::Class(class)
                    if class.class.members().any(|member| argument_class.contains(member)))
                // Only values living across a clobber of the loop compete for the registers
                // that survive it.
                && !loop_entry_clobbers(ctx, block, &next_uses.lookahead(other).affinity_clobbers)
                    .is_empty()
        })
        .collect();
    if !pending
        .iter()
        .any(|other| clobbered(pending_locations.get(other).expect("a location"), register))
    {
        return false;
    }
    let flow = ctx.flow.as_ref().expect("lookahead");
    let loop_id = flow.loops.node_to_loop[&block];
    // Without a call, the values the loop has no room for can go to memory instead; nothing says
    // a resident has to.
    if !ctx.calling_loops[loop_id.0] {
        return false;
    }
    let clobbers = &ctx.loop_clobbers[loop_id.0];
    let surviving = argument_class
        .members()
        .filter(|&candidate| {
            available(assigned_units, candidate) && !clobbered(clobbers, candidate)
        })
        .count();
    // Where more values cross the loop's clobbers than registers survive them at all, the
    // next-use order decides which go to memory, and an early displacement only hands one of
    // them a register another wanted.
    let unusable = clobbers.union(&ctx.unallocatable_units);
    let room = argument_class
        .members()
        .filter(|&candidate| !clobbered(&unusable, candidate))
        .count();
    surviving < pending.len() + 1 && pending.len() < room
}

/// Soft reservations for incoming locations of pending loop-used values.
fn loop_entry_locations(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &[ValueId],
    next_uses: &FlowCursor,
) -> OrderedMapOfUnits {
    let mut locations = OrderedMapOfUnits::new();
    for &value in entries {
        // Dormant values may use spare registers, but should not redirect the loop's working
        // values just to preserve an incoming callee-save value.
        if next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY {
            continue;
        }
        locations.insert(value, incoming_units(cx, ctx, block, value));
    }
    locations
}

#[derive(Default)]
struct LoopEntryBudget {
    remaining: Vec<i64>,
    /// The registers the header block leaves for the arguments it does not read, at the point
    /// where its temporaries and the entering values it reads need the most. None under
    /// entry-admits-unread and for a header that clobbers registers.
    header: Vec<Option<i64>>,
}

impl LoopEntryBudget {
    fn fits(&self, banks: &[usize], next_uses: &FlowCursor, value: ValueId) -> bool {
        next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
            || banks.iter().all(|&b| self.remaining[b] > 0)
    }

    fn header_fits(&self, banks: &[usize]) -> bool {
        banks
            .iter()
            .all(|&b| self.header.get(b).copied().flatten().unwrap_or(1) > 0)
    }

    fn consume(&mut self, banks: &[usize]) {
        for &b in banks {
            self.remaining[b] -= 1;
        }
    }

    fn consume_header(&mut self, banks: &[usize]) {
        for &b in banks {
            if let Some(Some(left)) = self.header.get_mut(b) {
                *left -= 1;
            }
        }
    }
}

/// The value that `value` holds the bits of where it is a header argument standing in for one
/// through a loop, itself otherwise. The operations of the loop name that value until its blocks
/// are allocated.
fn entering(ctx: &RegAllocContext, mut value: ValueId) -> ValueId {
    while let Some(carried) = ctx.carried.get(&value) {
        value = carried.value;
    }
    value
}

/// Whether an operation of `block` reads `value`, or the value it stands in for (`entering`).
fn read_in_block(cx: &Context, ctx: &RegAllocContext, block: BlockId, mut value: ValueId) -> bool {
    loop {
        let read = cx.value(value).uses().iter().any(|&use_| {
            matches!(cx.operand(use_).owner, OperandOwner::Operation(operation)
                if cx.operation(operation).block == Some(block))
        });
        if read {
            return true;
        }
        let Some(carried) = ctx.carried.get(&value) else {
            return false;
        };
        value = carried.value;
    }
}

/// Reserve loop demand before admitting values only needed after the loop.
fn loop_entry_budgets(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &[ValueId],
) -> LoopEntryBudget {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let loop_id = flow.loops.node_to_loop[&block];
    let peak = ctx.loop_pressure.get(&loop_id);
    let mut budgets = LoopEntryBudget::default();
    for (index, bank) in ctx.pressure_banks.iter().enumerate() {
        let incoming = entries
            .iter()
            .filter(|&&value| {
                bank.domain(Some(&cx.value(value).ty)) != 0
                    && (owner_block(cx, value) == Some(block)
                        || !ctx.loop_members[&loop_id].contains(&value_block(cx, value)))
            })
            .count() as i64;
        let internal = (peak.map_or(0, |p| p[index]) - incoming).max(0);
        budgets
            .remaining
            .push((bank.registers.len() as i64 - internal).max(0));
        let demand = if experiment(ctx, "entry-admits-unread") {
            None
        } else {
            header_demand(cx, ctx, block, index)
        };
        budgets
            .header
            .push(demand.map(|demand| bank.registers.len() as i64 - demand));
    }
    budgets
}

/// The most registers of bank `bank` that `block` needs at once for the values it defines and the
/// arguments it reads, or None if the block clobbers registers.
///
/// An argument counts from the block's start to its last read there, or to the end if it lives
/// on. A value the block defines counts while it is live. Neither counts with a recipe: such a
/// value yields its register at no cost and is recreated where it is read, as the constants
/// hoisted in front of an inner loop are. Values that live through the block do not count either,
/// read there or not: one that yields is restored for its read, or read in its slot, which costs
/// less than keeping an argument out that changes on every round. Across a call the question is
/// which registers survive, not how many are left, and other rules answer it.
fn header_demand(cx: &Context, ctx: &RegAllocContext, block: BlockId, bank: usize) -> Option<i64> {
    let bank = &ctx.pressure_banks[bank];
    // An argument standing in for a value and that value are one.
    let counted: HashSet<ValueId> = block_arguments(cx, ctx, block)
        .into_iter()
        .filter(|&argument| {
            bank.domain(Some(&cx.value(argument).ty)) != 0
                && read_in_block(cx, ctx, block, argument)
                && !is_rematerializable(cx, origin(ctx, entering(ctx, argument)))
        })
        .map(|argument| entering(ctx, argument))
        .collect();
    let is_temporary = |value: ValueId| {
        owner_of(cx, value).is_some_and(|owner| cx.operation(owner).block == Some(block))
            && bank.domain(Some(&cx.value(value).ty)) != 0
            && !is_rematerializable(cx, value)
    };
    let mut live: HashSet<ValueId> = HashSet::default();
    let add = |live: &mut HashSet<ValueId>, value: ValueId| {
        let entering = entering(ctx, value);
        if counted.contains(&entering) {
            live.insert(entering);
        } else if is_temporary(value) {
            live.insert(value);
        }
    };
    for value in ctx.liveness[&block].live_out.iter() {
        add(&mut live, value);
    }
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            if let Some(value) = cx.operand(operand).value {
                add(&mut live, value);
            }
        }
    }
    let mut peak = live.len();
    for &operation in cx.block(block).operations().iter().rev() {
        if cx.has_trait(operation, &Trait::Clobbers) {
            return None;
        }
        peak = peak.max(live.len());
        for result in cx.operation(operation).results() {
            live.remove(result);
        }
        for &operand in cx.operation(operation).operands() {
            if let Some(value) = cx.operand(operand).value {
                add(&mut live, value);
            }
        }
    }
    Some(peak.max(live.len()) as i64)
}

/// The registers each loop-used value wants on most rounds: those of its fixed-register uses, and
/// for an argument those its back edges carry the next value in. A resident live-in leaves such a
/// register to that value: a copy there would recur every round, where its own costs once at
/// entry.
///
/// A register the loop clobbers serves a value's use in it on the first round only, so it is no
/// claim against a resident value: that value is placed there again on every round whatever
/// register it enters in. It still counts with `clobbered_too`, for an argument choosing among
/// registers it has no preference of its own for: one that is wanted afresh every round is best
/// left free, or the value wanting it copies there every round.
fn loop_entry_claims(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    entries: &[ValueId],
    next_uses: &FlowCursor,
    allocated: &[BlockId],
    clobbered_too: bool,
) -> OrderedMapOfUnits {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let mut claims = OrderedMapOfUnits::new();
    let threshold = 0.5 * weight(ctx, block);
    let clobbers = if clobbered_too {
        RegisterUnits::EMPTY
    } else {
        ctx.loop_clobbers[flow.loops.node_to_loop[&block].0]
    };
    for &value in entries {
        if next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY {
            continue;
        }
        let mut hints: Vec<Hint> = next_uses.lookahead(value).hints.clone();
        if clobbered_too {
            // Only what the next value's definition wants: a use of the entering value itself in a
            // clobbered register is served from wherever the value survives the clobber, every
            // round alike.
            hints.clear();
        }
        if owner_block(cx, value) == Some(block) {
            hints.extend(carried_preferences(cx, ctx, block, value, allocated).1);
        }
        let mut units = RegisterUnits::EMPTY;
        for hint in &hints {
            if hint.weight >= threshold && !clobbered(&clobbers, hint.register) {
                units.insert(&hint.register.units());
            }
        }
        if !units.is_empty() {
            claims.insert(value, units);
        }
    }
    claims
}

fn incoming_units(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    value: ValueId,
) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    arrival_registers(cx, ctx, block, value, |_, register| {
        units.insert(&register.units())
    });
    units
}

/// Highest summed frequency, retaining the first register in edge order on ties.
fn incoming_home(weights: &super::ordered::OrderedMap<Register, f64>) -> Option<Register> {
    let mut home: Option<(Register, f64)> = None;
    for (&register, &w) in weights.iter() {
        if home.is_none_or(|(_, best)| w > best) {
            home = Some((register, w));
        }
    }
    home.map(|(r, _)| r)
}

/// Successors from which a block counts as a dispatch.
const DISPATCH_SUCCESSORS: usize = 8;

/// For each value, the share of `block`'s outgoing edges, by frequency, from which a path reads
/// it before coming back to `block`. A successor counts by how often its round reads the value,
/// the frequencies of the reading blocks relative to the successor's and at most one: a read on a
/// path that hardly ever runs, such as the comparison of a promoted indirect call in a
/// deallocation, weighs what that path does. `dispatch-counts-any-read` counts the successor
/// whole for any read.
fn dispatch_reads(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
) -> std::rc::Rc<HashMap<ValueId, f64>> {
    if let Some(known) = ctx.dispatch_reads.borrow().get(&block) {
        return known.clone();
    }
    let outs = cx.block(block).outgoing();
    let mut total = 0.0;
    for &edge in outs {
        total += edge_weight(cx, ctx, edge);
    }
    let by_frequency = !experiment(ctx, "dispatch-counts-any-read");
    let mut shares: HashMap<ValueId, f64> = HashMap::default();
    for &edge in outs {
        let mut read: HashMap<ValueId, f64> = HashMap::default();
        let entry = weight(ctx, cx.edge(edge).dest);
        let mut seen: crate::hash::HashSet<BlockId> = [block].into_iter().collect();
        let mut pending = vec![cx.edge(edge).dest];
        while let Some(current) = pending.pop() {
            if !seen.insert(current) {
                continue;
            }
            let mut values: crate::hash::HashSet<ValueId> = Default::default();
            for &operation in cx.block(current).operations() {
                for &operand in cx.operation(operation).operands() {
                    if let Some(value) = cx.operand(operand).value {
                        values.insert(origin(ctx, value));
                    }
                }
            }
            for &out in cx.block(current).outgoing() {
                for &operand in cx.edge(out).operands() {
                    if let Some(value) = cx.operand(operand).value {
                        values.insert(origin(ctx, value));
                    }
                }
                pending.push(cx.edge(out).dest);
            }
            let reads = if by_frequency && entry > 0.0 {
                (weight(ctx, current) / entry).min(1.0)
            } else {
                1.0
            };
            for value in values {
                let known = read.entry(value).or_insert(0.0);
                *known = (*known + reads).min(1.0);
            }
        }
        let share = if total != 0.0 {
            edge_weight(cx, ctx, edge) / total
        } else {
            0.0
        };
        for (value, reads) in read {
            *shares.entry(value).or_insert(0.0) += share * reads;
        }
    }
    let shares = std::rc::Rc::new(shares);
    ctx.dispatch_reads
        .borrow_mut()
        .insert(block, shares.clone());
    shares
}

/// Whether loop entry `block`, a dispatch to many successors, does better without `value` in a
/// register: it costs nothing to leave there, having a stack copy or a recipe, `block` does not
/// read it, and fewer than a quarter of the successors do before the dispatch runs again.
///
/// The nearest next use is that of the handler that reads the value soonest, however few of
/// them do. Restoring such a value in front of the dispatch costs every round what only those
/// handlers need.
fn rarely_read_after_dispatch(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    state: &AllocState,
    value: ValueId,
) -> bool {
    if cx.block(block).outgoing().len() < DISPATCH_SUCCESSORS {
        return false;
    }
    if !state.in_memory.contains(&value) && !is_rematerializable(cx, value) {
        return false;
    }
    if cx.block(block).operations().iter().any(|&operation| {
        cx.operation(operation)
            .operands()
            .iter()
            .any(|&operand| cx.operand(operand).value.map(|v| origin(ctx, v)) == Some(value))
    }) {
        return false;
    }
    if !experiment(ctx, "dispatch-keeps-recipes") && is_rematerializable(cx, value) {
        // Made again where it is read, it costs one instruction there, in the rounds that read
        // it; held here, it costs the register every round and its recipe again behind every
        // handler that lost it.
        return true;
    }
    4.0 * dispatch_reads(cx, ctx, block)
        .get(&value)
        .copied()
        .unwrap_or(0.0)
        < 1.0
}

/// Keep recipes out of a profiled loop header that rarely reaches a read (the experiment
/// `defer-guarded-recipes`, Python `_defer_guarded_recipe`).
///
/// A register at the header obliges every incoming edge to supply it. If the other arm skips all
/// the reads, restoring at those reads can cost less than recreating it on a hot backedge that
/// lost the register. Require an exclusive cold successor that dominates every read so a short
/// next-use distance on one arm does not stand for both.
fn defer_guarded_recipe(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    value: ValueId,
    next_uses: &FlowCursor,
) -> bool {
    let outgoing = cx.block(block).outgoing();
    if outgoing.len() != 2
        || !crate::mir::has_profiled_probabilities(cx, block)
        || !is_rematerializable(cx, value)
    {
        return false;
    }
    let block_weight = weight(ctx, block);
    if 4.0 * next_uses.lookahead(value).use_weight >= block_weight {
        return false;
    }
    let (left, right) = (outgoing[0], outgoing[1]);
    let left_weight = edge_weight(cx, ctx, left);
    let right_weight = edge_weight(cx, ctx, right);
    let cold = if left_weight <= right_weight {
        cx.edge(left).dest
    } else {
        cx.edge(right).dest
    };
    if cx.block(cold).incoming().len() != 1 || 8.0 * left_weight.min(right_weight) > block_weight {
        return false;
    }
    let dominators = ctx.dominators.as_ref().expect("dominators");
    cx.value(value).uses().iter().all(|&use_| {
        let reader = match cx.operand(use_).owner {
            OperandOwner::Edge(edge) => cx.edge(edge).source,
            OperandOwner::Operation(operation) => {
                cx.operation(operation).block.expect("a placed reader")
            }
        };
        dominators.dominates(cold, reader)
    })
}

/// Place one live-through value in the shared loop-entry priority order.
///
/// A value keeps the register it arrives in when that one is free, survives the loop's clobbers and
/// no other loop value claims it; otherwise it chooses like an argument among the unclaimed
/// registers, leaving those other resident values arrive in (`reserved_homes`) alone: with none
/// left, a resident value goes to memory. In a loop of this block and jump-only blocks,
/// a value read in the loop can displace one needed only after it (`displaced_live_in`).
#[allow(clippy::too_many_arguments)]
fn place_loop_live_in(
    env: &mut Env,
    block: BlockId,
    state: &mut AllocState,
    value: ValueId,
    allocated: &[BlockId],
    next_uses: &FlowCursor,
    budgets: &mut LoopEntryBudget,
    reserved_units: RegisterUnits,
    claimed_units: RegisterUnits,
    reserved_homes: RegisterUnits,
) {
    if !env
        .ctx
        .experiments
        .iter()
        .any(|e| e == "dispatch-keeps-rare-reads")
        && rarely_read_after_dispatch(env.cx, &env.ctx, block, state, value)
    {
        return;
    }
    if experiment(&env.ctx, "defer-guarded-recipes")
        && defer_guarded_recipe(env.cx, &env.ctx, block, value, next_uses)
    {
        return;
    }
    // Spare registers can carry an existing value through a loop, but filling them for a value only
    // needed afterwards creates entry/backedge work.
    if next_use_distance(next_uses, value) >= LOOP_EXIT_PENALTY
        && !allocated
            .iter()
            .any(|p| env.ctx.exit_states[p].register.contains_key(&value))
    {
        return;
    }
    let flow = env.ctx.flow.clone().expect("lookahead");
    let loop_id = flow.loops.node_to_loop[&block];
    let assigned = state.assigned_units().union(&env.ctx.unallocatable_units);
    if is_rematerializable(env.cx, value)
        && loop_reads(&env.ctx, loop_id, value)
        && !env.ctx.loop_members[&loop_id].contains(&value_block(env.cx, value))
        && !env
            .ctx
            .loop_rematerialization
            .get(&value)
            .is_some_and(|m| m.contains_key(&loop_id))
    {
        // Fixed, tied, and phi uses need a copy anyway. Recreating a cheap constant there costs no
        // more, without reserving a loop register.
        return;
    }
    // A dormant value that arrives in a register keeps one if any is free, no matter the loop's
    // peak demand: that peak may be on a cold path, and turning the value out here stores it on
    // every entry and restores it on every exit. Where pressure does arise, instruction-level
    // eviction prefers dormant values and places their store where it is cheapest.
    let banks: Vec<usize> = (0..env.ctx.pressure_banks.len())
        .filter(|&b| env.ctx.pressure_banks[b].domain(Some(&env.cx.value(value).ty)) != 0)
        .collect();
    let register_class = match &env.cx.value(value).ty {
        Type::Class(class) => Some(class.class),
        _ => hooks::copy_register_class(env.cx, value),
    };
    let candidates: Vec<Register> = match register_class {
        None => {
            let Type::Register(fixed) = &env.cx.value(value).ty else {
                panic!("a fixed-register value")
            };
            if available(&assigned, fixed.register) {
                vec![fixed.register]
            } else {
                Vec::new()
            }
        }
        Some(class) => class
            .members()
            .filter(|&r| available(&assigned, r))
            .collect(),
    };
    let ahead = next_uses.lookahead(value);
    let mut votes: super::ordered::OrderedMap<Register, f64> = super::ordered::OrderedMap::new();
    for hint in &ahead.hints {
        votes.insert(hint.register, hint.weight);
    }
    let incoming = arrivals(env.cx, &env.ctx, block, value);
    let avoid = loop_entry_clobbers(&env.ctx, block, &ahead.may_clobber);
    let home = incoming_home(&incoming);
    let mut register: Option<Register>;
    if let Some(home) = home
        && candidates.contains(&home)
        && !clobbered(&avoid, home)
        && !clobbered(&claimed_units, home)
    {
        register = Some(home);
    } else {
        let blocked = claimed_units.union(&reserved_homes);
        let mut unclaimed: Vec<Register> = candidates
            .iter()
            .copied()
            .filter(|&r| !clobbered(&blocked, r))
            .collect();
        if unclaimed.is_empty() && reserved_homes.is_empty() {
            unclaimed = candidates.clone();
        }
        register = if unclaimed.is_empty() {
            None
        } else {
            loop_entry_register(&unclaimed, &avoid, &votes, &incoming, &reserved_units)
        };
        if let Some(chosen) = register
            && clobbered(&avoid, chosen)
            && !experiment(&env.ctx, "entry-takes-clobbered")
            && (state.in_memory.contains(&value)
                || (Some(chosen) != home && is_rematerializable(env.cx, value)))
        {
            // On rounds that run the clobber, the loop clobbers the register before the next
            // read. Each such round restores or rebuilds the value there and on the way back
            // to the header. Read a filled slot instead. Rebuild a recipe at its reads unless
            // it already arrives in this register.
            register = None;
        }
    }
    // A simple inner loop can restore a hot invariant once at entry by turning out a value needed
    // only after it. Keep complex control flow's conservative residency policy, where local next
    // use cannot price all paths and an admitted value may immediately lose its new register.
    if register.is_none()
        && let Some(class) = register_class
        && next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        && flow.loops.loops[loop_id.0]
            .members
            .iter()
            .all(|member| match member {
                Member::Node(m) => {
                    *m == block
                        || (env.cx.block(*m).operations().len() == 1 && {
                            let terminator = env.cx.block(*m).terminator().expect("a terminator");
                            crate::x86::extension_analysis::opcode_of(env.cx, terminator)
                                .is_some_and(|o| o.info().control_flow == ControlFlow::Jump)
                        })
                }
                Member::Loop(_) => false,
            })
    {
        let wide = avoid.union(&reserved_units).union(&claimed_units);
        let displaced = displaced_live_in(
            env,
            block,
            state,
            next_uses,
            class,
            &assigned,
            &wide,
            next_use_distance(next_uses, value),
            &RegisterUnits::EMPTY,
        );
        if let Some((victim, freed)) = displaced
            && next_use_distance(next_uses, victim) >= LOOP_EXIT_PENALTY
        {
            register = Some(turn_out(env, state, (victim, freed)));
        }
    }
    let Some(register) = register else {
        if !state.in_memory.contains(&value) {
            yield_register(env, state, value);
        }
        return;
    };
    state.register.insert(value, register);
    budgets.consume(&banks);
}

/// Prefer survival, body uses, and entry locations before avoiding shuffles.
fn loop_entry_register(
    candidates: &[Register],
    avoid_units: &RegisterUnits,
    uses: &super::ordered::OrderedMap<Register, f64>,
    incoming: &super::ordered::OrderedMap<Register, f64>,
    reserved_units: &RegisterUnits,
) -> Option<Register> {
    if candidates.is_empty() {
        return None;
    }
    let surviving: Vec<Register> = candidates
        .iter()
        .copied()
        .filter(|&r| !clobbered(avoid_units, r))
        .collect();
    let mut candidates: Vec<Register> = if surviving.is_empty() {
        candidates.to_vec()
    } else {
        surviving
    };
    let preferred: Vec<Register> = candidates
        .iter()
        .copied()
        .filter(|r| uses.get(r).copied().unwrap_or(0.0) > 0.0)
        .collect();
    if !preferred.is_empty() {
        let best_weight = preferred.iter().map(|r| uses[r]).fold(f64::MIN, f64::max);
        candidates = preferred
            .into_iter()
            .filter(|r| uses[r] == best_weight)
            .collect();
    } else {
        // Without a preference of its own, the value leaves the registers other loop values want
        // every round, even the one it arrives in: that copy runs once at the entry, theirs would
        // run every round.
        let unwanted: Vec<Register> = candidates
            .iter()
            .copied()
            .filter(|&r| !clobbered(reserved_units, r))
            .collect();
        if !unwanted.is_empty() {
            candidates = unwanted;
        }
    }
    // `max` keeps the first of equal keys.
    let key = |r: Register| {
        (
            incoming.get(&r).copied().unwrap_or(0.0),
            !clobbered(reserved_units, r),
        )
    };
    let mut best = candidates[0];
    for &register in &candidates[1..] {
        let (a, b) = (key(register), key(best));
        if a.0 > b.0 || (a.0 == b.0 && a.1 && !b.1) {
            best = register;
        }
    }
    Some(best)
}

/// A live-in worth turning out for something needed `distance` from here.
///
/// Belady at the boundary: the value used furthest away yields, and only when it is used further
/// away than the one asking for its register. Among values not needed before the loop is left, one
/// in a register the asker arrives in (`preferred_units`) yields first: that saves the asker a copy
/// at the entry, and any such victim costs the same store and reload. Registers are walked in class
/// order so which value is picked does not depend on the iteration order of a set of values.
#[allow(clippy::too_many_arguments)]
fn displaced_live_in(
    env: &Env,
    block: BlockId,
    state: &AllocState,
    next_uses: &FlowCursor,
    register_class: RegisterClass,
    assigned_units: &RegisterUnits,
    avoid_units: &RegisterUnits,
    distance: i64,
    preferred_units: &RegisterUnits,
) -> Option<(ValueId, Register)> {
    let occupants: HashMap<Register, ValueId> =
        state.register.iter().map(|(v, r)| (*r, *v)).collect();
    let mut victim: Option<(ValueId, Register)> = None;
    let mut best: Option<(bool, i64, usize)> = None;
    for register in register_class.members() {
        if clobbered(avoid_units, register) {
            continue;
        }
        let Some(&value) = occupants.get(&register) else {
            continue;
        };
        if value_block(env.cx, value) == block {
            continue;
        }
        if !available(&assigned_units.without(&register.units()), register) {
            // An aliasing register still holds something else.
            continue;
        }
        let value_distance = next_use_distance(next_uses, value);
        let key = (
            value_distance >= LOOP_EXIT_PENALTY && clobbered(preferred_units, register),
            value_distance,
            env.ctx.value_order[&value],
        );
        if value_distance <= distance {
            continue;
        }
        if best.is_none_or(|b| key > b) {
            best = Some(key);
            victim = Some((value, register));
        }
    }
    victim
}

/// How often `value`, passed to `argument` on an edge of `weight`, has to be stored into the
/// argument's slot were the argument kept in memory.
///
/// Passing the argument itself stores nothing, nor does a value arriving in the slot it shares. A
/// join of the loop not allocated yet stores only on those of its own edges that bring something
/// new: a loop updating a value on a rare path passes it through unchanged on the others.
fn memory_writes(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    value: ValueId,
    weight_of_edge: f64,
    depth: usize,
) -> f64 {
    if value == argument {
        return 0.0;
    }
    if let Some(carried) = ctx.carried.get(&argument)
        && value == carried.value
    {
        return 0.0;
    }
    if let Some(owner) = owner_block(cx, value)
        && owner != block
        && !ctx.allocated_blocks.contains(&owner)
        && depth > 0
    {
        let mut writes = 0.0;
        for &edge in cx.block(owner).incoming() {
            let incoming = value_of_operand(cx, cx.edge(edge).operands()[cx.value(value).number()]);
            writes += memory_writes(
                cx,
                ctx,
                block,
                argument,
                incoming,
                edge_weight(cx, ctx, edge),
                depth - 1,
            );
        }
        return weight_of_edge.min(writes);
    }
    weight_of_edge
}

/// Stores into a loop header argument's slot and reloads at its next uses, in the weighted units of
/// `spill_restore_cost`, were it kept in memory.
fn argument_memory_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    next_uses: &FlowCursor,
    allocated: &[BlockId],
) -> f64 {
    let mut writes = 0.0;
    for &edge in cx.block(block).incoming() {
        let operand_value =
            value_of_operand(cx, cx.edge(edge).operands()[cx.value(argument).number()]);
        if is_arbitrary(cx, operand_value) {
            continue;
        }
        if allocated.contains(&cx.edge(edge).source) {
            let exit_state = &ctx.exit_states[&cx.edge(edge).source];
            let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
            if exit_state.in_memory.contains(&operand_value)
                && !exit_state.register.contains_key(&operand_value)
                && leader(operand_value) == leader(argument)
            {
                continue;
            }
        }
        writes += memory_writes(
            cx,
            ctx,
            block,
            argument,
            operand_value,
            edge_weight(cx, ctx, edge),
            4,
        );
    }
    2.0 * (writes + next_uses.lookahead(argument).use_weight)
}

/// What turning a dormant live-in out of its register at a loop entry costs: its store, unless it
/// has a stack copy, and its restores after the loop, or recreation for a constant -- the measure
/// of `spill_restore_cost`. For a callee-saved entry value that is one store at the entry and one
/// restore at the return: a push and a pop.
fn dormant_eviction_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    state: &AllocState,
    next_uses: &FlowCursor,
    value: ValueId,
) -> f64 {
    let ahead = next_uses.lookahead(value);
    if is_rematerializable(cx, value) {
        return ahead.use_weight;
    }
    let store = if state.in_memory.contains(&value) {
        0.0
    } else {
        weight(ctx, value_block(cx, value)).min(weight(ctx, block))
    };
    2.0 * (store + ahead.use_weight)
}

/// Give a loop header argument the register of a dormant live-in where that costs less than keeping
/// the argument in memory.
///
/// The loop entry budget leaves no room for another value only needed after the loop, but a live-in
/// not read before the loop is left holds such a register already: exchanging the two does not add
/// to the loop's pressure. The cheapest such live-in yields when the argument in memory would cost
/// more -- a store on every round that brings it a new value against one store and one restore
/// outside the loop for the caller's callee-saved values. Returns the register taken, or None.
#[allow(clippy::too_many_arguments)]
fn exchange_dormant_live_in(
    env: &mut Env,
    block: BlockId,
    state: &mut AllocState,
    next_uses: &FlowCursor,
    argument: ValueId,
    register_class: RegisterClass,
    assigned_units: &RegisterUnits,
    allocated: &[BlockId],
) -> Option<Register> {
    let cost = argument_memory_cost(env.cx, &env.ctx, block, argument, next_uses, allocated);
    // Living through all of the loop, the argument would lose any register the loop overwrites.
    let flow = env.ctx.flow.clone().expect("lookahead");
    let avoid_units = env.ctx.loop_clobbers[flow.loops.node_to_loop[&block].0];
    let occupants: HashMap<Register, ValueId> =
        state.register.iter().map(|(v, r)| (*r, *v)).collect();
    let mut best: Option<(f64, usize)> = None;
    let mut victim: Option<(ValueId, Register)> = None;
    for register in register_class.members() {
        if clobbered(&avoid_units, register) {
            continue;
        }
        let Some(&value) = occupants.get(&register) else {
            continue;
        };
        if owner_block(env.cx, value) == Some(block)
            || value_block(env.cx, value) == block
            || next_use_distance(next_uses, value) < LOOP_EXIT_PENALTY
        {
            continue;
        }
        if !available(&assigned_units.without(&register.units()), register) {
            // An aliasing register still holds something else.
            continue;
        }
        let key = (
            dormant_eviction_cost(env.cx, &env.ctx, block, state, next_uses, value),
            env.ctx.value_order[&value],
        );
        if key.0 < cost && best.is_none_or(|b| key.0 < b.0 || (key.0 == b.0 && key.1 < b.1)) {
            best = Some(key);
            victim = Some((value, register));
        }
    }
    Some(turn_out(env, state, victim?))
}

/// Free a register held by an unread live-in if storing and reloading
/// the values crossing the loop's calls would cost more. Ties stay.
/// With `call_room_recipes`, a recipe the loop reads can go as well.
fn make_call_room(env: &mut Env, block: BlockId, state: &mut AllocState, next_uses: &FlowCursor) {
    let id = env.ctx.flow.as_ref().unwrap().loops.node_to_loop[&block];
    if env.ctx.loop_call_demand[id.0].is_empty() {
        return;
    }
    let header_weight = weight(&env.ctx, block);
    let avoid = env.ctx.loop_clobbers[id.0].union(&env.ctx.unallocatable_units);
    for i in 0..env.ctx.loop_call_demand[id.0].len() {
        let ctx = &env.ctx;
        let demand = &ctx.loop_call_demand[id.0][i];
        if demand.runs.is_empty() && !demand.calls.iter().any(|&(_, n)| n != 0) {
            continue;
        }
        // A bank register of which the calls leave a part, such as the low half that AArch64
        // keeps of V8 to V15, holds a value that fits in that part across them: its occupant is
        // the value whose own register overlaps it and survives whole.
        let mut surviving: Vec<_> = ctx.pressure_banks[demand.bank]
            .registers
            .iter()
            .filter(|r| !r.units().without(&avoid).is_empty())
            .map(|&r| (r, r.units(), None))
            .collect();
        for (&value, &assigned) in state.register.iter() {
            if clobbered(&avoid, assigned) {
                continue;
            }
            let units = assigned.units();
            for (_, of_bank, occupant) in &mut surviving {
                if units.intersects(of_bank) {
                    *occupant = Some(value);
                }
            }
        }
        let mut supply = 0;
        let mut unread = Vec::new();
        for (register, _, occupant) in surviving {
            let Some(value) = occupant else {
                supply += 1;
                continue;
            };
            let recipe = is_rematerializable(env.cx, value);
            let cost = if owner_block(env.cx, value) == Some(block)
                || ctx.loop_members[&id].contains(&value_block(env.cx, value))
            {
                None
            } else if !loop_reads(ctx, id, value) {
                (next_uses.lookahead(value).use_weight <= header_weight)
                    .then(|| dormant_eviction_cost(env.cx, ctx, block, state, next_uses, value))
            } else {
                (ctx.call_room_recipes && recipe).then(|| recipe_rebuild_cost(ctx, id, value))
            };
            let Some(cost) = cost else {
                // A recipe kept for a read takes a register but is not
                // included in the crossing counts.
                supply += usize::from(!recipe);
                continue;
            };
            unread.push((!recipe, cost, ctx.value_order[&value], value, register));
        }
        if unread.is_empty() {
            continue;
        }

        // Only now do we know which live-ins arrived in registers.
        let mut crossing = vec![0isize; demand.calls.len() + 1];
        for &(value, first, end) in &demand.runs {
            if state.register.contains_key(&value) {
                crossing[first] += 1;
                crossing[end] -= 1;
            }
        }
        let mut entering = 0;
        for (delta, &(_, internal)) in crossing.iter_mut().zip(&demand.calls) {
            entering += *delta;
            *delta = entering + internal as isize - supply as isize;
        }
        unread.sort_by(|a, b| {
            a.0.cmp(&b.0)
                .then_with(|| a.1.total_cmp(&b.1))
                .then(a.2.cmp(&b.2))
        });
        let mut taken = 0;
        for (_, cost, _, value, register) in unread {
            let benefit = crate::graph::block_frequency::py_sum(
                env.ctx.loop_call_demand[id.0][i]
                    .calls
                    .iter()
                    .zip(&crossing)
                    .filter(|&(_, &short)| short > taken)
                    .map(|(&(weight, _), _)| 2.0 * weight),
            );
            if cost < benefit {
                turn_out(env, state, (value, register));
                taken += 1;
            }
        }
    }
}

/// What rebuilding a recipe at its reads in the loop costs: once in each block that reads it.
fn recipe_rebuild_cost(ctx: &RegAllocContext, id: LoopId, value: ValueId) -> f64 {
    let region = &ctx.loop_members[&id];
    crate::graph::block_frequency::py_sum(
        region
            .occurrences(&ctx.loop_read_positions[&value])
            .iter()
            .map(|&index| weight(ctx, region.block_at(index))),
    )
}

/// Remove a resident at block entry and return the register it vacated.
fn turn_out(
    env: &mut Env,
    state: &mut AllocState,
    (value, register): (ValueId, Register),
) -> Register {
    state.register.remove(&value);
    yield_register(env, state, value);
    register
}

/// Turn `value` out of its register, filling its slot from the definition.
///
/// Nothing is emitted here. Leaving it to the edges would put a store on each one that still holds
/// the value in a register, and an edge into a loop header runs every iteration -- whereas the
/// definition dominates all of them and runs once. Recording it as a spill point is what gets it
/// there, and `displaced` is what tells `reconcile_edge` the slot is already taken care of.
///
/// A rematerializable value needs no slot, so it arrives as neither.
fn yield_register(env: &mut Env, state: &mut AllocState, value: ValueId) {
    if is_rematerializable(env.cx, value) {
        return;
    }
    state.in_memory.insert(value);
    env.ctx.displaced.insert(value);
    stack_object(env, value);
}

/// What the values that edges not allocated yet will carry into `argument` have to survive, and
/// where they are wanted.
///
/// Those are the back edges of a loop, typically, and the value one carries is best in the
/// argument's register: then the edge needs no copy. So a call it lives across counts for the
/// argument, even when the argument itself dies before the call, as when the loop's first
/// instruction updates the counter it carries.
///
/// When the argument is still read after the carried value is defined, their
/// lifetimes overlap. A list walk can then keep the current pointer in the
/// argument register of free while the next pointer lives across the call.
///
/// The register the carried value is defined in counts too, as often as the edge runs
/// (`defined_registers`): a loop that carries a call's result wants the argument in the call's
/// result register, where the entry edge would vote for whatever its own value is in.
fn carried_preferences(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    allocated: &[BlockId],
) -> (RegisterUnits, Vec<Hint>) {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let mut units = RegisterUnits::EMPTY;
    let mut hints: Vec<Hint> = Vec::new();
    let mut wanted = None;
    for &edge in cx.block(block).incoming() {
        if allocated.contains(&cx.edge(edge).source) {
            continue;
        }
        let value = value_of_operand(cx, cx.edge(edge).operands()[cx.value(argument).number()]);
        let w = edge_weight(cx, ctx, edge);
        for (register, share) in defined_registers(cx, value, &ctx.allocated_blocks) {
            hints.push(Hint {
                register,
                distance: 0,
                weight: w * share,
            });
        }
        let Some(definition) = crate::x86::access::owner_of(cx, value) else {
            continue;
        };
        let definition_block = block_of(cx, definition);
        if !flow.blocks.contains_key(&definition_block) {
            continue;
        }
        let mut cursor = flow.cursor(definition_block);
        cursor.move_to(definition);
        let carried = cursor.lookahead(value);
        cursor.move_past(definition);
        if cursor.lookahead(argument).used() {
            // Only a pending input that overlaps the argument needs this lookahead.
            let wanted = wanted.get_or_insert_with(|| {
                let own = flow.cursor(block).lookahead(argument);
                let mut registers = RegisterUnits::EMPTY;
                for hint in own.hints {
                    registers.insert(&hint.register.units());
                }
                registers.without(&own.may_clobber)
            });
            units.insert(&carried.may_clobber.without(wanted));
        } else {
            units.insert(&carried.may_clobber);
        }
        // A register the carried value cannot keep until the back edge is no preference for the
        // argument: the copy happens either way.
        hints.extend(
            carried
                .hints
                .iter()
                .filter(|hint| !clobbered(&carried.may_clobber, hint.register))
                .cloned(),
        );
    }
    if !units.is_empty() {
        let loop_id = flow.loops.node_to_loop[&block];
        // A recipe used only by edges can be recreated at the transfer,
        // after the last clobber. Every pending input must allow this.
        let mut seen = crate::hash::HashSet::default();
        if cx
            .block(block)
            .incoming()
            .iter()
            .copied()
            .filter(|&edge| !allocated.contains(&cx.edge(edge).source))
            .map(|edge| value_of_operand(cx, cx.edge(edge).operands()[cx.value(argument).number()]))
            .filter(|&value| seen.insert(value))
            .all(|value| {
                is_rematerializable(cx, value)
                    && !ctx.loop_members[&loop_id].contains(&value_block(cx, value))
                    && !ctx
                        .loop_rematerialization
                        .get(&value)
                        .is_some_and(|m| m.contains_key(&loop_id))
                    && cx
                        .value(value)
                        .uses()
                        .iter()
                        .all(|&id| matches!(cx.operand(id).owner, crate::ir::OperandOwner::Edge(_)))
            })
        {
            units = RegisterUnits::EMPTY;
        }
    }
    (units, hints)
}

/// The fixed registers `value` is defined in, each with the share of `value` it defines: one for a
/// call's result; for a block argument, the fixed results its edges pass it, by how often each edge
/// runs among them. Already allocated definitions are entry preferences, not evidence about the
/// unknown backedge. Static branch probabilities are not at hand here, so the remaining edges count
/// alike.
fn defined_registers(
    cx: &Context,
    value: ValueId,
    allocated: &crate::hash::HashSet<BlockId>,
) -> Vec<(Register, f64)> {
    if let Some(home) = cx.value_block(value)
        && allocated.contains(&home)
    {
        return Vec::new();
    }
    if let Type::Register(fixed) = &cx.value(value).ty {
        return vec![(fixed.register, 1.0)];
    }
    // An argument demoted to memory is gone from its block already; its reads become reloads once
    // their block is allocated.
    let Some(owner) = owner_block(cx, value) else {
        return Vec::new();
    };
    let arguments = cx.block(owner).arguments();
    let number = cx.value(value).number();
    if number >= arguments.len() || arguments[number] != value {
        return Vec::new();
    }
    let edges: Vec<_> = cx
        .block(owner)
        .incoming()
        .iter()
        .copied()
        .filter(|&e| !allocated.contains(&cx.edge(e).source))
        .collect();
    let mut found = Vec::new();
    for &edge in &edges {
        let incoming = value_of_operand(cx, cx.edge(edge).operands()[number]);
        if let Type::Register(fixed) = &cx.value(incoming).ty {
            found.push((fixed.register, 1.0 / edges.len() as f64));
        }
    }
    found
}

/// The register a block argument gets, or None to put it in memory.
///
/// Ordinary joins choose among existing incoming locations, weighted by edge frequency and known
/// loop-header destinations. On equal weights, leave a register to a later argument arriving
/// in it. With an unknown backedge, body preferences decide first; already
/// allocated predecessors only break otherwise unpreferred choices.
#[allow(clippy::too_many_arguments)] // Python _argument_register, with the remaining arguments.
fn argument_register(
    env: &Env,
    block: BlockId,
    argument: ValueId,
    argument_type: &crate::mir::ClassConstraint,
    assigned_units: &RegisterUnits,
    allocated: &[BlockId],
    reserved_units: &RegisterUnits,
    unassigned: &[ValueId],
) -> Option<Register> {
    let (cx, ctx) = (&*env.cx, &env.ctx);
    let flow = ctx.flow.as_ref().expect("lookahead");
    let mut incoming = arrivals(cx, ctx, block, argument);
    if cx
        .block(block)
        .incoming()
        .iter()
        .any(|&e| !ctx.allocated_blocks.contains(&cx.edge(e).source))
    {
        let ahead = flow.cursor(block).lookahead(argument);
        let (carried_units, carried_hints) =
            carried_preferences(cx, ctx, block, argument, allocated);
        let avoid_units = ahead.affinity_clobbers.union(&carried_units);
        let mut votes: super::ordered::OrderedMap<Register, f64> =
            super::ordered::OrderedMap::new();
        for hint in carried_hints.iter().chain(ahead.hints.iter()) {
            let w = votes.get(&hint.register).copied().unwrap_or(0.0) + hint.weight;
            votes.insert(hint.register, w);
        }
        let candidates: Vec<Register> = argument_type
            .class
            .members()
            .filter(|&r| available(assigned_units, r))
            .collect();
        return loop_entry_register(
            &candidates,
            &loop_entry_clobbers(ctx, block, &avoid_units),
            &votes,
            &incoming,
            reserved_units,
        );
    }
    // Ordinary boundaries reconcile existing residency; they do not reload a value merely because a
    // future use would prefer it in a register.
    if incoming.is_empty() {
        if rematerialized_on_every_edge(cx, ctx, block, argument) {
            // Each edge recreates its constant in a register as cheaply as it would for a store
            // into the slot, which then needs a reload.
            return available_from_class(
                &assigned_units.union(&shared_branch_units(cx, ctx, block)),
                argument_type.class,
                &RegisterUnits::EMPTY,
                None,
            );
        }
        return None;
    }
    let candidates: Vec<Register> = argument_type
        .class
        .members()
        .filter(|r| incoming.contains_key(r) && available(assigned_units, *r))
        .collect();
    if !candidates.is_empty() {
        let hints = allocated_header_preferences(cx, ctx, argument);
        if !hints.is_empty() {
            // Retain ordinary join admission: only an existing incoming register may win, and
            // inherited live-ins have priority. A header location lost before the backedge saves
            // no copy.
            let ahead = flow.cursor(block).lookahead(argument);
            for hint in &hints {
                if !clobbered(&ahead.may_clobber, hint.register) {
                    let w = incoming.get(&hint.register).copied().unwrap_or(0.0) + hint.weight;
                    incoming.insert(hint.register, w);
                }
            }
        }
        // A tied candidate can save a later argument a copy. The shared
        // home of the arms breaks the remaining ties.
        let home = ctx.join_preferences.get(&argument).copied();
        let mut awaited = HashSet::default();
        if candidates.len() > 1 {
            for &other in unassigned {
                if owner_block(cx, other) == Some(block) {
                    arrival_registers(cx, ctx, block, other, |_, r| {
                        awaited.insert(r);
                    });
                }
            }
        }
        let key = |r: Register| (incoming[&r], !awaited.contains(&r), Some(r) == home);
        let mut best = candidates[0];
        for &register in &candidates[1..] {
            if key(register) > key(best) {
                best = register;
            }
        }
        return Some(best);
    }
    // Two distinct destination identities may share one incoming value, or different predecessors
    // may use the same register for different values. Preserve residency with a copy if a
    // compatible register remains free.
    available_from_class(
        &assigned_units.union(&shared_branch_units(cx, ctx, block)),
        argument_type.class,
        &RegisterUnits::EMPTY,
        None,
    )
}

/// A copy or rematerialization before a shared branch cannot write registers
/// read by the terminator or held or expected by a sibling. Keeping the
/// incoming register needs no code, so that choice precedes this check.
fn shared_branch_units(cx: &Context, ctx: &RegAllocContext, block: BlockId) -> RegisterUnits {
    let &[edge] = cx.block(block).incoming() else {
        return RegisterUnits::EMPTY;
    };
    let source = cx.edge(edge).source;
    let outs = cx.block(source).outgoing();
    if outs.len() < 2 {
        return RegisterUnits::EMPTY;
    }
    let mut units = RegisterUnits::EMPTY;
    for register in terminator_registers(cx, source) {
        units.insert(&register.units());
    }
    let exit = &ctx.exit_states[&source];
    for &other in outs {
        if other == edge {
            continue;
        }
        let dest = cx.edge(other).dest;
        if let Some(state) = ctx.entry_states.get(&dest) {
            for (_, register) in state.register.iter() {
                units.insert(&register.units());
            }
        } else {
            let live = &ctx.liveness[&dest].live_in;
            let passed = edge_operand_values(cx, other);
            for (&value, register) in exit.register.iter() {
                if live.contains(value) || passed.contains(&value) {
                    units.insert(&register.units());
                }
            }
        }
    }
    units
}

/// Whether every defined value flowing into `argument` is rematerializable, such as the constants
/// of a phi that placement hoisted out of the loop.
fn rematerialized_on_every_edge(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
) -> bool {
    let mut found = false;
    for &edge in cx.block(block).incoming() {
        let value = value_of_operand(cx, cx.edge(edge).operands()[cx.value(argument).number()]);
        if is_arbitrary(cx, value) {
            continue;
        }
        if !is_rematerializable(cx, origin(ctx, value)) {
            return false;
        }
        found = true;
    }
    found
}

/// Whether an allocated edge into `block` has the value it passes to `argument` outside memory,
/// such as a constant, and so would store it into the argument's slot if the argument went to
/// memory.
fn stored_on_some_edge(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    allocated: &[BlockId],
) -> bool {
    for &edge in cx.block(block).incoming() {
        let source = cx.edge(edge).source;
        if !allocated.contains(&source) {
            continue;
        }
        let value = value_of_operand(cx, cx.edge(edge).operands()[cx.value(argument).number()]);
        if is_arbitrary(cx, value) {
            continue;
        }
        if !ctx.exit_states[&source].in_memory.contains(&value) {
            return true;
        }
    }
    false
}

/// Nothing may still read a block argument that went to memory.
///
/// Every use of one turns into a reload while its block is allocated, which happens after the
/// argument itself is gone -- so this is the check that the IR is whole again at the end.
pub(super) fn check_demoted_arguments(cx: &Context, ctx: &RegAllocContext) {
    for &argument in &ctx.demoted_arguments {
        assert!(
            cx.value(argument).uses().is_empty(),
            "demoted block argument is still used"
        );
    }
}

/// Whether a join argument should keep the stack copy that some of its edges bring: the edges
/// whose value is not in the slot then store it, and so do those of the joins it feeds in the
/// same slot, and that is cheaper than the store due where its bits flow into a slot downstream
/// (`slot_needed_after`).
///
/// An interpreter's dispatch join takes the operand pointer of the last round from its slot on
/// most edges and a new one on the edge that computes it; the back edge passes it on to the
/// header argument, demoted into the same slot. Without the copy the back edge stores it on
/// every round, and every case that evicts it stores it again. A store on an edge out of a block
/// that only jumps costs that jump too (Python `_join_keeps_slot`).
fn join_keeps_slot(cx: &Context, ctx: &RegAllocContext, block: BlockId, argument: ValueId) -> bool {
    if ctx.experiments.iter().any(|e| e == "join-drops-slot") {
        return false;
    }
    let leader_of = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let leader = leader_of(argument);
    if !ctx.spill_groups.contains_key(&leader) {
        return false;
    }
    let (mut filled, mut unfilled) = (0.0, 0.0);
    let number = cx.value(argument).number();
    for &edge in cx.block(block).incoming() {
        let source = cx.edge(edge).source;
        if !ctx.allocated_blocks.contains(&source) {
            return false;
        }
        let incoming = origin(ctx, value_of_operand(cx, cx.edge(edge).operands()[number]));
        if is_arbitrary(cx, incoming) {
            continue;
        }
        let weight = edge_weight(cx, ctx, edge);
        if ctx.exit_states[&source].in_memory.contains(&incoming) && leader_of(incoming) == leader {
            filled += weight;
        } else {
            unfilled += store_weight(cx, edge, weight);
        }
    }
    if filled == 0.0 {
        return false;
    }
    let (need, downstream) = slot_needed_after(cx, ctx, block, argument, leader);
    unfilled + downstream < need
}

/// Whether an ordinary join argument costs less in memory than in a register: in a register, every
/// edge that brings it only in its slot reloads it; in memory, every edge that does not bring it
/// there stores it, and every read loads it, as often as the reading block runs. A single edge
/// with a register should not decide for a join whose other edges have the value spilled and whose
/// read is rare (xz's lzma_decode).
fn memory_cheaper(cx: &Context, ctx: &RegAllocContext, block: BlockId, argument: ValueId) -> bool {
    let leader_of = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let leader = leader_of(argument);
    let number = cx.value(argument).number();
    let (mut reloads, mut stores) = (0.0, 0.0);
    // Static counts as well: a value read in several places reloads at each, which frequencies
    // near zero or tied cannot tell from one edge reload.
    let (mut reloading, mut storing) = (0usize, 0usize);
    for &edge in cx.block(block).incoming() {
        let source = cx.edge(edge).source;
        if !ctx.allocated_blocks.contains(&source) {
            return false;
        }
        let incoming = origin(ctx, value_of_operand(cx, cx.edge(edge).operands()[number]));
        if is_arbitrary(cx, incoming) || is_rematerializable(cx, incoming) {
            continue;
        }
        let weight = edge_weight(cx, ctx, edge);
        let exit_state = &ctx.exit_states[&source];
        if exit_state.in_memory.contains(&incoming) && leader_of(incoming) == leader {
            if !exit_state.register.contains_key(&incoming) {
                reloads += weight;
                reloading += 1;
            }
        } else {
            // A value in neither register nor slot is loaded either way.
            stores += store_weight(cx, edge, weight);
            storing += 1;
        }
    }
    let uses = cx.value(argument).uses();
    if reloads <= stores || reloading < storing + uses.len() {
        return false;
    }
    let mut reads = 0.0;
    for &use_ in uses {
        reads += match cx.operand(use_).owner {
            OperandOwner::Operation(operation) => {
                weight(ctx, cx.operation(operation).block.expect("a placed reader"))
            }
            OperandOwner::Edge(edge) => edge_weight(cx, ctx, edge),
        };
    }
    reloads > stores + reads
}

/// What a store on `edge` costs, by frequency. A block with only its jump, as critical edge
/// splitting leaves them, goes in layout while empty; a store keeps it, and it jumps unless it
/// falls through, in place of another block.
fn store_weight(cx: &Context, edge: EdgeId, weight: f64) -> f64 {
    if cx.block(cx.edge(edge).source).operations().len() == 1 {
        2.0 * weight
    } else {
        weight
    }
}

/// How often the bits of `argument` are stored into its slot on the back edges of the loops
/// around `block`: the edges that pass it, or a join argument it feeds in the same slot, to a
/// header argument demoted into that slot. A store on an edge into a loop runs once per entry,
/// no more often than those into the join.
///
/// Second, what the joins it feeds on the way cost if they keep the copy too, as they must for
/// the back edge to find it in the slot: their edges that bring another value store it. A chain
/// of conditional updates, one join after the other, pays that at every join for one store saved.
fn slot_needed_after(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    leader: ValueId,
) -> (f64, f64) {
    let leader_of = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let mut demoted: HashMap<ValueId, Vec<EdgeId>> = HashMap::default();
    for &(id, edge, source) in ctx.slot_back_edges.get(&leader).into_iter().flatten() {
        if ctx.loop_members[&id].contains(&block) {
            demoted.entry(source).or_default().push(edge);
        }
    }
    if demoted.is_empty() {
        return (0.0, 0.0);
    }
    let mut need = 0.0;
    let mut chain: Vec<ValueId> = vec![argument];
    let mut feeders: HashMap<ValueId, Vec<ValueId>> = HashMap::default();
    let mut work = vec![argument];
    while let Some(value) = work.pop() {
        // A previous argument may have skipped an ARBITRARY input. Restore
        // first-pending order before adding floating-point weights.
        if let Some(edges) = demoted.get_mut(&value) {
            edges.sort_by_key(|e| ctx.back_edge_order[e]);
            for &edge in edges.iter() {
                need += edge_weight(cx, ctx, edge);
            }
        }
        for &use_ in cx.value(value).uses() {
            let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                continue;
            };
            let target = cx.block(cx.edge(edge).dest).arguments()[cx.operand(use_).number()];
            if leader_of(target) != leader {
                continue;
            }
            feeders.entry(target).or_default().push(value);
            if !chain.contains(&target) {
                chain.push(target);
                work.push(target);
            }
        }
    }
    if need == 0.0 {
        return (0.0, 0.0);
    }
    if !ctx.experiments.iter().any(|e| e == "join-slot-whole-chain") {
        chain = reaching_priced_edges(&chain, &demoted, &feeders);
    }
    let mut downstream = 0.0;
    for &target in &chain {
        if target != argument {
            downstream += chain_join_cost(cx, ctx, target, &chain, leader);
        }
    }
    (need, downstream)
}

/// The members of `chain` whose bits reach an edge in `demoted`: only their joins have to keep
/// the copy for that edge to find it in the slot. A join behind the loop's exits, such as a
/// return block most paths reach without this value, or one on a branch whose value never gets
/// to a priced back edge, may drop it.
fn reaching_priced_edges(
    chain: &[ValueId],
    demoted: &HashMap<ValueId, Vec<EdgeId>>,
    feeders: &HashMap<ValueId, Vec<ValueId>>,
) -> Vec<ValueId> {
    let mut reaching: crate::hash::HashSet<ValueId> = chain
        .iter()
        .copied()
        .filter(|value| demoted.contains_key(value))
        .collect();
    let mut work: Vec<ValueId> = reaching.iter().copied().collect();
    while let Some(value) = work.pop() {
        for &feeder in feeders.get(&value).into_iter().flatten() {
            if reaching.insert(feeder) {
                work.push(feeder);
            }
        }
    }
    chain
        .iter()
        .copied()
        .filter(|value| reaching.contains(value))
        .collect()
}

/// What the argument `target` of a join downstream stores on its edges when it keeps the stack
/// copy too: those that bring neither a value of the chain nor one already in the slot.
fn chain_join_cost(
    cx: &Context,
    ctx: &RegAllocContext,
    target: ValueId,
    chain: &[ValueId],
    leader: ValueId,
) -> f64 {
    let leader_of = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let join = value_block(cx, target);
    let number = cx.value(target).number();
    let mut cost = 0.0;
    for &edge in cx.block(join).incoming() {
        let source = cx.edge(edge).source;
        let incoming = origin(ctx, value_of_operand(cx, cx.edge(edge).operands()[number]));
        if is_arbitrary(cx, incoming) || chain.contains(&incoming) {
            continue;
        }
        if leader_of(incoming) == leader
            && (ctx.demoted_arguments.contains(&incoming)
                || ctx.filled_on_entry.contains(&incoming)
                || (ctx.allocated_blocks.contains(&source)
                    && ctx.exit_states[&source].in_memory.contains(&incoming)))
        {
            continue;
        }
        cost += store_weight(cx, edge, edge_weight(cx, ctx, edge));
    }
    cost
}

#[test]
fn slot_cost_keeps_first_pending_edge_order() {
    use super::context::Moves;
    use crate::graph::block_frequency::BlockFrequencyInfo;
    use crate::graph::loops::{compute_loopinfo, loop_regions};
    use crate::mir::{ClassConstraint, MIFunction, new_context};
    use crate::scheduler::pressure::compute_liveness;
    use crate::x86::registers::CLS_GR64;
    use std::rc::Rc;

    let mut cx = new_context();
    let mut function = MIFunction::new(&mut cx, "pending");
    let [entry, head, big, a, b] = ["entry", "head", "big", "a", "b"]
        .map(|name| cx.add_block(function.body, name, Default::default()));
    let [source, first, second] = [entry, head, head]
        .map(|block| cx.add_argument(block, Type::Class(ClassConstraint::new(CLS_GR64))));
    let unused = super::support::new_arbitrary(&mut cx, big, CLS_GR64, None);
    for block in [big, a, b] {
        cx.add_successor(head, block, &[]);
    }
    for block in [entry, big, a, b] {
        cx.add_successor(
            block,
            head,
            &[if block == big { unused } else { source }, source],
        );
    }
    let loops = Rc::new(compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    ));
    let live = compute_liveness(&cx, &function);
    let mut ctx = RegAllocContext::new(
        live,
        RegisterUnits::EMPTY,
        vec![],
        Moves::default(),
        HashMap::default(),
        vec![],
        false,
    );
    ctx.loop_members = loop_regions(&loops);
    ctx.flow = Some(Rc::new(super::flow::compute_flow(
        &cx,
        &function,
        &ctx.liveness,
        loops,
        None,
        None,
    )));
    let mut env = Env {
        cx: &mut cx,
        function: &mut function,
        ctx,
    };
    demote_argument(&mut env, head, first);
    demote_argument(&mut env, head, second);
    // Scale Python's weights by 2^-53 to stay below the frequency cap.
    // The first demotion skipped big, so the two small terms add first.
    let tiny = f64::EPSILON / 2.0;
    env.ctx.frequencies = Some(Rc::new(BlockFrequencyInfo::new(
        [(entry, 1.), (big, 1.), (a, tiny), (b, tiny)]
            .into_iter()
            .collect(),
    )));
    for block in [entry, big, a, b] {
        env.ctx.probabilities.insert(block, vec![1.]);
    }
    assert_eq!(
        slot_needed_after(env.cx, &env.ctx, head, source, second),
        (1. + f64::EPSILON, 0.)
    );
}
