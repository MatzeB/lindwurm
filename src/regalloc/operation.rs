//! Operand placement, result assignment and reload folding given the current register state.
//! Python `regalloc/operation.py`.

use super::calls::{
    avoid_units, displace_register, maybe_free_unused_value, spill_across_call, try_preserve,
};
use super::class_constraints::subclass_of;
use super::context::{
    AllocState, Env, RegAllocContext, RegAllocState, ValueSet, available, clobbered, experiment,
    get_register, is_back_edge, is_rematerializable, next_use_distance, operand_constraint_of,
    origin, tied_operand_of, tied_result_of,
};
use super::costs::{edge_weight, weight};
use super::flow::Hint;
use super::ordered::{OrderedMap, OrderedSet};
use super::state::{
    assign_register, available_from_class, copy_value, doomed, free_register, narrower,
    read_copy_whole, register_occupant, register_occupants, restore_value, spill_value,
    take_register,
};
use super::support::{assigned_register, fixed_early_tie, operand_constraints as constraints_of};
use crate::graph::loops::{LoopId, LoopRegion};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperandId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, OperationProperties, Type};
use crate::x86::access::{owner_block, value_of_operand};
use crate::x86::regalloc::hooks::{self, CommutationInfo};
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};

/// Where an operand of `register_class` reloads `original`: in the value's own class where that
/// is smaller, so that a later operand asking for the smaller class finds it there.
fn reload_class(
    cx: &Context,
    _ctx: &RegAllocContext,
    original: ValueId,
    register_class: RegisterClass,
) -> RegisterClass {
    match hooks::copy_register_class(cx, original) {
        Some(home) if home != register_class && subclass_of(home, register_class) => home,
        _ => register_class,
    }
}

/// Copy `value` from `register`, outside the class an operand asks for, into a register inside
/// it, in front of the operation. Narrowing keeps values in the classes their operands need; a
/// value restored into a fixed register, or one of a class two operands ask differently of,
/// arrives elsewhere. The copy lives for this operand only.
#[allow(clippy::too_many_arguments)]
fn copy_into_class(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    operands: &[OperandId],
    operand: OperandId,
    value: ValueId,
    register: Register,
    register_class: RegisterClass,
    pinned: &mut ValueSet,
    last_uses: &mut OrderedSet<OperandId>,
    dying: &mut Vec<(ValueId, Register)>,
) -> (ValueId, Register) {
    let target = take_register(
        env,
        state,
        register_class,
        operation,
        pinned,
        RegisterUnits::EMPTY,
        0,
        None,
    );
    let copy = copy_value(env, state, value, operation, Some(register_class));
    if last_uses.contains(&operand) {
        hand_over_last_use(
            env,
            state,
            operand,
            other_readers(env, operands, operand, value).next_back(),
            (value, register),
            last_uses,
            Some(dying),
        );
    }
    env.cx.set_operand(operand, Some(copy));
    read_copy_whole(env.cx, operation, operand, copy);
    assign_register(env, state, copy, target);
    pinned.insert(copy);
    last_uses.insert(operand);
    (copy, target)
}

/// Readers in operand order. An unvisited operand may still name the value
/// as it was before a reload or rename.
fn other_readers<'a>(
    env: &'a Env,
    operands: &'a [OperandId],
    operand: OperandId,
    value: ValueId,
) -> impl DoubleEndedIterator<Item = OperandId> + 'a {
    let original = origin(&env.ctx, value);
    operands.iter().copied().filter(move |&other| {
        other != operand
            && env.cx.operand(other).value.is_some_and(|v| {
                env.cx.value(v).ty != Type::State && origin(&env.ctx, v) == original
            })
    })
}

/// In pass 1 every reader will be visited again. In pass 2 an earlier reader
/// is already placed, so defer freeing its register until all operands are placed.
fn hand_over_last_use(
    env: &Env,
    state: &mut RegAllocState,
    operand: OperandId,
    last_other: Option<OperandId>,
    (value, register): (ValueId, Register),
    last_uses: &mut OrderedSet<OperandId>,
    dying: Option<&mut Vec<(ValueId, Register)>>,
) {
    let Some(other) = last_other else {
        free_register(&env.ctx, state, value, register);
        return;
    };
    if let Some(dying) = dying
        && env.cx.operand(other).number() < env.cx.operand(operand).number()
    {
        dying.push((value, register));
    } else {
        last_uses.insert(other);
    }
}

/// Last uses of values that die here and the last local read of each value.
///
/// Of several operands of one operation reading the same value, the rightmost is marked, unless
/// one of them is tied to a result that is not early clobber: then that one is, so the result may
/// take the value's register over, as `x * x + c` does with its multiplicand. The operation reads
/// all its operands before writing the result, so the others still see the value
/// (`resolve_operands`).
pub(super) fn compute_last_uses(
    cx: &Context,
    block: BlockId,
    live_outs: &[ValueId],
) -> (OrderedSet<OperandId>, HashMap<ValueId, OperationId>) {
    let mut last_local = HashMap::default();
    let mut seen: ValueSet = live_outs.iter().copied().collect();
    let mut last_uses = OrderedSet::new();
    for &operation in cx.block(block).operations().iter().rev() {
        let mut dying: Vec<(ValueId, OperandId)> = Vec::new();
        let mut repeated = false;
        for &operand in cx.operation(operation).operands().iter().rev() {
            let value = value_of_operand(cx, operand);
            last_local.entry(value).or_insert(operation);
            if dying.iter().any(|&(v, _)| v == value) {
                repeated = true;
            } else if !seen.contains(&value) {
                seen.insert(value);
                dying.push((value, operand));
            }
        }
        if repeated {
            prefer_tied_last_uses(cx, operation, &mut dying);
        }
        for (_, operand) in dying {
            last_uses.insert(operand);
        }
    }
    (last_uses, last_local)
}

/// Move each marker in `dying` to a tied operand reading the same value.
fn prefer_tied_last_uses(cx: &Context, operation: OperationId, dying: &mut [(ValueId, OperandId)]) {
    let Some(properties) = cx.properties::<OperationProperties>(operation) else {
        return;
    };
    let operands = cx.operation(operation).operands();
    let results = cx.operation(operation).results();
    for (index, constraint) in properties.operand_constraints.iter().enumerate() {
        if !matches!(constraint, Some(Type::Class(_))) {
            continue;
        }
        let Some(tied_to) = tied_result_of(cx, operation, index) else {
            continue;
        };
        let operand = operands[index];
        let value = value_of_operand(cx, operand);
        let Some(entry) = dying.iter_mut().find(|(v, _)| *v == value) else {
            continue;
        };
        if entry.1 == operand {
            continue;
        }
        if matches!(&cx.value(results[tied_to]).ty, Type::Class(c) if !c.early_clobber) {
            entry.1 = operand;
        }
    }
}

fn desired_register(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
) -> Option<Register> {
    desire(cx, ctx, state, result).0
}

/// The register `result` would best be in, and how strongly its uses vote for it, in weighted
/// uses: infinite for a fixed result.
fn desire(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
) -> (Option<Register>, f64) {
    match &cx.value(result).ty {
        Type::Register(fixed) => (Some(fixed.register), f64::INFINITY),
        Type::Class(constraint) => {
            let ahead = state.next_uses.lookahead(result);
            let mut edge_votes: OrderedMap<Register, f64> = OrderedMap::new();
            let mut through_header = false;
            for &use_ in cx.value(result).uses() {
                let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                    continue;
                };
                let dest = cx.edge(edge).dest;
                let target = cx.block(dest).arguments()[cx.operand(use_).number()];
                let target_register = match ctx.entry_states.get(&dest) {
                    Some(boundary) => boundary.register.get(&target).copied(),
                    None => ctx.join_preferences.get(&target).copied(),
                };
                if let Some(target_register) = target_register
                    && constraint.class.contains(target_register)
                {
                    let weight = weight(ctx, cx.edge(edge).source);
                    let vote = edge_votes.get(&target_register).copied().unwrap_or(0.0) + weight;
                    edge_votes.insert(target_register, vote);
                    through_header |= ctx.entry_states.contains_key(&dest)
                        && cx.edge(edge).source == state.block
                        && is_back_edge(cx, ctx, edge);
                } else if !ctx.entry_states.contains_key(&dest)
                    && target_register.is_none()
                    && cx.block(dest).incoming().len() > 1
                    && matches!(cx.value(target).ty, Type::Class(_))
                    && let Some(flow) = ctx.flow.as_ref()
                {
                    // A join's home is not seeded until its first arm is allocated. Its known
                    // loop-header destination can guide the definitions before that, including a
                    // dying tied/commutable chain in the head. Otherwise the join learns the
                    // header home too late to keep that chain in the carried register.
                    let target_ahead = flow.cursor(dest).lookahead(target);
                    for hint in allocated_header_preferences(cx, ctx, target) {
                        if constraint.class.contains(hint.register)
                            && !clobbered(&target_ahead.may_clobber, hint.register)
                        {
                            let vote = edge_votes.get(&hint.register).copied().unwrap_or(0.0)
                                + edge_weight(cx, ctx, edge).min(hint.weight);
                            edge_votes.insert(hint.register, vote);
                            through_header |= cx.edge(edge).source == state.block;
                        }
                    }
                }
            }
            let mut hints: Vec<_> = ahead.hints.iter().collect();
            if through_header {
                // The uses past the block are the header argument's, through the back edge that
                // leaves this block: the header has weighed them when it chose its register, and
                // counted again here they outvote it for a definition that only flows there.
                // Where the edge leaves a later block, the uses up to it are the definition's
                // own.
                let to_end = state.next_uses.remaining();
                hints.retain(|hint| hint.distance < to_end);
            }
            // Votes and distances in the order the hints come.
            let mut votes: OrderedMap<Register, f64> = OrderedMap::new();
            for hint in &hints {
                if constraint.class.contains(hint.register) {
                    votes.insert(hint.register, hint.weight);
                }
            }
            let mut distances: HashMap<Register, i64> = HashMap::default();
            for hint in &hints {
                distances.insert(hint.register, hint.distance);
            }
            for (&register, &weight) in edge_votes.iter() {
                let vote = votes.get(&register).copied().unwrap_or(0.0) + weight;
                votes.insert(register, vote);
            }
            // The register with the most votes, then the nearest, then by name: the first of
            // equal keys.
            let mut register: Option<Register> = None;
            for (&candidate, &vote) in votes.iter() {
                let better = match register {
                    None => true,
                    Some(best) => {
                        let (best_vote, best_distance) = (
                            votes.get(&best).copied().unwrap(),
                            distances.get(&best).copied().unwrap_or(0),
                        );
                        let distance = distances.get(&candidate).copied().unwrap_or(0);
                        (-vote, distance, candidate.name())
                            < (-best_vote, best_distance, best.name())
                    }
                };
                if better {
                    register = Some(candidate);
                }
            }
            if let Some(&(preferred, strength)) = state.tied_preferences.get(&result)
                && strength >= register.and_then(|r| votes.get(&r).copied()).unwrap_or(0.0)
            {
                return (Some(preferred), strength);
            }
            if let Some(register) = register
                && constraint.class.contains(register)
            {
                return (Some(register), votes.get(&register).copied().unwrap());
            }
            (None, 0.0)
        }
        _ => (None, 0.0),
    }
}

