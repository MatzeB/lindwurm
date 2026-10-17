//! Checked retirement of complete functions and their dependent context values.
use super::*;

impl Module {
    /// Erase complete function definitions or declarations as one checked set.
    /// Recursive calls and internal references between selected functions are
    /// allowed. Blocks (including entries), instructions, debug records, local
    /// metadata value wrappers, and constants depending on erased values retire
    /// together. Context metadata nodes and ordinary input constants survive.
    /// Every use of an erased value must be inside this set; retained globals,
    /// functions, metadata nodes and wrappers with outside users prevent deletion.
    ///
    /// All checks precede mutation. Duplicate IDs are ignored. Failure and empty
    /// selections preserve state; successful edits discard use-list hints and
    /// release symbol names. Surviving handles and use order remain stable, and
    /// no retired arena slot is reused. Returns the distinct function count.
    pub fn erase_functions(&mut self, functions: &[FunctionId]) -> Result<usize, IrError> {
        let mut selected = HashSet::new();
        let mut ordered = Vec::new();
        let mut values = Vec::new();
        let mut owners = Vec::new();
        let mut blocks = HashSet::new();
        let mut instructions = HashSet::new();
        let mut records = HashSet::new();
        let mut names = Vec::new();
        for &id in functions {
            let function = self.function(id)?;
            if !selected.insert(id) {
                continue;
            }
            if self.value(function.value)?.kind != ValueKind::Function(id) {
                return Err(IrError::BrokenLink);
            }
            ordered.push(id);
            values.push(function.value);
            owners.push(OperandOwner::Function(id));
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
            for &block_id in &function.blocks {
                let block = self.block(block_id)?;
                if block.parent != id
                    || !blocks.insert(block_id)
                    || self.value(block.value)?.kind != ValueKind::Block(block_id)
                {
                    return Err(IrError::BrokenLink);
                }
                values.push(block.value);
                let mut item_instructions = Vec::new();
                for item in &block.items {
                    match *item {
                        BlockItem::Instruction(instruction_id) => {
                            let instruction = self.instruction(instruction_id)?;
                            if instruction.parent != block_id
                                || !instructions.insert(instruction_id)
                            {
                                return Err(IrError::BrokenLink);
                            }
                            if let Some(result) = instruction.result {
                                if self.value(result)?.kind
                                    != ValueKind::Instruction(instruction_id)
                                {
                                    return Err(IrError::BrokenLink);
                                }
                                values.push(result);
                            }
                            item_instructions.push(instruction_id);
                            owners.push(OperandOwner::Instruction(instruction_id));
                        }
                        BlockItem::DebugRecord(record_id) => {
                            if self.debug_record(record_id)?.parent != block_id
                                || !records.insert(record_id)
                            {
                                return Err(IrError::BrokenLink);
                            }
                            owners.push(OperandOwner::DebugRecord(record_id));
                        }
                    }
                }
                if item_instructions != block.instructions {
                    return Err(IrError::BrokenLink);
                }
            }
        }
        if ordered.is_empty() {
            return Ok(0);
        }
        // Scoped wrappers can retain a function without an operand reference.
        // Include even unused wrappers, so no context scope outlives its owner.
        for (slot, wrapper) in self.metadata_values.iter().enumerate() {
            let Some(wrapper) = wrapper else { continue };
            if wrapper.scope.is_some_and(|scope| selected.contains(&scope)) {
                let id = MetadataAsValueId {
                    module: self.id,
                    slot,
                };
                if self.value(wrapper.value)?.kind != ValueKind::MetadataAsValue(id) {
                    return Err(IrError::BrokenLink);
                }
                values.push(wrapper.value);
            }
        }
        // Discover constant/wrapper users of doomed values. They can disappear
        // only when their entire user graph is internal to the deletion set.
        let mut value_set: HashSet<_> = values.iter().copied().collect();
        let mut wrappers = HashSet::new();
        let mut cursor = 0;
        while cursor < values.len() {
            let value = values[cursor];
            cursor += 1;
            match self.value(value)?.kind {
                ValueKind::MetadataAsValue(id) => {
                    if self.metadata_as_value(id)?.value != value {
                        return Err(IrError::BrokenLink);
                    }
                    wrappers.insert(id);
                    owners.push(OperandOwner::MetadataAsValue(id));
                }
                ValueKind::Constant => {
                    // A discovered constant has an operand referencing the
                    // doomed graph, so it cannot be an interned literal.
                    let constant = self
                        .value(value)?
                        .constant
                        .as_ref()
                        .ok_or(IrError::BrokenLink)?;
                    if LiteralConstantKey::new(constant).is_some() {
                        return Err(IrError::BrokenLink);
                    }
                    owners.push(OperandOwner::Constant(value));
                }
                _ => {}
            }
            for &slot in self.value(value)?.uses() {
                let operand = self.operand(slot)?;
                if operand.value != Some(value) {
                    return Err(IrError::BrokenLink);
                }
                let dependent = match operand.owner {
                    OperandOwner::Constant(id) => Some(id),
                    OperandOwner::MetadataAsValue(id) => Some(self.metadata_as_value(id)?.value),
                    _ => None,
                };
                if let Some(dependent) = dependent
                    && value_set.insert(dependent)
                {
                    values.push(dependent);
                }
            }
        }
        let mut slots = HashSet::new();
        let mut disconnect: HashMap<ValueId, HashSet<OperandId>> = HashMap::new();
        for owner in owners {
            for (index, slot) in self.owner_operands(owner)?.enumerate() {
                let operand = self.operand(slot)?;
                if operand.owner != owner || operand.index != index || !slots.insert(slot) {
                    return Err(IrError::BrokenLink);
                }
                if let Some(input) = operand.value {
                    self.value(input)?;
                    disconnect.entry(input).or_default().insert(slot);
                }
            }
        }
        for &value in &values {
            for &slot in self.value(value)?.uses() {
                if !slots.contains(&slot) {
                    return Err(IrError::LiveUses);
                }
            }
        }
        // Validate reverse links, including repeated inputs and retained inputs,
        // before teardown. Grouped filtering preserves surviving use order.
        for (&input, removed) in &disconnect {
            let mut found = HashSet::new();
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
            self.values[input.slot]
                .uses
                .retain(|slot| !removed.contains(slot));
        }
        for slot in slots {
            self.operands[slot.slot] = None;
        }
        for value in values {
            debug_assert!(self.values[value.slot].uses.is_empty());
            self.values[value.slot].kind = ValueKind::Erased;
            self.values[value.slot].constant = None;
            self.names.remove(&value);
        }
        for id in wrappers {
            self.metadata_values[id.slot] = None;
        }
        for id in records {
            self.debug_records[id.slot] = None;
        }
        for id in instructions {
            self.instructions[id.slot] = None;
        }
        for id in blocks {
            self.blocks[id.slot] = None;
        }
        for &id in &ordered {
            self.functions[id.slot] = None;
        }
        for name in names {
            self.global_names.remove(&name);
        }
        self.items
            .retain(|item| !matches!(item, ModuleItem::Function(id) if selected.contains(id)));
        Ok(ordered.len())
    }

