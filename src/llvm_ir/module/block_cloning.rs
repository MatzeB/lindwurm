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

/// Ordered maps for a staged multi-block copy. Block/value pairs begin with
/// blocks in requested layout order, followed by results in block/instruction
/// order and changed metadata-wrapper values in mixed-layout first-use order.
/// Instruction/record pairs include every copied item in their category;
/// assignment-ID pairs preserve metadata discovery order.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct RegionClone {
    pub blocks: Vec<(BlockId, BlockId)>,
    pub instructions: Vec<(InstructionId, InstructionId)>,
    pub debug_records: Vec<(DebugRecordId, DebugRecordId)>,
    pub values: Vec<(ValueId, ValueId)>,
    pub assignment_ids: Vec<(MetadataId, MetadataId)>,
}

struct CopyBlock {
    original: BlockId,
    value: ValueId,
    name: Option<super::super::ValueName>,
    items: Vec<BlockItem>,
}

struct CopyInstruction {
    original: InstructionId,
    parent: BlockId,
    opcode: Opcode,
    result: Option<(TypeRef, Option<super::super::ValueName>)>,
    data: InstructionData,
    inputs: Vec<ValueId>,
    metadata: Vec<MetadataAttachment>,
}

struct CopyRecord {
    original: DebugRecordId,
    parent: BlockId,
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
        let copied = self.clone_blocks_to_end(&[(source, name)], destination, mapping)?;
        Ok(BlockClone {
            block: copied.blocks[0].1,
            instructions: copied.instructions,
            debug_records: copied.debug_records,
            values: copied.values,
            assignment_ids: copied.assignment_ids,
        })
    }

    /// Append copies of distinct blocks from one source function, in requested
    /// order, reserving every block and instruction definition before remapping
    /// any operand. Internal branches, PHIs, forward SSA/debug uses and shared
    /// assignment identities follow one region-wide map. The input need not be
    /// contiguous or closed under CFG edges. Each pair selects a new debug name.
    ///
    /// External mapping, metadata/constant behavior and caller obligations are
    /// those of clone_block_to_end. The caller wires incoming CFG edges, repairs
    /// boundary PHIs and proves dominance/duplication/EH/convergence validity.
    /// This does not infer inline scopes or clone alias/loop identities. Source
    /// objects remain unchanged. Errors roll back the entire region. An empty
    /// request validates destination/maps and otherwise preserves exact state.
    pub fn clone_blocks_to_end(
        &mut self,
        sources: &[(BlockId, Option<super::super::ValueName>)],
        destination: FunctionId,
        mapping: &[(ValueId, ValueId)],
    ) -> Result<RegionClone, IrError> {
        if self.function(destination)?.declaration {
            return Err(IrError::InvalidDeclaration);
        }
        if !self.defer_instruction_metadata_contracts && self.is_intrinsic_function(destination)? {
            return Err(IrError::InvalidIntrinsicUse);
        }
        let mut blocks = vec![];
        let mut source_parent = None;
        let mut source_membership = HashMap::<BlockId, usize>::default();
        let mut seen_blocks = HashSet::default();
        let mut owned = HashSet::default();
        let mut instructions = vec![];
        let mut records = vec![];
        let mut seen_records = HashSet::default();
        let mut seen_instructions = HashSet::default();
        for (source, name) in sources {
            let source = *source;
            let block = self.block(source)?;
            if !seen_blocks.insert(source) {
                return Err(IrError::InvalidBlockOrder);
            }
            if source_parent.is_some_and(|parent| parent != block.parent) {
                return Err(IrError::CrossFunction);
            }
            if source_parent.is_none() {
                for &member in self.function(block.parent)?.blocks() {
                    *source_membership.entry(member).or_default() += 1;
                }
            }
            source_parent = Some(block.parent);
            if source_membership.get(&source) != Some(&1)
                || self.value(block.value)?.kind != ValueKind::Block(source)
                || self.value(block.value)?.ty != TypeRef::LABEL
            {
                return Err(IrError::BrokenLink);
            }
            let source_value = block.value;
            let items = block.items.clone();
            owned.insert(source_value);
            let instruction_start = instructions.len();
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
                                Ok((self.value(value)?.ty, self.value_name(value)?.cloned()))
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
                            parent: source,
                            opcode: data.opcode,
                            result,
                            data: data.data(),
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
                            parent: source,
                            kind: data.kind,
                            inputs,
                        });
                    }
                }
            }
            if instructions[instruction_start..]
                .iter()
                .map(|plan| plan.original)
                .ne(block.instructions().iter().copied())
            {
                return Err(IrError::BrokenLink);
            }
            blocks.push(CopyBlock {
                original: source,
                value: source_value,
                name: name.clone(),
                items,
            });
        }
        let mut mapped = HashMap::default();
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
        if blocks.is_empty() {
            return Ok(RegionClone::default());
        }
        let mut touched = HashSet::default();
        for &(old, new) in mapping {
            touched.extend([old, new]);
        }
        let mut wrappers = vec![];
        let mut seen_wrappers = HashSet::default();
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
        for item in blocks.iter().flat_map(|block| &block.items) {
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
                if wrapper.value != value || self.value(value)?.ty != TypeRef::METADATA {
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
        let mut seen = HashSet::default();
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
        let payload_marks = self.payloads.marks();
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
            let mut copied = RegionClone::default();
            for plan in &blocks {
                let block = self.append_block(destination, None)?;
                let new_label = self.block(block)?.value;
                copied.blocks.push((plan.original, block));
                copied.values.push((plan.value, new_label));
                mapped.insert(plan.value, new_label);
            }
            let block_map: HashMap<_, _> = copied.blocks.iter().copied().collect();
            for plan in &instructions {
                let id = self.append_instruction(
                    block_map[&plan.parent],
                    plan.opcode,
                    plan.result.as_ref().map(|(ty, _)| (*ty, None)),
                    plan.inputs.len(),
                )?;
                self.set_instruction_data(id, plan.data.clone())?;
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
                        self.metadata_values[id.slot()].as_mut().unwrap().scope = scope;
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
                self.instructions[id.slot()].as_mut().unwrap().metadata = metadata;
                operand_assignments.extend(
                    self.instruction(id)?.operands().iter().copied().zip(
                        plan.inputs
                            .iter()
                            .map(|value| mapped.get(value).copied().unwrap_or(*value)),
                    ),
                );
            }
            let mut record_map = HashMap::default();
            for plan in &records {
                let id = self.append_debug_record(block_map[&plan.parent], plan.kind)?;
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
            for plan in &blocks {
                let block = block_map[&plan.original];
                self.blocks[block.slot()].as_mut().unwrap().items = plan
                    .items
                    .iter()
                    .map(|item| match item {
                        BlockItem::Instruction(id) => BlockItem::Instruction(instruction_map[id]),
                        BlockItem::DebugRecord(id) => BlockItem::DebugRecord(record_map[id]),
                    })
                    .collect();
            }
            self.set_operands(&operand_assignments)?;
            for &(_, id) in &copied.instructions {
                self.check_linked_instruction(id)?;
                if self.instruction_form(id)? == InstructionForm::ReturnVoid
                    && self.function(destination)?.return_type != TypeRef::VOID
                {
                    return Err(IrError::TypeMismatch);
                }
                let instruction = self.instruction(id)?;
                self.check_instruction_metadata_for_function(destination, instruction.metadata())?;
            }
            for plan in &blocks {
                if let Some(name) = &plan.name {
                    self.names.insert(mapped[&plan.value], name.clone());
                }
            }
            for (plan, &(_, id)) in instructions.iter().zip(&copied.instructions) {
                if let Some((_, Some(name))) = &plan.result {
                    let result = self.instructions[id.slot()]
                        .as_ref()
                        .unwrap()
                        .result
                        .unwrap();
                    self.names.insert(result, name.clone());
                }
            }
            self.discard_use_list_orders();
            Ok(copied)
        })();
        if result.is_err() {
            self.functions[destination.slot()]
                .as_mut()
                .unwrap()
                .blocks
                .truncate(layout_len);
            self.blocks.truncate(counts.0);
            self.instructions.truncate(counts.1);
            self.payloads.truncate(payload_marks);
            self.debug_records.truncate(counts.2);
            self.values.truncate(counts.3);
            self.operands.truncate(counts.4);
            self.metadata_nodes.truncate(counts.5);
            self.metadata_values.truncate(counts.6);
            for (value, uses) in original_uses {
                self.values[value.slot()].uses = uses;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }
}
