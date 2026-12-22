//! Helpers the allocator modules share: frame setup and ARBITRARY values, register and constraint
//! queries, liveness steps, and register pressure for loops.

use super::ordered::OrderedMap;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperationId, Trait, ValueId};
use crate::mir::generic::{Arbitrary, GenericOp, GenericProps};
use crate::mir::state::{arbitrary_state, is_arbitrary};
use crate::mir::{ClassConstraint, Context, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::x86::access::value_of_operand;
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{Opcode, OperandSpec};
use crate::x86::operands::{PropValue, default_properties};
use crate::x86::registers::{Register, RegisterClass};
use crate::x86::schedule::pressure::{
    LiveValues, Liveness, PressureBank, compute_liveness, pressure,
};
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

/// A fresh `arbitrary` of `register_class` in `block`, for one read there: in front of `before`
/// where given (in scheduled MIR, the reader), else at the block's start (Python
/// `new_arbitrary`).
pub fn new_arbitrary(
    cx: &mut Context,
    block: crate::ir::BlockId,
    register_class: RegisterClass,
    before: Option<OperationId>,
) -> ValueId {
    let op = cx.add_operation(
        block,
        GenericOp::Arbitrary.id(),
        OperationProperties::new(GenericProps::Arbitrary(Arbitrary {
            register_class: Some(register_class),
        })),
    );
    let value = cx.add_result(op, Type::Class(ClassConstraint::new(register_class)));
    place_before(cx, op, block, before);
    value
}

fn place_before(
    cx: &mut Context,
    op: OperationId,
    block: crate::ir::BlockId,
    before: Option<OperationId>,
) {
    let position = match before {
        None => 0,
        Some(before) => cx
            .block(block)
            .operations()
            .iter()
            .position(|&o| o == before)
            .expect("the reader in the block"),
    };
    cx.move_operation(op, block, position);
}

/// A fresh instance like the `arbitrary` `value`, in `block` (in front of `before` where given)
/// (Python `copy_arbitrary`).
pub fn copy_arbitrary(
    cx: &mut Context,
    value: ValueId,
    block: crate::ir::BlockId,
    before: Option<OperationId>,
) -> ValueId {
    let owner = crate::x86::access::owner_of(cx, value).expect("an arbitrary");
    let properties = cx
        .operation(owner)
        .properties::<OperationProperties>()
        .expect("MIR properties")
        .clone();
    let ty = cx.value(value).ty.clone();
    let op = cx.add_operation(block, GenericOp::Arbitrary.id(), properties);
    let result = cx.add_result(op, ty);
    place_before(cx, op, block, before);
    result
}

/// After register allocation, give each read of an `arbitrary` without a register that is not
/// alone in that instance's block a fresh instance of its own, in front of the reader (Python
/// `localize_unallocated_arbitrary`).
///
/// Allocation gives a committed instance a register, so one without was uncommitted then: its
/// reads take any bits. A later pass that moved such a read to another block, or copied it, left
/// it reading an instance that is no longer uncommitted, but that the allocator never gave a
/// register.
pub fn localize_unallocated_arbitrary(cx: &mut Context, function: &MIFunction) {
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            if !cx.operation_exists(operation)
                || cx.opcode(operation) != GenericOp::Arbitrary.id()
                || cx.operation(operation).results().is_empty()
            {
                continue;
            }
            let value = cx.operation(operation).results()[0];
            if !matches!(&cx.value(value).ty, Type::Class(class) if class.assigned.is_none())
                || crate::mir::state::is_uncommitted(cx, value)
            {
                continue;
            }
            for use_ in cx.value(value).uses().to_vec() {
                let (reader, before) = match cx.operand(use_).owner {
                    crate::ir::OperandOwner::Operation(owner) => (
                        cx.operation(owner).block.expect("a placed reader"),
                        Some(owner),
                    ),
                    crate::ir::OperandOwner::Edge(edge) => {
                        let source = cx.edge(edge).source;
                        (source, cx.block(source).terminator())
                    }
                };
                let copy = copy_arbitrary(cx, value, reader, before);
                cx.set_operand(use_, Some(copy));
            }
            cx.invalidate_operation(operation);
        }
    }
}

