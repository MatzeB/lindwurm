//! Shared operand boundaries for native SCEV-based transformations.
use crate::bytes::ByteStrExt;
use crate::llvm_analysis::recurrence::RecurrenceError;
use crate::llvm_ir::{InstructionId, IrError, Module, Opcode, OperandId, ValueId};
fn input(module: &Module, slot: OperandId) -> Result<ValueId, RecurrenceError> {
    Ok(module.operand(slot)?.value.ok_or(IrError::BrokenLink)?)
}
pub(crate) fn callee_name(
    module: &Module,
    id: InstructionId,
) -> Result<Option<&[u8]>, RecurrenceError> {
    let Some(call) = module.instruction(id)?.call_operands() else {
        return Ok(None);
    };
    let value = module.strip_constant_identities(input(module, call.callee)?)?;
    Ok(module.name(value)?)
}
/// Mirror the reference's SCEV operand boundary, using native opcodes and
/// constant payloads. A modeled producer contributes its inputs, not a second
/// opaque register representing that whole producer.
pub(crate) fn modeled(module: &Module, id: InstructionId) -> Result<bool, RecurrenceError> {
    let instruction = module.instruction(id)?;
    Ok(match instruction.opcode {
        Opcode::Add
        | Opcode::Sub
        | Opcode::Mul
        | Opcode::UDiv
        | Opcode::Trunc
        | Opcode::SExt
        | Opcode::ZExt
        | Opcode::GetElementPtr
        | Opcode::PtrToInt
        | Opcode::BitCast => true,
        Opcode::Shl | Opcode::LShr | Opcode::AShr | Opcode::And | Opcode::Or | Opcode::Xor => {
            match instruction.operands().get(1) {
                Some(&slot) => matches!(
                    module.value(input(module, slot)?)?.constant(),
                    Some(crate::llvm_ir::Constant::Integer(_) | crate::llvm_ir::Constant::Bool(_))
                ),
                None => false,
            }
        }
        Opcode::Call => callee_name(module, id)?.is_some_and(|name| {
            ["llvm.smin.i", "llvm.smax.i", "llvm.umin.i", "llvm.umax.i"]
                .iter()
                .any(|prefix| {
                    name.strip_prefix(prefix.as_bytes())
                        .is_some_and(|bits| bits.parse_ascii::<u32>().is_ok())
                })
        }),
        _ => false,
    })
}
