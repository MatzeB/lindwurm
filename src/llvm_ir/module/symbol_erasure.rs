//! Checked retirement of global symbols and their dependent context values.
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
        let values = functions
            .iter()
            .map(|&id| self.function(id).map(|f| f.value))
            .collect::<Result<Vec<_>, _>>()?;
        self.erase_global_values(&values)
    }

    /// Erase global variables, aliases, ifuncs and complete functions as one set.
    /// References between selected symbols are allowed, including recursive
    /// initializer/call graphs. Dependent constants and metadata-as-value
    /// wrappers retire when every use is internal to the deletion set. Ordinary
    /// input constants, context metadata nodes, attribute groups and comdats
    /// survive. Any outside user prevents deletion; metadata is never salvaged
    /// implicitly. Unfilled inputs can be torn down during staged construction.
    ///
    /// All checks precede mutation. Duplicate IDs are ignored. Failure and empty
    /// selections preserve state. Success releases names, discards use-list hints
    /// and retires value/object/operand handles without reusing their slots.
    /// Returns the number of distinct selected symbols, excluding dependents.
    pub fn erase_global_values(&mut self, symbols: &[ValueId]) -> Result<usize, IrError> {
        self.erase_symbol_graph(symbols, None, None)
    }

    pub(super) fn erase_function_body_contents(
        &mut self,
        function: FunctionId,
    ) -> Result<(), IrError> {
        let value = self.function(function)?.value;
        self.erase_symbol_graph(&[value], Some(function), None)
            .map(|_| ())
    }

    /// The body of `function` erased as [`Self::erase_function_body_contents`] does, except
    /// that the blocks in `labels` stay, empty, as the function's labels, and that the module's
    /// use-list orders stay as they are (see [`Self::strip_definition`]).
    pub(super) fn strip_function_body(
        &mut self,
        function: FunctionId,
        labels: &HashSet<BlockId>,
    ) -> Result<(), IrError> {
        let value = self.function(function)?.value;
        self.erase_symbol_graph(&[value], Some(function), Some(labels))
            .map(|_| ())
    }

    fn erase_symbol_graph(
        &mut self,
        symbols: &[ValueId],
        retained_function: Option<FunctionId>,
        labels: Option<&HashSet<BlockId>>,
    ) -> Result<usize, IrError> {
        let kept = |block: BlockId| labels.is_some_and(|labels| labels.contains(&block));
        let mut function_ids = Vec::new();
        let mut globals = HashSet::default();
        let mut indirect = HashSet::default();
        let mut symbol_set = HashSet::default();
        let mut selected = HashSet::default();
        let mut ordered = Vec::new();
        let mut values = Vec::new();
        let mut owners = Vec::new();
        let mut blocks = HashSet::default();
        let mut instructions = HashSet::default();
        let mut records = HashSet::default();
        let mut names = Vec::new();
        for &value in symbols {
            let kind = self.value(value)?.kind;
            if !symbol_set.insert(value) {
                continue;
            }
            match kind {
                ValueKind::Function(id) => {
                    if self.function(id)?.value != value {
                        return Err(IrError::BrokenLink);
                    }
                    function_ids.push(id);
                    continue;
                }
                ValueKind::Global(id) => {
                    if self.global(id)?.value != value || !globals.insert(id) {
                        return Err(IrError::BrokenLink);
                    }
                    owners.push(OperandOwner::Global(id));
                }
                ValueKind::IndirectSymbol(id) => {
                    if self.indirect_symbol(id)?.value != value || !indirect.insert(id) {
                        return Err(IrError::BrokenLink);
                    }
                    owners.push(OperandOwner::IndirectSymbol(id));
                }
                _ => return Err(IrError::InvalidGlobalValue),
            }
            values.push(value);
            if let Some(super::super::ValueName::Named(name)) = self.names.get(&value) {
                if self.global_names.get(name) != Some(&value) {
                    return Err(IrError::BrokenLink);
                }
                names.push(name.clone());
            }
        }
        for &id in &function_ids {
            let function = self.function(id)?;
            if !selected.insert(id) {
                continue;
            }
            if self.value(function.value)?.kind != ValueKind::Function(id) {
                return Err(IrError::BrokenLink);
            }
            ordered.push(id);
            owners.push(OperandOwner::Function(id));
            if Some(id) != retained_function {
                values.push(function.value);
            }
            if let Some(super::super::ValueName::Named(name)) = self.names.get(&function.value) {
                if self.global_names.get(name) != Some(&function.value) {
                    return Err(IrError::BrokenLink);
                }
                if Some(id) != retained_function {
                    names.push(name.clone());
                }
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
                if Some(id) != retained_function {
                    values.push(argument);
                }
            }
            for &block_id in &function.blocks {
                let block = self.block(block_id)?;
                if block.parent != id
                    || !blocks.insert(block_id)
                    || self.value(block.value)?.kind != ValueKind::Block(block_id)
                {
                    return Err(IrError::BrokenLink);
                }
                if !kept(block_id) {
                    values.push(block.value);
                }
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
        if symbol_set.is_empty() {
            return Ok(0);
        }
        // Scoped wrappers can retain a function without an operand reference.
        // Include even unused wrappers, so no context scope outlives its owner. Only the
        // retained function selected: there are none to find.
        let only_retained =
            selected.len() == 1 && retained_function.is_some_and(|f| selected.contains(&f));
        for (slot, wrapper) in self
            .metadata_values
            .iter()
            .enumerate()
            .filter(|_| !only_retained)
        {
            let Some(wrapper) = wrapper else { continue };
            if wrapper
                .scope
                .is_some_and(|scope| selected.contains(&scope) && Some(scope) != retained_function)
            {
                let id = MetadataAsValueId::new(self.id, slot);
                if self.value(wrapper.value)?.kind != ValueKind::MetadataAsValue(id) {
                    return Err(IrError::BrokenLink);
                }
                values.push(wrapper.value);
            }
        }
        // Discover constant/wrapper users of doomed values. They can disappear
        // only when their entire user graph is internal to the deletion set.
        let mut value_set: HashSet<_> = values.iter().copied().collect();
        let mut wrappers = HashSet::default();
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
            for slot in self.checked_uses(value)? {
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
        let mut slots = HashSet::default();
        let mut disconnect: HashMap<ValueId, HashSet<OperandId>> = HashMap::default();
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
            for slot in self.checked_uses(value)? {
                if !slots.contains(&slot) {
                    return Err(IrError::LiveUses);
                }
            }
        }
        // Validate reverse links, including repeated inputs and retained inputs,
        // before teardown. Grouped filtering preserves surviving use order.
        for (&input, removed) in &disconnect {
            let mut found = HashSet::default();
            for slot in self.checked_uses(input)? {
                if removed.contains(&slot) && !found.insert(slot) {
                    return Err(IrError::BrokenLink);
                }
            }
            if found.len() != removed.len() {
                return Err(IrError::BrokenLink);
            }
        }
        if labels.is_none() {
            self.discard_use_list_orders();
        }
        for order in &mut self.use_list_orders {
            if order.scope.is_some_and(|scope| selected.contains(&scope)) {
                order.discarded = true;
                order.scope = None;
            }
        }
        for (input, removed) in disconnect {
            self.retain_uses(input, |slot| !removed.contains(slot));
        }
        for slot in slots {
            self.operands.set(slot.slot(), None);
        }
        for value in values {
            debug_assert!(self.values[value.slot()].uses.is_empty());
            self.values[value.slot()].kind = ValueKind::Erased;
            self.values[value.slot()].constant = None;
            self.names.remove(&value);
        }
        for id in wrappers {
            self.metadata_values[id.slot()] = None;
        }
        for id in records {
            self.debug_records[id.slot()] = None;
        }
        for id in instructions {
            self.instructions[id.slot()] = None;
        }
        for id in blocks {
            if kept(id) {
                let block = self.blocks[id.slot()].as_mut().unwrap();
                block.instructions.clear();
                block.items.clear();
            } else {
                self.blocks[id.slot()] = None;
            }
        }
        for &id in &ordered {
            if Some(id) == retained_function {
                let function = self.functions[id.slot()].as_mut().unwrap();
                function.blocks.retain(|&block| kept(block));
                function.data.clear();
                function.metadata.clear();
                function.use_list_orders.clear();
            } else {
                self.functions[id.slot()] = None;
            }
        }
        for &id in &globals {
            self.globals[id.slot()] = None;
        }
        for &id in &indirect {
            self.indirect_symbols[id.slot()] = None;
        }
        for name in names {
            self.global_names.remove(&name);
        }
        if only_retained && globals.is_empty() && indirect.is_empty() {
            return Ok(symbol_set.len());
        }
        self.items.retain(|item| match item {
            ModuleItem::Function(id) => Some(*id) == retained_function || !selected.contains(id),
            ModuleItem::Global(id) => !globals.contains(id),
            ModuleItem::IndirectSymbol(id) => !indirect.contains(id),
            _ => true,
        });
        Ok(symbol_set.len())
    }

    /// Erase global variables with no users outside the selected deletion graph.
    pub fn erase_globals(&mut self, globals: &[GlobalId]) -> Result<usize, IrError> {
        let values = globals
            .iter()
            .map(|&id| self.global(id).map(|g| g.value))
            .collect::<Result<Vec<_>, _>>()?;
        self.erase_global_values(&values)
    }

    pub fn erase_global(&mut self, global: GlobalId) -> Result<(), IrError> {
        self.erase_globals(&[global]).map(|_| ())
    }

    /// Erase aliases/ifuncs with no users outside the selected deletion graph.
    pub fn erase_indirect_symbols(
        &mut self,
        symbols: &[IndirectSymbolId],
    ) -> Result<usize, IrError> {
        let values = symbols
            .iter()
            .map(|&id| self.indirect_symbol(id).map(|s| s.value))
            .collect::<Result<Vec<_>, _>>()?;
        self.erase_global_values(&values)
    }

    pub fn erase_indirect_symbol(&mut self, symbol: IndirectSymbolId) -> Result<(), IrError> {
        self.erase_indirect_symbols(&[symbol]).map(|_| ())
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
            let slot = module.uses(value).unwrap().next().unwrap();
            if duplicate {
                module.link_use(value, slot);
            } else {
                module.clear_uses(value);
            }
            let uses = module.save_uses(value);
            let hint = module
                .reserve_use_list_order(Some(ids[1]), vec![1, 0])
                .unwrap();
            let lengths = (
                module.values.len(),
                module.operands.len(),
                module.instructions.len(),
            );
            assert_eq!(module.erase_functions(&ids[1..]), Err(IrError::BrokenLink));
            assert_eq!(module.save_uses(value), uses);
            assert_eq!(
                (
                    module.values.len(),
                    module.operands.len(),
                    module.instructions.len()
                ),
                lengths
            );
            assert!(!module.use_list_orders[hint.slot()].discarded);
            for id in ids {
                assert!(module.function(id).is_ok());
            }
            assert!(module.named_global(b"first").is_some());
            assert!(module.named_global(b"second").is_some());
            assert!(module.operand(slot).is_ok());
        }
    }

    #[test]
    fn broken_variable_and_alias_inputs_roll_back_the_whole_mixed_selection() {
        for corrupt_alias in [false, true] {
            for duplicate in [false, true] {
                let mut module = crate::llvm_parse::parse_module(
                    "@first = global i32 1\n@second = global i32 1\n@a = alias i32, ptr @second\ndefine void @f() {\nentry:\n ret void\n}\n"
                ).unwrap();
                let values: Vec<_> = [b"first".as_slice(), b"second", b"a", b"f"]
                    .into_iter()
                    .map(|name| module.named_global(name).unwrap())
                    .collect();
                let input = if corrupt_alias {
                    values[1]
                } else {
                    let global = module.globals().nth(1).unwrap().1;
                    module
                        .operand(global.initializer.unwrap())
                        .unwrap()
                        .value
                        .unwrap()
                };
                let slot = module.uses(input).unwrap().next_back().unwrap();
                if duplicate {
                    module.link_use(input, slot);
                } else {
                    module.unlink_use(input, slot);
                }
                let hint = module.reserve_use_list_order(None, vec![1, 0]).unwrap();
                let before = format!("{module:?}");
                assert_eq!(
                    module.erase_global_values(&values),
                    Err(IrError::BrokenLink)
                );
                assert_eq!(format!("{module:?}"), before);
                assert!(!module.use_list_orders[hint.slot()].discarded);
            }
        }
    }
}