/// Pass known edge destinations backwards through dying tied operands.
///
/// Header registers become known after immutable lookahead was computed. Propagate those
/// preferences before choosing the inputs' definition registers, when a free compatible register
/// may still satisfy them. A dying operand and its tied result can share a register; a still-live
/// operand cannot. The dying operands the tied one commutes with inherit as well, since
/// `pin_fixed_and_tied` commutes the operation to overwrite whichever of them holds the wanted
/// register. A preference never displaces a live value, so the operand that cannot have the
/// register simply takes another.
pub(super) fn inherit_tied_preferences(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &mut RegAllocState,
    last_uses: &OrderedSet<OperandId>,
) {
    let block_weight = weight(ctx, state.block);
    for &operation in cx.block(state.block).operations().iter().rev() {
        let operands = cx.operation(operation).operands().to_vec();
        for (index, constraint) in constraints_of(cx, operation).iter().enumerate() {
            let Some(Type::Class(_)) = constraint else {
                continue;
            };
            let Some(tied_to) = tied_result_of(cx, operation, index) else {
                continue;
            };
            let mut candidates = vec![operands[index]];
            for commutation in hooks::can_commute(cx, operation) {
                if commutation.index0 == index {
                    candidates.push(operands[commutation.index1]);
                } else if commutation.index1 == index {
                    candidates.push(operands[commutation.index0]);
                }
            }
            let (mut register, mut strength): (Option<Register>, f64) = (None, 0.0);
            for operand in candidates {
                if !last_uses.contains(&operand) {
                    continue;
                }
                let value = value_of_operand(cx, operand);
                let Type::Class(value_type) = &cx.value(value).ty else {
                    continue;
                };
                if register.is_none() {
                    (register, strength) =
                        desire(cx, ctx, state, cx.operation(operation).results()[tied_to]);
                    if register.is_none() {
                        break;
                    }
                }
                if value_type.class.contains(register.unwrap()) {
                    state
                        .tied_preferences
                        .insert(value, (register.unwrap(), strength.min(block_weight)));
                }
            }
        }
    }
}

/// Whether a tied result can just take over its operand's register.
///
/// Only called for an operand at its last use, so nothing reads the register afterwards and the
/// two-address operation may overwrite it in place. The copy the caller would otherwise insert is
/// only worth making when it lands the result somewhere better: in a register the operand may not
/// stay in, or in the one a later fixed-register use wants and can still have. Commuting is tried
/// first, so a desired register the other operand holds is already spoken for by the time this
/// runs.
fn tie_coalesces(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    tied_constraint: &crate::mir::ClassConstraint,
    tied_avoid_units: &RegisterUnits,
    current_register: Option<Register>,
    desired_register: Option<Register>,
    desired_weight: f64,
) -> bool {
    let Some(current_register) = current_register else {
        return false;
    };
    if clobbered(tied_avoid_units, current_register)
        && survivor_exists(tied_avoid_units, tied_constraint.class)
    {
        return false;
    }
    if !tied_constraint.class.contains(current_register) {
        return false;
    }
    let Some(desired_register) = desired_register else {
        return true;
    };
    if desired_register == current_register {
        return true;
    }
    // The copy runs every time the operation does: a use wanting the result elsewhere has to run
    // as often to pay for it.
    if desired_weight < weight(ctx, state.block) {
        return true;
    }
    // A desired register someone else holds is not on offer here -- the tied path never displaces
    // one -- so copying would only pick an arbitrary third register.
    !available(&state.assigned_units, desired_register)
}

/// How many ties `tied_chain_avoid_units` follows.
const TIED_CHAIN_DEPTH: usize = 4;

/// What the results `value` hands its register to must avoid (Python
/// `_tied_chain_avoid_units`).
///
/// A value whose last read in this block is a tied operand passes its register to that
/// operation's result, and that one perhaps on to the next: the chain shares one register only if
/// none of its values is clobbered there. bigfib's quotient from MULX is shifted, then the next
/// digits are added to it twice; the last sum lives past the next MULX, which reads RDX. RDX,
/// vacated by the MULX's factor, looked free to the quotient, the chain followed it into RDX, and
/// the sum had to leave it again: two copies a limb where llc makes one. The chain is followed for
/// a few ties within the block, each the value's last use.
fn tied_chain_avoid_units(cx: &Context, state: &RegAllocState, value: ValueId) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    let mut current = value;
    let positions = state.next_uses.block_positions();
    for _ in 0..TIED_CHAIN_DEPTH {
        let mut last: Option<(OperationId, usize)> = None;
        for &use_ in cx.value(current).uses() {
            let operand = cx.operand(use_);
            let OperandOwner::Operation(owner) = operand.owner else {
                last = None;
                break;
            };
            if cx.operation(owner).block != Some(state.block) {
                last = None;
                break;
            }
            if last.is_none_or(|(last_owner, _)| positions[&owner] > positions[&last_owner]) {
                last = Some((owner, operand.number()));
            }
        }
        let Some((operation, number)) = last else {
            break;
        };
        if !matches!(
            operand_constraint_of(cx, operation, number),
            Some(Type::Class(_))
        ) {
            break;
        }
        let Some(tied_to) = tied_result_of(cx, operation, number) else {
            break;
        };
        if cx.value(current).uses().iter().any(|&use_| {
            let operand = cx.operand(use_);
            operand.owner == OperandOwner::Operation(operation) && operand.number() != number
        }) {
            break;
        }
        current = cx.operation(operation).results()[tied_to];
        if !matches!(cx.value(current).ty, Type::Class(_)) {
            break;
        }
        units.insert(&state.next_uses.lookahead(current).affinity_clobbers);
    }
    units
}

/// Keep cross-phi survival from evicting a loop invariant unnecessarily.
///
/// If no preferred survivor is free, use a free register safe for this SSA lifetime. A different
/// surviving register would still need a phi copy. Keep the existing definition policy outside
/// loops and where this value itself faces the clobber.
fn fallback_clobbers(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
    register_class: RegisterClass,
    avoid_units: RegisterUnits,
) -> RegisterUnits {
    let Some(flow) = &ctx.flow else {
        return avoid_units;
    };
    if avoid_units.is_empty()
        || flow.loops.loops[flow.loops.node_to_loop[&state.block].0].depth == 0
    {
        return avoid_units;
    }
    let free = available_from_class(
        &state.assigned_units,
        register_class,
        &avoid_units,
        ctx.cheaper_registers.get(&register_class).copied(),
    );
    let Some(free) = free else { return avoid_units };
    if !clobbered(&avoid_units, free) {
        return avoid_units;
    }
    let actual = state.next_uses.lookahead(value).may_clobber;
    let fallback = available_from_class(
        &state.assigned_units,
        register_class,
        &actual,
        ctx.cheaper_registers.get(&register_class).copied(),
    );
    match fallback {
        Some(fallback) if !clobbered(&actual, fallback) => actual,
        _ => avoid_units,
    }
}

/// Of `clobbers`, those inside the loop being allocated.
///
/// A value defined in a loop may take a register that is only clobbered after the loop is left:
/// preserving it once at the exit costs less than the copy every iteration would make when its
/// loop-carried successor, or the operand it is tied to, sits in that register. The loop entry
/// counts survival the same way, so the two choices agree on the register.
fn loop_local_clobbers(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    clobbers: RegisterUnits,
) -> RegisterUnits {
    let Some(flow) = &ctx.flow else {
        return clobbers;
    };
    let Some(&loop_id) = flow.loops.node_to_loop.get(&state.block) else {
        return clobbers;
    };
    intersection(&clobbers, &ctx.loop_clobbers[loop_id.0])
}

