//! Register assignment, eviction and restoration from a seeded block entry state.
//! Python `regalloc/state.py`.

use super::class_constraints::subclass_of;
use super::context::{
    Env, Moves, RegAllocContext, RegAllocState, SpillPoint, ValueSet, available, clobbered,
    is_rematerializable, iter_bits, next_use_distance, origin, stand_in,
};
use super::costs::{loop_reads, two_part_cost};
use super::hooks::{self, SlotId};
use crate::graph::loops::LoopId;
use crate::ir::{OperandId, OperationId, Trait, ValueId};
use crate::mir::{Context, Type};
use crate::x86::access::{block_of, owner_of, value_block};
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};

/// The bytes a slot for `value` takes (`make_spill_slot`'s size), without making it.
fn spill_slot_bytes(cx: &Context, moves: &Moves, value: ValueId) -> u64 {
    let (whole, narrow) = (moves.whole.contains(&value), moves.narrow.contains(&value));
    hooks::spill_slot_bytes(cx, value, whole, narrow, moves.wide_masks)
}

/// `make_copy` of the function's move hooks.
fn make_copy(
    env: &mut Env,
    before: OperationId,
    value: ValueId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let narrow = env.ctx.moves.narrow.contains(&value);
    let wide_masks = env.ctx.moves.wide_masks;
    hooks::make_copy(env.cx, before, value, narrow, register_class, wide_masks)
}

/// `make_spill_slot` of the function's move hooks.
pub(super) fn make_spill_slot_for(env: &mut Env, value: ValueId) -> SlotId {
    let whole = env.ctx.moves.whole.contains(&value);
    let narrow = env.ctx.moves.narrow.contains(&value);
    let slot = hooks::make_spill_slot(
        env.cx,
        env.function,
        value,
        whole,
        narrow,
        env.ctx.moves.wide_masks,
    );
    if let Some(class) = hooks::copy_register_class(env.cx, value) {
        env.ctx.moves.slot_classes.insert(slot, class);
    }
    slot
}

/// `reload` in the class of the values the slot holds (xmm16 to xmm31 for those that may be
/// there).
pub(super) fn reload(env: &mut Env, before: OperationId, slot: SlotId) -> ValueId {
    let class = env.ctx.moves.slot_classes.get(&slot).copied();
    hooks::reload(env.cx, env.function, before, slot, class)
}

pub(super) fn assign_register(
    env: &mut Env,
    state: &mut RegAllocState,
    value: ValueId,
    register: Register,
) {
    let (cx, ctx) = (&mut *env.cx, &env.ctx);
    let units = register.units();
    assert!(!state.assigned_units.intersects(&units));

    let original = origin(ctx, value);
    for unit in iter_bits(&units) {
        assert!(!state.regunit2value.contains_key(&unit));
        state.regunit2value.insert(unit, original);
    }
    state.assigned_units.insert(&units);
    state.register.insert(original, register);
    state.current.insert(original, value);
    match cx.value(value).ty.clone() {
        Type::Class(mut class) => {
            // A value keeps one register for its whole life; a restored value is a new value and
            // gets its own.
            assert!(class.assigned.is_none() || class.assigned == Some(register));
            if original != value {
                keep_class(cx, &mut class, original, register);
            }
            class.assigned = Some(register);
            cx.set_value_type(value, Type::Class(class));
        }
        Type::Register(fixed) => assert_eq!(fixed.register, register),
        other => panic!("a value without a register class: {other}"),
    }
}

/// A restore or copy of a value narrowed to a smaller class (regalloc/class_constraints.py) stays
/// in that class where its register lies in it, so that moving it later keeps it there too.
fn keep_class(
    cx: &Context,
    value_type: &mut crate::mir::ClassConstraint,
    original: ValueId,
    register: Register,
) {
    if let Type::Class(original_type) = &cx.value(original).ty
        && original_type.class != value_type.class
        && original_type.class.contains(register)
        && subclass_of(original_type.class, value_type.class)
    {
        value_type.class = original_type.class;
    }
}

