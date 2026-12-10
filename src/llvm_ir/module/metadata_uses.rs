//! Immediate metadata users and final-graph reference replacement.
use super::*;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum MetadataUseOwner {
    Metadata(MetadataId),
    NamedMetadata(NamedMetadataId),
    MetadataAsValue(MetadataAsValueId),
    Global(GlobalId),
    IndirectSymbol(IndirectSymbolId),
    Function(FunctionId),
    Instruction(InstructionId),
}

impl Module {
    /// Immediate references in category/arena/field order: metadata nodes,
    /// named roots, wrappers, globals, indirect symbols, functions, instructions.
    /// Repeated edges are separate uses. Wrappers include debug/call consumers
    /// indirectly; their ordinary Value uses remain separately inspectable.
    /// Number maps and metadata-definition module items are identities, not uses.
    /// This scans current storage rather than maintaining a second use cache.
    pub fn metadata_uses(&self, node: MetadataId) -> Result<Vec<MetadataUse>, IrError> {
        self.metadata_node(node)?;
        let mut uses = vec![];
        let mut add = |owner, index, target| {
            if target == node {
                uses.push(MetadataUse { node, owner, index });
            }
        };
        for (id, metadata) in self.metadata_nodes() {
            if let Some(data) = &metadata.data {
                for (index, value) in data.values().enumerate() {
                    if let MetadataValue::Node(target) = value {
                        add(MetadataUseOwner::Metadata(id), index, *target);
                    }
                }
            }
        }
        for (id, root) in self.named_metadata_entries() {
            for (index, &target) in root.operands.iter().enumerate() {
                add(MetadataUseOwner::NamedMetadata(id), index, target);
            }
        }
        for (slot, wrapper) in self.metadata_values.iter().enumerate() {
            if let Some(MetadataAsValue {
                data: MetadataAsValueData::Node(target),
                ..
            }) = wrapper
            {
                add(
                    MetadataUseOwner::MetadataAsValue(MetadataAsValueId {
                        module: self.id,
                        slot,
                    }),
                    0,
                    *target,
                );
            }
        }
        for (id, global) in self.globals() {
            for (index, attachment) in global.metadata.iter().enumerate() {
                add(MetadataUseOwner::Global(id), index, attachment.node);
            }
        }
        for (id, symbol) in self.indirect_symbols() {
            for (index, attachment) in symbol.metadata.iter().enumerate() {
                add(MetadataUseOwner::IndirectSymbol(id), index, attachment.node);
            }
        }
        for (id, function) in self.functions() {
            for (index, attachment) in function.metadata.iter().enumerate() {
                add(MetadataUseOwner::Function(id), index, attachment.node);
            }
        }
        for (slot, instruction) in self.instructions.iter().enumerate() {
            if let Some(instruction) = instruction {
                for (index, attachment) in instruction.metadata.iter().enumerate() {
                    add(
                        MetadataUseOwner::Instruction(InstructionId {
                            module: self.id,
                            slot,
                        }),
                        index,
                        attachment.node,
                    );
                }
            }
        }
        Ok(uses)
    }

    /// Distinct immediate owners in first-use order; no transitive traversal.
    pub fn metadata_users(&self, node: MetadataId) -> Result<Vec<MetadataUseOwner>, IrError> {
        let mut seen = HashSet::default();
        Ok(self
            .metadata_uses(node)?
            .into_iter()
            .filter_map(|use_| seen.insert(use_.owner).then_some(use_.owner))
            .collect())
    }

    /// Replace all immediate references, including self references. Node
    /// payloads, IDs, source numbers and definition items survive. Metadata
    /// cycles may be formed. Scope validation uses the joint final graph.
    pub fn replace_all_metadata_uses(
        &mut self,
        old: MetadataId,
        new: MetadataId,
    ) -> Result<usize, IrError> {
        self.replace_metadata_uses_where(old, new, |_, _| true)
    }

    /// Predicate sees the unchanged module and each original use once. Identity
    /// replacements return zero without invoking it. Other no-ops and failures
    /// preserve hints, LLVM operand slots and reverse-use order too.
    pub fn replace_metadata_uses_where(
        &mut self,
        old: MetadataId,
        new: MetadataId,
        mut predicate: impl FnMut(&Module, &MetadataUse) -> bool,
    ) -> Result<usize, IrError> {
        self.metadata_node(old)?;
        self.metadata_node(new)?;
        if old == new {
            return Ok(0);
        }
        let changes: Vec<_> = self
            .metadata_uses(old)?
            .into_iter()
            .filter(|use_| predicate(self, use_))
            .map(|use_| (use_, new))
            .collect();
        self.set_metadata_uses(&changes)
    }

