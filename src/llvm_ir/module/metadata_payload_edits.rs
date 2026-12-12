//! Final-state edits of installed metadata payloads and their LLVM value inputs.
use super::*;
use smallvec::{SmallVec, smallvec};

impl Module {
    /// Replace or remove a named debug field, appending a newly present field.
    /// Required fields and allowed value categories follow the node's schema.
    /// Positional forms and fields outside that schema are rejected. Operand
    /// moves/retirement and scope checks use set_metadata_data's transaction.
    pub fn set_debug_metadata_field(
        &mut self,
        id: MetadataId,
        field: super::super::DebugField,
        value: Option<MetadataValue>,
    ) -> Result<(), IrError> {
        let node = self.metadata_node(id)?;
        let distinct = node.distinct;
        let Some(MetadataNodeData::Specialized { kind, fields }) = &node.data else {
            return Err(IrError::InvalidMetadata);
        };
        if kind.field_schema(field).is_none() {
            return Err(IrError::InvalidMetadata);
        }
        let mut fields = fields.clone();
        match (
            fields.iter().position(|(name, _)| *name == Some(field)),
            value,
        ) {
            (Some(index), Some(value)) => fields[index].1 = value,
            (Some(index), None) => {
                fields.remove(index);
            }
            (None, Some(value)) => fields.push((Some(field), value)),
            (None, None) => {}
        }
        self.set_metadata_data(
            id,
            distinct,
            MetadataNodeData::Specialized {
                kind: *kind,
                fields,
            },
        )
    }

    /// [`Self::rewrite_metadata_data`] of a node that the caller has just reserved and that
    /// nothing refers to yet (no attachment, node, wrapper or named metadata): the checks of the
    /// instructions that use the node would scan the whole module for none.
    pub(super) fn rewrite_fresh_metadata_data(
        &mut self,
        node: MetadataId,
        data: MetadataNodeData,
        assignments: &[(OperandId, ValueId)],
    ) -> Result<(), IrError> {
        debug_assert!(self.metadata_uses(node).is_ok_and(|uses| uses.is_empty()));
        let outer = self.unreferenced_metadata.replace(node);
        let result = self.rewrite_metadata_data(node, false, data, assignments);
        self.unreferenced_metadata = outer;
        result
    }