    /// Erase one complete function with no outside users of its owned values.
    pub fn erase_function(&mut self, function: FunctionId) -> Result<(), IrError> {
        self.erase_functions(&[function]).map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_retained_input_reverse_links_fail_before_any_function_is_retired() {
        for duplicate in [false, true] {
            let mut module = crate::llvm_parse::parse_module("declare void @external()\ndefine void @first() {\nentry:\n ret void\n}\ndefine void @second() {\nentry:\n call void @external()\n ret void\n}\n").unwrap();
            let ids: Vec<_> = module.functions().map(|(id, _)| id).collect();
            let value = module.function(ids[0]).unwrap().value;
            let slot = module.value(value).unwrap().uses()[0];
            if duplicate {
                module.values[value.slot].uses.push(slot);
            } else {
                module.values[value.slot].uses.clear();
            }
            let uses = module.values[value.slot].uses.clone();
            let hint = module
                .reserve_use_list_order(Some(ids[1]), vec![1, 0])
                .unwrap();
            let lengths = (
                module.values.len(),
                module.operands.len(),
                module.instructions.len(),
            );
            assert_eq!(module.erase_functions(&ids[1..]), Err(IrError::BrokenLink));
            assert_eq!(module.values[value.slot].uses, uses);
            assert_eq!(
                (
                    module.values.len(),
                    module.operands.len(),
                    module.instructions.len()
                ),
                lengths
            );
            assert!(!module.use_list_orders[hint.slot].discarded);
            for id in ids {
                assert!(module.function(id).is_ok());
            }
            assert!(module.named_global(b"first").is_some());
            assert!(module.named_global(b"second").is_some());
            assert!(module.operand(slot).is_ok());
        }
    }
}