pub(super) fn intersection(a: &RegisterUnits, b: &RegisterUnits) -> RegisterUnits {
    let mut result = *a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x &= y;
    }
    result
}

/// The registers of the other arguments of blocks `result` feeds through an edge whose entry
/// state is known already: a loop header's, from its back edge. Also
/// those of a join whose entry state is not known yet, by the registers the loop header behind it
/// holds their values in (`allocated_header_preferences`).
fn argument_units(cx: &Context, ctx: &RegAllocContext, result: ValueId) -> RegisterUnits {
    let joins = ctx.flow.is_some();
    let mut units = RegisterUnits::EMPTY;
    for &use_ in cx.value(result).uses() {
        let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
            continue;
        };
        let dest = cx.edge(edge).dest;
        let Some(boundary) = ctx.entry_states.get(&dest) else {
            if joins && cx.block(dest).incoming().len() > 1 {
                units.insert(&join_argument_units(
                    cx,
                    ctx,
                    dest,
                    cx.operand(use_).number(),
                ));
            }
            continue;
        };
        for (number, &argument) in cx.block(dest).arguments().iter().enumerate() {
            if number == cx.operand(use_).number() {
                continue;
            }
            if let Some(register) = boundary.register.get(&argument) {
                units.insert(&register.units());
            }
        }
    }
    units
}

/// The registers the loop header behind `join` holds the values of its arguments in, but for
/// argument `skip`: the preferred register of each (its own once chosen, otherwise the header's
/// heaviest) (Python `_join_argument_units`).
fn join_argument_units(
    cx: &Context,
    ctx: &RegAllocContext,
    join: BlockId,
    skip: usize,
) -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    for (number, &argument) in cx.block(join).arguments().iter().enumerate() {
        if number == skip || !matches!(cx.value(argument).ty, Type::Class(_)) {
            continue;
        }
        let mut register = ctx.join_preferences.get(&argument).copied();
        if register.is_none() {
            let hints = allocated_header_preferences(cx, ctx, argument);
            let mut best: Option<&super::flow::Hint> = None;
            for hint in &hints {
                if best.is_none_or(|b| hint.weight > b.weight) {
                    best = Some(hint);
                }
            }
            register = best.map(|hint| hint.register);
        }
        if let Some(register) = register {
            units.insert(&register.units());
        }
    }
    units
}

/// A free register that is no other argument's, for a value that feeds a block argument but
/// cannot have that argument's register.
///
/// The edge copies the arguments' registers in parallel. Defined in the register of another
/// argument, the value has to leave it before that argument is written; when that argument's value
/// is still live in the register this one wants, the two form a cycle, and a swap of three moves
/// replaces two. A preference among free registers only: None leaves the choice to `take_register`.
fn free_beside_arguments(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
    register_class: RegisterClass,
    avoid_units: &RegisterUnits,
) -> Option<Register> {
    let units = argument_units(cx, ctx, result);
    if units.is_empty() {
        return None;
    }
    let both = avoid_units.union(&units);
    let register = available_from_class(
        &state.assigned_units,
        register_class,
        &both,
        ctx.cheaper_registers.get(&register_class).copied(),
    )?;
    if clobbered(&both, register) {
        None
    } else {
        Some(register)
    }
}

/// Whether some register of the class is outside `avoid_units`.
///
/// A result living across a call that clobbers every register of its class, as SysV does all XMM
/// registers, is spilled whichever it takes: copying it out of a clobbered register into another
/// gains nothing.
fn survivor_exists(avoid_units: &RegisterUnits, register_class: RegisterClass) -> bool {
    register_class
        .members()
        .any(|register| !clobbered(avoid_units, register))
}

/// Keep placements out of these units, including occupied units given up during
/// the hold. Restore the previous masks on release so holds can nest.
fn hold(state: &mut RegAllocState, units: RegisterUnits) -> (RegisterUnits, RegisterUnits) {
    let previous = (state.held_units, state.held_free);
    let new = units.without(&state.held_units);
    let free = new.without(&state.assigned_units);
    state.assigned_units.insert(&free);
    state.held_units.insert(&new);
    state.held_free.insert(&free);
    previous
}

fn release(state: &mut RegAllocState, (units, free): (RegisterUnits, RegisterUnits)) {
    state.assigned_units = state
        .assigned_units
        .without(&state.held_free.without(&free));
    state.held_units = units;
    state.held_free = free;
}

/// The value naming `value`'s register right now.
///
/// Inside a block that may be a reload or rematerialization rather than the pre-regalloc value
/// itself. None means the value is in its stack slot or can be rematerialized from its definition.
fn current_value(ctx: &RegAllocContext, state: &RegAllocState, value: ValueId) -> Option<ValueId> {
    state.current.get(&origin(ctx, value)).copied()
}

/// Point `operand` at the value that holds it in a register right now.
///
/// Mutates the operand if the current holder differs from the original value. The register is
/// None for a state value, which has none, and for a value that currently exists only in its
/// stack slot or defining recipe.
fn remap_operand(
    env: &mut Env,
    state: &RegAllocState,
    operand: OperandId,
) -> (ValueId, Option<Register>) {
    let operand_value = value_of_operand(env.cx, operand);
    match &env.cx.value(operand_value).ty {
        Type::State => return (operand_value, None),
        Type::Register(fixed) if env.ctx.unallocatable_modeled.contains(&fixed.register) => {
            // Never allocated, so never moved: the stack pointer a dynamic alloca subtracts from
            // is where its definition put it.
            return (operand_value, Some(fixed.register));
        }
        _ => {}
    }
    let Some(current) = current_value(&env.ctx, state, operand_value) else {
        return (operand_value, None);
    };
    if current != operand_value {
        env.cx.set_operand(operand, Some(current));
    }
    (current, Some(get_register(env.cx, current)))
}

/// Place a repeated fixed-register read just once. For a tail jump that
/// passes its target as an argument the two operands must follow the same
/// copy or reload. Restore the later read after pinning the earlier one.
fn duplicate_fixed_operands(
    cx: &mut Context,
    operands: &[OperandId],
    constraints: &[Option<Type>],
    last_uses: &mut OrderedSet<OperandId>,
) -> Vec<(OperandId, OperandId)> {
    let mut first = crate::hash::HashMap::default();
    let mut duplicates = Vec::new();
    for (&operand, constraint) in operands.iter().zip(constraints) {
        let Some(Type::Register(fixed)) = constraint else {
            continue;
        };
        let earlier = *first.entry(fixed.register).or_insert(operand);
        if earlier == operand || cx.operand(earlier).value != cx.operand(operand).value {
            continue;
        }
        if last_uses.remove(&operand) {
            last_uses.insert(earlier);
        }
        cx.set_operand(operand, None);
        duplicates.push((operand, earlier));
    }
    duplicates
}

