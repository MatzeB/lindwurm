//! Helpers the allocator modules share: frame setup and ARBITRARY values, register and constraint
//! queries, liveness steps, and register pressure for loops.

use super::ordered::OrderedMap;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::mir::generic::{Arbitrary, GenericOp, GenericProps};
use crate::mir::state::{arbitrary_state, is_arbitrary};
use crate::mir::{ClassConstraint, Context, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::x86::access::value_of_operand;
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{Opcode, OperandSpec};
use crate::x86::operands::{PropValue, default_properties};
use crate::x86::registers::{Register, RegisterClass};
use crate::x86::schedule::pressure::{
    LiveValues, PressureBank, compute_liveness, instruction_pressure,
};
use std::collections::{HashMap, HashSet};
use std::hash::Hash;

// ---- from support
/// The frame-ready state: the result of the function's `frame_setup`, made in the entry block's
/// prefix of unscheduled operations if the function has none yet (Python `mir/mistack.py`
/// `frame_setup`). The stack accesses the allocator adds depend on it.
pub fn frame_setup(cx: &mut Context, function: &MIFunction) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    let is_setup = |cx: &Context, op: OperationId| cx.opcode(op) == GenericOp::FrameSetup.id();
    // Selection puts it before the first scheduled operation; search the rest only on a miss.
    let found = cx
        .block(entry)
        .operations()
        .iter()
        .copied()
        .take_while(|&op| cx.has_trait(op, &Trait::Unscheduled))
        .find(|&op| is_setup(cx, op))
        .or_else(|| {
            function
                .blocks(cx)
                .iter()
                .flat_map(|&block| cx.block(block).operations().iter().copied())
                .find(|&op| is_setup(cx, op))
        });
    if let Some(setup) = found {
        return cx.operation(setup).results()[0];
    }
    // Some hand-written MIR has no ABI state parameter.
    let state = match cx
        .block(entry)
        .arguments()
        .iter()
        .copied()
        .find(|&a| cx.value(a).ty == Type::State)
    {
        Some(state) => state,
        None => arbitrary_state(cx, entry),
    };
    let setup = cx.add_operation(
        entry,
        GenericOp::FrameSetup.id(),
        OperationProperties::default(),
    );
    add_mi_operand(cx, setup, Some(state), Some(Type::State));
    let result = cx.add_result(setup, Type::State);
    let position = cx
        .block(entry)
        .operations()
        .iter()
        .position(|&op| op != setup && !cx.has_trait(op, &Trait::Unscheduled))
        .unwrap_or(cx.block(entry).operations().len() - 1);
    cx.move_operation(setup, entry, position);
    result
}

/// The function's `arbitrary` value of `register_class` (bits nobody may rely on), made at the
/// start of the entry block if it has none yet (Python `mir/arbitrary.py` `arbitrary_value`).
pub fn arbitrary_value(
    cx: &mut Context,
    function: &MIFunction,
    register_class: RegisterClass,
) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    for &op in cx.block(entry).operations() {
        if cx.opcode(op) != GenericOp::Arbitrary.id() {
            continue;
        }
        let properties = cx
            .operation(op)
            .properties::<OperationProperties>()
            .expect("MIR properties");
        if matches!(&properties.generic, GenericProps::Arbitrary(a) if a.register_class == Some(register_class))
        {
            return cx.operation(op).results()[0];
        }
    }
    let op = cx.add_operation(
        entry,
        GenericOp::Arbitrary.id(),
        OperationProperties::new(GenericProps::Arbitrary(Arbitrary {
            register_class: Some(register_class),
        })),
    );
    let value = cx.add_result(op, Type::Class(ClassConstraint::new(register_class)));
    cx.move_operation(op, entry, 0);
    value
}

// ---- from support
/// The register allocation gave `value`, or that its type fixes (Python's `assigned_register`):
/// the base allocation, without applying a use's subregister selector.
pub fn assigned_register(cx: &Context, value: ValueId) -> Option<Register> {
    match &cx.value(value).ty {
        Type::Register(fixed) => Some(fixed.register),
        Type::Class(class) => class.assigned,
        _ => None,
    }
}

/// The operand constraints of `operation`, one per operand (Python's `operand_constraints`).
pub fn operand_constraints(cx: &Context, operation: OperationId) -> Vec<Option<Type>> {
    cx.operation(operation)
        .properties::<OperationProperties>()
        .expect("MIR properties")
        .operand_constraints
        .clone()
}

/// Replace the constraint of operand `number` of `operation`.
pub fn set_operand_constraint(
    cx: &mut Context,
    operation: OperationId,
    number: usize,
    constraint: Type,
) {
    cx.properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .operand_constraints[number] = Some(constraint);
}

