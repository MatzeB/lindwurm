//! Flag producers ahead of the work their reader waits for (Python `scheduler/flag_producers.py`).
//!
//! `hoist_flag_producers` runs on a scheduled function. The scheduler puts the definition of an
//! unspillable register right in front of its reader: the flags then live as briefly as possible.
//! Where the reader's other operands come out of a chain of long-latency operations and the flag
//! producer does not depend on that chain, it is computed only after the chain has been issued:
//! with the chain filling the scheduler of an out-of-order core, its inputs, often a reload,
//! arrive late, and the reader waits for them on the chain's critical path.
//!
//! This moves such a producer up, past the operations its first reader in the block depends on,
//! to right after the last operation that touches the given registers, reads or writes memory, or
//! computes one of the producer's inputs. The operations right in front of the producer that only
//! feed it, whose own flags nothing reads, move with it. Only a producer whose register results
//! are unused moves, so no allocatable value lives longer; one that reads flags itself (a link of
//! an `adc` chain), touches memory, or forms a pair with its reader that `should_schedule_adjacent`
//! asks for (a macro-fused compare and branch) stays. doc/scheduling.md, "Flag producers ahead of
//! a chain".

use super::normal::{Registers, clobbered_register_units};
use super::pressure_schedule::Policy;
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, MIFunction, Type};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::registers::RegisterUnits;

/// The register units of `value` where its type fixes a register.
fn fixed_units(cx: &Context, value: ValueId) -> RegisterUnits {
    match &cx.value(value).ty {
        Type::Register(fixed) => fixed.register.units(),
        _ => RegisterUnits::EMPTY,
    }
}

fn operand_values(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .collect()
}

fn clobbers(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::CLOBBERS))
}

/// Whether `operation` reads, defines or clobbers one of `units`.
fn touches(cx: &Context, operation: OperationId, units: &RegisterUnits) -> bool {
    if clobbers(cx, operation) && clobbered_register_units(cx, operation).intersects(units) {
        return true;
    }
    if cx
        .operation(operation)
        .results()
        .iter()
        .any(|&result| fixed_units(cx, result).intersects(units))
    {
        return true;
    }
    operand_values(cx, operation)
        .into_iter()
        .any(|value| fixed_units(cx, value).intersects(units))
}

fn has_state(cx: &Context, operation: OperationId) -> bool {
    cx.operation(operation)
        .results()
        .iter()
        .any(|&result| cx.value(result).ty == Type::State)
        || operand_values(cx, operation)
            .into_iter()
            .any(|value| cx.value(value).ty == Type::State)
}

fn reads_units(cx: &Context, operation: OperationId, units: &RegisterUnits) -> bool {
    operand_values(cx, operation)
        .into_iter()
        .any(|value| fixed_units(cx, value).intersects(units))
}

/// A flag producer that may move: it defines one of `units`, reads none, has no other register
/// result in use and does not touch memory.
fn movable(cx: &Context, operation: OperationId, units: &RegisterUnits) -> bool {
    if cx.has_trait(operation, &Trait::Terminator) || clobbers(cx, operation) {
        return false;
    }
    if has_state(cx, operation) || reads_units(cx, operation, units) {
        return false;
    }
    let mut defines = false;
    for &result in cx.operation(operation).results() {
        if fixed_units(cx, result).intersects(units) {
            defines = true;
        } else if !cx.value(result).uses().is_empty() {
            return false;
        }
    }
    defines
}

/// Where the first operation stands that reads the flags of `operations[index]`, all of them
/// operations of the scheduled block `block`.
fn first_reader(
    cx: &Context,
    index: usize,
    block: BlockId,
    operations: &[OperationId],
    units: &RegisterUnits,
) -> Option<usize> {
    let operation = operations[index];
    let mut readers: HashSet<OperationId> = HashSet::default();
    for &result in cx.operation(operation).results() {
        if !fixed_units(cx, result).intersects(units) {
            continue;
        }
        for &use_ in cx.value(result).uses() {
            if let OperandOwner::Operation(owner) = cx.operand(use_).owner
                && cx.operation(owner).block == Some(block)
            {
                readers.insert(owner);
            }
        }
    }
    if readers.is_empty() {
        return None;
    }
    (index + 1..operations.len()).find(|&position| readers.contains(&operations[position]))
}