/// Pass 1: Pin fixed registers and tied operands.
#[allow(clippy::too_many_arguments)]
fn pin_fixed_and_tied(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    operands: &[OperandId],
    results: &[ValueId],
    constraints: &[Option<Type>],
    num_constraints: usize,
    pinned: &mut ValueSet,
    last_uses: &mut OrderedSet<OperandId>,
    early_fixed_ties: &[(usize, Register)],
    exclusive_units: RegisterUnits,
    fixed_result_units: RegisterUnits,
) {
    let mut fixed_units = RegisterUnits::EMPTY;
    // A fixed result would displace a tied result assigned its register.
    let tie_units = exclusive_units.union(&fixed_result_units);
    // Fix the early-tied homes before choosing registers for any class-constrained ties using the
    // same value.
    let is_early = |index: usize| early_fixed_ties.iter().any(|&(i, _)| i == index);
    let indices = early_fixed_ties
        .iter()
        .map(|&(index, _)| index)
        .chain((0..num_constraints).filter(|&index| !is_early(index)));
    for index in indices {
        let operand = operands[index];
        let constraint = &constraints[index];
        if matches!(constraint, Some(Type::State)) {
            continue;
        }
        let Some(mut operand_value) = env.cx.operand(operand).value else {
            continue; // A duplicate cleared until its fixed register is pinned.
        };
        if is_arbitrary(env.cx, operand_value) {
            // Left to pass 2, which places a tied result.
            continue;
        }
        let (mut current_value, mut current_register) = remap_operand(env, state, operand);

        if let Some(Type::Register(expected)) = constraint {
            let expected_register = expected.register;
            if current_register == Some(expected_register) {
                fixed_units.insert(&expected_register.units());
                continue;
            }
            if !available(&state.assigned_units, expected_register) {
                if env.ctx.unallocatable_modeled.contains(&expected_register) {
                    continue;
                }
                // Fixed inputs form a parallel assignment, including DIV's implicit RAX/RDX
                // inputs, not just call arguments. Preserve a source occupying another input's
                // destination; its operand will remap or reload it when its own turn comes.
                let occupants = register_occupants(state, expected_register);
                let mut both: Vec<ValueId> =
                    occupants.iter().filter(|v| pinned.contains(v)).collect();
                if !both.is_empty() {
                    assert!(!fixed_units.intersects(&expected_register.units()));
                    both.sort_by_key(|v| env.ctx.value_order[v]);
                    for occupant in both {
                        if !try_preserve(env, state, occupant, operation, None) {
                            spill_value(env, state, occupant, operation);
                        }
                    }
                }
                let mut others: ValueSet = pinned.iter().collect();
                others.remove(&operand_value);
                displace_register(env, state, expected_register, operation, &others);
                assert!(available(&state.assigned_units, expected_register));
            }
            let Some(current_register_now) = current_register else {
                let original = origin(&env.ctx, operand_value);
                let reloaded = restore_value(env, state, original, operation, expected_register);
                env.cx.set_operand(operand, Some(reloaded));
                fixed_units.insert(&expected_register.units());
                continue;
            };
            let copy = copy_value(env, state, current_value, operation, None);
            // A fixed copy is its own origin, so it cannot match a later search
            // for readers of the original value.
            debug_assert_eq!(origin(&env.ctx, copy), copy);
            if last_uses.contains(&operand) {
                hand_over_last_use(
                    env,
                    state,
                    operand,
                    other_readers(env, operands, operand, current_value).next_back(),
                    (current_value, current_register_now),
                    last_uses,
                    None,
                );
            }
            env.cx.set_operand(operand, Some(copy));
            assign_register(env, state, copy, expected_register);
            // A value of its own, so a later operand's reload must not turn it out (DIV's
            // divisor, reloaded next to its RDX input).
            pinned.insert(copy);
            last_uses.insert(operand);
            fixed_units.insert(&expected_register.units());
            continue;
        }

        if let Some(Type::Class(input)) = constraint {
            let Some(tied_to) = tied_result_of(env.cx, operation, index) else {
                continue;
            };
            let mut last_use = last_uses.contains(&operand);

            // Decide early on register for tied result.
            let tied_result = results[tied_to];
            let Type::Class(tied_constraint) = env.cx.value(tied_result).ty.clone() else {
                panic!("a tied result in a register class")
            };
            // The tied result inherits this operand's register, so a result living across a call
            // constrains where the operand may sit too.
            let tied_avoid_units = avoid_units(env.cx, &env.ctx, state, tied_result)
                .union(&tied_chain_avoid_units(env.cx, state, tied_result));
            let local_avoid_units = loop_local_clobbers(&env.ctx, state, tied_avoid_units);
            let (mut desired, desired_weight) = desire(env.cx, &env.ctx, state, tied_result);
            if let Some(register) = desired
                && clobbered(&local_avoid_units.union(&tie_units), register)
            {
                desired = None;
            }
            // Commute when the other operand's register suits the tied result better: it holds
            // the desired register, or it dies here and can simply be overwritten where this
            // operand would need a copy. Also when this operand lives on and the other is a
            // constant in no register: rebuilt in the result's register, it needs no copy.
            let mut commuted = false;
            let mut rebuilt = false;
            for commutation in commutations(env, state, operation, index, desired, last_uses) {
                let other = if commutation.index0 == index {
                    Some(commutation.index1)
                } else if commutation.index1 == index {
                    Some(commutation.index0)
                } else {
                    None
                };
                let Some(other) = other else { continue };
                let other_operand = operands[other];
                let Some(other_value) = env.cx.operand(other_operand).value else {
                    continue;
                };
                let other_current = current_value_of(&env.ctx, state, other_value);
                let other_register = other_current.map(|v| get_register(env.cx, v));
                // Both operands the same value: there is nothing to swap.
                let same = origin(&env.ctx, other_value) == origin(&env.ctx, operand_value);
                if (!same && last_uses.contains(&other_operand))
                    && (other_register == desired
                        || (!(last_use
                            && tie_coalesces(
                                &env.ctx,
                                state,
                                &tied_constraint,
                                &local_avoid_units,
                                current_register,
                                desired,
                                desired_weight,
                            ))
                            && tie_coalesces(
                                &env.ctx,
                                state,
                                &tied_constraint,
                                &local_avoid_units,
                                other_register,
                                desired,
                                desired_weight,
                            )))
                {
                    commutation.commute(env.cx, operation);
                    if !last_use {
                        last_uses.remove(&other_operand);
                        last_uses.insert(operand);
                    }
                    commuted = true;
                    break;
                }
                if !same
                    && !last_use
                    && current_register.is_some()
                    && other_register.is_none()
                    && !is_arbitrary(env.cx, other_value)
                    && is_rematerializable(env.cx, origin(&env.ctx, other_value))
                {
                    commutation.commute(env.cx, operation);
                    // Last uses mark operands: the constant's moves with it, and the value now
                    // read in place keeps its register while the result's is chosen.
                    if last_uses.contains(&other_operand) {
                        last_uses.remove(&other_operand);
                        last_uses.insert(operand);
                    }
                    pinned.insert(current_value);
                    rebuilt = true;
                    break;
                }
                // Or a value that dies here and is only in its slot: it has to be reloaded
                // anyway, and reloaded into the result's register, it needs no copy either.
                if !same
                    && !last_use
                    && last_uses.contains(&other_operand)
                    && current_register.is_some()
                    && other_register.is_none()
                    && !is_arbitrary(env.cx, other_value)
                    && !is_rematerializable(env.cx, origin(&env.ctx, other_value))
                {
                    commutation.commute(env.cx, operation);
                    last_uses.remove(&other_operand);
                    last_uses.insert(operand);
                    pinned.insert(current_value);
                    rebuilt = true;
                    break;
                }
            }
            if commuted {
                // No need to update `value`, `current_register`, etc. as we immediately continue.
                continue;
            }
            // Other operands reading the same value. An early-clobber result overwrites its
            // register before they are read, so they need the value elsewhere: the tied operand
            // takes a copy.
            let shared: Vec<OperandId> = operands[..num_constraints]
                .iter()
                .copied()
                .filter(|&other| {
                    other != operand
                        && matches!(
                            constraints[env.cx.operand(other).number()],
                            Some(Type::Class(_) | Type::Register(_))
                        )
                        && env.cx.operand(other).value.is_some_and(|other| {
                            origin(&env.ctx, other) == origin(&env.ctx, operand_value)
                        })
                })
                .collect();
            if tied_constraint.early_clobber && !shared.is_empty() && last_use {
                last_uses.remove(&operand);
                last_uses.insert(*shared.last().unwrap());
                last_use = false;
            }
            if rebuilt {
                operand_value = value_of_operand(env.cx, operand);
                (current_value, current_register) = remap_operand(env, state, operand);
                assert!(current_register.is_none());
            }

            if last_use
                && current_register.is_none_or(|r| !clobbered(&tie_units, r))
                && tie_coalesces(
                    &env.ctx,
                    state,
                    &tied_constraint,
                    &local_avoid_units,
                    current_register,
                    desired,
                    desired_weight,
                )
            {
                // The result takes the operand's register over as-is.
                continue;
            }

            let mut current_register = current_register;
            if current_register.is_none()
                && (narrower(
                    env.cx,
                    origin(&env.ctx, operand_value),
                    Some(tied_constraint.class),
                ) || (tied_constraint.early_clobber && !shared.is_empty()))
            {
                // The operand reads a part of the value, the XMM register inside a YMM one:
                // restored whole first, it gives the tied register a copy of that part. Or other
                // operands read the value too and the result is written before they are read:
                // restored into the result's register it would be theirs as well, so it is
                // restored for them and copied for the tie.
                let original = origin(&env.ctx, operand_value);
                let Type::Class(original_type) = env.cx.value(original).ty.clone() else {
                    panic!("a class value")
                };
                let wanted = reload_class(env.cx, &env.ctx, original, original_type.class);
                let reload_register = take_register(
                    env,
                    state,
                    wanted,
                    operation,
                    pinned,
                    RegisterUnits::EMPTY,
                    0,
                    None,
                );
                current_value = restore_value(env, state, original, operation, reload_register);
                current_register = Some(reload_register);
                env.cx.set_operand(operand, Some(current_value));
                pinned.insert(current_value);
            }

            // Keep the next iteration's argument in its header register.
            // This operation still reads the old location, later readers
            // use a copy in a free register.
            if !last_use
                && shared.is_empty()
                && let Some(register) = current_register
                && desired == Some(register)
                && input.class.contains(register)
                && tied_constraint.class.contains(register)
                && !env.cx.has_trait(operation, &Trait::Clobbers)
                && !constraints
                    .iter()
                    .any(|c| matches!(c, Some(Type::Register(_))))
                && !narrower(
                    env.cx,
                    origin(&env.ctx, operand_value),
                    Some(tied_constraint.class),
                )
                && carried_back(env.cx, &env.ctx, state, tied_result, operand_value)
                && read_later_in_loop(env.cx, &env.ctx, state, origin(&env.ctx, operand_value))
                && try_preserve(env, state, origin(&env.ctx, operand_value), operation, None)
            {
                assign_register(env, state, tied_result, register);
                pinned.insert(tied_result);
                continue;
            }

            // Grab new or desired_register register and copy into.
            let mut copy_to_register = None;
            let held = hold(state, fixed_result_units);
            if let Some(register) = desired {
                let mut keep = pinned.clone();
                for &other in operands.iter() {
                    if let Some(value) = env.cx.operand(other).value {
                        keep.insert(origin(&env.ctx, value));
                    }
                }
                claim_desired(env, state, operation, tied_result, register, &keep);
            }
            if let Some(register) = desired
                && available(&state.assigned_units, register)
            {
                copy_to_register = Some(register);
            }
            let copy_to_register = match copy_to_register {
                Some(register) => register,
                None => {
                    let distance = next_use_distance(&state.next_uses, tied_result);
                    take_register(
                        env,
                        state,
                        tied_constraint.class,
                        operation,
                        pinned,
                        tied_avoid_units,
                        distance,
                        None,
                    )
                }
            };

            release(state, held);

            let Some(current_register) = current_register else {
                // Only in memory: the reload lands in the register the tied result wants
                // straight away, so no copy is needed on top.
                let original = origin(&env.ctx, operand_value);
                let reloaded = restore_value(env, state, original, operation, copy_to_register);
                env.cx.set_operand(operand, Some(reloaded));
                last_uses.insert(operand);
                continue;
            };

            let copy = copy_value(
                env,
                state,
                current_value,
                operation,
                Some(tied_constraint.class),
            );
            if last_use {
                // Only the register operands in shared count for this tie.
                hand_over_last_use(
                    env,
                    state,
                    operand,
                    shared.last().copied(),
                    (current_value, current_register),
                    last_uses,
                    None,
                );
            }
            env.cx.set_operand(operand, Some(copy));
            read_copy_whole(env.cx, operation, operand, copy);
            assign_register(env, state, copy, copy_to_register);
            last_uses.insert(operand);
            continue;
        }
    }
}

