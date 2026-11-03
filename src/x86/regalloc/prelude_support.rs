//! Small helpers the register allocator's support modules share: the assigned register of a
//! value, the constraints of an operation, ties derived from its description, and changing an
//! instruction's opcode in place.

use crate::ir::{OperationId, ValueId};
use crate::mir::{Context, OperationProperties, Type};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{OperandSpec, Opcode};
use crate::x86::operands::{PropValue, default_properties};
use crate::x86::registers::Register;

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
pub fn set_operand_constraint(cx: &mut Context, operation: OperationId, number: usize, constraint: Type) {
    cx.properties_mut::<OperationProperties>(operation).expect("MIR properties").operand_constraints[number] =
        Some(constraint);
}

/// The operand the result `result` of `operation` is tied to (Python's `tied_to` of a result
/// type): by the description, or for inline assembly by the ties its properties record.
pub fn result_tied_operand(cx: &Context, operation: OperationId, result: usize) -> Option<usize> {
    let opcode = opcode_of(cx, operation)?;
    if let Some(PropValue::Asm(asm)) = crate::x86::extension::property(cx, operation, "asm") {
        return asm.ties.iter().find(|&&(_, r)| r == result as i64).map(|&(operand, _)| operand as usize);
    }
    opcode.info().operands().iter().find_map(|spec| match *spec {
        OperandSpec::WriteRegister { result: r, tied_to: Some(tied), .. } if usize::from(r) == result => {
            Some(usize::from(tied))
        }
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
    let values = cx.operation(operation).properties::<OperationProperties>().expect("MIR properties").machine.clone();
    let mut machine = default_properties(new_layout);
    for (field, value) in old_layout.iter().zip(values) {
        let at = new_layout
            .iter()
            .position(|f| f.name == field.name)
            .unwrap_or_else(|| panic!("{} has no property {}", new.name(), field.name));
        machine[at] = value;
    }
    cx.properties_mut::<OperationProperties>(operation).expect("MIR properties").machine = machine;
    let op = crate::mir::x86_instructions::instruction_op(cx, new);
    cx.set_operation_name(operation, op);
}
