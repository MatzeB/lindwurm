//! Checked retirement of function declarations and their arena identities.
use super::*;

impl Module {
    /// Erase function declarations, retaining all definitions and other symbols.
    /// Definitions (including staged definitions with no blocks) are rejected.
    /// Every function/argument use must belong to function-data inputs of another
    /// selected declaration. Metadata/debug references and context wrappers whose
    /// scope names a selected function must be repaired or retired first.
    ///
    /// Checks precede mutation; failure and empty sets preserve all state.
    /// Duplicate IDs are ignored. Function/argument/input handles are retired,
    /// surviving handles and use order remain stable, and symbol names become
    /// available again. Attribute groups and metadata nodes remain context-owned.
    /// Actual edits discard use-list hints; directives scoped to erased functions
    /// are discarded even if their construction target has not been assigned.
    /// Returns the distinct declaration count.
    pub fn erase_function_declarations(
        &mut self,
        functions: &[FunctionId],
    ) -> Result<usize, IrError> {
        let mut selected = HashSet::default();
        let mut ordered = Vec::new();
        let mut values = Vec::new();
        let mut names = Vec::new();
        for &id in functions {
            let function = self.function(id)?;
            if !function.declaration || !function.blocks.is_empty() {
                return Err(IrError::InvalidDeclaration);
            }
            if !selected.insert(id) {
                continue;
            }
            if self.value(function.value)?.kind != ValueKind::Function(id) {
                return Err(IrError::BrokenLink);
            }
            values.push(function.value);
            if let Some(super::super::ValueName::Named(name)) = self.names.get(&function.value) {
                if self.global_names.get(name) != Some(&function.value) {
                    return Err(IrError::BrokenLink);
                }
                names.push(name.clone());
            }
            for (index, &argument) in function.arguments.iter().enumerate() {
                if self.value(argument)?.kind
                    != (ValueKind::Argument {
                        function: id,
                        index,
                    })
                {
                    return Err(IrError::BrokenLink);
                }
                values.push(argument);
            }
            ordered.push(id);
        }
        if ordered.is_empty() {
            return Ok(0);
        }
        if self
            .metadata_values
            .iter()
            .flatten()
            .any(|wrapper| wrapper.scope.is_some_and(|scope| selected.contains(&scope)))
        {
            return Err(IrError::LiveUses);
        }
        for &value in &values {
            for &slot in self.value(value)?.uses() {
                let operand = self.operand(slot)?;
                if operand.value != Some(value) {
                    return Err(IrError::BrokenLink);
                }
                let OperandOwner::Function(owner) = operand.owner else {
                    return Err(IrError::LiveUses);
                };
                if !selected.contains(&owner) {
                    return Err(IrError::LiveUses);
                }
                if self
                    .function(owner)?
                    .data
                    .get(operand.index)
                    .map(|data| data.operand)
                    != Some(slot)
                {
                    return Err(IrError::BrokenLink);
                }
            }
        }
        let mut slots = Vec::new();
        let mut disconnect: HashMap<ValueId, HashSet<OperandId>> = HashMap::default();
        for &id in &ordered {
            for (index, data) in self.function(id)?.data.iter().enumerate() {
                let operand = self.operand(data.operand)?;
                if operand.owner != OperandOwner::Function(id) || operand.index != index {
                    return Err(IrError::BrokenLink);
                }
                slots.push(data.operand);
                if let Some(input) = operand.value {
                    self.value(input)?;
                    disconnect.entry(input).or_default().insert(data.operand);
                }
            }
        }
        for (&input, removed) in &disconnect {
            let mut found = HashSet::default();
            for &slot in self.value(input)?.uses() {
                if removed.contains(&slot) && !found.insert(slot) {
                    return Err(IrError::BrokenLink);
                }
            }
            if found.len() != removed.len() {
                return Err(IrError::BrokenLink);
            }
        }
        self.discard_use_list_orders();
        for order in &mut self.use_list_orders {
            if order.scope.is_some_and(|scope| selected.contains(&scope)) {
                order.discarded = true;
                order.scope = None;
            }
        }
        for (input, removed) in disconnect {
            self.values[input.slot()]
                .uses
                .retain(|slot| !removed.contains(slot));
        }
        for slot in slots {
            self.operands[slot.slot()] = None;
        }
        for value in values {
            debug_assert!(self.values[value.slot()].uses.is_empty());
            self.values[value.slot()].kind = ValueKind::Erased;
            self.names.remove(&value);
        }
        for name in names {
            self.global_names.remove(&name);
        }
        for &id in &ordered {
            self.functions[id.slot()] = None;
        }
        self.items
            .retain(|item| !matches!(item, ModuleItem::Function(id) if selected.contains(id)));
        Ok(ordered.len())
    }

    /// Erase one unused declaration. Function definitions are rejected.
    pub fn erase_function_declaration(&mut self, function: FunctionId) -> Result<(), IrError> {
        self.erase_function_declarations(&[function]).map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_input_link_failures_do_not_retire_earlier_symbols_or_touch_names_and_hints() {
        for duplicate in [false, true] {
            let mut module = Module::new();
            let first = module
                .add_function_signature("first", Type::Void, false, true)
                .unwrap();
            let second = module
                .add_function_signature("second", Type::Void, false, true)
                .unwrap();
            let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
            let slot = module
                .add_function_data(second, FunctionDataKind::Prefix, Type::Integer(32))
                .unwrap();
            module.set_operand(slot, one).unwrap();
            let hint = module
                .reserve_use_list_order(Some(first), vec![1, 0])
                .unwrap();
            if duplicate {
                module.values[one.slot()].uses.push(slot);
            } else {
                module.values[one.slot()].uses.clear();
            }
            let names = module.names.clone();
            let symbols = module.global_names.clone();
            let items = module.items.clone();
            let operands = module.operands.clone();
            let values: Vec<_> = module
                .values
                .iter()
                .map(|v| (v.kind, v.uses.clone()))
                .collect();
            assert_eq!(
                module.erase_function_declarations(&[first, second]),
                Err(IrError::BrokenLink)
            );
            assert!(module.function(first).is_ok());
            assert!(module.function(second).is_ok());
            assert_eq!(module.names, names);
            assert_eq!(module.global_names, symbols);
            assert_eq!(module.items, items);
            assert_eq!(module.operands, operands);
            assert_eq!(
                module
                    .values
                    .iter()
                    .map(|v| (v.kind, v.uses.clone()))
                    .collect::<Vec<_>>(),
                values
            );
            assert_eq!(module.use_list_order(hint).unwrap().scope, Some(first));
            assert!(!module.use_list_order(hint).unwrap().discarded);
        }
    }
}
