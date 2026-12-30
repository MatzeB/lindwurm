//! x86 push order and register access for callee-save discovery.

use crate::ir::{OperationId, ValueId};
use crate::mir::{Context, Type};
use crate::x86::access::operand_value;

use crate::x86::instructions::{MOV64mr, MOV64rm, Opcode, OperandSpec};

use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::{CLS_GR64, R_R12, R_R13, R_R14, R_R15, R_RBP, R_RBX, Register};

/// LLVM's order, so that the prologues of both compilers read alike.
pub const PUSH_ORDER: [Register; 6] = [R_RBP, R_R15, R_R14, R_R13, R_R12, R_RBX];

/// The operand number of the register operand `name` of `opcode`.
pub fn register_operand(opcode: Opcode, name: &str) -> usize {
    for spec in opcode.info().operands() {
        if let OperandSpec::ReadRegister {
            name: n, operand, ..
        } = spec
            && *n == name
        {
            return usize::from(*operand);
        }
    }
    panic!("{} has no register operand {name}", opcode.name())
}

/// The result number of the register result `name` of `opcode`.
pub fn register_result(opcode: Opcode, name: &str) -> usize {
    for spec in opcode.info().operands() {
        if let OperandSpec::WriteRegister {
            name: n, result, ..
        } = spec
            && *n == name
        {
            return usize::from(*result);
        }
    }
    panic!("{} has no register result {name}", opcode.name())
}

/// The operand number of the state `opcode` reads.
pub fn state_operand(opcode: Opcode) -> usize {
    for spec in opcode.info().operands() {
        if let OperandSpec::ReadState { operand } = spec {
            return usize::from(*operand);
        }
    }
    panic!("{} reads no state", opcode.name())
}

/// The result number of the state `opcode` writes.
pub fn state_result(opcode: Opcode) -> usize {
    for spec in opcode.info().operands() {
        if let OperandSpec::WriteState { result } = spec {
            return usize::from(*result);
        }
    }
    panic!("{} writes no state", opcode.name())
}

/// The value a spill (`MOV64mr`) stores.
pub fn stored_value(cx: &Context, store: OperationId) -> ValueId {
    operand_value(cx, store, register_operand(MOV64mr, "src"))
}

pub(crate) fn reloaded_value(cx: &Context, load: OperationId) -> ValueId {
    cx.operation(load).results()[register_result(MOV64rm, "dst")]
}

/// Whether `value` occupies a full 64-bit general purpose register, so that it can hold the
/// caller's value of one.
pub(crate) fn whole_register(cx: &Context, value: ValueId) -> bool {
    if let Type::Class(class) = &cx.value(value).ty
        && class.subregister.is_some()
    {
        return false;
    }
    assigned_register(cx, value).is_some_and(|register| CLS_GR64.contains(register))
}
