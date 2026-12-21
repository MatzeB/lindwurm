//! Checked replacement of an instruction's operation, properties, and inputs.
use super::*;

fn rewritable(form: InstructionForm) -> bool {
    match form {
        InstructionForm::IntegerBinary
        | InstructionForm::FloatingNegate
        | InstructionForm::FloatingBinary
        | InstructionForm::IntegerCompare
        | InstructionForm::FloatingCompare
        | InstructionForm::Select
        | InstructionForm::Freeze
        | InstructionForm::VAArg
        | InstructionForm::Cast
        | InstructionForm::ExtractValue
        | InstructionForm::InsertValue
        | InstructionForm::ExtractElement
        | InstructionForm::InsertElement
        | InstructionForm::ShuffleVector
        | InstructionForm::Alloca
        | InstructionForm::GetElementPtr
        | InstructionForm::Load
        | InstructionForm::Store
        | InstructionForm::Fence
        | InstructionForm::CmpXchg
        | InstructionForm::AtomicRmw
        | InstructionForm::Call => true,
        InstructionForm::ReturnVoid
        | InstructionForm::ReturnValue
        | InstructionForm::Branch
        | InstructionForm::ConditionalBranch
        | InstructionForm::Switch
        | InstructionForm::IndirectBranch
        | InstructionForm::Phi
        | InstructionForm::Unreachable
        | InstructionForm::Invoke
        | InstructionForm::CallBr
        | InstructionForm::LandingPad
        | InstructionForm::Resume
        | InstructionForm::CatchSwitch
        | InstructionForm::CatchPad
        | InstructionForm::CleanupPad
        | InstructionForm::CatchRet
        | InstructionForm::CleanupRet => false,
    }
}

impl Module {
    pub(super) fn prepare_instruction_data(
        &mut self,
        data: InstructionData,
    ) -> Result<InstructionData, IrError> {
        Ok(match data {
            InstructionData::GetElementPtr(Some(mut properties)) => {
                properties.source_element_type =
                    self.prepare_type(properties.source_element_type)?;
                InstructionData::GetElementPtr(Some(properties))
            }
            InstructionData::Alloca(Some(mut properties)) => {
                self.storage_seen.inalloca |= properties.inalloca;
                self.storage_seen.swift_error |= properties.swifterror;
                properties.allocated_type = self.prepare_type(properties.allocated_type)?;
                InstructionData::Alloca(Some(properties))
            }
            InstructionData::Call(Some(properties)) => {
                InstructionData::Call(Some(self.prepare_call_properties(properties)?))
            }
            data => data,
        })
    }

    pub(super) fn check_linked_instruction(&self, id: InstructionId) -> Result<(), IrError> {
        self.check_linked_instruction_impl(id, false)
    }

    /// `rewritten`: the instruction was linked before, in the same function and with the same
    /// result, so that the metadata reading its result passed the check of its scope already.
    /// That check walks the module's metadata graph, which a rewrite adds no links to.
    fn check_linked_instruction_impl(
        &self,
        id: InstructionId,
        rewritten: bool,
    ) -> Result<(), IrError> {
        self.instruction_form(id)?;
        let instruction = self.instruction(id)?;
        self.verify_instruction_sizedness(instruction)?;
        self.verify_instruction_data(instruction, true)?;
        if !self.defer_instruction_metadata_contracts {
            self.check_swift_error_instruction(id, StorageContractView::default(), true)?;
            self.check_inalloca_call(id, StorageContractView::default(), true)?;
            self.check_preallocated_instruction(id, StorageContractView::default())?;
            self.check_intrinsic_instruction(id, StorageContractView::default())?;
        }
        for &slot in instruction.operands() {
            self.check_operand_assignment(
                slot,
                self.operand(slot)?.value.ok_or(IrError::BrokenLink)?,
            )?;
        }
        if let Some(properties) = instruction.call_properties() {
            for ty in std::iter::once(&properties.return_type)
                .chain(properties.input_types())
                .chain(properties.function_type.iter())
            {
                self.validate_type(&self.types[*ty])
                    .map_err(|_| IrError::InvalidType)?;
            }
            self.verify_attribute_type_annotations(
                self.call_attributes(id)?
                    .into_iter()
                    .chain(&properties.return_attributes)
                    .chain(properties.argument_attributes.iter().flatten()),
            )?;
        }
        if let Some(result) = instruction.result {
            self.check_dependent_value_uses_impl(std::iter::once(result), rewritten)?;
            if !self.defer_instruction_metadata_contracts && self.is_storage_pointer(result)? {
                self.check_inalloca_users(result, StorageContractView::default())?;
            }
        }
        Ok(())
    }

    /// Replace a non-CFG, non-PHI, non-exception instruction against its final
    /// operation/properties/inputs. Ordinary calls and memory operations are
    /// supported. The caller proves semantic equivalence and repairs dominance.
    ///
    /// Result identity and type, parent, position, and debug name stay unchanged.
    /// Operand slots survive by position; extra slots are added or retired.
    /// A real rewrite keeps dbg/annotation attachments and drops other metadata
    /// whose semantic facts may no longer hold. A no-op retains all metadata and
    /// use-list directives. Every failure restores the previous graph exactly.
    pub fn rewrite_instruction(
        &mut self,
        id: InstructionId,
        opcode: Opcode,
        data: InstructionData,
        values: &[ValueId],
    ) -> Result<(), IrError> {
        let original = self.instruction(id)?;
        let result_type = original
            .result
            .map(|value| self.value(value).map(|value| &self.types[value.ty]))
            .transpose()?;
        let new_form =
            InstructionForm::for_signature(&self.types, &opcode, result_type, values.len())?;
        if !rewritable(self.instruction_form(id)?) || !rewritable(new_form) {
            return Err(IrError::InvalidInstructionRewrite);
        }
        let data = self.prepare_instruction_data(data)?;
        if std::mem::discriminant(&data)
            != std::mem::discriminant(&Self::default_instruction_data(&opcode))
        {
            return Err(IrError::InvalidInstructionData);
        }
        self.replace_instruction_state(id, opcode, data, values, true)?;
        Ok(())
    }