/// After the edges out of `block` took over edges out of `old_source`, as splitting an edge does,
/// move each `arbitrary` that only such an edge reads and that stayed in `old_source` into
/// `block`: it stays uncommitted (Python `carry_edge_arbitrary`).
pub fn carry_edge_arbitrary(
    cx: &mut Context,
    old_source: crate::ir::BlockId,
    block: crate::ir::BlockId,
) {
    for edge in cx.block(block).outgoing().to_vec() {
        for operand in cx.edge(edge).operands().to_vec() {
            let Some(value) = cx.operand(operand).value else {
                continue;
            };
            let crate::ir::ValueProducer::Operation(owner) = cx.value(value).owner else {
                continue;
            };
            if cx.opcode(owner) == GenericOp::Arbitrary.id()
                && cx.operation(owner).block == Some(old_source)
                && cx.value(value).uses().len() == 1
            {
                cx.move_operation(owner, block, 0);
            }
        }
    }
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
pub fn operand_constraints(
    cx: &Context,
    operation: OperationId,
) -> &crate::mir::OperandConstraints {
    &cx.operation(operation)
        .properties::<OperationProperties>()
        .expect("MIR properties")
        .operand_constraints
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
    if let Some(PropValue::Asm(asm)) =
        crate::x86::extension_analysis::property(cx, operation, "asm")
    {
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

/// The operand that may share the register of `result`, an early-clobber result in a fixed
/// register, which inline assembly ties to it (Python's `FixedRegisterResult.tied_to`).
pub fn fixed_early_tie(cx: &Context, operation: OperationId, result: usize) -> Option<usize> {
    crate::x86::extension_analysis::property(cx, operation, "asm")?;
    result_tied_operand(cx, operation, result)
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
        .fields()
        .to_vec();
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
        .set_fields(machine);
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

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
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

impl RegisterPressure {
    /// Carrying preserves the CFG and existing types. The walk depends only on
    /// local operations and live-out membership, not discovery order.
    pub fn refresh(
        &mut self,
        cx: &Context,
        changed: &HashSet<BlockId>,
        before: &Liveness,
        after: &Liveness,
    ) {
        self.maximum.fill(0);
        for (&block, peaks) in &mut self.blocks {
            let old = &before[&block].live_out;
            let live = &after[&block].live_out;
            if changed.contains(&block)
                || old.order.len() != live.order.len()
                || !live.iter().all(|v| old.contains(v))
            {
                *peaks = block_pressure(cx, block, &self.banks, live);
            }
            for (max, peak) in self.maximum.iter_mut().zip(peaks) {
                *max = (*max).max(peak.count);
            }
        }
    }
}

/// Visit the exit boundary, then each scheduled instruction in reverse order.
/// Unscheduled operations contribute to liveness but have no peak of their own.
pub fn pressure_steps(
    cx: &Context,
    block: BlockId,
    banks: &[PressureBank],
    live_out: &LiveValues,
    mut visit: impl FnMut(usize, &[i64]),
) {
    let operations = cx.block(block).operations();
    let mut live = smallvec::SmallVec::<[HashSet<ValueId>; 2]>::new();
    let mut counts = smallvec::SmallVec::<[i64; 2]>::new();
    for bank in banks {
        let values: HashSet<_> = live_out
            .iter()
            .filter(|&v| bank.domain(Some(&cx.value(v).ty)) != 0)
            .collect();
        counts.push(values.len() as i64);
        live.push(values);
    }
    visit(operations.len(), &counts);
    for (index, &operation) in operations.iter().enumerate().rev() {
        let op = cx.operation(operation);
        for values in &mut live {
            for result in op.results() {
                values.remove(result);
            }
        }
        if !cx.has_trait(operation, &Trait::Unscheduled) {
            for ((bank, values), count) in banks.iter().zip(&live).zip(&mut counts) {
                *count = pressure(cx, bank, operation, values.len(), |v| values.contains(&v));
            }
            visit(index, &counts);
        }
        for &operand in op.operands() {
            let Some(value) = cx.operand(operand).value else {
                continue;
            };
            if !is_arbitrary(cx, value) {
                for (bank, values) in banks.iter().zip(&mut live) {
                    if bank.domain(Some(&cx.value(value).ty)) != 0 {
                        values.insert(value);
                    }
                }
            }
        }
    }
}

/// Demand of a scheduled block with a known set of live-out values (indexed like `banks`).
pub fn block_pressure(
    cx: &Context,
    block: BlockId,
    banks: &[PressureBank],
    live_out: &LiveValues,
) -> Vec<PressurePeak> {
    let mut peaks = vec![PressurePeak::default(); banks.len()];
    let operations = cx.block(block).operations();
    pressure_steps(cx, block, banks, live_out, |index, counts| {
        for (peak, &count) in peaks.iter_mut().zip(counts) {
            // Backwards, the last equal count is the earliest instruction.
            if count >= peak.count {
                let operation = operations.get(index).copied();
                *peak = PressurePeak {
                    count,
                    operation,
                    operation_index: operation.map(|_| index),
                };
            }
        }
    });
    peaks
}

/// Per-bank maxima in each block (only those in `only`, if given) and across them.
pub fn compute_register_pressure(
    cx: &Context,
    function: &MIFunction,
    banks: &[PressureBank],
    only: Option<&HashSet<BlockId>>,
    liveness: Option<&Liveness>,
) -> RegisterPressure {
    let owned;
    let liveness = match liveness {
        Some(info) => info,
        None => {
            owned = compute_liveness(cx, function);
            &owned
        }
    };
    let mut blocks = HashMap::default();
    let mut maximum = vec![0i64; banks.len()];
    for &block in function.blocks(cx) {
        if only.is_some_and(|only| !only.contains(&block)) {
            continue;
        }
        let peaks = block_pressure(cx, block, banks, &liveness[&block].live_out);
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
