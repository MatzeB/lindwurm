//! Typed call-graph profiles backed by the CG Profile module flag.
use super::*;

/// Original endpoint values are retained, including permitted pointer casts.
/// None is metadata null (e.g. a function deleted by a transformation).
/// Count retains its native constant/type identity and is not narrowed to u64.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CallGraphProfileEntry {
    pub node: MetadataId,
    pub from: Option<ValueId>,
    pub to: Option<ValueId>,
    pub count: ValueId,
}

impl Module {
    /// Ordered profile edges, without merging duplicates or folding counts.
    /// Unfilled metadata or value links report BrokenLink. An absent profile
    /// returns an empty list.
    pub fn call_graph_profile(&self) -> Result<Vec<CallGraphProfileEntry>, IrError> {
        let Some(flag) = self.module_flag(b"CG Profile")? else {
            return Ok(vec![]);
        };
        self.read_call_graph_profile(&flag.value, false)
    }

    pub(super) fn read_call_graph_profile(
        &self,
        value: &ModuleFlagValue,
        allow_pending: bool,
    ) -> Result<Vec<CallGraphProfileEntry>, IrError> {
        let ModuleFlagValue::Node(node) = *value else {
            return Err(IrError::InvalidModuleFlag);
        };
        let Some(data) = &self.metadata_node(node)?.data else {
            return if allow_pending {
                Ok(vec![])
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidModuleFlag);
        };
        let mut entries = vec![];
        for operand in operands {
            let MetadataValue::Node(node) = *operand else {
                return Err(IrError::InvalidModuleFlag);
            };
            match self.read_call_graph_profile_entry(node) {
                Ok(entry) => entries.push(entry),
                Err(IrError::BrokenLink) if allow_pending => {}
                Err(error) => return Err(error),
            }
        }
        Ok(entries)
    }

