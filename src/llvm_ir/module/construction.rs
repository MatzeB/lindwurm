//! Complete instruction construction using the shared local IR validators.
use super::{
    BlockId, BlockItem, InstructionData, InstructionForm, InstructionId, IrError, Module, Opcode,
    TypeRef, ValueId,
};
use crate::hash::HashMap;
use crate::llvm_ir::ValueName;

impl Module {
    /// Append an instruction with all properties and operands supplied together.
    /// Local types, flags, ownership, scope, and call signatures are checked.
    /// CFG/PHI repair, instruction placement, and dominance remain the caller's
    /// responsibility. Use staged construction for self/forward references.
    /// Failure leaves arenas, names, links, use order, and formatting hints intact.
    pub fn append_instruction_with_operands(
        &mut self,
        block: BlockId,
        opcode: Opcode,
        result: Option<(TypeRef, Option<ValueName>)>,
        data: InstructionData,
        values: &[ValueId],
    ) -> Result<InstructionId, IrError> {
        let position = self.block(block)?.instructions.len();
        self.insert_linked_instruction_at(block, position, opcode, result, data, values)
    }

    /// Insert a complete instruction before an existing instruction. Validation
    /// and failure guarantees match `append_instruction_with_operands`.
    pub fn insert_instruction_with_operands_before(
        &mut self,
        anchor: InstructionId,
        opcode: Opcode,
        result: Option<(TypeRef, Option<ValueName>)>,
        data: InstructionData,
        values: &[ValueId],
    ) -> Result<InstructionId, IrError> {
        let block = self.instruction(anchor)?.parent;
        let position = self
            .block(block)?
            .instructions
            .iter()
            .position(|&id| id == anchor)
            .ok_or(IrError::BrokenLink)?;
        self.insert_linked_instruction_at(block, position, opcode, result, data, values)
    }

    fn insert_linked_instruction_at(
        &mut self,
        block: BlockId,
        position: usize,
        opcode: Opcode,
        result: Option<(TypeRef, Option<ValueName>)>,
        data: InstructionData,
        values: &[ValueId],
    ) -> Result<InstructionId, IrError> {
        let mut original_uses = HashMap::default();
        for &value in values {
            let entry = self.value(value)?;
            original_uses
                .entry(value)
                .or_insert_with(|| entry.uses.clone());
        }
        let data = self.prepare_instruction_data(data)?;
        let operand_count = self.operands.len();
        let value_count = self.values.len();
        let instruction_count = self.instructions.len();
        let payload_marks = self.payloads.marks();
        let id = self.insert_instruction_at(block, position, opcode, result, values.len())?;
        self.set_instruction_data(id, data)?;
        let instruction = self.instructions[id.slot()].as_ref().unwrap();
        for (&slot, &value) in instruction.operands.iter().zip(values) {
            self.operands[slot.slot()].as_mut().unwrap().value = Some(value);
            self.values[value.slot()].uses.push(slot);
        }
        let checked = self.check_linked_instruction(id).and_then(|()| {
            if self.instruction_form(id)? == InstructionForm::ReturnVoid
                && self.function(self.block(block)?.parent)?.return_type != TypeRef::VOID
            {
                return Err(IrError::TypeMismatch);
            }
            Ok(())
        });
        if let Err(error) = checked {
            if let Some(result) = self.instructions[id.slot()].as_ref().unwrap().result {
                self.names.remove(&result);
            }
            self.blocks[block.slot()]
                .as_mut()
                .unwrap()
                .instructions
                .remove(position);
            self.blocks[block.slot()]
                .as_mut()
                .unwrap()
                .items
                .retain(|item| *item != BlockItem::Instruction(id));
            self.instructions.truncate(instruction_count);
            self.payloads.truncate(payload_marks);
            self.operands.truncate(operand_count);
            self.values.truncate(value_count);
            for (value, uses) in original_uses {
                self.values[value.slot()].uses = uses;
            }
            return Err(error);
        }
        self.discard_use_list_orders();
        Ok(id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::llvm_ir::Type;

    #[test]
    fn rejected_creation_restores_all_arena_lengths_and_names() {
        let mut module = Module::new();
        let function = module.add_function("f");
        let block = module.append_block(function, None).unwrap();
        let x = module
            .add_argument(function, Type::Integer(32), Some("x".into()))
            .unwrap();
        let counts = (
            module.instructions.len(),
            module.values.len(),
            module.operands.len(),
        );
        let names = module.names.clone();
        for _ in 0..3 {
            assert_eq!(
                module.append_instruction_with_operands(
                    block,
                    Opcode::Freeze,
                    Some((TypeRef::I32, Some("rejected".into()))),
                    InstructionData::Memory(super::super::MemoryProperties::default()),
                    &[x]
                ),
                Err(IrError::InvalidInstructionData)
            );
            assert_eq!(
                (
                    module.instructions.len(),
                    module.values.len(),
                    module.operands.len()
                ),
                counts
            );
            assert_eq!(module.names, names);
            assert!(module.block(block).unwrap().items().is_empty());
            assert!(module.value(x).unwrap().uses().is_empty());
        }
    }
}