pub(super) fn free_register(
    ctx: &RegAllocContext,
    state: &mut RegAllocState,
    value: ValueId,
    register: Register,
) {
    let units = register.units();
    assert!(state.assigned_units.contains(&units));

    let original = origin(ctx, value);
    for unit in iter_bits(&units) {
        assert_eq!(state.regunit2value.get(&unit), Some(&original));
        state.regunit2value.remove(&unit);
    }
    let kept = units.intersection(&state.held_units);
    state.assigned_units = state.assigned_units.without(&units).union(&kept);
    state.held_free.insert(&kept);
    let assigned = state.register.remove(&original);
    assert_eq!(
        assigned,
        Some(register),
        "{original:?} is not in {register:?}"
    );
    state.current.remove(&original);
}

/// Free register from `register_class`, preferring ones outside `avoid_units`; with `cheaper`, a
/// subclass and a count, those of the subclass first while more than the count of them are free,
/// and the others first once fewer are.
pub(super) fn available_from_class(
    assigned_units: &RegisterUnits,
    register_class: RegisterClass,
    avoid_units: &RegisterUnits,
    cheaper: Option<(RegisterClass, usize)>,
) -> Option<Register> {
    let mut fallback: Option<Register> = None;
    let mut order: Vec<Register> = register_class.members().collect();
    if let Some((subclass, reserve)) = cheaper {
        let free = subclass
            .members()
            .filter(|&r| available(assigned_units, r))
            .count();
        if free <= reserve {
            order = register_class
                .members()
                .filter(|r| !subclass.contains(*r))
                .chain(subclass.members())
                .collect();
        }
    }
    for register in order {
        if !available(assigned_units, register) {
            continue;
        }
        if !clobbered(avoid_units, register) {
            return Some(register);
        }
        if fallback.is_none() {
            fallback = Some(register);
        }
    }
    fallback
}

/// A new value with `value`'s contents in front of `before`, for a register of `register_class`
/// (`make_copy`): a copy, or the definition executed again where that is no dearer than a move
/// (AS_CHEAP_AS_MOVE). Recomputing does not read the register the value is in, so that one need
/// not survive until here, and the zeroing `xor` a tied `setcc` result starts from turns into one
/// more `mov $0` rather than a `mov` from another register. A class of smaller registers takes a
/// copy of the part they hold: the definition would write all of the value.
pub(super) fn duplicate_value(
    env: &mut Env,
    before: OperationId,
    value: ValueId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let original = origin(&env.ctx, value);
    if let Some(owner) = owner_of(env.cx, original)
        && env.cx.has_trait(owner, &Trait::AsCheapAsMove)
        && is_rematerializable(env.cx, original)
        && !narrower(env.cx, original, register_class)
    {
        return hooks::rematerialize(env.cx, before, original);
    }
    make_copy(env, before, value, register_class)
}

/// Whether the registers of `register_class` are smaller than those of `value`'s class, and hold
/// only a part of it.
pub(super) fn narrower(
    cx: &Context,
    value: ValueId,
    register_class: Option<RegisterClass>,
) -> bool {
    match (register_class, &cx.value(value).ty) {
        (Some(class), Type::Class(constraint)) => {
            class_units(class) < class_units(constraint.class)
        }
        _ => false,
    }
}

/// How many register units a register of `register_class` has: a YMM register those of the XMM
/// register inside it and more.
fn class_units(register_class: RegisterClass) -> u32 {
    static UNITS: std::sync::OnceLock<Vec<u32>> = std::sync::OnceLock::new();
    let units = UNITS.get_or_init(|| {
        (0..crate::x86::registers::CLASS_COUNT)
            .map(|i| {
                RegisterClass(i as u16)
                    .members()
                    .map(|register| register.units().iter_units().count() as u32)
                    .max()
                    .unwrap_or(0)
            })
            .collect()
    });
    units[usize::from(register_class.0)]
}

