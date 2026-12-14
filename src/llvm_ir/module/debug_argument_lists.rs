//! Typed DIArgList inputs and transactional slot-preserving edits.
use super::super::DebugNodeKind;
use super::*;

impl Module {
    /// Empty the argument list `node`, which nothing reads any more, so that its values lose
    /// these uses; false for any other metadata.
    pub(super) fn release_argument_list(&mut self, node: MetadataId) -> bool {
        let Some(MetadataNodeData::Specialized {
            kind: DebugNodeKind::ArgumentList,
            fields,
        }) = &mut self.metadata_nodes[node.slot()].data
        else {
            return false;
        };
        for (_, field) in std::mem::take(fields) {
            let MetadataValue::TypedValue { operand, .. } = field else {
                continue;
            };
            if let Some(value) = self.operands.get(operand.slot()).and_then(|o| o.value) {
                self.unlink_use(value, operand);
            }
            self.operands.set(operand.slot(), None);
        }
        true
    }

    pub(super) fn check_debug_argument_values(&self, values: &[ValueId]) -> Result<(), IrError> {
        let mut scope = None;
        for &value in values {
            let data = self.value(value)?;
            if matches!(data.kind, ValueKind::InlineAsm(_))
                || matches!(
                    self.types[data.ty],
                    Type::Void | Type::Metadata | Type::Function { .. }
                )
            {
                return Err(IrError::InvalidMetadata);
            }
            self.check_type_structure(&self.types[data.ty])?;
            if let Some(function) = self.value_function(value)? {
                if scope.is_some_and(|scope| scope != function) {
                    return Err(IrError::CrossFunction);
                }
                scope = Some(function);
            }
        }
        Ok(())
    }

    fn debug_argument_slots(
        &self,
        node: MetadataId,
        allow_shell: bool,
    ) -> Result<Option<Vec<OperandId>>, IrError> {
        let metadata = self.metadata_node(node)?;
        let fields = match &metadata.data {
            Some(MetadataNodeData::Specialized {
                kind: DebugNodeKind::ArgumentList,
                fields,
            }) => fields,
            Some(_) => return Ok(None),
            None if allow_shell => return Ok(Some(vec![])),
            None => return Err(IrError::BrokenLink),
        };
        if metadata.number.is_some() || metadata.distinct {
            return Err(IrError::InvalidMetadata);
        }
        let data = metadata.data.as_ref().unwrap();
        data.validate_types(&self.types)?;
        data.validate_debug(metadata.distinct)?;
        self.check_metadata_inputs(node, data)?;
        let mut slots = vec![];
        for (_, field) in fields {
            let MetadataValue::TypedValue { operand, .. } = field else {
                unreachable!()
            };
            if let Some(value) = self.operand(*operand)?.value
                && !self.is_use_of(value, *operand)?
            {
                return Err(IrError::BrokenLink);
            }
            slots.push(*operand);
        }
        Ok(Some(slots))
    }

    /// Ordered ValueId snapshot of a DIArgList, including repeated arguments.
    /// Other installed metadata kinds return None; unfilled inputs/shells error.
    /// Values must have a valid ValueAsMetadata category and one coherent local
    /// function scope. This does not check a consumer's DIExpression indices.
    pub fn debug_argument_list(&self, node: MetadataId) -> Result<Option<Vec<ValueId>>, IrError> {
        let Some(slots) = self.debug_argument_slots(node, false)? else {
            return Ok(None);
        };
        let values = slots
            .into_iter()
            .map(|slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<Vec<_>, _>>()?;
        self.check_debug_argument_values(&values)?;
        Ok(Some(values))
    }

    /// Create a fresh anonymous argument list from native value handles. No
    /// source parser, numbered definition or metadata field assembly is needed.
    /// Invalid values/scopes fail before allocation; later failures retire the
    /// fresh construction state without changing existing uses or hints.
    pub fn add_debug_argument_list(&mut self, values: &[ValueId]) -> Result<MetadataId, IrError> {
        self.check_debug_argument_values(values)?;
        let count = self.metadata_nodes.len();
        let node = self.reserve_inline_metadata(false);
        if let Err(error) = self.set_debug_argument_list(node, values) {
            self.metadata_nodes.truncate(count);
            return Err(error);
        }
        Ok(node)
    }

    /// Fill a fresh anonymous shell or replace an argument list, reusing slots
    /// at surviving positions and retiring a removed tail. Growth gets fresh
    /// slots. Existing metadata/wrapper identities and unchanged uses survive.
    /// Raw preallocated slots must first be installed through generic payload
    /// construction; unlisted slots are rejected rather than orphaned.
    /// All value/scope/category and retained-link checks precede allocation;
    /// generic metadata validation checks the final publication graph. Failure
    /// restores all state, including newly allocated slots, and no-ops retain
    /// hints. Real edits conservatively invalidate hints. Clients remain
    /// responsible for updating associated DW_OP_LLVM_arg expression indices.
    pub fn set_debug_argument_list(
        &mut self,
        node: MetadataId,
        values: &[ValueId],
    ) -> Result<(), IrError> {
        self.check_debug_argument_values(values)?;
        let original = self.metadata_node(node)?;
        if original.number.is_some() || original.distinct {
            return Err(IrError::InvalidMetadata);
        }
        let slots = self
            .debug_argument_slots(node, true)?
            .ok_or(IrError::InvalidMetadata)?;
        let declared: HashSet<_> = slots.iter().copied().collect();
        for (index, operand) in self.operands.iter().enumerate() {
            if operand
                .as_ref()
                .is_some_and(|operand| operand.owner == OperandOwner::Metadata(node))
                && !declared.contains(&OperandId::new(self.id, index))
            {
                return Err(IrError::BrokenLink);
            }
        }
        if self
            .metadata_uses(node)?
            .iter()
            .any(|use_| !matches!(use_.owner, MetadataUseOwner::MetadataAsValue(_)))
        {
            return Err(IrError::InvalidMetadata);
        }
        if original.data.is_some()
            && slots.len() == values.len()
            && slots.iter().zip(values).all(|(&slot, &value)| {
                self.operands.get(slot.slot()).as_ref().unwrap().value == Some(value)
            })
        {
            return Ok(());
        }

        let operand_count = self.operands.len();
        let mut fields = vec![];
        let mut assignments = vec![];
        for (index, &value) in values.iter().enumerate() {
            let slot = if let Some(&slot) = slots.get(index) {
                slot
            } else {
                self.add_metadata_value_operand(node, index)?
            };
            fields.push((
                None,
                MetadataValue::TypedValue {
                    ty: self.values[value.slot()].ty,
                    operand: slot,
                },
            ));
            assignments.push((slot, value));
        }
        let data = MetadataNodeData::Specialized {
            kind: DebugNodeKind::ArgumentList,
            fields,
        };
        if let Err(error) = self.rewrite_metadata_data(node, false, data, &assignments) {
            self.operands.truncate(operand_count);
            return Err(error);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_retained_reverse_use_fails_before_growing_the_list() {
        let mut module = Module::new();
        let value = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let list = module.add_debug_argument_list(&[value]).unwrap();
        module.clear_uses(value);
        let before = format!("{module:?}");
        assert_eq!(module.debug_argument_list(list), Err(IrError::BrokenLink));
        assert_eq!(
            module.set_debug_argument_list(list, &[value, value]),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}
