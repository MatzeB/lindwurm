//! Memory effects from linked functions, calls, and ordinary instructions.
use super::*;
use crate::llvm_ir::{MemoryAccess, MemoryLocation};

fn attribute_memory_effects(attributes: &[&Attribute]) -> MemoryEffects {
    let mut effects = MemoryEffects::unknown();
    for attribute in attributes {
        let restriction = match attribute {
            Attribute::Memory(effects) => effects.clone(),
            Attribute::Flag(AttributeKind::ReadNone) => MemoryEffects::none(),
            Attribute::Flag(AttributeKind::ReadOnly) => MemoryEffects::read_only(),
            Attribute::Flag(AttributeKind::WriteOnly) => MemoryEffects::write_only(),
            Attribute::Flag(kind) => {
                let locations: &[MemoryLocation] = match kind {
                    AttributeKind::ArgMemOnly => &[MemoryLocation::Argument],
                    AttributeKind::InaccessibleMemOnly => &[MemoryLocation::Inaccessible],
                    AttributeKind::InaccessibleMemOrArgMemOnly => {
                        &[MemoryLocation::Argument, MemoryLocation::Inaccessible]
                    }
                    _ => continue,
                };
                MemoryEffects {
                    default: MemoryAccess::None,
                    locations: locations
                        .iter()
                        .map(|&location| (location, MemoryAccess::ReadWrite))
                        .collect(),
                }
            }
            _ => continue,
        };
        effects = effects.intersection(&restriction);
    }
    effects
}

impl Module {
    /// Declared function effects, including referenced attribute groups and
    /// legacy readnone/readonly/writeonly and memory-location restrictions.
    /// This does not infer effects from the body or an intrinsic name.
    pub fn function_memory_effects(&self, function: FunctionId) -> Result<MemoryEffects, IrError> {
        Ok(attribute_memory_effects(
            &self.function_attributes(function)?,
        ))
    }

    /// Call-site effects intersected with a direct function's declared effects,
    /// following constant constructor identities without changing the graph.
    /// Operand bundles can broaden the callee's effects before intersection;
    /// the call-site restrictions still apply. Indirect calls and aliases use
    /// only call-site restrictions. Unresolved attributes/callees are errors.
    pub fn call_memory_effects(&self, call: InstructionId) -> Result<MemoryEffects, IrError> {
        let instruction = self.instruction(call)?;
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let effects = attribute_memory_effects(&self.call_attributes(call)?);
        let callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        let callee = self.strip_constant_identities(callee)?;
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(effects);
        };
        let mut callee_effects = self.function_memory_effects(function)?;
        // LLVM's assume bundles describe facts rather than extra heap access.
        let assume = self
            .value_name(callee)?
            .and_then(super::super::ValueName::as_bytes)
            == Some(b"llvm.assume".as_slice());
        if !assume {
            for bundle in &properties.operand_bundles {
                match bundle.kind() {
                    Some(OperandBundleKind::PtrAuth | OperandBundleKind::Kcfi) => {}
                    Some(OperandBundleKind::Deopt | OperandBundleKind::Funclet) => {
                        callee_effects = callee_effects.union(&MemoryEffects::read_only());
                    }
                    _ => callee_effects = MemoryEffects::unknown(),
                }
            }
        }
        Ok(effects.intersection(&callee_effects))
    }

    /// Conservative memory access, including ordering/volatile dependencies.
    /// This does not prove removability, speculatability, or absence of other
    /// effects (unwinding, nontermination, control flow, or synchronization).
    pub fn instruction_memory_access(&self, id: InstructionId) -> Result<MemoryAccess, IrError> {
        let instruction = self.instruction(id)?;
        Ok(match instruction.opcode {
            Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
                self.call_memory_effects(id)?.overall_access()
            }
            Opcode::Load | Opcode::Store => {
                let properties = instruction
                    .memory_properties()
                    .ok_or(IrError::InvalidInstructionData)?;
                let unordered = !properties.volatile
                    && properties
                        .atomic
                        .is_none_or(|atomic| atomic.ordering == AtomicOrdering::Unordered);
                if !unordered {
                    MemoryAccess::ReadWrite
                } else if instruction.opcode == Opcode::Load {
                    MemoryAccess::Read
                } else {
                    MemoryAccess::Write
                }
            }
            Opcode::VAArg
            | Opcode::Fence
            | Opcode::CmpXchg
            | Opcode::AtomicRmw
            | Opcode::CatchPad
            | Opcode::CatchRet => MemoryAccess::ReadWrite,
            _ => MemoryAccess::None,
        })
    }
}