/// Let `operand` of `operation`, which read a part of a value, read all of `copy` where that
/// holds just the part (a copy into a class of smaller registers, `make_copy`).
pub(super) fn read_copy_whole(
    cx: &mut Context,
    operation: OperationId,
    operand: OperandId,
    copy: ValueId,
) {
    let number = cx.operand(operand).number();
    let Some(Type::Class(mut constraint)) =
        super::support::operand_constraints(cx, operation)[number].clone()
    else {
        return;
    };
    let Type::Class(copy_type) = &cx.value(copy).ty else {
        return;
    };
    if constraint.subregister.is_some()
        && class_units(copy_type.class) < class_units(constraint.class)
    {
        constraint.class = copy_type.class;
        constraint.subregister = None;
        super::support::set_operand_constraint(cx, operation, number, Type::Class(constraint));
    }
}

pub(super) fn copy_value(
    env: &mut Env,
    state: &mut RegAllocState,
    value: ValueId,
    insert_before: OperationId,
    register_class: Option<RegisterClass>,
) -> ValueId {
    let copy = duplicate_value(env, insert_before, value, register_class);
    state.instructions_inserted = true;
    copy
}

/// The frame slot `value` spills to, created the first time it is asked for.
///
/// Handing out the address does not fill the slot; the store that does is placed by
/// `emit_deferred_spills`.
pub(super) fn stack_object(env: &mut Env, value: ValueId) -> SlotId {
    if let Some(&slot) = env.ctx.spill_infos.get(&value) {
        return slot;
    }
    let leader = env.ctx.spill_leader.get(&value).copied().unwrap_or(value);
    let slot = match env.ctx.spill_infos.get(&leader) {
        Some(&slot) => slot,
        None => {
            // A slot as large as the largest of them (x86: a narrow value sharing it with a wider
            // one).
            let members: Vec<ValueId> = env
                .ctx
                .spill_groups
                .get(&leader)
                .cloned()
                .unwrap_or_else(|| vec![value]);
            // The first of the largest: only that slot is made, as the others would be orphans.
            let mut best: Option<(ValueId, u64)> = None;
            for member in members {
                let bytes = spill_slot_bytes(env.cx, &env.ctx.moves, member);
                if best.is_none_or(|(_, b)| bytes > b) {
                    best = Some((member, bytes));
                }
            }
            let (member, _) = best.expect("a member");
            let slot = make_spill_slot_for(env, member);
            env.ctx.spill_infos.insert(leader, slot);
            slot
        }
    };
    env.ctx.spill_infos.insert(value, slot);
    slot
}

/// Give up `original`'s register, noting that its slot has to be filled.
///
/// `before` records where the value left the live set, not where the store goes: no instruction is
/// emitted here. A value is defined once and never written again, so its bits are the same
/// everywhere between the definition and any eviction, and `emit_deferred_spills` places the store
/// once the whole function is allocated and every point that needs it is on record.
///
/// Only an eviction that finds the slot still empty is recorded. Each point retains the actual SSA
/// representative in a register there. If local preservation copies have moved it since, use the
/// first preservation point, whose representative was still valid before those copies. A slot
/// filled earlier still holds the right bits, and a rematerializable value needs no slot at all.
pub(super) fn spill_value(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
) {
    let value = *state.current.get(&original).expect("a current value");
    let register = *state.register.get(&original).expect("a register");
    let rematerializable = is_rematerializable(env.cx, original);
    if !rematerializable {
        if !state.in_memory.contains(&original) {
            let point = state.preservation_points.get(&original).cloned();
            stack_object(env, original);
            let block = block_of(env.cx, before);
            let operations = env.cx.block(block).operations();
            let index = operations
                .iter()
                .position(|&o| o == before)
                .expect("the operation");
            let point = point.unwrap_or_else(|| SpillPoint {
                block,
                after: if index > 0 {
                    Some(operations[index - 1])
                } else {
                    None
                },
                value,
            });
            env.ctx
                .spill_points
                .get_or_insert_with(original, Vec::new)
                .push(point);
        }
        state.in_memory.insert(original);
    }
    free_register(&env.ctx, state, value, register);
}