    /// Fill a reserved inline node or replace an installed payload and assign
    /// its typed LLVM inputs in one checked edit. Numbering, node identity and
    /// module-item order survive. Numbered shells first use define_metadata.
    /// Retained OperandIds survive moves between sparse field positions; removed
    /// slots are retired and unlinked from their values. New slots may be staged
    /// with add_metadata_value_operand and supplied in the proposed payload.
    ///
    /// Assignments may name only slots in that payload. Duplicate identical
    /// assignments are ignored; conflicting ones fail. Unfilled new slots and
    /// forward metadata references permit staged construction, but must be filled
    /// before final verification. Type, ownership and publication-scope checks
    /// use the resulting graph, including other nodes reached through cycles or
    /// shared ancestors. Rejected edits restore payloads, slots, exact reverse-use
    /// ordering and hints. No-ops preserve them too.
    pub fn rewrite_metadata_data(
        &mut self,
        id: MetadataId,
        distinct: bool,
        data: MetadataNodeData,
        assignments: &[(OperandId, ValueId)],
    ) -> Result<(), IrError> {
        let original = self.metadata_node(id)?.clone();
        if original.data.is_none() && original.number.is_some() {
            return Err(IrError::InvalidMetadata);
        }
        let data = self.prepare_metadata_data(data)?;
        data.validate_types(&self.types)?;
        data.validate_debug(distinct)?;
        if let Some(old_data) = &original.data {
            self.check_metadata_inputs(id, old_data)?;
        }
        let old_slots: HashSet<_> = original
            .data
            .iter()
            .flat_map(MetadataNodeData::values)
            .filter_map(|value| match value {
                MetadataValue::TypedValue { operand, .. } => Some(*operand),
                _ => None,
            })
            .collect();
        let mut new_slots = HashSet::default();
        let mut positions = Vec::new();
        for (index, value) in data.values().enumerate() {
            match value {
                MetadataValue::Node(child) => {
                    self.metadata_node(*child)?;
                }
                MetadataValue::TypedValue { operand, .. } => {
                    if self.operand(*operand)?.owner != OperandOwner::Metadata(id) {
                        return Err(IrError::BrokenLink);
                    }
                    if !new_slots.insert(*operand) {
                        return Err(IrError::ConflictingOperandAssignment);
                    }
                    positions.push((*operand, index));
                }
                _ => {}
            }
        }
        let mut requested = HashMap::default();
        let mut normalized = Vec::new();
        for &(slot, value) in assignments {
            self.operand(slot)?;
            self.value(value)?;
            if !new_slots.contains(&slot) {
                return Err(IrError::BrokenLink);
            }
            if let Some(previous) = requested.insert(slot, value) {
                if previous != value {
                    return Err(IrError::ConflictingOperandAssignment);
                }
            } else {
                normalized.push((slot, value));
            }
        }
        let slots: HashSet<_> = old_slots.union(&new_slots).copied().collect();
        let original_operands = slots
            .iter()
            .map(|&slot| self.operand(slot).map(|operand| (slot, operand)))
            .collect::<Result<Vec<_>, _>>()?;
        for &(slot, operand) in &original_operands {
            if let Some(value) = operand.value
                && self.uses(value)?.filter(|&use_id| use_id == slot).count() != 1
            {
                return Err(IrError::BrokenLink);
            }
        }
        let removed: HashSet<_> = old_slots.difference(&new_slots).copied().collect();
        let changes: Vec<_> = normalized
            .into_iter()
            .filter(|&(slot, value)| {
                self.operands.get(slot.slot()).as_ref().unwrap().value != Some(value)
            })
            .collect();
        let detached: HashSet<_> = removed
            .iter()
            .copied()
            .chain(changes.iter().map(|&(slot, _)| slot))
            .collect();
        let mut original_uses = HashMap::default();
        for value in detached
            .iter()
            .filter_map(|slot| self.operands.get(slot.slot()).as_ref().unwrap().value)
            .chain(changes.iter().map(|&(_, value)| value))
        {
            original_uses
                .entry(value)
                .or_insert_with(|| self.save_uses(value));
        }
        let changed = original.distinct != distinct
            || original.data.as_ref() != Some(&data)
            || !changes.is_empty();
        for &value in original_uses.keys() {
            self.retain_uses(value, |slot| !detached.contains(slot));
        }
        for slot in removed {
            self.operands.set(slot.slot(), None);
        }
        for (slot, index) in positions {
            self.operands.set_index(slot.slot(), index);
        }
        for &(slot, value) in &changes {
            self.operands.set_value(slot.slot(), Some(value));
            self.link_use(value, slot);
        }
        self.metadata_nodes[id.slot()].distinct = distinct;
        self.metadata_nodes[id.slot()].data = Some(data);
        // A changed node edge can publish local values from a descendant even
        // when none of this node's own typed slots changed. Follow its final
        // descendants and check their publication roots. Removing an edge only
        // relaxes the old descendant's scope; unrelated nodes need no recheck.
        let validation = (|| {
            self.check_metadata_class_users(id)?;
            self.check_metadata_contract_users(id, self.metadata_node(id)?.data.as_ref(), None)?;
            let mut pending: SmallVec<[_; 8]> = smallvec![id];
            let mut seen = HashSet::default();
            while let Some(owner) = pending.pop() {
                let Some(data) = &self.metadata_node(owner)?.data else {
                    continue;
                };
                // Only a node with children can be on a cycle or repeat a walk.
                let is_child = |value: &MetadataValue| matches!(value, MetadataValue::Node(_));
                if data.values().any(is_child) && !seen.insert(owner) {
                    continue;
                }
                self.check_metadata_inputs(owner, data)?;
                for value in data.values() {
                    if let MetadataValue::Node(child) = value {
                        pending.push(*child);
                    }
                    if let MetadataValue::TypedValue { operand, .. } = value
                        && let Some(value) = self.operand(*operand)?.value
                    {
                        self.check_operand_assignment(*operand, value)?;
                    }
                }
            }
            Ok(())
        })();
        if let Err(error) = validation {
            self.metadata_nodes[id.slot()] = original;
            for (slot, operand) in original_operands {
                self.operands.set(slot.slot(), Some(operand));
            }
            for (_, uses) in original_uses {
                self.restore_uses(uses);
            }
            return Err(error);
        }
        if changed {
            self.discard_use_list_orders();
        }
        Ok(())
    }
}
