//! Drive allocation over scheduled MIR and record block entry and exit states.
//! Python `regalloc/regalloc.py`.
//! This file is named `driver` to avoid nesting a second `regalloc` module.

use super::calls::{call_reloads, prepare_address_recreations};
use super::context::{
    AllocState, Env, Moves, RegAllocContext, RegAllocState, available, block_arguments, cfg_rpo,
    is_rematerializable, next_use_distance, operand_constraint_of, origin, stand_in,
    tied_operand_of, tied_result_of, top_of,
};
use super::costs::{edge_weight, prepare_loop_costs};
use super::deferred_spills::{emit_deferred_spills, snapshot};
use super::entry::{check_demoted_arguments, entry_state};
use super::flow::{FlowCursor, compute_flow};
use super::loop_invariants::carry_loop_invariants;
use super::operation::{
    allocate_operation, compute_last_uses, fold_reload, inherit_tied_preferences,
};
use super::ordered::OrderedMap;
use super::post::{
    coalesce_spill_slots, fold_allocated_constants, fold_allocated_reloads,
    keep_unused_loop_values_in_memory, simplify_boundary_parameters, value_order,
};
use super::reconcile::{reconcile_from, refuse_edge};
use super::state::{assign_register, free_register, spill_value};
use super::support::{
    assigned_register, compute_register_pressure, operand_constraints as constraints_of,
};
use crate::graph::block_frequency::py_sum;
use crate::graph::dominance::DominatorTree;
use crate::graph::loops::LoopId;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperandId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::{Context, Type};
use crate::scheduler::normal::clobbered_register_units;
use crate::scheduler::pressure::compute_liveness;
use crate::x86::access::{block_of, operand_values, owner_of, value_block, value_of_operand};
use crate::x86::regalloc::hooks;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits, UNIT_COUNT};
use std::rc::Rc;

/// The type of a value in `register_class` that holds `value`, such as a block argument the
/// allocator adds for it: of the same bits, if `value` is only a subregister. A narrow value's
/// stand-in is narrow.
fn stand_in_type(
    cx: &Context,
    moves: &Moves,
    value: ValueId,
    register_class: RegisterClass,
) -> Type {
    let mut class = crate::mir::ClassConstraint::new(register_class);
    class.subregister = match &cx.value(value).ty {
        Type::Class(c) => c.subregister,
        Type::Register(f) => f.subregister,
        _ => None,
    };
    if moves.narrow.contains(&value) {
        class.subregister = Some(crate::x86::registers::sub_32bit);
    }
    Type::Class(class)
}

/// The most registers of `bank` that `block` needs at once for the values it defines and the
/// values of `read` (originals) it reads, from the top to their last read there; none if the block
/// clobbers registers, where calls decide what stays.
fn block_demand(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    bank: &crate::scheduler::pressure::PressureBank,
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

fn allocate_block(env: &mut Env, state: &mut RegAllocState, block: BlockId) {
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
fn seed_state(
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
        regunit2value: [None; UNIT_COUNT],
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

/// Small if regions whose only exit is their join.
///
/// Include nested conditionals, split edges and whole loops inside an arm, such as patternCompare's
/// loop over a multibyte character's continuation bytes. The region is what the head dominates on
/// the way to the join: every edge goes to the join or to a block the head strictly dominates, and
/// an edge back in RPO is a loop's own back edge to a header inside the region. A side exit, an
/// edge back to the head or a block without successors rejects the join, as does a join that is a
/// loop header itself; its back edges are not allocated when its arguments are. The walk is
/// bounded to 32 blocks.
fn hammock_joins(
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
fn record_join_preferences(env: &mut Env, block: BlockId, joins: &HashSet<BlockId>) {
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
fn coalesce_header_registers(env: &mut Env, state: &mut RegAllocState, block: BlockId) {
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

/// Every edge out of a shared branch must enter a single-predecessor
/// block. Abnormal edges carry only state.
fn check_split_edges(env: &Env) {
    for &block in env.function.blocks(env.cx) {
        let outs = env.cx.block(block).outgoing();
        if outs.len() < 2 {
            continue;
        }
        for &edge in outs {
            let dest = env.cx.edge(edge).dest;
            if env.cx.block(dest).incoming().len() > 1
                && !crate::mir::returns_twice::is_abnormal_edge(env.cx, block, dest)
            {
                refuse_edge(
                    env,
                    format!(
                        "critical edge {} -> {} reaches register allocation",
                        env.cx.block(block).label.escaped(),
                        env.cx.block(dest).label.escaped()
                    ),
                );
            }
        }
    }
}

/// Allocate registers for the scheduled function (Python `allocate_registers`).
pub(crate) fn allocate_registers(
    env: &mut Env,
    am: &mut crate::mir::analyses::Manager<'_>,
    check_liveness: bool,
) -> Result<(), String> {
    check_split_edges(env);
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
        prepare_address_recreations(env.cx, &mut env.ctx, env.function);
    }
    call_reloads(
        env,
        am.get_analysis((env.cx, env.function), crate::mir::analyses::dominators),
    );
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
    {
        // Before the folds: a restore read once more than by the store that goes may fold into
        // that reader.
        let slots: HashMap<crate::bytes::ByteString, hooks::SlotId> = env
            .ctx
            .spill_infos
            .iter()
            .map(|(_, &slot)| (env.function.stack_objects[slot.0].name.clone(), slot))
            .collect();
        let classify = |cx: &Context, operation| hooks::classify_transfer(cx, operation, &slots);
        let mut references = Vec::new();
        super::filled_stores::remove_filled_stores(
            env.cx,
            env.function,
            &classify,
            &mut |cx, op, transfer| {
                if let Some(transfer) = transfer {
                    references.push((op, super::dead_slot_stores::Access::Transfer(transfer)));
                } else if !slots.is_empty() {
                    hooks::slot_references(cx, op, &slots, |slot, kind| {
                        references.push((op, super::dead_slot_stores::Access::Other(slot, kind)));
                    });
                }
            },
        );
        // Removing a repeated store can make an earlier one live.
        if !references.is_empty() {
            super::dead_slot_stores::remove_dead_slot_stores(env.cx, env.function, references);
        }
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
