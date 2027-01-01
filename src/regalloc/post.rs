//! Coalesce spill slots after invariant carrying, drop unused register obligations
//! before reconciliation and clean up boundaries and folds after spill placement.
//! Python `regalloc/post.py`.

use super::context::{
    AllocState, Env, RegAllocContext, SpillPoint, is_rematerializable, origin, stand_in,
    terminator_registers, tied_result_of, top_of,
};
use super::costs::{edge_weight, weight};
use super::ordered::{OrderedMap, OrderedSet};
use super::reconcile::emit_restore;
use super::support::operand_constraints as constraints_of;
use crate::graph::block_frequency::py_sum;
use crate::graph::loops::Member;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, IdMap, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::emitted_blocks::never_reached;
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{operand_values, value_block, value_of_operand};
use crate::x86::regalloc::hooks;
use crate::x86::registers::{Register, RegisterUnits};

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
pub(super) fn coalesce_spill_slots(cx: &Context, function: &MIFunction, ctx: &mut RegAllocContext) {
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
pub(super) fn value_order(cx: &Context, function: &MIFunction) -> HashMap<ValueId, usize> {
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
pub(super) fn fold_allocated_reloads(env: &mut Env) {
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
        live = crate::scheduler::edge_moves::step_backward(cx, operation, live);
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

pub(super) fn simplify_boundary_parameters(env: &mut Env) {
    let mut pending: Vec<ValueId> = Vec::new();
    for (block, values) in env.ctx.boundary_parameters.iter() {
        for (value, parameter) in values.iter() {
            if env.ctx.entry_states[block].register.contains_key(value) {
                pending.push(*parameter);
            }
        }
    }
    if pending.is_empty() {
        return;
    }
    // Number the boundary parameters once in worklist order. Removing the
    // index retires the parameter without moving any other row.
    let mut parameters = IdMap::with_bound(env.cx.value_bound());
    for (i, &parameter) in pending.iter().enumerate() {
        parameters.insert(parameter, i);
    }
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
    let mut incoming = Vec::with_capacity(pending.len());
    let mut feeds = Vec::with_capacity(pending.len());
    for &parameter in &pending {
        let ValueProducer::Block(block) = env.cx.value(parameter).owner else {
            panic!("a block parameter")
        };
        let number = env.cx.value(parameter).number();
        let mut counts = Incoming::default();
        for &edge in env.cx.block(block).incoming() {
            let value = env.cx.operand(env.cx.edge(edge).operands()[number]).value;
            if value != Some(parameter) {
                counts.add(value, 1);
            }
        }
        incoming.push(counts);
        // Read targets in use-list order. The edge values themselves were
        // counted above, once per incoming operand.
        let mut fed = Feeds::default();
        for &use_ in env.cx.value(parameter).uses() {
            if let OperandOwner::Edge(edge) = env.cx.operand(use_).owner {
                let other =
                    env.cx.block(env.cx.edge(edge).dest).arguments()[env.cx.operand(use_).number()];
                if parameters.contains_key(&other) {
                    fed.append(other, 1);
                }
            }
        }
        feeds.push(fed);
    }
    let mut steps: Vec<(ValueId, ValueId)> = Vec::new();
    // Parameters whose incoming values changed since they were last found to have several.
    // Popping one that did not change finds what it found before, and is skipped.
    let mut changed = vec![true; pending.len()];
    while let Some(parameter) = pending.pop() {
        let Some(&i) = parameters.get(&parameter) else {
            continue;
        };
        if !std::mem::take(&mut changed[i]) {
            continue;
        }
        let Some(replacement) = incoming[i].replacement() else {
            continue;
        };
        let fed = std::mem::take(&mut feeds[i]);
        for (other, count) in fed.iter() {
            let Some(&j) = parameters.get(&other) else {
                continue;
            };
            pending.push(other);
            changed[j] = true;
            if other == parameter {
                continue;
            }
            let counts = &mut incoming[j];
            counts.subtract(parameter, count);
            if replacement != other {
                counts.add(Some(replacement), count);
            }
        }
        // The uses of the parameter go behind those of its replacement.
        if let Some(&j) = parameters.get(&replacement) {
            // Ignore replaced parameters when reading each map, so a chain
            // never has to scan the entire destination for obsolete entries.
            for (other, count) in fed.iter() {
                if other == parameter || other == replacement || !parameters.contains_key(&other) {
                    continue;
                }
                feeds[j].append(other, count);
            }
        }
        steps.push((parameter, replacement));
        parameters.remove(&parameter);
        incoming[i] = Incoming::default();
    }
    crate::ir::deferred_uses::replace_block_arguments(env.cx, &steps);
}

/// Drop register obligations for spilled values not read inside a loop.
///
/// Run before edge transfers are emitted, when all local spills are known. Allocation may have
/// reserved their registers, but no instruction in the loop depends on their contents. The deferred
/// store must dominate every loop path, and reconciliation restores them on the way to an outside
/// use.
pub(super) fn keep_unused_loop_values_in_memory(env: &mut Env) {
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
                    if sibling_edge_lacks(env.cx, &env.ctx, edge, value)
                        || sibling_needs_register(env.cx, &env.ctx, edge, value)
                    {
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

/// A reload at the branch would overwrite an input of the terminator or
/// a different value another successor expects in the same register.
fn sibling_needs_register(
    cx: &Context,
    ctx: &RegAllocContext,
    edge: EdgeId,
    value: ValueId,
) -> bool {
    let source = cx.edge(edge).source;
    let Some(register) = ctx.entry_states[&cx.edge(edge).dest].register.get(&value) else {
        return false;
    };
    let units = register.units();
    if terminator_registers(cx, source).any(|r| r.units().intersects(&units)) {
        return true;
    }
    let original = origin(ctx, value);
    for &other in cx.block(source).outgoing() {
        if other != edge
            && let Some(state) = ctx.entry_states.get(&cx.edge(other).dest)
            && state
                .register
                .iter()
                .any(|(&held, r)| r.units().intersects(&units) && origin(ctx, held) != original)
        {
            return true;
        }
    }
    false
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

/// Fold each rematerializable value that ended up with one untied reader in its block into that
/// reader, where the target can read it from memory as its definition does: from the constant
/// pool, whose contents never change, so the reader need not follow the definition at once. A
/// value that also feeds an edge or another read keeps its register. Runs once dead code is gone,
/// block arguments nothing reads included; returns whether anything folded (Python
/// `_fold_allocated_constants`, doc/regalloc_operations.md, "Reading a constant from memory").
pub(super) fn fold_allocated_constants(env: &mut Env) -> bool {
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
