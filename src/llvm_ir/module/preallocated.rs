//! Call-frame contracts connecting preallocated parameters and setup bundles.
use super::*;
use crate::llvm_ir::ValueName;

impl Module {
    pub(super) fn check_preallocated_call(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(());
        }
        let Some(properties) = view.call(self, id)? else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::InvalidCall)
            };
        };
        let callee = view.input(
            self,
            *instruction.operands.first().ok_or(IrError::InvalidCall)?,
        )?;
        let mut count = 0;
        let mut fixed_marked = false;
        let fixed = match &properties.function_type {
            Some(Type::Function { parameters, .. }) => parameters.len(),
            _ => properties.argument_types.len(),
        };
        for index in 0..properties.argument_types.len() {
            if view.call_attribute(self, properties, callee, index, AttributeKind::Preallocated)? {
                count += 1;
                fixed_marked |= index < fixed;
            }
        }
        let mut bundles = properties
            .operand_bundles
            .iter()
            .enumerate()
            .filter(|(_, bundle)| bundle.kind() == Some(OperandBundleKind::Preallocated));
        let bundle = bundles.next();
        if bundles.next().is_some() {
            return Err(IrError::InvalidPreallocated);
        }
        if fixed_marked && (bundle.is_some() == (properties.tail_kind == TailCallKind::MustTail)) {
            return Err(IrError::InvalidPreallocated);
        }
        let Some((index, bundle)) = bundle else {
            return Ok(());
        };
        if bundle.input_types != [Type::Token] {
            return Err(IrError::InvalidPreallocated);
        }
        let range = properties
            .bundle_operand_range(index)
            .ok_or(IrError::InvalidCall)?;
        let slot = *instruction
            .operands
            .get(range.start)
            .ok_or(IrError::InvalidCall)?;
        let Some(token) = view.input(self, slot)? else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let ValueKind::Instruction(setup) = self.value(token)?.kind else {
            return Err(IrError::InvalidPreallocated);
        };
        let producer = self.instruction(setup)?;
        if producer.opcode != Opcode::Call || self.value(token)?.ty != Type::Token {
            return Err(IrError::InvalidPreallocated);
        }
        let Some(setup_properties) = view.call(self, setup)? else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::InvalidCall)
            };
        };
        if setup_properties.return_type != Type::Token
            || setup_properties.argument_types != [Type::Integer(32)]
        {
            return Err(IrError::InvalidPreallocated);
        }
        let Some(target) = view.input(
            self,
            *producer.operands.first().ok_or(IrError::InvalidCall)?,
        )?
        else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let Some(function) = self.called_function_for_signature(setup_properties, target)? else {
            return Err(IrError::InvalidPreallocated);
        };
        if view
            .name(self, self.function(function)?.value)?
            .and_then(ValueName::as_bytes)
            != Some(b"llvm.call.preallocated.setup")
        {
            return Err(IrError::InvalidPreallocated);
        }
        let Some(size) =
            view.input(self, *producer.operands.get(1).ok_or(IrError::InvalidCall)?)?
        else {
            return if allow_pending {
                Ok(())
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let Some(Constant::Integer(size)) = &self.value(size)?.constant else {
            return Err(IrError::InvalidPreallocated);
        };
        // An unfilled callee may later supply inherited parameter attributes.
        if !(allow_pending && callee.is_none()) && (count == 0 || size.to_usize() != Some(count)) {
            return Err(IrError::InvalidPreallocated);
        }
        // One setup frame belongs to at most one consuming call. Include this
        // candidate explicitly: a proposed operand has no reverse use yet.
        let mut consumers = HashSet::from([id]);
        for &usage in self.value(token)?.uses() {
            let OperandOwner::Instruction(user) = self.operand(usage)?.owner else {
                continue;
            };
            let Some(properties) = view.call(self, user)? else {
                continue;
            };
            for (index, bundle) in properties.operand_bundles.iter().enumerate() {
                if bundle.kind() != Some(OperandBundleKind::Preallocated) {
                    continue;
                }
                let range = properties
                    .bundle_operand_range(index)
                    .ok_or(IrError::InvalidCall)?;
                let instruction = self.instruction(user)?;
                if let Some(&slot) = instruction.operands.get(range.start)
                    && view.input(self, slot)? == Some(token)
                {
                    consumers.insert(user);
                    if consumers.len() > 1 {
                        return Err(IrError::InvalidPreallocated);
                    }
                }
            }
        }
        Ok(())
    }

    /// Recheck direct call users (of a function or setup token). No traversal
    /// through arbitrary token operations is needed: a bundle requires the
    /// setup call itself. Views make this work for unpublished local edits.
    pub(super) fn check_preallocated_users(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let mut seen = HashSet::new();
        for &slot in self.value(value)?.uses() {
            if let OperandOwner::Instruction(id) = self.operand(slot)?.owner
                && seen.insert(id)
            {
                self.check_preallocated_call(id, view, true)?;
                if let Some(result) = self.instruction(id)?.result
                    && self.value(result)?.ty == Type::Token
                {
                    for &user in self.value(result)?.uses() {
                        if let OperandOwner::Instruction(consumer) = self.operand(user)?.owner {
                            self.check_preallocated_call(consumer, view, true)?;
                        }
                    }
                }
            }
        }
        Ok(())
    }

    pub(super) fn check_preallocated_instruction(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        self.check_preallocated_call(id, view, true)?;
        if let Some(result) = self.instruction(id)?.result
            && self.value(result)?.ty == Type::Token
        {
            self.check_preallocated_users(result, view)?;
        }
        Ok(())
    }
}