/// The ways to commute `operation`, one that puts an operand dying in the desired register in
/// place of the tied operand `index` first. A fused multiply-add can exchange its tied factor for
/// the other factor or for the addend: if both die here, overwriting the factor needs no copy
/// either, but the sum then leaves the register the loop carries it in.
fn commutations(
    env: &Env,
    state: &RegAllocState,
    operation: OperationId,
    index: usize,
    desired: Option<Register>,
    last_uses: &OrderedSet<OperandId>,
) -> Vec<CommutationInfo> {
    let commutations = hooks::can_commute(env.cx, operation);
    if desired.is_none() || commutations.len() < 2 {
        return commutations;
    }
    let (mut ordered, others): (Vec<_>, Vec<_>) = commutations.into_iter().partition(|info| {
        let other = if info.index0 == index {
            info.index1
        } else if info.index1 == index {
            info.index0
        } else {
            return false;
        };
        let operand = env.cx.operation(operation).operands()[other];
        last_uses.contains(&operand)
            && current_value_of(&env.ctx, state, value_of_operand(env.cx, operand))
                .is_some_and(|current| Some(get_register(env.cx, current)) == desired)
    });
    ordered.extend(others);
    ordered
}

fn current_value_of(
    ctx: &RegAllocContext,
    state: &RegAllocState,
    value: ValueId,
) -> Option<ValueId> {
    current_value(ctx, state, value)
}

/// Place the result tied to an operand that reads an ARBITRARY value.
///
/// The operand has no register; it reads whatever the result's register holds, so the result is
/// placed as if the operation made it from nothing.
fn place_arbitrary_tie(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    result: ValueId,
    pinned: &mut ValueSet,
    forbidden: RegisterUnits,
) {
    let Type::Class(constraint) = env.cx.value(result).ty.clone() else {
        panic!("a class result")
    };
    let avoid = avoid_units(env.cx, &env.ctx, state, result);
    let mut register = desired_register(env.cx, &env.ctx, state, result);
    let held = hold(state, forbidden);
    if register.is_none_or(|r| clobbered(&avoid, r) || !available(&state.assigned_units, r)) {
        let distance = next_use_distance(&state.next_uses, result);
        register = Some(take_register(
            env,
            state,
            constraint.class,
            operation,
            pinned,
            avoid,
            distance,
            None,
        ));
    }
    release(state, held);
    assign_register(env, state, result, register.unwrap());
    pinned.insert(result);
}

/// Pass 2: Resolve remaining operands, free last uses.
///
/// The operation reads all its operands at once, so a register given up by a last use is not free
/// until every operand is in place: a reload made for a later operand goes in front of the
/// operation and would overwrite it. The frees are collected and done after the loop, once nothing
/// else is placed. A tied operand is the exception, its register passes straight to the result --
/// which is then pinned, so that a later reload cannot turn it out either.
///
/// Returns the dying operands with the registers they gave up, in operand order, for the results
/// to prefer. With `keep_dying` the caller frees them, after placing early-clobber results, which
/// must not take them.
#[allow(clippy::too_many_arguments)]
fn resolve_operands(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    operands: &[OperandId],
    results: &[ValueId],
    constraints: &[Option<Type>],
    num_constraints: usize,
    pinned: &mut ValueSet,
    last_uses: &mut OrderedSet<OperandId>,
    keep_dying: bool,
    exclusive_units: RegisterUnits,
    fixed_result_units: RegisterUnits,
) -> Vec<(ValueId, Register)> {
    let mut dying: Vec<(ValueId, Register)> = Vec::new();
    // Values whose register a tied operand at its last use passed to the result, by origin:
    // another operand reading the same value reads that register before the operation writes it.
    let mut handed_over: crate::hash::HashMap<ValueId, ValueId> = crate::hash::HashMap::default();
    for index in 0..num_constraints {
        let operand = operands[index];
        let constraint = &constraints[index];
        let operand_value = value_of_operand(env.cx, operand);
        if !handed_over.is_empty()
            && let Some(Type::Class(class)) = constraint
            && let Some(&holder) = handed_over.get(&origin(&env.ctx, operand_value))
            && tied_result_of(env.cx, operation, index).is_none()
        {
            env.cx.set_operand(operand, Some(holder));
            let register = assigned_register(env.cx, holder).expect("a register");
            if !class.class.contains(register) {
                // A copy in front of the operation, which still reads the register before the
                // result overwrites it.
                let copy = copy_into_class(
                    env,
                    state,
                    operation,
                    operands,
                    operand,
                    holder,
                    register,
                    class.class,
                    pinned,
                    last_uses,
                    &mut dying,
                );
                dying.push(copy);
            }
            continue;
        }
        // A fixed operand can still read the register handed to the tied result.
        if !handed_over.is_empty()
            && let Some(Type::Register(fixed)) = constraint
            && let Some(&holder) = handed_over.get(&origin(&env.ctx, operand_value))
            && get_register(env.cx, holder) == fixed.register
        {
            env.cx.set_operand(operand, Some(holder));
            continue;
        }
        if is_arbitrary(env.cx, operand_value) {
            if let Some(Type::Class(_)) = constraint
                && let Some(tied_to) = tied_result_of(env.cx, operation, index)
            {
                place_arbitrary_tie(
                    env,
                    state,
                    operation,
                    results[tied_to],
                    pinned,
                    exclusive_units.union(&fixed_result_units),
                );
            }
            continue;
        }
        if matches!(constraint, Some(Type::Class(_)))
            && let Some(tie) = tied_result_of(env.cx, operation, index)
            && pinned.contains(&results[tie])
        {
            // Pass one assigned the carried result. Remapping the input
            // now would read the preserved copy instead.
            continue;
        }
        let (mut current_value, mut current_register) = remap_operand(env, state, operand);

        if let Some(Type::Register(expected)) = constraint {
            // Should already be resolved by the first pass.
            assert_eq!(current_register, Some(expected.register));
            if last_uses.contains(&operand) {
                if env
                    .ctx
                    .unallocatable_modeled
                    .contains(&current_register.unwrap())
                {
                    continue;
                }
                dying.push((current_value, current_register.unwrap()));
            }
            continue;
        }

        if let Some(Type::Class(class)) = constraint {
            let register_class = class.class;
            let tied = tied_result_of(env.cx, operation, index);
            let mut avoid = exclusive_units;
            let mut held = None;
            if tied.is_some() && !fixed_result_units.is_empty() {
                avoid.insert(&fixed_result_units);
                held = Some(hold(state, fixed_result_units));
            }
            match current_register {
                None => {
                    let original = origin(&env.ctx, operand_value);
                    let wanted = reload_class(env.cx, &env.ctx, original, register_class);
                    let reload_register = take_register(
                        env,
                        state,
                        wanted,
                        operation,
                        pinned,
                        RegisterUnits::EMPTY,
                        0,
                        None,
                    );
                    let reloaded = restore_value(env, state, original, operation, reload_register);
                    env.cx.set_operand(operand, Some(reloaded));
                    current_value = reloaded;
                    current_register = Some(reload_register);
                }
                Some(register)
                    if !register_class.contains(register) || clobbered(&avoid, register) =>
                {
                    let (value, register) = copy_into_class(
                        env,
                        state,
                        operation,
                        operands,
                        operand,
                        current_value,
                        register,
                        register_class,
                        pinned,
                        last_uses,
                        &mut dying,
                    );
                    current_value = value;
                    current_register = Some(register);
                }
                _ => {}
            }
            if let Some(held) = held {
                release(state, held);
            }
            let register = current_register.unwrap();

            let Some(tied_to) = tied else {
                if last_uses.contains(&operand)
                    && !env.ctx.unallocatable_modeled.contains(&register)
                {
                    dying.push((current_value, register));
                }
                continue;
            };
            let tied_result = results[tied_to];
            let Type::Class(tied_constraint) = env.cx.value(tied_result).ty.clone() else {
                panic!("a tied result in a register class")
            };
            let mut register = register;
            if narrower(
                env.cx,
                origin(&env.ctx, operand_value),
                Some(tied_constraint.class),
            ) {
                // The operand reads a part of its value, the XMM register inside a YMM one: the
                // tied result starts from a copy of that part.
                let (value, copied) = copy_into_class(
                    env,
                    state,
                    operation,
                    operands,
                    operand,
                    current_value,
                    register,
                    tied_constraint.class,
                    pinned,
                    last_uses,
                    &mut dying,
                );
                current_value = value;
                register = copied;
            }
            if last_uses.contains(&operand) {
                free_register(&env.ctx, state, current_value, register);
                handed_over.insert(origin(&env.ctx, operand_value), current_value);
            }
            // Immediate allocate register to tied result.
            assign_register(env, state, tied_result, register);
            pinned.insert(tied_result);
            continue;
        }
    }

    if !keep_dying {
        for &(value, register) in &dying {
            free_register(&env.ctx, state, value, register);
        }
    }
    dying
}

