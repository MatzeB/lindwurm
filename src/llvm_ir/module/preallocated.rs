//! Call-frame contracts connecting preallocated parameters and setup bundles.
use super::*;

impl Module {
    pub(super) fn check_preallocated_call(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        self.check_preallocated_protocol(id, view, allow_pending)?;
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
        let fixed = match properties.function_type.map(|ty| &self.types[ty]) {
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
        if bundle.input_types != [TypeRef::TOKEN] {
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
        let Some(size) = self.preallocated_setup_count(token, view, allow_pending)? else {
            return Ok(());
        };
        // An unfilled callee may later supply inherited parameter attributes.
        if !(allow_pending && callee.is_none()) && (count == 0 || size.to_usize() != Some(count)) {
            return Err(IrError::InvalidPreallocated);
        }
        // One setup frame belongs to at most one consuming call. Include this
        // candidate explicitly: a proposed operand has no reverse use yet.
        let mut consumers = HashSet::from_iter([id]);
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

    /// Recheck call users through constant DAGs (of a function or setup token). No traversal
    /// through arbitrary token operations is needed: a bundle requires the
    /// setup call itself. Views make this work for unpublished local edits.
    pub(super) fn check_preallocated_users(
        &self,
        value: ValueId,
        view: StorageContractView<'_>,
    ) -> Result<(), IrError> {
        let mut seen = HashSet::default();
        let mut pending = vec![value];
        let mut seen_values = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen_values.insert(value) {
                continue;
            }
            for &slot in self.value(value)?.uses() {
                if let OperandOwner::Constant(owner) = self.operand(slot)?.owner {
                    pending.push(owner);
                }

                if let OperandOwner::Instruction(id) = self.operand(slot)?.owner
                    && seen.insert(id)
                {
                    self.check_preallocated_call(id, view, true)?;
                    if let Some(result) = self.instruction(id)?.result
                        && self.value(result)?.ty == TypeRef::TOKEN
                    {
                        for &user in self.value(result)?.uses() {
                            if let OperandOwner::Instruction(consumer) = self.operand(user)?.owner {
                                self.check_preallocated_call(consumer, view, true)?;
                            }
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
            && self.value(result)?.ty == TypeRef::TOKEN
        {
            self.check_preallocated_users(result, view)?;
        }
        Ok(())
    }
}
