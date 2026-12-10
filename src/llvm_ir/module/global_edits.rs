//! Checked global declaration/definition transitions without replacing identity.
use super::intrinsic_uses::IntrinsicUseRole;
use super::*;

impl Module {
    /// Install an initializer or clear it to turn a definition into a declaration.
    /// The value must be a module-owned constant with the global's value type.
    /// Function/global/alias/ifunc addresses are valid pointer constants too.
    /// Existing initializer slots are reused while present; clearing retires the
    /// slot, and subsequent promotion allocates a fresh one. Global/value IDs,
    /// names, item positions, metadata and other properties are retained.
    ///
    /// Linkage must be valid for the final declaration/definition state. Use
    /// set_global_properties_and_initializer to change both in one transaction.
    /// All checks precede mutation. Failure and no-ops preserve links/use order
    /// and hints; real changes invalidate installed use-list directives.
    pub fn set_global_initializer(
        &mut self,
        id: GlobalId,
        initializer: Option<ValueId>,
    ) -> Result<(), IrError> {
        let properties = self.global(id)?.properties.clone();
        self.set_global_properties_and_initializer(id, properties, initializer)
    }

    /// Change properties and declaration/definition state against their final
    /// configuration. Address-space changes require replacing the global value
    /// and are rejected, as by set_global_properties. The value type, mutability,
    /// alignment, attributes and metadata are unchanged. Staged unfilled slots
    /// may be filled or retired. Failure preserves the complete prior state.
    pub fn set_global_properties_and_initializer(
        &mut self,
        id: GlobalId,
        properties: GlobalProperties,
        initializer: Option<ValueId>,
    ) -> Result<(), IrError> {
        let global = self.global(id)?;
        let value = self.value(global.value)?;
        if value.kind != ValueKind::Global(id) {
            return Err(IrError::BrokenLink);
        }
        self.check_global_properties(
            &properties,
            initializer.is_some(),
            &self.types[global.value_type],
            global.constant,
        )?;
        if self.types[value.ty]
            != (Type::Pointer {
                address_space: properties.address_space,
            })
        {
            return Err(IrError::TypeMismatch);
        }
        if let Some(input) = initializer {
            self.check_global_initializer_value(&self.types[global.value_type], input)?;
            self.check_global_initializer_linkage(&properties, input)?;
        }
        let old_slot = global.initializer;
        let old_value = if let Some(slot) = old_slot {
            let operand = self.operand(slot)?;
            if operand.owner != OperandOwner::Global(id) || operand.index != 0 {
                return Err(IrError::BrokenLink);
            }
            if let Some(input) = operand.value
                && self
                    .value(input)?
                    .uses
                    .iter()
                    .filter(|&&s| s == slot)
                    .count()
                    != 1
            {
                return Err(IrError::BrokenLink);
            }
            if initializer != operand.value
                && let Some(input) = initializer
                && self.value(input)?.uses.contains(&slot)
            {
                return Err(IrError::BrokenLink);
            }
            operand.value
        } else {
            None
        };
        if global.properties == properties
            && old_value == initializer
            && old_slot.is_some() == initializer.is_some()
        {
            return Ok(());
        }

        if global.properties.linkage != properties.linkage
            || old_slot.is_some() != initializer.is_some()
        {
            self.check_alias_definition_change(
                global.value,
                properties.linkage,
                initializer.is_none(),
            )?;
        }
        // Preflight is complete. Slot allocation and the following edits cannot
        // fail; unmodified links retain their original reverse-use positions.
        let new_slot = match (old_slot, initializer) {
            (_, None) => None,
            (Some(slot), Some(_)) => Some(slot),
            (None, Some(_)) => {
                let slot = OperandId {
                    module: self.id,
                    slot: self.operands.len(),
                };
                self.operands.push(Some(Operand {
                    owner: OperandOwner::Global(id),
                    index: 0,
                    value: None,
                }));
                Some(slot)
            }
        };
        if old_value != initializer {
            if let (Some(input), Some(slot)) = (old_value, old_slot) {
                self.values[input.slot].uses.retain(|&s| s != slot);
            }
            if let (Some(input), Some(slot)) = (initializer, new_slot) {
                self.values[input.slot].uses.push(slot);
            }
        }
        if let Some(slot) = new_slot {
            self.operands[slot.slot].as_mut().unwrap().value = initializer;
        } else if let Some(slot) = old_slot {
            self.operands[slot.slot] = None;
        }
        let global = self.globals[id.slot].as_mut().unwrap();
        global.initializer = new_slot;
        global.properties = properties;
        self.discard_use_list_orders();
        Ok(())
    }

    /// Change the global's constant/mutable qualifier without replacing identity.
    /// Common definitions must remain mutable. Links and use-list hints stay intact.
    pub fn set_global_constant(&mut self, id: GlobalId, constant: bool) -> Result<(), IrError> {
        let global = self.global(id)?;
        self.check_global_properties(
            &global.properties,
            global.initializer.is_some(),
            &self.types[global.value_type],
            constant,
        )?;
        self.globals[id.slot].as_mut().unwrap().constant = constant;
        Ok(())
    }

    pub(super) fn check_global_initializer_linkage(
        &self,
        properties: &GlobalProperties,
        initializer: ValueId,
    ) -> Result<(), IrError> {
        if properties.linkage == Linkage::Common
            && self.constant_is_null_value(initializer)? != Some(true)
        {
            return Err(IrError::InvalidGlobalProperties);
        }
        Ok(())
    }

    pub(super) fn check_global_initializer_value(
        &self,
        value_type: &Type,
        value: ValueId,
    ) -> Result<(), IrError> {
        let candidate = self.value(value)?;
        self.check_constant_input(value)?;
        if self.types[candidate.ty] != *value_type {
            return Err(IrError::TypeMismatch);
        }
        if !self.defer_instruction_metadata_contracts {
            self.check_intrinsic_value_use(
                value,
                IntrinsicUseRole::Data,
                StorageContractView::default(),
                true,
            )?;
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn malformed_existing_slots_fail_before_properties_links_or_hints_change() {
        for corruption in 0..5 {
            let mut module =
                crate::llvm_parse::parse_module("@g = global i32 1\n@other = global i32 1\n")
                    .unwrap();
            let globals: Vec<_> = module.globals().map(|(id, _)| id).collect();
            let slot = module.global(globals[0]).unwrap().initializer.unwrap();
            let old = module.operand(slot).unwrap().value.unwrap();
            let new = module.add_integer_constant(Type::Integer(32), 2).unwrap();
            match corruption {
                0 => {
                    module.operands[slot.slot].as_mut().unwrap().owner =
                        OperandOwner::Global(globals[1])
                }
                1 => module.operands[slot.slot].as_mut().unwrap().index = 1,
                2 => module.values[old.slot].uses.retain(|&s| s != slot),
                3 => module.values[old.slot].uses.push(slot),
                4 => module.values[new.slot].uses.push(slot),
                _ => unreachable!(),
            }
            let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
            let properties = GlobalProperties {
                section: Some(b"changed".to_vec()),
                ..GlobalProperties::default()
            };
            let before = format!("{module:?}");
            assert_eq!(
                module.set_global_properties_and_initializer(globals[0], properties, Some(new)),
                Err(IrError::BrokenLink)
            );
            assert_eq!(format!("{module:?}"), before);
            assert!(!module.use_list_orders[hint.slot].discarded);
        }
    }
}