/// Restore `original` into `register` as a new value.
pub(super) fn restore_value(
    env: &mut Env,
    state: &mut RegAllocState,
    original: ValueId,
    before: OperationId,
    register: Register,
) -> ValueId {
    let reloaded = if is_rematerializable(env.cx, original) {
        hooks::rematerialize(env.cx, before, original)
    } else {
        let slot = env.ctx.spill_infos[&original];
        let reloaded = reload(env, before, slot);
        env.ctx.local_reloads.insert(reloaded, slot);
        reloaded
    };
    stand_in(&mut env.ctx, reloaded, original);
    assign_register(env, state, reloaded, register);
    state.instructions_inserted = true;
    reloaded
}

/// The one value whose eviction frees `register`: the only value on any of its units. It may hold
/// the whole register, a part of it (a 128-bit value in the XMM register inside a YMM one) or more
/// (a 256-bit value when an XMM register is wanted).
pub(super) fn register_occupant(state: &RegAllocState, register: Register) -> Option<ValueId> {
    let mut occupant: Option<ValueId> = None;
    for unit in iter_bits(&register.units()) {
        let Some(&value) = state.regunit2value.get(&unit) else {
            continue;
        };
        match occupant {
            None => occupant = Some(value),
            Some(existing) if existing != value => return None,
            _ => {}
        }
    }
    occupant
}

/// Values occupying any unit of `register`, including aliasing registers.
pub(super) fn register_occupants(state: &RegAllocState, register: Register) -> ValueSet {
    iter_bits(&register.units())
        .into_iter()
        .filter_map(|unit| state.regunit2value.get(&unit).copied())
        .collect()
}

/// A straight-line clobber will evict this register before its next use.
pub(super) fn doomed(state: &RegAllocState, value: ValueId) -> bool {
    let ahead = state.next_uses.lookahead(value);
    clobbered(&ahead.local_before_use, state.register[&value])
}

/// Free a register in `register_class` by spilling whoever holds it.
///
/// Prefer an inevitable eviction, then values defined outside the loop and unused in it. Rank the
/// remaining choices by their store plus their restores per instruction of next-use distance
/// (`two_part_cost`). An inevitable eviction is free to make early, although a preservation copy
/// may avoid it altogether. `loop_id` can describe an invariant's future loop while its definition
/// is being allocated in a preheader. `farther_than` narrows that to values used further away than
/// the one asking, for callers that would rather not evict at all than evict something needed
/// sooner than what they are placing.
#[allow(clippy::too_many_arguments)]
fn evict_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register_class: RegisterClass,
    before: OperationId,
    keep: &ValueSet,
    avoid_units: &RegisterUnits,
    farther_than: i64,
    loop_id: Option<LoopId>,
) -> Option<Register> {
    let (cx, ctx) = (&*env.cx, &env.ctx);
    let mut victim: Option<ValueId> = None;
    let mut victim_register: Option<Register> = None;
    let mut victim_key: Option<(bool, bool, f64, i64)> = None;
    let mut loop_id = loop_id;
    if loop_id.is_none()
        && let Some(flow) = &ctx.flow
    {
        loop_id = Some(flow.loops.node_to_loop[&state.block]);
    }
    let forbidden = avoid_units.union(&state.held_units);
    for register in register_class.members() {
        if clobbered(&forbidden, register) {
            continue;
        }
        let Some(occupant) = register_occupant(state, register) else {
            continue;
        };
        if keep.contains(&occupant) {
            continue;
        }
        let distance = next_use_distance(&state.next_uses, occupant);
        let doomed_now = doomed(state, occupant);
        if !doomed_now && distance <= farther_than {
            continue;
        }
        let flow = ctx.flow.as_ref();
        let dormant = match (loop_id, flow) {
            (Some(l), Some(flow)) => {
                flow.loops.loops[l.0].depth > 0
                    && !loop_reads(ctx, l, occupant)
                    && !ctx.demoted_arguments.contains(&occupant)
                    && !ctx.loop_members[&l].contains(&value_block(cx, occupant))
            }
            _ => false,
        };
        let cost = if doomed_now {
            0.0
        } else {
            two_part_cost(cx, ctx, state, occupant, distance)
        };
        let key = (doomed_now, dormant, -cost, distance);
        let better = match victim_key {
            None => true,
            Some(best) => key_greater(key, best),
        };
        if better {
            victim = Some(occupant);
            victim_register = Some(register);
            victim_key = Some(key);
        }
    }
    let victim = victim?;
    spill_value(env, state, victim, before);
    victim_register
}

