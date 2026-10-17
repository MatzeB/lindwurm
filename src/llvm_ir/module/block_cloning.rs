//! Atomic staged block copies with forward/self references and debug remapping.
use super::*;
use std::collections::VecDeque;

/// Maps for wiring a copied region and repairing successor PHIs. Value pairs
/// contain the block first, instruction results in source order, then changed
/// automatically remapped metadata-wrapper values in first-use order. Explicit
/// caller mappings are not repeated here. Instruction/record pairs include void
/// instructions and preserve the source's order within each category.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BlockClone {
    pub block: BlockId,
    pub instructions: Vec<(InstructionId, InstructionId)>,
    pub debug_records: Vec<(DebugRecordId, DebugRecordId)>,
    pub values: Vec<(ValueId, ValueId)>,
    /// Fresh assignment-tracking identities in metadata discovery order.
    pub assignment_ids: Vec<(MetadataId, MetadataId)>,
}

struct CopyInstruction {
    original: InstructionId,
    opcode: Opcode,
    result: Option<(Type, Option<super::super::ValueName>)>,
    data: InstructionData,
    inputs: Vec<ValueId>,
    metadata: Vec<MetadataAttachment>,
}

struct CopyRecord {
    original: DebugRecordId,
    kind: DebugRecordKind,
    inputs: Vec<ValueId>,
}

struct CopyWrapper {
    original: MetadataAsValueId,
    scope: Option<FunctionId>,
    data: MetadataAsValueData,
    input: Option<ValueId>,
}