/// Only pending instructions in this loop need a preservation register.
/// The cursor follows the original schedule, excluding inserted copies.
fn read_later_in_loop(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    argument: ValueId,
) -> bool {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let members = &ctx.loop_members[&flow.loops.node_to_loop[&state.block]];
    let cursor = &state.next_uses;
    for &id in cx.value(argument).uses() {
        let OperandOwner::Operation(owner) = cx.operand(id).owner else {
            continue;
        };
        let Some(block) = cx.operation(owner).block else {
            continue;
        };
        if block == state.block {
            if cursor
                .block_positions()
                .get(&owner)
                .is_some_and(|&at| at > cursor.position)
            {
                return true;
            }
        } else if members.contains(&block) && !ctx.allocated_blocks.contains(&block) {
            return true;
        }
    }
    false
}

/// Whether `result` flows back into `dying`, an argument of the header of the loop being
/// allocated, through the loop's block arguments.
///
/// Then `result` is the argument's next round, and taking its register saves the copy on the back
/// edge, as `loop_local_clobbers` lets a desired register do: a clobber after the loop costs one
/// preservation at the exit instead.
fn carried_back(
    cx: &Context,
    ctx: &RegAllocContext,
    state: &RegAllocState,
    result: ValueId,
    dying: ValueId,
) -> bool {
    let Some(flow) = &ctx.flow else { return false };
    let loop_id = flow.loops.node_to_loop[&state.block];
    let argument = origin(ctx, dying);
    let loop_data = &flow.loops.loops[loop_id.0];
    if loop_data.depth == 0
        || cx.value(argument).owner != crate::ir::ValueProducer::Block(flow.loops.header(loop_id))
    {
        return false;
    }
    let members = &ctx.loop_members[&loop_id];
    let mut pending = vec![result];
    let mut seen: ValueSet = [result].into_iter().collect();
    while let Some(value) = pending.pop() {
        for &use_ in cx.value(value).uses() {
            let OperandOwner::Edge(edge) = cx.operand(use_).owner else {
                continue;
            };
            let dest = cx.edge(edge).dest;
            if !members.contains(&dest) {
                continue;
            }
            let target = cx.block(dest).arguments()[cx.operand(use_).number()];
            if target == argument {
                return true;
            }
            if !seen.contains(&target) && seen.len() < 32 {
                seen.insert(target);
                pending.push(target);
            }
        }
    }
    false
}

/// Move an old carried value to its home before defining its successor.
fn move_carried_value(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    result: ValueId,
    register: Register,
) -> bool {
    let Some(flow) = env.ctx.flow.clone() else {
        return false;
    };
    if flow.loops.loops[flow.loops.node_to_loop[&state.block].0].depth == 0 {
        return false;
    }
    let Some(occupant) = register_occupant(state, register) else {
        return false;
    };
    let uses: Vec<OperandId> = env.cx.value(result).uses().to_vec();
    for use_ in uses {
        let OperandOwner::Edge(edge) = env.cx.operand(use_).owner else {
            continue;
        };
        let dest = env.cx.edge(edge).dest;
        let loop_id: LoopId = flow.loops.node_to_loop[&dest];
        if flow.loops.loops[loop_id.0].depth == 0
            || flow.loops.header(loop_id) != dest
            || !env.ctx.loop_members[&loop_id].contains(&env.cx.edge(edge).source)
        {
            continue;
        }
        let number = env.cx.operand(use_).number();
        let argument_here = env.cx.block(dest).arguments()[number];
        let Some(boundary) = env.ctx.entry_states.get(&dest) else {
            continue;
        };
        if boundary.register.get(&argument_here) != Some(&register) {
            continue;
        }
        if edge_weight(env.cx, &env.ctx, edge) < 0.5 * weight(&env.ctx, state.block) {
            continue;
        }
        let incoming_operands: Vec<OperandId> = env.cx.edge(edge).operands().to_vec();
        let arguments: Vec<ValueId> = env.cx.block(dest).arguments().to_vec();
        for (incoming, argument) in incoming_operands.into_iter().zip(arguments) {
            // (An operand for an allocator-added parameter has no value yet.)
            let Some(incoming_value) = env.cx.operand(incoming).value else {
                continue;
            };
            if origin(&env.ctx, incoming_value) != occupant {
                continue;
            }
            let target = env
                .ctx
                .entry_states
                .get(&dest)
                .and_then(|b| b.register.get(&argument))
                .copied();
            if let Some(target) = target
                && !clobbered(&state.next_uses.lookahead(occupant).may_clobber, target)
                && try_preserve(env, state, occupant, operation, Some(target))
            {
                return true;
            }
        }
    }
    false
}

/// Empty the register `result` wants where that costs nothing.
///
/// An old carried value in it moves to its own header register (`move_carried_value`).
/// Occupants with a valid slot, or that a clobber evicts before their next use anyway, are
/// displaced: their register is worth more to a result that otherwise needs a copy on the back
/// edge.
fn claim_desired(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    result: ValueId,
    register: Register,
    pinned: &ValueSet,
) {
    if available(&state.assigned_units, register) || clobbered(&state.held_units, register) {
        return;
    }
    move_carried_value(env, state, operation, result, register);
    let occupants = register_occupants(state, register);
    if occupants.is_empty() || occupants.iter().any(|v| pinned.contains(&v)) {
        return;
    }
    let mut stored: Vec<ValueId> = occupants
        .iter()
        .filter(|&v| only_stored_ahead(env, state, v))
        .collect();
    if occupants
        .iter()
        .all(|v| stored.contains(&v) || state.in_memory.contains(&v) || doomed(state, v))
    {
        stored.sort_by_key(|v| env.ctx.value_order[v]);
        for value in stored {
            // Its slot is all that is left to fill: a copy elsewhere would only take another
            // register to the back edge.
            spill_value(env, state, value, operation);
        }
        displace_register(env, state, register, operation, pinned);
    }
}

/// Whether all `value` still has to do in its loop is fill a slot.
///
/// No instruction of this loop reads it any more; the back edge passes it, possibly through a
/// jump-only block, to a header argument demoted to memory, into the slot it shares with the
/// value. That store is due either way: made where its register is wanted, it frees the register
/// early, while at the edge the value would hold it to the end of the round. Edges that leave the
/// loop may still read the register; they reload instead, as rarely as they run.
fn only_stored_ahead(env: &Env, state: &RegAllocState, value: ValueId) -> bool {
    let Some(flow) = env.ctx.flow.as_ref() else {
        return false;
    };
    if state.in_memory.contains(&value) || is_rematerializable(env.cx, value) {
        return false;
    }
    let cursor = &state.next_uses;
    if cursor.lookahead(value).next_use < cursor.remaining() {
        return false;
    }
    let Some(&loop_id) = flow.loops.node_to_loop.get(&state.block) else {
        return false;
    };
    if flow.loops.loops[loop_id.0].depth == 0 {
        return false;
    }
    let members = &env.ctx.loop_members[&loop_id];
    let mut stored = false;
    for &edge in env.cx.block(state.block).outgoing() {
        match stored_on(env.cx, &env.ctx, edge, value, members, 1) {
            None => return false,
            Some(on_edge) => stored |= on_edge,
        }
    }
    stored
}

/// Whether `edge` and the jump-only blocks after it, at most `depth`, store `value` into its
/// slot, or None if one of them needs its register.
///
/// An edge that leaves the loop of `members` needs nothing here. Within the loop, `value` may
/// only pass to header arguments demoted into its slot.
fn stored_on(
    cx: &Context,
    ctx: &RegAllocContext,
    edge: EdgeId,
    value: ValueId,
    members: &LoopRegion<BlockId>,
    depth: usize,
) -> Option<bool> {
    let dest = cx.edge(edge).dest;
    if !members.contains(&dest) {
        return Some(false);
    }
    if cx
        .edge(edge)
        .operands()
        .iter()
        .any(|&operand| cx.operand(operand).value == Some(value))
    {
        return None;
    }
    let leader = |v: ValueId| ctx.spill_leader.get(&v).copied().unwrap_or(v);
    let mut stored = false;
    for transfer in ctx.pending_transfers.get(&edge).into_iter().flatten() {
        if transfer.source == value {
            if leader(transfer.target) != leader(value) {
                return None;
            }
            stored = true;
        }
    }
    if !ctx.liveness[&dest].live_in.contains(value) {
        return Some(stored);
    }
    if depth == 0 || cx.block(dest).operations().len() != 1 {
        return None;
    }
    let terminator = cx.block(dest).operations()[0];
    if cx
        .operation(terminator)
        .operands()
        .iter()
        .any(|&operand| cx.operand(operand).value == Some(value))
    {
        return None;
    }
    for &out in cx.block(dest).outgoing() {
        stored |= stored_on(cx, ctx, out, value, members, depth - 1)?;
    }
    Some(stored)
}