fn key_greater(a: (bool, bool, f64, i64), b: (bool, bool, f64, i64)) -> bool {
    (a.0, a.1)
        .cmp(&(b.0, b.1))
        .then(a.2.partial_cmp(&b.2).unwrap_or(std::cmp::Ordering::Equal))
        .then(a.3.cmp(&b.3))
        == std::cmp::Ordering::Greater
}

/// A register from `register_class`, spilling someone out of one if needed.
///
/// `distance` is how far off the next use of whatever is being placed is, which decides who is
/// worth turning out for it.
#[allow(clippy::too_many_arguments)]
pub(super) fn take_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register_class: RegisterClass,
    before: OperationId,
    keep: &ValueSet,
    avoid_units: RegisterUnits,
    distance: i64,
    loop_id: Option<LoopId>,
) -> Register {
    let available_register = available_from_class(
        &state.assigned_units,
        register_class,
        &avoid_units,
        env.ctx.cheaper_registers.get(&register_class).copied(),
    );
    if let Some(register) = available_register
        && !clobbered(&avoid_units, register)
    {
        return register;
    }
    if !avoid_units.is_empty() {
        // Only registers clobbered later are free. Taking one can cost a spill around a call, or
        // a copy into a surviving phi register. Evicting a value that is needed later out of one
        // it may keep is the cheaper trade: it pays for itself once and leaves this value in a
        // register throughout.
        if let Some(register) = evict_register(
            env,
            state,
            register_class,
            before,
            keep,
            &avoid_units,
            distance,
            loop_id,
        ) {
            return register;
        }
    }
    if let Some(register) = available_register {
        return register;
    }
    let mut register = evict_register(
        env,
        state,
        register_class,
        before,
        keep,
        &avoid_units,
        -1,
        None,
    );
    if register.is_none() && !avoid_units.is_empty() {
        // Better to spill around the call than to fail.
        register = evict_register(
            env,
            state,
            register_class,
            before,
            keep,
            &RegisterUnits::EMPTY,
            -1,
            None,
        );
    }
    register.unwrap_or_else(|| no_register(env, register_class, before))
}

/// Python's NoRegisterError is rejected input only for inline assembly.
/// Here the x86 allocator has both the operation and the function at the failure site.
#[cold]
fn no_register(env: &Env, register_class: RegisterClass, before: OperationId) -> ! {
    use crate::x86::extension_analysis::{opcode_of, property};
    use crate::x86::instructions::{INLINEASM, INLINEASM_BR};
    use crate::x86::operands::PropValue;

    if matches!(opcode_of(env.cx, before), Some(INLINEASM | INLINEASM_BR)) {
        let Some(PropValue::Template(template)) = property(env.cx, before, "template") else {
            panic!("inline assembly without a template")
        };
        crate::raise::raise(crate::raise::Raised::RefusedInput(format!(
            "@{}: inline assembly requires more registers than available: {}",
            env.function.name.escaped(),
            crate::bytes::python_repr(template, false),
        )));
    }
    panic!(
        "No register in x.{} can be freed",
        register_class.name().to_lowercase()
    )
}