    fn metadata_use_target(&self, use_: MetadataUse) -> Result<MetadataId, IrError> {
        let attachments: &[MetadataAttachment] = match use_.owner {
            MetadataUseOwner::Metadata(id) => {
                let data = self
                    .metadata_node(id)?
                    .data
                    .as_ref()
                    .ok_or(IrError::BrokenLink)?;
                return match data.values().nth(use_.index) {
                    Some(MetadataValue::Node(node)) => Ok(*node),
                    _ => Err(IrError::BrokenLink),
                };
            }
            MetadataUseOwner::NamedMetadata(id) => {
                return self
                    .named_metadata(id)?
                    .operands
                    .get(use_.index)
                    .copied()
                    .ok_or(IrError::BrokenLink);
            }
            MetadataUseOwner::MetadataAsValue(id) => {
                return match (&self.metadata_as_value(id)?.data, use_.index) {
                    (MetadataAsValueData::Node(node), 0) => Ok(*node),
                    _ => Err(IrError::BrokenLink),
                };
            }
            MetadataUseOwner::Global(id) => &self.global(id)?.metadata,
            MetadataUseOwner::IndirectSymbol(id) => &self.indirect_symbol(id)?.metadata,
            MetadataUseOwner::Function(id) => &self.function(id)?.metadata,
            MetadataUseOwner::Instruction(id) => &self.instruction(id)?.metadata,
        };
        attachments
            .get(use_.index)
            .map(|attachment| attachment.node)
            .ok_or(IrError::BrokenLink)
    }

    fn metadata_use_target_mut(&mut self, use_: MetadataUse) -> &mut MetadataId {
        let attachments = match use_.owner {
            MetadataUseOwner::Metadata(id) => {
                let value = match self.metadata_nodes[id.slot].data.as_mut().unwrap() {
                    MetadataNodeData::Tuple { operands } => &mut operands[use_.index],
                    MetadataNodeData::Specialized { fields, .. } => &mut fields[use_.index].1,
                };
                let MetadataValue::Node(node) = value else {
                    unreachable!()
                };
                return node;
            }
            MetadataUseOwner::NamedMetadata(id) => {
                return &mut self.named_metadata[id.slot].as_mut().unwrap().operands[use_.index];
            }
            MetadataUseOwner::MetadataAsValue(id) => {
                let MetadataAsValueData::Node(node) =
                    &mut self.metadata_values[id.slot].as_mut().unwrap().data
                else {
                    unreachable!()
                };
                return node;
            }
            MetadataUseOwner::Global(id) => &mut self.globals[id.slot].as_mut().unwrap().metadata,
            MetadataUseOwner::IndirectSymbol(id) => {
                &mut self.indirect_symbols[id.slot].as_mut().unwrap().metadata
            }
            MetadataUseOwner::Function(id) => {
                &mut self.functions[id.slot].as_mut().unwrap().metadata
            }
            MetadataUseOwner::Instruction(id) => {
                &mut self.instructions[id.slot].as_mut().unwrap().metadata
            }
        };
        &mut attachments[use_.index].node
    }

    /// Replace selected reference snapshots atomically. Stale positions/targets,
    /// foreign handles and conflicting assignments fail before mutation. Repeated
    /// identical assignments count once. Forward nodes are allowed. This checks
    /// native payload/link/scope contracts, like generic payload/root editing;
    /// implemented module-flag checks run during final verification and deeper
    /// debug referent-class validation remains incomplete. No node is erased.
    pub fn set_metadata_uses(
        &mut self,
        assignments: &[(MetadataUse, MetadataId)],
    ) -> Result<usize, IrError> {
        let mut seen = HashMap::default();
        let mut changes = vec![];
        for &(use_, new) in assignments {
            self.metadata_node(use_.node)?;
            self.metadata_node(new)?;
            if self.metadata_use_target(use_)? != use_.node {
                return Err(IrError::BrokenLink);
            }
            if let Some(previous) = seen.insert((use_.owner, use_.index), new) {
                if previous != new {
                    return Err(IrError::ConflictingMetadataAssignment);
                }
                continue;
            }
            if new != use_.node {
                changes.push((use_, new));
            }
        }
        if changes.is_empty() {
            return Ok(0);
        }
        self.verify_named_metadata_links()?;
        for &(use_, new) in &changes {
            *self.metadata_use_target_mut(use_) = new;
        }
        let validation = self.check_changed_metadata_uses(&changes);
        if let Err(error) = validation {
            for &(use_, _) in &changes {
                *self.metadata_use_target_mut(use_) = use_.node;
            }
            return Err(error);
        }
        self.discard_use_list_orders();
        Ok(changes.len())
    }