/// The operations of `window`, everything from some place of the block to `reader`, that `reader`
/// depends on, other than through `producer`. What stands in front of the window depends on nothing
/// in it, so the walk need not go there: it would go to the start of the block for every producer.
fn cone(
    cx: &Context,
    reader: OperationId,
    producer: OperationId,
    window: &HashSet<OperationId>,
) -> HashSet<OperationId> {
    let mut cone: HashSet<OperationId> = HashSet::default();
    let mut stack = vec![reader];
    while let Some(current) = stack.pop() {
        for value in operand_values(cx, current) {
            if let ValueProducer::Operation(owner) = cx.value(value).owner
                && window.contains(&owner)
                && owner != producer
                && cone.insert(owner)
            {
                stack.push(owner);
            }
        }
    }
    cone
}

/// Whether `operation` may travel in front of `group`: what it computes is read in `group` or
/// nowhere, its flags by nothing, and it reads no flags and does not touch memory.
fn feeds_only(
    cx: &Context,
    operation: OperationId,
    group: &[OperationId],
    units: &RegisterUnits,
) -> bool {
    if cx.has_trait(operation, &Trait::Terminator)
        || clobbers(cx, operation)
        || has_state(cx, operation)
        || reads_units(cx, operation, units)
    {
        return false;
    }
    for &result in cx.operation(operation).results() {
        for &use_ in cx.value(result).uses() {
            let in_group = matches!(
                cx.operand(use_).owner,
                OperandOwner::Operation(owner) if group.contains(&owner)
            );
            if fixed_units(cx, result).intersects(units) || !in_group {
                return false;
            }
        }
    }
    true
}

fn hoist_in_block(
    cx: &mut Context,
    block: BlockId,
    units: &RegisterUnits,
    should_schedule_adjacent: Option<Policy<'_>>,
) {
    let mut operations = cx.block(block).operations().to_vec();
    let original = operations.clone();
    let mut index = 0;
    while index < operations.len() {
        let producer = operations[index];
        index += 1;
        if !movable(cx, producer, units) {
            continue;
        }
        let Some(reader_position) = first_reader(cx, index - 1, block, &operations, units) else {
            continue;
        };
        let reader = operations[reader_position];
        if should_schedule_adjacent.is_some_and(|adjacent| adjacent(cx, producer, reader)) {
            continue;
        }
        // The operations right in front of the producer that only feed it, such as the `andn`
        // whose result an `or` producing the flags reads, travel with it.
        let mut start = index - 1;
        let mut group = vec![producer];
        while start > 0 && feeds_only(cx, operations[start - 1], &group, units) {
            start -= 1;
            group.insert(0, operations[start]);
        }
        let inputs: HashSet<OperationId> = group
            .iter()
            .flat_map(|&member| operand_values(cx, member))
            .filter_map(|value| match cx.value(value).owner {
                ValueProducer::Operation(owner) => Some(owner),
                ValueProducer::Block(_) => None,
            })
            .collect();
        let mut passable = start;
        while passable > 0 {
            let before = operations[passable - 1];
            if inputs.contains(&before) || touches(cx, before, units) || has_state(cx, before) {
                break;
            }
            passable -= 1;
        }
        if passable == start {
            continue;
        }
        let window = operations[passable..reader_position]
            .iter()
            .copied()
            .collect();
        let cone = cone(cx, reader, producer, &window);
        let mut position = start;
        while position > passable && cone.contains(&operations[position - 1]) {
            position -= 1;
        }
        if position < start {
            let moved: Vec<OperationId> = operations[position..start].to_vec();
            let mut replacement = group.clone();
            replacement.extend(moved);
            operations.splice(position..index, replacement);
        }
    }
    if operations != original {
        cx.reorder_operations(block, operations);
    }
}

/// Move each flag producer of `function` that its reader's chain does not feed ahead of that
/// chain (Python `hoist_flag_producers`); the module documentation says how.
pub fn hoist_flag_producers(
    cx: &mut Context,
    function: &MIFunction,
    registers: &Registers,
    should_schedule_adjacent: Option<Policy<'_>>,
) {
    for block in function.blocks(cx).to_vec() {
        hoist_in_block(cx, block, &registers.units, should_schedule_adjacent);
    }
}
