//! Placing the operands and results of one operation (Python `regalloc/regalloc.py`,
//! `_try_preserve` to `_allocate_operation`): fixed and tied operands first, then the remaining
//! operands, then the results.

use super::alloc::*;
use super::hooks::{self, CommutationInfo};
use super::ordered::OrderedSet;
use super::support::fixed_early_tie;
use crate::graph::loops::{LoopId, LoopRegion};
use crate::ir::{BlockId, EdgeId, OperandId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, Type};
use crate::x86::access::{block_of, value_of_operand};
use crate::x86::registers::{Register, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;

/// Move a live value to a surviving register at an actual conflict.
///
/// Only free registers are candidates. The new representative can cross blocks. Operand locations
/// remain intact for this instruction; future uses remap through `current`. Include dead inputs
/// and unused outputs in the exclusion mask: they can have been freed in the allocation state
/// already.
pub fn try_preserve(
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
                None if env.ctx.call_positions.contains_key(&before) => {
                    match super::call_exchange::exchange_entry_value(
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
                None => return false,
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
pub fn displace_register(
    env: &mut Env,
    state: &mut RegAllocState,
    register: Register,
    before: OperationId,
    pinned: &ValueSet,
) {
    for unit in iter_bits(&register.units()) {
        let Some(&value) = state.regunit2value.get(&unit) else {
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

pub fn maybe_free_unused_value(env: &mut Env, state: &mut RegAllocState, value: ValueId) {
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
pub fn spill_across_call(env: &mut Env, state: &mut RegAllocState, operation: OperationId) {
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

/// Point `operand` at the value that holds it in a register right now.
///
/// Mutates the operand if the current holder differs from the original value. The register is
/// None for a state value, which has none, and for a value that currently exists only in its
/// stack slot or defining recipe.
pub fn remap_operand(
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
pub fn pin_fixed_and_tied(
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
    // Copies made here into fixed registers read no other operand's register.
    let mut fixed_copies = ValueSet::new();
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
            if last_uses.contains(&operand) {
                // An early fixed tie goes first. Unvisited operands can still
                // name the value as it was before a rename.
                let original = origin(&env.ctx, current_value);
                let remaining = operands.iter().copied().rfind(|&other| {
                    other != operand
                        && env.cx.operand(other).value.is_some_and(|value| {
                            !fixed_copies.contains(&value)
                                && env.cx.value(value).ty != Type::State
                                && origin(&env.ctx, value) == original
                        })
                });
                if let Some(last) = remaining {
                    // The value dies at the instruction. Transfer its last use
                    // so the reader keeps the register until then.
                    last_uses.insert(last);
                } else {
                    free_register(&env.ctx, state, current_value, current_register_now);
                }
            }
            env.cx.set_operand(operand, Some(copy));
            fixed_copies.insert(copy);
            assign_register(env, state, copy, expected_register);
            // A value of its own, so a later operand's reload must not turn it out (DIV's
            // divisor, reloaded next to its RDX input).
            pinned.insert(copy);
            last_uses.insert(operand);
            fixed_units.insert(&expected_register.units());
            continue;
        }

        if let Some(Type::Class(_)) = constraint {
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
            if last_use && !shared.is_empty() {
                // The value dies at the instruction, which still reads it through another
                // operand, not at this copy.
                last_uses.remove(&operand);
                last_uses.insert(*shared.last().unwrap());
            } else if last_use {
                free_register(&env.ctx, state, current_value, current_register);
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
pub fn place_arbitrary_tie(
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
pub fn resolve_operands(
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

/// Whether `result` flows back into `dying`, an argument of the header of the loop being
/// allocated, through the loop's block arguments.
///
/// Then `result` is the argument's next round, and taking its register saves the copy on the back
/// edge, as `loop_local_clobbers` lets a desired register do: a clobber after the loop costs one
/// preservation at the exit instead.
pub fn carried_back(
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

/// How often `edge` runs, by block frequency and branch probability.
pub fn edge_weight(cx: &Context, ctx: &RegAllocContext, edge: EdgeId) -> f64 {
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

/// Move an old carried value to its home before defining its successor.
pub fn move_carried_value(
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
pub fn claim_desired(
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
pub fn assign_results(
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
                    for unit in iter_bits(&register.units()) {
                        assert_eq!(state.regunit2value.get(&unit), Some(&result));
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
                // Unless no-argument-homes, an operand's register that is another argument's home is
                // no reuse: the edge would have to move this value out before the other one can
                // go in.
                let beside = if !vacated.is_empty()
                    && !env.ctx.experiments.iter().any(|e| e == "no-argument-homes")
                {
                    super::alloc::argument_units(env.cx, &env.ctx, result)
                } else {
                    RegisterUnits::EMPTY
                };
                let mut reuse: Option<Register> = None;
                for &(vacated_value, vacated_register) in vacated {
                    if result_type.class.contains(vacated_register)
                        && !clobbered(&beside, vacated_register)
                        && available(&state.assigned_units, vacated_register)
                        && !clobbered(
                            &if carried_back(env.cx, &env.ctx, state, result, vacated_value) {
                                loop_local_clobbers(&env.ctx, state, avoid)
                            } else {
                                avoid
                            },
                            vacated_register,
                        )
                    {
                        reuse = Some(vacated_register);
                        break;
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
        crate::x86::schedule::normal::clobbered_register_units(env.cx, operation)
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

pub fn allocate_operation(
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