    /// Shared transactional link/shape replacement. Callers decide which forms
    /// can change and which metadata remains valid for their operation.
    pub(super) fn replace_instruction_state(
        &mut self,
        id: InstructionId,
        opcode: Opcode,
        data: InstructionData,
        values: &[ValueId],
        drop_unknown_metadata: bool,
    ) -> Result<bool, IrError> {
        let original = self.instruction(id)?;
        let slots: Vec<_> = (0..values.len())
            .map(|i| original.operands().get(i).copied())
            .collect();
        self.replace_instruction_state_with_slots(
            id,
            opcode,
            data,
            values,
            &slots,
            drop_unknown_metadata,
        )
    }

    /// Transactional replacement with role-selected surviving operand slots.
    /// Some slots must be distinct existing operands of this instruction;
    /// None allocates a fresh slot. Omitted old slots are retired on success.
    pub(super) fn replace_instruction_state_with_slots(
        &mut self,
        id: InstructionId,
        opcode: Opcode,
        data: InstructionData,
        values: &[ValueId],
        slots: &[Option<OperandId>],
        drop_unknown_metadata: bool,
    ) -> Result<bool, IrError> {
        for &value in values {
            self.value(value)?;
        }
        let original = self.instruction(id)?;
        let old_slots = original.operands().to_vec();
        if slots.len() != values.len() {
            return Err(IrError::InvalidOperandCount);
        }
        let allowed: HashSet<_> = old_slots.iter().copied().collect();
        let mut retained = HashSet::default();
        for &slot in slots.iter().flatten() {
            self.operand(slot)?;
            if !allowed.contains(&slot) {
                return Err(IrError::InvalidInstructionRewrite);
            }
            if !retained.insert(slot) {
                return Err(IrError::ConflictingOperandAssignment);
            }
        }
        let old_operands = old_slots
            .iter()
            .map(|&slot| self.operand(slot).map(|operand| (slot, operand)))
            .collect::<Result<Vec<_>, _>>()?;
        if original.opcode == opcode
            && original.data() == data
            && slots
                .iter()
                .copied()
                .eq(old_slots.iter().copied().map(Some))
            && old_operands
                .iter()
                .map(|(_, operand)| operand.value)
                .eq(values.iter().copied().map(Some))
        {
            return self.check_linked_instruction_impl(id, true).map(|()| false);
        }
        let arena_length = self.operands.len();
        let new_slots = slots
            .iter()
            .map(|slot| {
                slot.unwrap_or_else(|| {
                    let slot = OperandId::new(self.id, self.operands.len());
                    self.operands.push(None);
                    slot
                })
            })
            .collect::<Vec<_>>();
        let mut unlinked = Vec::new();
        for &(slot, operand) in &old_operands {
            if let Some(value) = operand.value {
                unlinked.extend(self.unlink_use_logged(value, slot));
            }
            self.operands.set(slot.slot(), None);
        }
        for (index, (&slot, &value)) in new_slots.iter().zip(values).enumerate() {
            self.operands.set(
                slot.slot(),
                Some(Operand {
                    owner: OperandOwner::Instruction(id),
                    index,
                    value: Some(value),
                }),
            );
            self.link_use(value, slot);
        }
        let original = self.instructions[id.slot()].take().unwrap();
        // The new data gets a row of its own, so that a failure can restore the original.
        let payload_marks = self.payloads.marks();
        let data = self.payloads.store(data);
        let operands = self.payloads.store_operands(new_slots.iter().copied());
        self.instructions[id.slot()] = Some(Instruction {
            opcode,
            data,
            operands,
            result: original.result,
            parent: original.parent,
            metadata: if drop_unknown_metadata {
                let kept = self
                    .payloads
                    .metadata(original.metadata)
                    .iter()
                    .filter(|a| matches!(a.kind, MD_DBG | MD_ANNOTATION))
                    .cloned()
                    .collect();
                self.payloads.store_metadata(kept)
            } else {
                original.metadata
            },
        });
        if let Err(error) = self.check_linked_instruction_impl(id, true) {
            // Undo the links in reverse: the new uses come off the tails, then the old ones
            // go back between their old neighbors.
            self.instructions[id.slot()] = Some(original);
            for (&slot, &value) in new_slots.iter().zip(values).rev() {
                self.unlink_use(value, slot);
            }
            self.payloads.truncate(payload_marks);
            for (slot, operand) in old_operands {
                self.operands.set(slot.slot(), Some(operand));
            }
            self.operands.truncate(arena_length);
            for removed in unlinked.into_iter().rev() {
                self.relink_use(removed);
            }
            return Err(error);
        }
        self.discard_use_list_orders();
        Ok(true)
    }
}