impl Module {
    /// Append a fresh copy of a block to a definition's layout. Every owned
    /// result and self-block reference is remapped, including PHI backedges and
    /// forward debug uses. Instruction properties, result debug names, item order
    /// and records survive. Metadata copies are selective; assignment IDs are
    /// fresh and shared consistently by copied stores/records. Source objects
    /// and publication roots are never changed.
    ///
    /// The supplied same-typed value map applies once to external inputs, with
    /// identical duplicates allowed. Owned block/results cannot be overridden.
    /// Explicit metadata-wrapper mappings override automatic wrapper remapping.
    /// Cross-function copies need maps for every external local value/label.
    /// Constants remain shared internally: map whole constant roots explicitly.
    ///
    /// This is a staged graph operation. The caller proves duplication valid,
    /// wires incoming CFG edges, repairs PHIs in copied/external successors and
    /// restores dominance/EH/convergence placement. Debug inline scopes and
    /// alias/loop identity adaptation are caller decisions. Local types, scopes
    /// and instruction contracts are checked. Any error restores all fresh
    /// arenas, destination layout, names, exact existing uses and hint flags.
    pub fn clone_block_to_end(
        &mut self,
        source: BlockId,
        destination: FunctionId,
        name: Option<super::super::ValueName>,
        mapping: &[(ValueId, ValueId)],
    ) -> Result<BlockClone, IrError> {
        let block = self.block(source)?;
        let source_function = self.function(block.parent)?;
        if source_function
            .blocks()
            .iter()
            .filter(|&&b| b == source)
            .count()
            != 1
            || self.value(block.value)?.kind != ValueKind::Block(source)
            || self.value(block.value)?.ty != Type::Label
        {
            return Err(IrError::BrokenLink);
        }
        if self.function(destination)?.declaration {
            return Err(IrError::InvalidDeclaration);
        }
        let source_value = block.value;
        let items = block.items.clone();
        let mut owned = HashSet::from([source_value]);
        let mut instructions = vec![];
        let mut records = vec![];
        let mut seen_records = HashSet::new();
        let mut seen_instructions = HashSet::new();
        for item in &items {
            match *item {
                BlockItem::Instruction(id) => {
                    let data = self.instruction(id)?;
                    if data.parent != source || !seen_instructions.insert(id) {
                        return Err(IrError::BrokenLink);
                    }
                    self.check_linked_instruction(id)?;
                    let result = data
                        .result
                        .map(|value| {
                            if self.value(value)?.kind != ValueKind::Instruction(id) {
                                return Err(IrError::BrokenLink);
                            }
                            owned.insert(value);
                            Ok((
                                self.value(value)?.ty.clone(),
                                self.value_name(value)?.cloned(),
                            ))
                        })
                        .transpose()?;
                    let inputs = data
                        .operands()
                        .iter()
                        .enumerate()
                        .map(|(index, &slot)| {
                            let operand = self.operand(slot)?;
                            let value = operand.value.ok_or(IrError::BrokenLink)?;
                            if operand.owner != OperandOwner::Instruction(id)
                                || operand.index != index
                                || self
                                    .value(value)?
                                    .uses()
                                    .iter()
                                    .filter(|&&use_| use_ == slot)
                                    .count()
                                    != 1
                            {
                                return Err(IrError::BrokenLink);
                            }
                            Ok(value)
                        })
                        .collect::<Result<Vec<_>, _>>()?;
                    instructions.push(CopyInstruction {
                        original: id,
                        opcode: data.opcode,
                        result,
                        data: data.data.clone(),
                        inputs,
                        metadata: data.metadata.clone(),
                    });
                }
                BlockItem::DebugRecord(id) => {
                    let data = self.debug_record(id)?;
                    if data.parent != source
                        || !seen_records.insert(id)
                        || data.operands.len() != data.kind.argument_count()
                    {
                        return Err(IrError::InvalidDebugRecord);
                    }
                    let mut inputs = vec![];
                    for (index, &slot) in data.operands().iter().enumerate() {
                        let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                        if self.operand(slot)?.owner != OperandOwner::DebugRecord(id)
                            || self.operand(slot)?.index != index
                            || self
                                .value(value)?
                                .uses()
                                .iter()
                                .filter(|&&use_| use_ == slot)
                                .count()
                                != 1
                        {
                            return Err(IrError::BrokenLink);
                        }
                        self.check_operand_assignment(slot, value)?;
                        inputs.push(value);
                    }
                    records.push(CopyRecord {
                        original: id,
                        kind: data.kind,
                        inputs,
                    });
                }
            }
        }
        if instructions
            .iter()
            .map(|plan| plan.original)
            .ne(block.instructions().iter().copied())
        {
            return Err(IrError::BrokenLink);
        }
        let mut mapped = HashMap::new();
        for &(old, new) in mapping {
            if self.value(old)?.ty != self.value(new)?.ty {
                return Err(IrError::TypeMismatch);
            }
            if owned.contains(&old)
                || mapped
                    .insert(old, new)
                    .is_some_and(|previous| previous != new)
            {
                return Err(IrError::ConflictingValueMapping);
            }
        }
        let mut touched = HashSet::new();
        for &(old, new) in mapping {
            touched.extend([old, new]);
        }
        let mut wrappers = vec![];
        let mut seen_wrappers = HashSet::new();
        let mut roots = vec![];
        for plan in &instructions {
            roots.extend(plan.metadata.iter().map(|a| a.node));
        }
        let instruction_indices: HashMap<_, _> = instructions
            .iter()
            .enumerate()
            .map(|(index, plan)| (plan.original, index))
            .collect();
        let record_indices: HashMap<_, _> = records
            .iter()
            .enumerate()
            .map(|(index, plan)| (plan.original, index))
            .collect();
        // First-use order across the actual mixed instruction/record layout.
        for item in &items {
            let inputs = match item {
                BlockItem::Instruction(id) => &instructions[instruction_indices[id]].inputs,
                BlockItem::DebugRecord(id) => &records[record_indices[id]].inputs,
            };
            for &value in inputs {
                touched.insert(value);
                if mapped.contains_key(&value) {
                    continue;
                }
                let ValueKind::MetadataAsValue(id) = self.value(value)?.kind else {
                    continue;
                };
                if !seen_wrappers.insert(id) {
                    continue;
                }
                let wrapper = self.metadata_as_value(id)?;
                if wrapper.value != value || self.value(value)?.ty != Type::Metadata {
                    return Err(IrError::BrokenLink);
                }
                let input = match &wrapper.data {
                    MetadataAsValueData::Value { ty, operand } => {
                        let slot = self.operand(*operand)?;
                        let target = slot.value.ok_or(IrError::BrokenLink)?;
                        if slot.owner != OperandOwner::MetadataAsValue(id)
                            || slot.index != 0
                            || self.value(target)?.ty != *ty
                            || self
                                .value(target)?
                                .uses()
                                .iter()
                                .filter(|&&use_| use_ == *operand)
                                .count()
                                != 1
                        {
                            return Err(IrError::BrokenLink);
                        }
                        self.check_operand_assignment(*operand, target)?;
                        touched.insert(target);
                        Some(target)
                    }
                    MetadataAsValueData::Node(node) => {
                        self.check_metadata_attachment_scope(*node, wrapper.scope)?;
                        roots.push(*node);
                        None
                    }
                    _ => None,
                };
                wrappers.push(CopyWrapper {
                    original: id,
                    scope: wrapper.scope,
                    data: wrapper.data.clone(),
                    input,
                });
            }
        }
        let mut pending: VecDeque<_> = roots.iter().copied().collect();
        let mut seen = HashSet::new();
        let mut assignments = vec![];
        while let Some(node) = pending.pop_front() {
            if !seen.insert(node) {
                continue;
            }
            let data = self
                .metadata_node(node)?
                .data
                .as_ref()
                .ok_or(IrError::BrokenLink)?;
            data.validate_debug(self.metadata_node(node)?.distinct)?;
            if data.debug_kind() == Some(super::super::DebugNodeKind::AssignId) {
                assignments.push(node);
            }
            for field in data.values() {
                match field {
                    MetadataValue::Node(child) => pending.push_back(*child),
                    MetadataValue::TypedValue { operand, .. } => {
                        touched.insert(self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?);
                    }
                    _ => {}
                }
            }
        }
        let original_uses: Vec<_> = touched
            .into_iter()
            .map(|value| self.value(value).map(|data| (value, data.uses.clone())))
            .collect::<Result<_, _>>()?;
        let counts = (
            self.blocks.len(),
            self.instructions.len(),
            self.debug_records.len(),
            self.values.len(),
            self.operands.len(),
            self.metadata_nodes.len(),
            self.metadata_values.len(),
        );
        let layout_len = self.function(destination)?.blocks.len();
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = (|| {
            // Names are debug data. Install them only after validation, keeping
            // even the existing name-map allocation/order intact on failures.
            let block = self.append_block(destination, None)?;
            let new_label = self.block(block)?.value;
            let mut copied = BlockClone {
                block,
                instructions: vec![],
                debug_records: vec![],
                values: vec![(source_value, new_label)],
                assignment_ids: vec![],
            };
            mapped.insert(source_value, new_label);
            for plan in &instructions {
                let id = self.append_instruction(
                    block,
                    plan.opcode,
                    plan.result.as_ref().map(|(ty, _)| (ty.clone(), None)),
                    plan.inputs.len(),
                )?;
                self.instructions[id.slot].as_mut().unwrap().data = plan.data.clone();
                if let Some(old) = self.instruction(plan.original)?.result {
                    let new = self.instruction(id)?.result.unwrap();
                    mapped.insert(old, new);
                    copied.values.push((old, new));
                }
                copied.instructions.push((plan.original, id));
            }
            let mut overrides = vec![];
            for old in assignments {
                let data = self.metadata_node(old)?.data.clone().unwrap();
                overrides.push((old, self.add_inline_metadata(true, data)?));
            }
            let value_map: Vec<_> = mapping
                .iter()
                .copied()
                .chain(copied.values.iter().copied())
                .collect();
            let remapped = self.clone_metadata_with_overrides(&roots, &value_map, &overrides)?;
            copied.assignment_ids = overrides;
            let metadata_map: HashMap<_, _> = roots.iter().copied().zip(remapped).collect();
            for plan in &wrappers {
                let old = self.metadata_as_value(plan.original)?.value;
                let input = plan
                    .input
                    .map(|value| mapped.get(&value).copied().unwrap_or(value));
                let mut data = plan.data.clone();
                if let MetadataAsValueData::Node(node) = &mut data {
                    *node = metadata_map[node];
                }
                let local = if let Some(value) = input {
                    self.value_function(value)?
                } else if let MetadataAsValueData::Node(node) = data {
                    self.debug_argument_list(node)?
                        .unwrap_or_default()
                        .into_iter()
                        .map(|value| self.value_function(value))
                        .collect::<Result<Vec<_>, _>>()?
                        .into_iter()
                        .flatten()
                        .next()
                } else {
                    None
                };
                if local.is_some_and(|owner| owner != destination) {
                    return Err(IrError::CrossFunction);
                }
                let scope = if plan.scope.is_some() {
                    Some(destination)
                } else {
                    local
                };
                let unchanged = self.metadata_as_value(plan.original)?.scope == scope
                    && data == plan.data
                    && input == plan.input;
                let new = if unchanged {
                    old
                } else {
                    let id = if let Some(value) = input {
                        let id = self.add_value_as_metadata(value)?;
                        self.metadata_values[id.slot].as_mut().unwrap().scope = scope;
                        id
                    } else {
                        self.add_metadata_as_value(scope, data)?
                    };
                    self.metadata_as_value(id)?.value
                };
                mapped.insert(old, new);
                if new != old {
                    copied.values.push((old, new));
                }
            }
            let mut operand_assignments = vec![];
            for (plan, &(_, id)) in instructions.iter().zip(&copied.instructions) {
                let metadata: Vec<_> = plan
                    .metadata
                    .iter()
                    .map(|attachment| MetadataAttachment {
                        kind: attachment.kind.clone(),
                        node: metadata_map[&attachment.node],
                    })
                    .collect();
                self.instructions[id.slot].as_mut().unwrap().metadata = metadata;
                operand_assignments.extend(
                    self.instruction(id)?.operands().iter().copied().zip(
                        plan.inputs
                            .iter()
                            .map(|value| mapped.get(value).copied().unwrap_or(*value)),
                    ),
                );
            }
            let mut record_map = HashMap::new();
            for plan in &records {
                let id = self.append_debug_record(block, plan.kind)?;
                operand_assignments.extend(
                    self.debug_record(id)?.operands().iter().copied().zip(
                        plan.inputs
                            .iter()
                            .map(|value| mapped.get(value).copied().unwrap_or(*value)),
                    ),
                );
                record_map.insert(plan.original, id);
                copied.debug_records.push((plan.original, id));
            }
            let instruction_map: HashMap<_, _> = copied.instructions.iter().copied().collect();
            self.blocks[block.slot].as_mut().unwrap().items = items
                .iter()
                .map(|item| match item {
                    BlockItem::Instruction(id) => BlockItem::Instruction(instruction_map[id]),
                    BlockItem::DebugRecord(id) => BlockItem::DebugRecord(record_map[id]),
                })
                .collect();
            self.set_operands(&operand_assignments)?;
            for &(_, id) in &copied.instructions {
                self.check_linked_instruction(id)?;
                if self.instruction_form(id)? == InstructionForm::ReturnVoid
                    && self.function(destination)?.return_type != Type::Void
                {
                    return Err(IrError::TypeMismatch);
                }
                let instruction = self.instruction(id)?;
                self.check_instruction_metadata_for_function(destination, instruction.metadata())?;
            }
            if let Some(name) = name {
                self.names.insert(new_label, name);
            }
            for (plan, &(_, id)) in instructions.iter().zip(&copied.instructions) {
                if let Some((_, Some(name))) = &plan.result {
                    let result = self.instructions[id.slot].as_ref().unwrap().result.unwrap();
                    self.names.insert(result, name.clone());
                }
            }
            self.discard_use_list_orders();
            Ok(copied)
        })();
        if result.is_err() {
            self.functions[destination.slot]
                .as_mut()
                .unwrap()
                .blocks
                .truncate(layout_len);
            self.blocks.truncate(counts.0);
            self.instructions.truncate(counts.1);
            self.debug_records.truncate(counts.2);
            self.values.truncate(counts.3);
            self.operands.truncate(counts.4);
            self.metadata_nodes.truncate(counts.5);
            self.metadata_values.truncate(counts.6);
            for (value, uses) in original_uses {
                self.values[value.slot].uses = uses;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }
}