/// The operand the result `result` of `operation` is tied to (Python's `tied_to` of a result
/// type): by the description, or for inline assembly by the ties its properties record.
pub fn result_tied_operand(cx: &Context, operation: OperationId, result: usize) -> Option<usize> {
    let opcode = opcode_of(cx, operation)?;
    if let Some(PropValue::Asm(asm)) = crate::x86::extension::property(cx, operation, "asm") {
        return asm
            .ties
            .iter()
            .find(|&&(_, r)| r == result as i64)
            .map(|&(operand, _)| operand as usize);
    }
    opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match *spec {
            OperandSpec::WriteRegister {
                result: r,
                tied_to: Some(tied),
                ..
            } if usize::from(r) == result => Some(usize::from(tied)),
            _ => None,
        })
}

/// The same operation under another opcode whose properties have (at least) the fields of the
/// old one's, by name (Python's `_retarget`): the values of those carry over, the others have
/// their defaults. Operands, results and their constraints stay.
pub fn retarget_opcode(cx: &mut Context, operation: OperationId, new: Opcode) {
    let old = opcode_of(cx, operation).expect("an x86 instruction");
    let old_layout = old.info().properties();
    let new_layout = new.info().properties();
    let values = cx
        .operation(operation)
        .properties::<OperationProperties>()
        .expect("MIR properties")
        .machine
        .clone();
    let mut machine = default_properties(new_layout);
    for (field, value) in old_layout.iter().zip(values) {
        let at = new_layout
            .iter()
            .position(|f| f.name == field.name)
            .unwrap_or_else(|| panic!("{} has no property {}", new.name(), field.name));
        machine[at] = value;
    }
    cx.properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .machine = machine;
    let op = crate::mir::x86_instructions::instruction_op(cx, new);
    cx.set_operation_name(operation, op);
}

// ---- from support
pub const DEFAULT_MAX_FREQUENCY: f64 = 1_000_000.0;

/// Dict equality: the same keys with equal values, whatever the order.
pub fn maps_equal<K: Copy + Eq + Hash, V: PartialEq>(
    a: &OrderedMap<K, V>,
    b: &OrderedMap<K, V>,
) -> bool {
    a.len() == b.len() && a.iter().all(|(k, v)| b.get(k) == Some(v))
}

/// `min(frequency(node), DEFAULT_MAX_FREQUENCY)`.
pub fn bounded_weight(frequencies: &BlockFrequencyInfo<BlockId>, node: BlockId) -> f64 {
    let frequency = frequencies.frequency(node);
    if DEFAULT_MAX_FREQUENCY < frequency {
        DEFAULT_MAX_FREQUENCY
    } else {
        frequency
    }
}

/// What is live before `operation` given what is live after it.
pub fn liveness_step_backward(cx: &Context, operation: OperationId, live: &mut LiveValues) {
    for &result in cx.operation(operation).results() {
        live.remove(result);
    }
    for &operand in cx.operation(operation).operands() {
        let value = value_of_operand(cx, operand);
        if !is_arbitrary(cx, value) {
            live.insert(value);
        }
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct PressurePeak {
    pub count: i64,
    /// None denotes the block-exit boundary (including an empty block).
    pub operation: Option<OperationId>,
    pub operation_index: Option<usize>,
}

pub struct RegisterPressure {
    pub banks: Vec<PressureBank>,
    /// Per block, the peak of each bank (indexed like `banks`).
    pub blocks: HashMap<BlockId, Vec<PressurePeak>>,
    pub maximum: Vec<i64>,
}

/// Per-bank maxima in each block (only those in `only`, if given) and across them.
pub fn compute_register_pressure(
    cx: &Context,
    function: &MIFunction,
    banks: &[PressureBank],
    only: Option<&HashSet<BlockId>>,
) -> RegisterPressure {
    let liveness = compute_liveness(cx, function);
    let mut blocks = HashMap::new();
    let mut maximum = vec![0i64; banks.len()];
    for &block in function.blocks(cx) {
        if only.is_some_and(|only| !only.contains(&block)) {
            continue;
        }
        let mut live = liveness[&block].live_out.clone();
        let mut peaks: Vec<PressurePeak> = banks
            .iter()
            .map(|bank| PressurePeak {
                count: live
                    .iter()
                    .filter(|&v| bank.domain(Some(&cx.value(v).ty)) != 0)
                    .count() as i64,
                ..Default::default()
            })
            .collect();
        let operations = cx.block(block).operations();
        for index in (0..operations.len()).rev() {
            let operation = operations[index];
            if !cx.has_trait(operation, &Trait::Unscheduled) {
                for (bank, peak) in banks.iter().zip(peaks.iter_mut()) {
                    let count = instruction_pressure(cx, bank, operation, &live.order);
                    if count >= peak.count {
                        *peak = PressurePeak {
                            count,
                            operation: Some(operation),
                            operation_index: Some(index),
                        };
                    }
                }
            }
            liveness_step_backward(cx, operation, &mut live);
        }
        for (max, peak) in maximum.iter_mut().zip(&peaks) {
            if peak.count > *max {
                *max = peak.count;
            }
        }
        blocks.insert(block, peaks);
    }
    RegisterPressure {
        banks: banks.to_vec(),
        blocks,
        maximum,
    }
}