    fn read_call_graph_profile_entry(
        &self,
        node: MetadataId,
    ) -> Result<CallGraphProfileEntry, IrError> {
        let data = self
            .metadata_node(node)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidModuleFlag);
        };
        let [from, to, count] = operands.as_slice() else {
            return Err(IrError::InvalidModuleFlag);
        };
        let endpoint = |index, value| -> Result<Option<ValueId>, IrError> {
            match self.read_flag_value(node, index, value)? {
                ModuleFlagValue::Null => Ok(None),
                ModuleFlagValue::Value(value) => {
                    self.check_profile_endpoint(value)?;
                    Ok(Some(value))
                }
                _ => Err(IrError::InvalidModuleFlag),
            }
        };
        let from = endpoint(0, from)?;
        let to = endpoint(1, to)?;
        let ModuleFlagValue::Value(count) = self.read_flag_value(node, 2, count)? else {
            return Err(IrError::InvalidModuleFlag);
        };
        self.check_profile_count(count)?;
        Ok(CallGraphProfileEntry {
            node,
            from,
            to,
            count,
        })
    }

    fn check_profile_endpoint(&self, value: ValueId) -> Result<(), IrError> {
        self.check_constant_input(value)?;
        if !matches!(
            self.value(self.strip_pointer_casts(value)?)?.kind,
            ValueKind::Function(_)
        ) {
            return Err(IrError::InvalidModuleFlag);
        }
        Ok(())
    }

    fn check_profile_count(&self, value: ValueId) -> Result<(), IrError> {
        self.check_constant_input(value)?;
        if !matches!(*self.value_type(value)?, Type::Integer(_)) {
            return Err(IrError::InvalidModuleFlag);
        }
        Ok(())
    }

    fn check_profile_inputs(
        &self,
        from: Option<ValueId>,
        to: Option<ValueId>,
        count: ValueId,
    ) -> Result<(), IrError> {
        for value in [from, to].into_iter().flatten() {
            self.check_profile_endpoint(value)?;
        }
        self.check_profile_count(count)
    }

    fn commit_profile_data(
        &mut self,
        node: MetadataId,
        old: Option<&MetadataNodeData>,
        from: Option<ValueId>,
        to: Option<ValueId>,
        count: ValueId,
    ) -> MetadataNodeData {
        let values = [from, to, Some(count)];
        let old_values: Vec<_> = old.into_iter().flat_map(MetadataNodeData::values).collect();
        let operands = values
            .into_iter()
            .enumerate()
            .map(|(index, value)| {
                let slot = match old_values.get(index) {
                    Some(MetadataValue::TypedValue { operand, .. }) => Some(*operand),
                    _ => None,
                };
                self.commit_module_flag_value(
                    node,
                    index,
                    slot,
                    value.map_or(ModuleFlagValue::Null, ModuleFlagValue::Value),
                )
            })
            .collect();
        MetadataNodeData::Tuple { operands }
    }

    /// Append an edge, creating an AppendUnique CG Profile flag if absent.
    /// Existing flag/list identities and behavior survive; duplicate edges are
    /// retained. Validation precedes all allocation and graph mutation.
    pub fn add_call_graph_profile_entry(
        &mut self,
        from: Option<ValueId>,
        to: Option<ValueId>,
        count: ValueId,
    ) -> Result<MetadataId, IrError> {
        self.verify_named_metadata_links()?;
        self.check_profile_inputs(from, to, count)?;
        let flag = self.module_flag(b"CG Profile")?;
        let list = if let Some(flag) = &flag {
            self.read_call_graph_profile(&flag.value, false)?;
            let ModuleFlagValue::Node(list) = flag.value else {
                unreachable!()
            };
            Some(list)
        } else {
            None
        };
        // The only fallible allocation is preflighted before profile nodes.
        let behavior =
            if list.is_none() {
                Some(self.add_integer_constant(
                    Type::Integer(32),
                    ModuleFlagBehavior::AppendUnique.code(),
                )?)
            } else {
                None
            };
        let node = MetadataId {
            module: self.id,
            slot: self.metadata_nodes.len(),
        };
        let data = self.commit_profile_data(node, None, from, to, count);
        self.metadata_nodes.push(MetadataNode {
            number: None,
            distinct: false,
            data: Some(data),
        });
        if let Some(list) = list {
            let Some(MetadataNodeData::Tuple { operands }) =
                &mut self.metadata_nodes[list.slot].data
            else {
                unreachable!()
            };
            operands.push(MetadataValue::Node(node));
        } else {
            let list = MetadataId {
                module: self.id,
                slot: self.metadata_nodes.len(),
            };
            self.metadata_nodes.push(MetadataNode {
                number: None,
                distinct: false,
                data: Some(MetadataNodeData::Tuple {
                    operands: vec![MetadataValue::Node(node)],
                }),
            });
            self.commit_new_module_flag(
                behavior.unwrap(),
                b"CG Profile".to_vec(),
                ModuleFlagValue::Node(list),
            );
        }
        self.discard_use_list_orders();
        Ok(node)
    }

    /// Rewrite a published edge while retaining metadata identity and surviving
    /// typed operand slots. Null transitions retire/create endpoint slots.
    /// Shared list entries observe the edit; no-ops and failures preserve state.
    pub fn rewrite_call_graph_profile_entry(
        &mut self,
        node: MetadataId,
        from: Option<ValueId>,
        to: Option<ValueId>,
        count: ValueId,
    ) -> Result<(), IrError> {
        self.metadata_node(node)?;
        self.verify_named_metadata_links()?;
        let old = self
            .call_graph_profile()?
            .into_iter()
            .find(|entry| entry.node == node)
            .ok_or(IrError::InvalidModuleFlag)?;
        self.check_profile_inputs(from, to, count)?;
        if (old.from, old.to, old.count) == (from, to, count) {
            return Ok(());
        }
        let data = self.metadata_node(node)?.data.clone().unwrap();
        let data = self.commit_profile_data(node, Some(&data), from, to, count);
        self.metadata_nodes[node.slot].data = Some(data);
        self.discard_use_list_orders();
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_retained_profile_links_fail_before_allocating_another_edge() {
        let mut module = Module::new();
        let count = module.add_integer_constant(Type::Integer(64), 1).unwrap();
        let node = module
            .add_call_graph_profile_entry(None, None, count)
            .unwrap();
        let slot = module
            .owner_operands(OperandOwner::Metadata(node))
            .unwrap()
            .next()
            .unwrap();
        module.values[count.slot].uses.retain(|&s| s != slot);
        let before = format!("{module:?}");
        assert_eq!(
            module.add_call_graph_profile_entry(None, None, count),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
        assert_eq!(
            module.rewrite_call_graph_profile_entry(node, None, None, count),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
    }
}
