//! Checked instruction copies using the ordinary complete-construction path.
use super::*;

struct InstructionClone {
    opcode: Opcode,
    result: Option<(TypeRef, Option<super::super::ValueName>)>,
    data: InstructionData,
    values: Vec<ValueId>,
    metadata: Vec<MetadataAttachment>,
}

impl Module {
    /// Copy an instruction before an anchor with fresh result/operand handles.
    /// Typed properties and metadata attachments are retained. `name` names the
    /// new result; None leaves it unnamed, and void instructions reject a name.
    ///
    /// `remap` simultaneously replaces direct operand values with same-typed
    /// values. Constants/metadata remain shared; nested references and the
    /// source result's self references are not automatically remapped. All
    /// mappings are checked, including unused entries. Duplicate identical
    /// mappings are allowed; conflicting mappings fail without changes.
    ///
    /// Local types, scopes, and metadata scope are checked. The caller proves
    /// duplication is valid and repairs CFG/PHIs, placement, and dominance;
    /// neighboring debug records are not copied. Failed clones preserve state.
    pub fn clone_instruction_before(
        &mut self,
        source: InstructionId,
        anchor: InstructionId,
        name: Option<super::super::ValueName>,
        remap: &[(ValueId, ValueId)],
    ) -> Result<InstructionId, IrError> {
        let metadata = self.instruction(source)?.metadata().to_vec();
        self.clone_instruction_before_with_metadata(source, anchor, name, remap, metadata)
    }

    /// Clone with an explicit attachment list, for caller-remapped metadata or
    /// deliberate omission. Shared source metadata is not modified. Attachment
    /// uniqueness, ownership, and destination scope are checked before copying.
    pub fn clone_instruction_before_with_metadata(
        &mut self,
        source: InstructionId,
        anchor: InstructionId,
        name: Option<super::super::ValueName>,
        remap: &[(ValueId, ValueId)],
        metadata: Vec<MetadataAttachment>,
    ) -> Result<InstructionId, IrError> {
        let block = self.instruction(anchor)?.parent;
        let plan = self.instruction_clone_plan(source, block, name, remap, metadata)?;
        let id = self.insert_instruction_with_operands_before(
            anchor,
            plan.opcode,
            plan.result,
            plan.data,
            &plan.values,
        )?;
        self.instructions[id.slot()].as_mut().unwrap().metadata =
            self.payloads.store_metadata(plan.metadata);
        Ok(id)
    }

    /// Append a copy to a block. Guarantees and remapping semantics match
    /// clone_instruction_before; terminators/PHIs may require staged CFG repair.
    pub fn clone_instruction_to_end(
        &mut self,
        source: InstructionId,
        block: BlockId,
        name: Option<super::super::ValueName>,
        remap: &[(ValueId, ValueId)],
    ) -> Result<InstructionId, IrError> {
        let metadata = self.instruction(source)?.metadata().to_vec();
        self.clone_instruction_to_end_with_metadata(source, block, name, remap, metadata)
    }

    /// Append a clone with caller-selected attachments; semantics match
    /// clone_instruction_before_with_metadata.
    pub fn clone_instruction_to_end_with_metadata(
        &mut self,
        source: InstructionId,
        block: BlockId,
        name: Option<super::super::ValueName>,
        remap: &[(ValueId, ValueId)],
        metadata: Vec<MetadataAttachment>,
    ) -> Result<InstructionId, IrError> {
        let plan = self.instruction_clone_plan(source, block, name, remap, metadata)?;
        let id = self.append_instruction_with_operands(
            block,
            plan.opcode,
            plan.result,
            plan.data,
            &plan.values,
        )?;
        self.instructions[id.slot()].as_mut().unwrap().metadata =
            self.payloads.store_metadata(plan.metadata);
        Ok(id)
    }

    fn instruction_clone_plan(
        &self,
        source: InstructionId,
        block: BlockId,
        name: Option<super::super::ValueName>,
        remap: &[(ValueId, ValueId)],
        metadata: Vec<MetadataAttachment>,
    ) -> Result<InstructionClone, IrError> {
        let instruction = self.instruction(source)?;
        let function = self.block(block)?.parent;
        if instruction.result.is_none() && name.is_some() {
            return Err(IrError::InvalidName);
        }
        let mut mapped = HashMap::default();
        for &(old, new) in remap {
            if self.value(old)?.ty != self.value(new)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if mapped
                .insert(old, new)
                .is_some_and(|previous| previous != new)
            {
                return Err(IrError::ConflictingValueMapping);
            }
        }
        self.check_instruction_metadata_for_function(function, &metadata)?;
        self.check_instruction_metadata_contracts(instruction, &metadata, true)?;
        let values = instruction
            .operands()
            .iter()
            .map(|&slot| {
                let original = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                self.value(original)?;
                Ok(mapped.get(&original).copied().unwrap_or(original))
            })
            .collect::<Result<Vec<_>, IrError>>()?;
        let result = instruction
            .result
            .map(|value| self.value(value).map(|value| (value.ty, name)))
            .transpose()?;
        Ok(InstructionClone {
            opcode: instruction.opcode,
            result,
            data: instruction.data(),
            values,
            metadata,
        })
    }
}