/// Pass 3: Assign registers to results.
///
/// A class result takes its wish if that register is free, then a register an operand of this
/// operation just died in, then whatever is free. Reusing a dying input's register is what a
/// two-address instruction would have forced; doing it by preference keeps a loop-carried value in
/// one register across `x = x + 1` written as a three-address LEA, so the back edge needs no move,
/// and leaves such an LEA in the shape a peephole can turn back into an add.
fn assign_results(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    results: &[ValueId],
    pinned: &mut ValueSet,
    vacated: &[(ValueId, Register)],
) {
    for &result in results {
        match env.cx.value(result).ty.clone() {
            Type::Register(fixed) => {
                let register = fixed.register;
                if !available(&state.assigned_units, register) {
                    if env.ctx.unallocatable_modeled.contains(&register) {
                        continue;
                    }
                    // The operation is about to overwrite the register anyway, so whoever is in
                    // it has to go somewhere. Reading it as an operand is fine: the store goes in
                    // front of the operation.
                    displace_register(env, state, register, operation, &ValueSet::new());
                }
                assign_register(env, state, result, register);
                // Not to be claimed by a class result of the operation after it.
                pinned.insert(result);
            }
            Type::Class(result_type) => {
                let result_index = env.cx.value(result).number();
                if tied_operand_of(env.cx, operation, result_index).is_some() {
                    // Should already be assigned.
                    let register = result_type.assigned.expect("a tied result was assigned");
                    for unit in register.units().iter_units() {
                        assert_eq!(state.regunit2value[unit], Some(result));
                    }
                    continue;
                }

                // A value that stays live across a call has to survive in a callee-saved
                // register, so ignore a desired register the callee would trash.
                let mut avoid = avoid_units(env.cx, &env.ctx, state, result)
                    .union(&tied_chain_avoid_units(env.cx, state, result));
                let desired = desired_register(env.cx, &env.ctx, state, result);
                let can_use_desired = desired
                    .is_some_and(|d| !clobbered(&loop_local_clobbers(&env.ctx, state, avoid), d));
                if can_use_desired {
                    claim_desired(env, state, operation, result, desired.unwrap(), pinned);
                }
                avoid = fallback_clobbers(&env.ctx, state, result, result_type.class, avoid);
                // An operand's register that is another argument's home is
                // no reuse: the edge would have to move this value out before the other one can
                // go in.
                let beside = if !vacated.is_empty() {
                    argument_units(env.cx, &env.ctx, result)
                } else {
                    RegisterUnits::EMPTY
                };
                // A carried operand can save the copy back into its header
                // argument. Keep the first other usable register as fallback.
                let mut reuse = None;
                for &(vacated_value, vacated_register) in vacated {
                    if !result_type.class.contains(vacated_register)
                        || clobbered(&beside, vacated_register)
                        || !available(&state.assigned_units, vacated_register)
                    {
                        continue;
                    }
                    if carried_back(env.cx, &env.ctx, state, result, vacated_value) {
                        if !clobbered(
                            &loop_local_clobbers(&env.ctx, state, avoid),
                            vacated_register,
                        ) {
                            reuse = Some(vacated_register);
                            break;
                        }
                    } else if reuse.is_none() && !clobbered(&avoid, vacated_register) {
                        reuse = Some(vacated_register);
                    }
                }
                let register =
                    if can_use_desired && available(&state.assigned_units, desired.unwrap()) {
                        desired.unwrap()
                    } else if let Some(reuse) = reuse {
                        reuse
                    } else if let Some(register) = free_beside_arguments(
                        env.cx,
                        &env.ctx,
                        state,
                        result,
                        result_type.class,
                        &avoid,
                    ) {
                        register
                    } else {
                        let distance = next_use_distance(&state.next_uses, result);
                        let loop_id = env
                            .ctx
                            .loop_rematerialization
                            .get(&result)
                            .and_then(|m| m.keys().next());
                        take_register(
                            env,
                            state,
                            result_type.class,
                            operation,
                            pinned,
                            avoid,
                            distance,
                            loop_id,
                        )
                    };
                assign_register(env, state, result, register);
                pinned.insert(result);
            }
            _ => {}
        }
    }
}

/// `assign_results()` of `results` in none of the registers that the clobbers of
/// `operation` or the `fixed` results still to be placed write. A call's results come back after
/// its clobbers, in any of their registers; those of inline assembly are written beside them.
fn reserved_assign(
    env: &mut Env,
    state: &mut RegAllocState,
    operation: OperationId,
    results: &[ValueId],
    pinned: &mut ValueSet,
    vacated: &[(ValueId, Register)],
    fixed: &[ValueId],
) {
    if results.is_empty() {
        return;
    }
    let is_call =
        crate::x86::extension_analysis::opcode_of(env.cx, operation).is_some_and(|opcode| {
            opcode
                .info()
                .has_trait(crate::x86::instructions::traits::IS_CALL)
        });
    let mut units = if is_call {
        RegisterUnits::EMPTY
    } else {
        crate::scheduler::normal::clobbered_register_units(env.cx, operation)
    };
    for &result in fixed {
        let Type::Register(constraint) = &env.cx.value(result).ty else {
            panic!("a fixed register result");
        };
        units.insert(&constraint.register.units());
    }
    let held = hold(state, units);
    assign_results(env, state, operation, results, pinned, vacated);
    release(state, held);
}

pub(super) fn allocate_operation(
    env: &mut Env,
    state: &mut RegAllocState,
    last_uses: &mut OrderedSet<OperandId>,
    operation: OperationId,
) {
    let operands: Vec<OperandId> = env.cx.operation(operation).operands().to_vec();
    let mut results: Vec<ValueId> = env.cx.operation(operation).results().to_vec();
    let constraints = constraints_of(env.cx, operation).to_vec();
    let num_constraints = constraints.len();
    assert!(num_constraints <= operands.len());

    if env.cx.opcode(operation) == crate::mir::GenericOp::Arbitrary.id()
        && crate::mir::state::is_arbitrary(env.cx, env.cx.operation(operation).results()[0])
    {
        // Uncommitted: never live, so it gets no register.
        return;
    }

    // Values this operation reads or defines, whose registers must survive until it has run:
    // making room for one operand must not evict another.
    let mut pinned: ValueSet = ValueSet::new();
    for &operand in &operands[..num_constraints] {
        let operand_value = value_of_operand(env.cx, operand);
        if matches!(env.cx.value(operand_value).ty, Type::State) {
            continue;
        }
        pinned.insert(origin(&env.ctx, operand_value));
    }

    // Inline assembly may overwrite its explicit clobbers at any time. Only
    // fixed operands and results may use them. Calls read their operands first.
    let clobbers = crate::mir::verify_registers::non_call_clobbers(env.cx, operation);
    let mut fixed_result_units = RegisterUnits::EMPTY;
    for &result in &results {
        if let Type::Register(fixed) = &env.cx.value(result).ty {
            fixed_result_units.insert(&fixed.register.units());
        }
    }
    let whole = if clobbers.is_empty() {
        None
    } else {
        let mut fixed_operand_units = RegisterUnits::EMPTY;
        for constraint in &constraints {
            if let Some(Type::Register(fixed)) = constraint {
                fixed_operand_units.insert(&fixed.register.units());
            }
        }
        Some(hold(
            state,
            clobbers
                .without(&fixed_operand_units)
                .without(&fixed_result_units),
        ))
    };

    let mut fixed_early: Vec<ValueId> = Vec::new();
    let mut early_fixed_ties: Vec<(usize, Register)> = Vec::new();
    let mut early: Vec<ValueId> = Vec::new();
    for &result in &results {
        match &env.cx.value(result).ty {
            Type::Register(fixed) if fixed.early_clobber => {
                match fixed_early_tie(env.cx, operation, env.cx.value(result).number()) {
                    Some(tied)
                        if !is_arbitrary(env.cx, value_of_operand(env.cx, operands[tied])) =>
                    {
                        early_fixed_ties.push((tied, fixed.register));
                    }
                    _ => fixed_early.push(result),
                }
            }
            Type::Class(class)
                if class.early_clobber
                    && tied_operand_of(env.cx, operation, env.cx.value(result).number())
                        .is_none() =>
            {
                early.push(result);
            }
            _ => {}
        }
    }
    let mut exclusive_units = clobbers;
    for (_, register) in &early_fixed_ties {
        exclusive_units.insert(&register.units());
    }
    if !fixed_early.is_empty() {
        // Reserve these registers before placing any inputs. If an input already holds one,
        // preserve or spill it and resolve its new location below.
        assign_results(env, state, operation, &fixed_early, &mut pinned, &[]);
        for &result in &fixed_early {
            pinned.insert(result);
        }
    }

    let duplicates = duplicate_fixed_operands(
        env.cx,
        &operands,
        &constraints[..num_constraints],
        last_uses,
    );
    pin_fixed_and_tied(
        env,
        state,
        operation,
        &operands,
        &results,
        &constraints,
        num_constraints,
        &mut pinned,
        last_uses,
        &early_fixed_ties,
        exclusive_units,
        fixed_result_units,
    );
    for (duplicate, earlier) in duplicates {
        env.cx.set_operand(duplicate, env.cx.operand(earlier).value);
    }
    // A commutation or a copy of part of a value changed the constraints in place.
    let constraints = constraints_of(env.cx, operation).to_vec();
    let vacated = resolve_operands(
        env,
        state,
        operation,
        &operands,
        &results,
        &constraints,
        num_constraints,
        &mut pinned,
        last_uses,
        !early.is_empty(),
        exclusive_units,
        fixed_result_units,
    );
    if !fixed_early.is_empty() || !early.is_empty() {
        results.retain(|r| !fixed_early.contains(r) && !early.contains(r));
    }
    let (fixed, others): (Vec<ValueId>, Vec<ValueId>) = results
        .iter()
        .partition(|&&r| matches!(env.cx.value(r).ty, Type::Register(_)));
    if !early.is_empty() {
        // Written before the operands are read: placed while every operand still holds its
        // register, and none reused. Not in a register a later fixed result or a clobber of
        // this operation takes either (`={dx},=&r` of inline assembly around cpuid).
        reserved_assign(env, state, operation, &early, &mut pinned, &[], &fixed);
        for &(value, register) in &vacated {
            free_register(&env.ctx, state, value, register);
        }
    }
    // A fixed result writes its register whatever holds it, so it goes first, and the others
    // take neither its register nor a clobbered one: a class result there would be displaced by
    // a copy in front of the operation, which reads it before it is defined, or overwritten.
    assign_results(env, state, operation, &fixed, &mut pinned, &vacated);
    reserved_assign(env, state, operation, &others, &mut pinned, &vacated, &[]);

    if let Some(held) = whole {
        release(state, held);
    }

    // Free unused registers.
    let all_results: Vec<ValueId> = env.cx.operation(operation).results().to_vec();
    for result in all_results {
        maybe_free_unused_value(env, state, result);
    }

    if env.cx.has_trait(operation, &Trait::Clobbers) {
        spill_across_call(env, state, operation);
    }
}