    fn check_changed_metadata_uses(
        &self,
        changes: &[(MetadataUse, MetadataId)],
    ) -> Result<(), IrError> {
        let mut pending = vec![];
        for &(use_, new) in changes {
            if !matches!(use_.owner, MetadataUseOwner::MetadataAsValue(_)) {
                self.check_metadata_node_class(new, true)?;
            }
            pending.push(new);
            let scope = match use_.owner {
                MetadataUseOwner::Metadata(owner) => {
                    pending.push(owner);
                    continue;
                }
                MetadataUseOwner::Function(function) => Some(function),
                MetadataUseOwner::Instruction(instruction) => {
                    let data = self.instruction(instruction)?;
                    self.check_instruction_metadata_contracts(data, data.metadata(), true)?;
                    Some(self.block(self.instruction(instruction)?.parent)?.parent)
                }
                MetadataUseOwner::MetadataAsValue(wrapper) => {
                    let wrapper = self.metadata_as_value(wrapper)?;
                    if let Some(function) = wrapper.scope {
                        self.function(function)?;
                    }
                    self.check_dependent_value_uses(std::iter::once(wrapper.value))?;
                    wrapper.scope
                }
                MetadataUseOwner::NamedMetadata(_)
                | MetadataUseOwner::Global(_)
                | MetadataUseOwner::IndirectSymbol(_) => None,
            };
            self.check_metadata_attachment_scope(new, scope)?;
        }
        let mut visited = HashSet::default();
        while let Some(node) = pending.pop() {
            if !visited.insert(node) {
                continue;
            }
            let owner = self.metadata_node(node)?;
            let Some(data) = &owner.data else { continue };
            self.check_metadata_contract_users(node, Some(data), None)?;
            data.validate_types(&self.types)?;
            data.validate_debug(owner.distinct)?;
            self.check_metadata_inputs(node, data)?;
            for value in data.values() {
                match value {
                    MetadataValue::Node(node) => pending.push(*node),
                    MetadataValue::TypedValue { operand, .. } => {
                        if let Some(value) = self.operand(*operand)?.value {
                            if self
                                .value(value)?
                                .uses()
                                .iter()
                                .filter(|&&slot| slot == *operand)
                                .count()
                                != 1
                            {
                                return Err(IrError::BrokenLink);
                            }
                            self.check_operand_assignment(*operand, value)?;
                        }
                    }
                    _ => {}
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn late_descendant_link_failures_restore_all_changed_edges_and_hints() {
        let mut module = Module::new();
        let old = module
            .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
            .unwrap();
        let parent = module
            .add_inline_metadata(
                false,
                MetadataNodeData::Tuple {
                    operands: vec![MetadataValue::Node(old)],
                },
            )
            .unwrap();
        module
            .add_named_metadata("roots".into(), vec![old, parent])
            .unwrap();
        let new = module.reserve_inline_metadata(false);
        let count = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let slot = module.add_metadata_value_operand(new, 0).unwrap();
        module
            .rewrite_metadata_data(
                new,
                false,
                MetadataNodeData::Tuple {
                    operands: vec![MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand: slot,
                    }],
                },
                &[(slot, count)],
            )
            .unwrap();
        module.values[count.slot].uses.retain(|&use_| use_ != slot);
        let before = format!("{module:?}");
        assert_eq!(
            module.replace_all_metadata_uses(old, new),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}

/// Immediate reference snapshot. Index is the metadata field/tuple position,
/// named-root operand, attachment position, or zero for a metadata-as-value
/// wrapper. It is not a persistent edge handle: edits can shift positions.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct MetadataUse {
    pub node: MetadataId,
    pub owner: MetadataUseOwner,
    pub index: usize,
}
