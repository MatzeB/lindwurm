//! Native return-signature and return-terminator edits against one final state.
use super::*;

struct ReturnPlan {
    instruction: InstructionId,
    slot: Option<OperandId>,
    previous: Option<ValueId>,
    has_value: bool,
    value: Option<ValueId>,
}

impl Module {
    /// Change a function's return type while preserving its identity/signature
    /// parameters, body and attributes. Existing returns must fit the new type;
    /// use the joint variant to change their values or void/value shape too.
    /// Call-site prototypes/results, musttail/ABI semantics and dominance repair
    /// are the client's responsibility, as with set_function_parameters.
    pub fn set_function_return_type(
        &mut self,
        function: FunctionId,
        return_type: Type,
    ) -> Result<(), IrError> {
        self.set_function_return_type_and_returns(function, return_type, &[])
    }

    /// Change return type and selected ret terminators atomically. Some(value)
    /// means ret value; None means ret void. Omitted returns retain their shape
    /// and input (including unfilled staged inputs). Every final return must fit
    /// the signature. Duplicate identical edits are ignored; conflicts fail.
    /// Ret instruction/block identity, position and metadata survive. Existing
    /// value-return slots are reused; void transitions retire/allocate slots.
    /// All checks precede mutation. Failure and exact no-ops retain the entire
    /// graph and hints; real edits conservatively invalidate use-list hints.
    pub fn set_function_return_type_and_returns(
        &mut self,
        function: FunctionId,
        return_type: impl IntoTypeRef,
        returns: &[(InstructionId, Option<ValueId>)],
    ) -> Result<(), IrError> {
        self.function(function)?;
        let return_ref = self.prepare_type(return_type)?;
        let return_type = self.types[return_ref].clone();
        if !return_type.is_valid_return_type() {
            return Err(IrError::InvalidType);
        }
        let original = self.function(function)?;
        self.check_value_attributes(
            &original.return_attributes,
            AttributePosition::Return,
            &return_type,
        )?;
        let parameters = self.function_parameter_types(function)?;
        if !self.defer_instruction_metadata_contracts {
            self.check_special_function_signature(
                self.value_name(original.value)?,
                &return_type,
                &parameters,
            )?;
        }
        let attributes: Vec<_> = original
            .argument_attributes
            .iter()
            .map(Vec::as_slice)
            .collect();
        self.check_parameter_attribute_signature(
            &return_type,
            &parameters,
            &attributes,
            SignatureAttributeContext::Function,
        )?;
        self.check_ifunc_function_return_type(function, &return_type)?;

        let mut requested = HashMap::default();
        for &(instruction, value) in returns {
            let data = self.instruction(instruction)?;
            if data.opcode != Opcode::Ret {
                return Err(IrError::InvalidInstructionRewrite);
            }
            if self.block(data.parent)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            if let Some(value) = value {
                self.value(value)?;
            }
            if let Some(previous) = requested.insert(instruction, value)
                && previous != value
            {
                return Err(IrError::ConflictingReturnAssignment);
            }
        }

        let mut plans = Vec::new();
        let mut encountered = HashSet::default();
        let expects_value = return_ref != TypeRef::VOID;
        for &block in original.blocks() {
            let block_data = self.block(block)?;
            if block_data.parent != function {
                return Err(IrError::BrokenLink);
            }
            for &instruction in block_data.instructions() {
                let data = self.instruction(instruction)?;
                if data.opcode != Opcode::Ret {
                    continue;
                }
                if data.parent != block || !encountered.insert(instruction) {
                    return Err(IrError::BrokenLink);
                }
                if data.result.is_some() {
                    return Err(IrError::TypeMismatch);
                }
                let slot = match data.operands() {
                    [] => None,
                    &[slot] => Some(slot),
                    _ => return Err(IrError::InvalidOperandCount),
                };
                let previous = if let Some(slot) = slot {
                    let operand = self.operand(slot)?;
                    if operand.owner != OperandOwner::Instruction(instruction) || operand.index != 0
                    {
                        return Err(IrError::BrokenLink);
                    }
                    if let Some(value) = operand.value
                        && self
                            .value(value)?
                            .uses()
                            .iter()
                            .filter(|&&s| s == slot)
                            .count()
                            != 1
                    {
                        return Err(IrError::BrokenLink);
                    }
                    operand.value
                } else {
                    None
                };
                let (has_value, value) = match requested.get(&instruction) {
                    Some(value) => (value.is_some(), *value),
                    None => (slot.is_some(), previous),
                };
                if has_value != expects_value {
                    return Err(IrError::TypeMismatch);
                }
                if let Some(value) = value {
                    let candidate = self.value(value)?;
                    if candidate.ty != return_ref {
                        return Err(IrError::TypeMismatch);
                    }
                    if matches!(candidate.kind, ValueKind::InlineAsm(_)) {
                        return Err(IrError::InvalidInlineAsmUse);
                    }
                    if self
                        .value_function(value)?
                        .is_some_and(|owner| owner != function)
                    {
                        return Err(IrError::CrossFunction);
                    }
                    if previous != Some(value)
                        && slot.is_some_and(|slot| candidate.uses().contains(&slot))
                    {
                        return Err(IrError::BrokenLink);
                    }
                }
                plans.push(ReturnPlan {
                    instruction,
                    slot,
                    previous,
                    has_value,
                    value,
                });
            }
        }
        if requested
            .keys()
            .any(|instruction| !encountered.contains(instruction))
        {
            return Err(IrError::BrokenLink);
        }
        let changed = original.return_type != return_ref
            || plans
                .iter()
                .any(|plan| plan.slot.is_some() != plan.has_value || plan.previous != plan.value);
        if !changed {
            return Ok(());
        }

        // Commit only the prevalidated link/shape changes, preserving untouched
        // reverse-use positions and every surviving ret instruction identity.
        for plan in plans {
            if plan.slot.is_some() == plan.has_value && plan.previous == plan.value {
                continue;
            }
            if let (Some(slot), Some(previous)) = (plan.slot, plan.previous) {
                self.values[previous.slot].uses.retain(|&s| s != slot);
            }
            match (plan.slot, plan.has_value) {
                (Some(slot), false) => {
                    self.operands[slot.slot] = None;
                    self.instructions[plan.instruction.slot]
                        .as_mut()
                        .unwrap()
                        .operands
                        .clear();
                }
                (slot, true) => {
                    let slot = if let Some(slot) = slot {
                        slot
                    } else {
                        let slot = OperandId {
                            module: self.id,
                            slot: self.operands.len(),
                        };
                        self.operands.push(Some(Operand {
                            owner: OperandOwner::Instruction(plan.instruction),
                            index: 0,
                            value: None,
                        }));
                        self.instructions[plan.instruction.slot]
                            .as_mut()
                            .unwrap()
                            .operands
                            .push(slot);
                        slot
                    };
                    self.operands[slot.slot].as_mut().unwrap().value = plan.value;
                    if let Some(value) = plan.value {
                        self.values[value.slot].uses.push(slot);
                    }
                }
                (None, false) => {}
            }
        }
        self.functions[function.slot].as_mut().unwrap().return_type = return_ref;
        self.discard_use_list_orders();
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_reverse_link_failure_does_not_change_earlier_return_slots_or_signature() {
        let mut module = Module::new();
        let f = module
            .add_function_with_type("f", Type::Integer(32))
            .unwrap();
        let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let entry = module.append_block(f, None).unwrap();
        let other = module.append_block(f, None).unwrap();
        let first = module
            .append_instruction_with_operands(
                entry,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[one],
            )
            .unwrap();
        let second = module
            .append_instruction_with_operands(
                other,
                Opcode::Ret,
                None,
                InstructionData::Plain,
                &[one],
            )
            .unwrap();
        module.verify().unwrap();
        let slot = module.instruction(second).unwrap().operands()[0];
        module.values[one.slot].uses.retain(|&s| s != slot);
        let before = format!("{module:?}");
        assert_eq!(
            module.set_function_return_type_and_returns(
                f,
                Type::Void,
                &[(first, None), (second, None)]
            ),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}