/// The predecessors with a completed exit state, in edge order including parallel edges.
fn allocated_edges<'a>(
    cx: &'a Context,
    ctx: &'a RegAllocContext,
    block: BlockId,
) -> impl Iterator<Item = (EdgeId, &'a AllocState)> {
    cx.block(block)
        .incoming()
        .iter()
        .filter_map(move |&edge| Some((edge, ctx.exit_states.get(&cx.edge(edge).source)?)))
}

/// Resolve a block argument through each edge's operand. Unit-only queries
/// use the same walk without computing frequencies or allocating a map.
pub(super) fn arrival_registers(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    value: ValueId,
    mut visit: impl FnMut(EdgeId, Register),
) {
    let argument = (owner_block(cx, value) == Some(block)).then(|| cx.value(value).number());
    for (edge, boundary) in allocated_edges(cx, ctx, block) {
        let incoming = argument.map_or(value, |index| {
            value_of_operand(cx, cx.edge(edge).operands()[index])
        });
        if let Some(&register) = boundary.register.get(&incoming) {
            visit(edge, register);
        }
    }
}

pub(super) fn arrivals(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    value: ValueId,
) -> super::ordered::OrderedMap<Register, f64> {
    let mut weights = super::ordered::OrderedMap::new();
    arrival_registers(cx, ctx, block, value, |edge, register| {
        let w = weights.get(&register).copied().unwrap_or(0.0) + edge_weight(cx, ctx, edge);
        weights.insert(register, w);
    });
    weights
}

/// Whether the join of `argument` will give `register` to another of its arguments.
///
/// Moving several join arguments independently to their header homes can turn their existing
/// incoming placement into a register permutation, so a register another argument is expected in
/// is not claimed for a backedge hint. An edge that brings another argument there while the join
/// holds that argument elsewhere does not count: it costs its own transfer whatever `argument`
/// gets, and among the hundreds of edges into the latch of an interpreter's dispatch loop there
/// always is one. The claims are kept until another block is allocated: every definition in
/// front of the join asks.
fn join_register_conflicts(
    cx: &Context,
    ctx: &RegAllocContext,
    argument: ValueId,
    register: Register,
) -> bool {
    let block = owner_block(cx, argument).expect("a block argument");
    if experiment(ctx, "join-hint-any-edge") {
        return arrives_in_register(cx, ctx, block, argument, register);
    }
    let stamp = ctx.exit_states.len();
    let known = ctx
        .join_claims
        .borrow()
        .get(&block)
        .filter(|(count, _)| *count == stamp)
        .map(|(_, claims)| claims.clone());
    let claims = known.unwrap_or_else(|| {
        let claims = std::rc::Rc::new(join_claims(cx, ctx, block));
        ctx.join_claims
            .borrow_mut()
            .insert(block, (stamp, claims.clone()));
        claims
    });
    claims
        .iter()
        .any(|(other, units)| *other != argument && clobbered(units, register))
}

/// Whether another argument of `block` arrives in `register` on any allocated incoming edge.
fn arrives_in_register(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
    argument: ValueId,
    register: Register,
) -> bool {
    for &edge in cx.block(block).incoming() {
        let Some(boundary) = ctx.exit_states.get(&cx.edge(edge).source) else {
            continue;
        };
        for (&incoming, &other) in cx
            .edge(edge)
            .operands()
            .iter()
            .zip(cx.block(block).arguments())
        {
            if other == argument {
                continue;
            }
            if let Some(home) = boundary.register.get(&value_of_operand(cx, incoming))
                && clobbered(&home.units(), register)
            {
                return true;
            }
        }
    }
    false
}

/// Per argument of `block`, the units of the registers the join is expected to hold it in.
///
/// An argument that feeds allocated loop headers claims their registers, wherever it arrives: the
/// header's vote carries all that flows through the join and decides the join for it too, and an
/// edge that brings it elsewhere, the first one allocated or a rare one, would otherwise keep
/// every argument of the join from its header's register. Any other argument claims the
/// registers it arrives in on the allocated edges with the greatest frequency together.
fn join_claims(
    cx: &Context,
    ctx: &RegAllocContext,
    block: BlockId,
) -> Vec<(ValueId, RegisterUnits)> {
    let mut arriving: Vec<(ValueId, Vec<(Register, f64)>)> = Vec::new();
    // Accumulate all arguments together to look up each exit and edge weight once.
    for (edge, boundary) in allocated_edges(cx, ctx, block) {
        let weight = edge_weight(cx, ctx, edge);
        for (&incoming, &argument) in cx
            .edge(edge)
            .operands()
            .iter()
            .zip(cx.block(block).arguments())
        {
            let Some(&home) = boundary.register.get(&value_of_operand(cx, incoming)) else {
                continue;
            };
            let at = match arriving.iter().position(|(known, _)| *known == argument) {
                Some(at) => at,
                None => {
                    arriving.push((argument, Vec::new()));
                    arriving.len() - 1
                }
            };
            let by_register = &mut arriving[at].1;
            match by_register.iter_mut().find(|(known, _)| *known == home) {
                Some((_, total)) => *total += weight,
                None => by_register.push((home, weight)),
            }
        }
    }
    arriving
        .into_iter()
        .map(|(argument, by_register)| {
            let mut units = RegisterUnits::EMPTY;
            for (home, _) in header_registers(cx, ctx, argument) {
                units = units.union(&home.units());
            }
            if units == RegisterUnits::EMPTY {
                let most = by_register
                    .iter()
                    .map(|&(_, weight)| weight)
                    .fold(f64::NEG_INFINITY, f64::max);
                for &(home, weight) in &by_register {
                    if weight == most {
                        units = units.union(&home.units());
                    }
                }
            }
            (argument, units)
        })
        .collect()
}

/// The registers of the allocated loop headers that `argument` feeds on back edges, each with
/// its edge's frequency.
fn header_registers(
    cx: &Context,
    ctx: &RegAllocContext,
    argument: ValueId,
) -> Vec<(Register, f64)> {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let mut found = Vec::new();
    for &use_ in cx.value(argument).uses() {
        let crate::ir::OperandOwner::Edge(edge) = cx.operand(use_).owner else {
            continue;
        };
        let dest = cx.edge(edge).dest;
        let Some(boundary) = ctx.entry_states.get(&dest) else {
            continue;
        };
        let loop_id: LoopId = flow.loops.node_to_loop[&dest];
        if flow.loops.loops[loop_id.0].depth == 0
            || flow.loops.header(loop_id) != dest
            || !ctx.loop_members[&loop_id].contains(&cx.edge(edge).source)
        {
            continue;
        }
        let target = cx.block(dest).arguments()[cx.operand(use_).number()];
        if let Some(&register) = boundary.register.get(&target) {
            found.push((register, edge_weight(cx, ctx, edge)));
        }
    }
    found
}

/// The known registers a join's value feeds on loop backedges.
///
/// This complements `carried_preferences`: the header has already chosen a location, and the join
/// should keep the same variable there. An edge may read the argument in a later split block,
/// without another SSA definition between the join and the header.
pub(super) fn allocated_header_preferences(
    cx: &Context,
    ctx: &RegAllocContext,
    argument: ValueId,
) -> Vec<Hint> {
    let flow = ctx.flow.as_ref().expect("lookahead");
    let crate::ir::ValueProducer::Block(block) = cx.value(argument).owner else {
        panic!("a block argument")
    };
    let loop_id: LoopId = flow.loops.node_to_loop[&block];
    if flow.loops.loops[loop_id.0].depth != 0 && flow.loops.header(loop_id) == block {
        // A header's own carried value must not become a preference for its preheader
        // definition. This query describes an ordinary join only.
        return Vec::new();
    }
    header_registers(cx, ctx, argument)
        .into_iter()
        .filter(|&(register, _)| !join_register_conflicts(cx, ctx, argument, register))
        .map(|(register, weight)| Hint {
            register,
            distance: 0,
            weight,
        })
        .collect()
}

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
pub(super) fn fold_reload(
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
    // The exchange still prices this call at the same point in its block.
    if let Some(position) = env.ctx.call_positions.remove(&operation) {
        env.ctx.call_positions.insert(replacement, position);
    }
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
