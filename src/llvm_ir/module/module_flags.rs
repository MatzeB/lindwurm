//! Typed module flags backed by the ordinary context-owned metadata graph.
use super::*;
mod cg_profile;
pub use cg_profile::CallGraphProfileEntry;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum ModuleFlagBehavior {
    Error = 1,
    Warning = 2,
    Require = 3,
    Override = 4,
    Append = 5,
    AppendUnique = 6,
    Max = 7,
    Min = 8,
}

impl ModuleFlagBehavior {
    pub const ALL: &'static [Self] = &[
        Self::Error,
        Self::Warning,
        Self::Require,
        Self::Override,
        Self::Append,
        Self::AppendUnique,
        Self::Max,
        Self::Min,
    ];

    pub const fn code(self) -> u8 {
        self as u8
    }

    pub const fn from_code(code: u64) -> Option<Self> {
        Some(match code {
            1 => Self::Error,
            2 => Self::Warning,
            3 => Self::Require,
            4 => Self::Override,
            5 => Self::Append,
            6 => Self::AppendUnique,
            7 => Self::Max,
            8 => Self::Min,
            _ => return None,
        })
    }
}

/// Metadata value categories accepted by ordinary module-flag tuples. Value
/// refers to a module-owned constant/global address, not a function-local SSA use.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ModuleFlagValue {
    Null,
    String(Vec<u8>),
    Node(MetadataId),
    Value(ValueId),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ModuleFlag {
    pub node: MetadataId,
    pub behavior: ModuleFlagBehavior,
    pub key: Vec<u8>,
    pub value: ModuleFlagValue,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ModuleFlagRequirement {
    pub node: MetadataId,
    pub key: Vec<u8>,
    pub value: ModuleFlagValue,
}

impl Module {
    /// Shape-checked native entries in source/root order. Node payloads may be
    /// forward shells. Malformed entries and unfilled typed value links error.
    /// This does not perform linking or enforce cross-flag Require constraints.
    pub fn module_flags(&self) -> Result<Vec<ModuleFlag>, IrError> {
        let Some(root) = self.named_metadata_id("llvm.module.flags") else {
            return Ok(vec![]);
        };
        let mut flags = Vec::new();
        let mut keys = HashSet::default();
        for &node in &self.named_metadata(root)?.operands {
            let flag = self.read_module_flag(node)?;
            self.check_module_flag_payload(flag.behavior, &flag.key, &flag.value, true)?;
            if flag.behavior != ModuleFlagBehavior::Require && !keys.insert(flag.key.clone()) {
                return Err(IrError::InvalidModuleFlag);
            }
            flags.push(flag);
        }
        Ok(flags)
    }

    /// The first key that two entries of `!llvm.module.flags` share, Require (3) entries aside,
    /// which makes the module invalid, as in LLVM: which of two values counts is not defined.
    /// Running clang's pipeline again on its own output adds a second `CG Profile` so. As Python's
    /// parser, it looks only at tuples of three with a string key.
    pub fn duplicate_module_flag(&self) -> Option<Vec<u8>> {
        let mut keys = HashSet::default();
        for (_, named) in self.named_metadata_entries() {
            if named.name.as_bytes() != b"llvm.module.flags" {
                continue;
            }
            for &node in &named.operands {
                let Some(MetadataNodeData::Tuple { operands }) =
                    self.metadata_node(node).ok().and_then(|n| n.data.as_ref())
                else {
                    continue;
                };
                let [behavior, MetadataValue::String(key), _] = operands.as_slice() else {
                    continue;
                };
                let require = self
                    .read_flag_value(node, 0, behavior)
                    .and_then(|value| self.module_flag_integer(&value))
                    .is_ok_and(|(_, integer)| integer.to_bigint() == BigInt::from(3));
                if require {
                    continue;
                }
                if !keys.insert(key.to_vec()) {
                    return Some(key.to_vec());
                }
            }
        }
        None
    }

    /// The first matching entry, including Require entries, as in LLVM's lookup.
    pub fn module_flag(&self, key: &[u8]) -> Result<Option<ModuleFlag>, IrError> {
        Ok(self
            .module_flags()?
            .into_iter()
            .find(|flag| flag.key == key))
    }

    /// Native SemanticInterposition flag, false when absent. Any nonzero scalar
    /// integer enables it; no source parsing or target/default inference occurs.
    pub fn semantic_interposition(&self) -> Result<bool, IrError> {
        let Some(flag) = self.module_flag(b"SemanticInterposition")? else {
            return Ok(false);
        };
        Ok(!self.module_flag_integer(&flag.value)?.1.is_zero())
    }

    /// Decode a Require payload without inspecting tuple positions. Non-Require
    /// flags return None; unfinished requirement payloads report BrokenLink.
    pub fn module_flag_requirement(
        &self,
        node: MetadataId,
    ) -> Result<Option<ModuleFlagRequirement>, IrError> {
        self.metadata_node(node)?;
        let flag = self
            .module_flags()?
            .into_iter()
            .find(|flag| flag.node == node)
            .ok_or(IrError::InvalidModuleFlag)?;
        if flag.behavior != ModuleFlagBehavior::Require {
            return Ok(None);
        }
        let ModuleFlagValue::Node(pair) = flag.value else {
            unreachable!()
        };
        let data = self
            .metadata_node(pair)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidModuleFlag);
        };
        let [MetadataValue::String(key), value] = operands.as_slice() else {
            return Err(IrError::InvalidModuleFlag);
        };
        Ok(Some(ModuleFlagRequirement {
            node: pair,
            key: key.to_vec(),
            value: self.read_flag_value(pair, 1, value)?,
        }))
    }

    /// Append a new typed flag, creating the named root when needed. Non-Require
    /// keys must be unique; Require keys may repeat. Values use native handles.
    /// Forward metadata payloads are allowed. All checks precede allocation.
    pub fn add_module_flag(
        &mut self,
        behavior: ModuleFlagBehavior,
        key: Vec<u8>,
        value: ModuleFlagValue,
    ) -> Result<MetadataId, IrError> {
        self.verify_named_metadata_links()?;
        self.check_module_flag_payload(behavior, &key, &value, true)?;
        let flags = self.module_flags()?;
        self.check_module_flag_key(None, behavior, &key, &flags)?;
        let behavior_value = self.add_integer_constant(Type::Integer(32), behavior.code())?;
        Ok(self.commit_new_module_flag(behavior_value, key, value))
    }

    /// Build the nested required-key/value pair and its Require entry natively.
    /// Whether the target flag exists and has that value is a separate semantic
    /// constraint; this permits adding requirements before their target flags.
    pub fn add_module_flag_requirement(
        &mut self,
        key: Vec<u8>,
        required_key: Vec<u8>,
        value: ModuleFlagValue,
    ) -> Result<MetadataId, IrError> {
        self.verify_named_metadata_links()?;
        self.module_flags()?;
        self.check_module_flag_payload(ModuleFlagBehavior::Error, b"", &value, true)?;
        if matches!(key.as_slice(), b"SemanticInterposition" | b"wchar_size") {
            return Err(IrError::InvalidModuleFlag);
        }
        let behavior =
            self.add_integer_constant(Type::Integer(32), ModuleFlagBehavior::Require.code())?;
        let pair = MetadataId::new(self.id, self.metadata_nodes.len());
        let value = self.commit_module_flag_value(pair, 1, None, value);
        self.metadata_nodes.push(MetadataNode {
            number: None,
            distinct: false,
            data: Some(MetadataNodeData::Tuple {
                operands: vec![MetadataValue::String(required_key.into()), value],
            }),
        });
        Ok(self.commit_new_module_flag(behavior, key, ModuleFlagValue::Node(pair)))
    }

    /// Edit a Require pair in place. Its shared node identity/number and retained
    /// value slot survive; other consumers of that same pair see the edit too.
    pub fn rewrite_module_flag_requirement(
        &mut self,
        node: MetadataId,
        key: Vec<u8>,
        value: ModuleFlagValue,
    ) -> Result<(), IrError> {
        self.verify_named_metadata_links()?;
        let old = self
            .module_flag_requirement(node)?
            .ok_or(IrError::InvalidModuleFlag)?;
        self.check_module_flag_payload(ModuleFlagBehavior::Error, b"", &value, true)?;
        if old.key == key && old.value == value {
            return Ok(());
        }
        let MetadataNodeData::Tuple { operands } =
            self.metadata_node(old.node)?.data.as_ref().unwrap()
        else {
            unreachable!()
        };
        let slot = match operands[1] {
            MetadataValue::TypedValue { operand, .. } => Some(operand),
            _ => None,
        };
        let value = self.commit_module_flag_value(old.node, 1, slot, value);
        self.metadata_nodes[old.node.slot()].data = Some(MetadataNodeData::Tuple {
            operands: vec![MetadataValue::String(key.into()), value],
        });
        self.discard_use_list_orders();
        Ok(())
    }

    fn commit_new_module_flag(
        &mut self,
        behavior_value: ValueId,
        key: Vec<u8>,
        value: ModuleFlagValue,
    ) -> MetadataId {
        let node = MetadataId::new(self.id, self.metadata_nodes.len());
        let behavior_slot = self.new_flag_slot(node, 0, behavior_value);
        let value = self.commit_module_flag_value(node, 2, None, value);
        self.metadata_nodes.push(MetadataNode {
            number: None,
            distinct: false,
            data: Some(MetadataNodeData::Tuple {
                operands: vec![
                    MetadataValue::TypedValue {
                        ty: TypeRef::I32,
                        operand: behavior_slot,
                    },
                    MetadataValue::String(key.into()),
                    value,
                ],
            }),
        });
        if let Some(root) = self.named_metadata_id("llvm.module.flags") {
            self.named_metadata[root.slot()]
                .as_mut()
                .unwrap()
                .operands
                .push(node);
        } else {
            let root = NamedMetadataId::new(self.id, self.named_metadata.len());
            self.named_metadata.push(Some(NamedMetadata {
                name: "llvm.module.flags".into(),
                operands: vec![node],
            }));
            self.items.push(ModuleItem::NamedMetadata(root));
        }
        self.discard_use_list_orders();
        node
    }

    /// Rewrite a published flag's behavior, key and value in place, preserving
    /// its node/number/item and retained typed slots. Failed edits and no-ops
    /// preserve all state and formatting hints.
    pub fn rewrite_module_flag(
        &mut self,
        node: MetadataId,
        behavior: ModuleFlagBehavior,
        key: Vec<u8>,
        value: ModuleFlagValue,
    ) -> Result<(), IrError> {
        self.metadata_node(node)?;
        self.verify_named_metadata_links()?;
        let flags = self.module_flags()?;
        let old = flags
            .iter()
            .find(|flag| flag.node == node)
            .ok_or(IrError::InvalidModuleFlag)?;
        self.check_module_flag_payload(behavior, &key, &value, true)?;
        self.check_module_flag_key(Some(node), behavior, &key, &flags)?;
        if old.behavior == behavior && old.key == key && old.value == value {
            return Ok(());
        }
        let MetadataNodeData::Tuple { operands } = self.metadata_node(node)?.data.as_ref().unwrap()
        else {
            unreachable!()
        };
        let MetadataValue::TypedValue { ty, operand } = &operands[0] else {
            unreachable!()
        };
        let behavior_slot = *operand;
        let mut behavior_type = *ty;
        let old_value_slot = match operands[2] {
            MetadataValue::TypedValue { operand, .. } => Some(operand),
            _ => None,
        };
        if old.behavior != behavior {
            let new_value = self.add_integer_constant(Type::Integer(32), behavior.code())?;
            self.relink_flag_slot(behavior_slot, new_value);
            behavior_type = TypeRef::I32;
        }
        let value = self.commit_module_flag_value(node, 2, old_value_slot, value);
        self.metadata_nodes[node.slot()].data = Some(MetadataNodeData::Tuple {
            operands: vec![
                MetadataValue::TypedValue {
                    ty: behavior_type,
                    operand: behavior_slot,
                },
                MetadataValue::String(key.into()),
                value,
            ],
        });
        self.discard_use_list_orders();
        Ok(())
    }

    fn check_module_flag_key(
        &self,
        replaced: Option<MetadataId>,
        behavior: ModuleFlagBehavior,
        key: &[u8],
        flags: &[ModuleFlag],
    ) -> Result<(), IrError> {
        if behavior != ModuleFlagBehavior::Require
            && (flags.iter().any(|flag| {
                Some(flag.node) != replaced
                    && flag.behavior != ModuleFlagBehavior::Require
                    && flag.key == key
            }) || replaced
                .is_some_and(|node| flags.iter().filter(|flag| flag.node == node).count() > 1))
        {
            return Err(IrError::InvalidModuleFlag);
        }
        Ok(())
    }

    fn read_module_flag(&self, node: MetadataId) -> Result<ModuleFlag, IrError> {
        let data = self
            .metadata_node(node)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidModuleFlag);
        };
        let [behavior, MetadataValue::String(key), value] = operands.as_slice() else {
            return Err(IrError::InvalidModuleFlag);
        };
        let behavior = self.read_flag_value(node, 0, behavior)?;
        let (bits, integer) = self.module_flag_integer(&behavior)?;
        let unsigned = if integer.is_negative() {
            integer.to_bigint() + (BigInt::from(1_u8) << bits)
        } else {
            integer.to_bigint()
        };
        let behavior = unsigned
            .to_u64()
            .and_then(ModuleFlagBehavior::from_code)
            .ok_or(IrError::InvalidModuleFlag)?;
        Ok(ModuleFlag {
            node,
            behavior,
            key: key.to_vec(),
            value: self.read_flag_value(node, 2, value)?,
        })
    }

    fn read_flag_value(
        &self,
        node: MetadataId,
        index: usize,
        value: &MetadataValue,
    ) -> Result<ModuleFlagValue, IrError> {
        Ok(match value {
            MetadataValue::Null => ModuleFlagValue::Null,
            MetadataValue::String(bytes) => ModuleFlagValue::String(bytes.to_vec()),
            MetadataValue::Node(node) => {
                self.metadata_node(*node)?;
                ModuleFlagValue::Node(*node)
            }
            MetadataValue::TypedValue { ty, operand } => {
                let slot = self.operand(*operand)?;
                let value = slot.value.ok_or(IrError::BrokenLink)?;
                if slot.owner != OperandOwner::Metadata(node)
                    || slot.index != index
                    || self.value(value)?.ty != *ty
                    || !self.is_use_of(value, *operand)?
                {
                    return Err(IrError::BrokenLink);
                }
                self.check_constant_input(value)?;
                ModuleFlagValue::Value(value)
            }
            _ => return Err(IrError::InvalidModuleFlag),
        })
    }

    pub(crate) fn module_flag_integer(
        &self,
        value: &ModuleFlagValue,
    ) -> Result<(u32, IntegerValue), IrError> {
        let ModuleFlagValue::Value(value) = *value else {
            return Err(IrError::InvalidModuleFlag);
        };
        let Type::Integer(bits) = *self.value_type(value)? else {
            return Err(IrError::InvalidModuleFlag);
        };
        match self.fold_integer_constant(value)? {
            IntegerConstantFold::Value(integer) => Ok((bits, integer)),
            _ => Err(IrError::InvalidModuleFlag),
        }
    }

    fn check_module_flag_payload(
        &self,
        behavior: ModuleFlagBehavior,
        key: &[u8],
        value: &ModuleFlagValue,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        match value {
            ModuleFlagValue::Node(node) => {
                self.check_metadata_node_class(*node, true)?;
                self.check_metadata_attachment_scope(*node, None)?;
            }
            ModuleFlagValue::Value(value) => {
                self.check_constant_input(*value)?;
                if matches!(
                    *self.value_type(*value)?,
                    Type::Void | Type::Metadata | Type::Function { .. }
                ) {
                    return Err(IrError::InvalidModuleFlag);
                }
            }
            _ => {}
        }
        if matches!(key, b"SemanticInterposition" | b"wchar_size") {
            self.module_flag_integer(value)?;
        }
        if key == b"CG Profile" {
            self.read_call_graph_profile(value, allow_pending)?;
        }
        match behavior {
            ModuleFlagBehavior::Max => {
                self.module_flag_integer(value)?;
            }
            ModuleFlagBehavior::Min if self.module_flag_integer(value)?.1.is_negative() => {
                return Err(IrError::InvalidModuleFlag);
            }
            ModuleFlagBehavior::Append | ModuleFlagBehavior::AppendUnique
                if !matches!(value, ModuleFlagValue::Node(_)) =>
            {
                return Err(IrError::InvalidModuleFlag);
            }
            ModuleFlagBehavior::Require => {
                let ModuleFlagValue::Node(node) = *value else {
                    return Err(IrError::InvalidModuleFlag);
                };
                let Some(data) = &self.metadata_node(node)?.data else {
                    return if allow_pending {
                        Ok(())
                    } else {
                        Err(IrError::BrokenLink)
                    };
                };
                let MetadataNodeData::Tuple { operands } = data else {
                    return Err(IrError::InvalidModuleFlag);
                };
                let [MetadataValue::String(_), required] = operands.as_slice() else {
                    return Err(IrError::InvalidModuleFlag);
                };
                self.read_flag_value(node, 1, required)?;
            }
            _ => {}
        }
        Ok(())
    }

    pub(super) fn check_module_flags(&self) -> Result<(), IrError> {
        for flag in self.module_flags()? {
            self.check_module_flag_payload(flag.behavior, &flag.key, &flag.value, false)?;
        }
        Ok(())
    }

    fn new_flag_slot(&mut self, node: MetadataId, index: usize, value: ValueId) -> OperandId {
        let slot = OperandId::new(self.id, self.operands.len());
        self.operands.push(Some(Operand {
            owner: OperandOwner::Metadata(node),
            index,
            value: Some(value),
        }));
        self.link_use(value, slot);
        slot
    }

    fn relink_flag_slot(&mut self, slot: OperandId, value: ValueId) {
        let previous = self.operands.get(slot.slot()).as_ref().unwrap().value;
        if previous == Some(value) {
            return;
        }
        if let Some(previous) = previous {
            self.unlink_use(previous, slot);
        }
        self.operands.set_value(slot.slot(), Some(value));
        self.link_use(value, slot);
    }

    fn commit_module_flag_value(
        &mut self,
        node: MetadataId,
        index: usize,
        old_slot: Option<OperandId>,
        value: ModuleFlagValue,
    ) -> MetadataValue {
        if let ModuleFlagValue::Value(value) = value {
            let slot = if let Some(slot) = old_slot {
                self.relink_flag_slot(slot, value);
                slot
            } else {
                self.new_flag_slot(node, index, value)
            };
            return MetadataValue::TypedValue {
                ty: self.values[value.slot()].ty,
                operand: slot,
            };
        }
        if let Some(slot) = old_slot {
            if let Some(value) = self.operands.get(slot.slot()).as_ref().unwrap().value {
                self.unlink_use(value, slot);
            }
            self.operands.set(slot.slot(), None);
        }
        match value {
            ModuleFlagValue::Null => MetadataValue::Null,
            ModuleFlagValue::String(bytes) => MetadataValue::String(bytes.into()),
            ModuleFlagValue::Node(node) => MetadataValue::Node(node),
            ModuleFlagValue::Value(_) => unreachable!(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broken_retained_flag_inputs_fail_before_new_literal_or_operand_allocation() {
        let mut module = Module::new();
        let one = module.add_integer_constant(Type::Integer(32), 1).unwrap();
        let flag = module
            .add_module_flag(
                ModuleFlagBehavior::Error,
                b"key".to_vec(),
                ModuleFlagValue::Value(one),
            )
            .unwrap();
        let slot = module
            .owner_operands(OperandOwner::Metadata(flag))
            .unwrap()
            .nth(1)
            .unwrap();
        module.unlink_use(one, slot);
        let before = format!("{module:?}");
        assert_eq!(
            module.rewrite_module_flag(
                flag,
                ModuleFlagBehavior::Warning,
                b"renamed".to_vec(),
                ModuleFlagValue::String(vec![])
            ),
            Err(IrError::BrokenLink)
        );
        assert_eq!(format!("{module:?}"), before);
    }

    #[test]
    fn a_use_is_found_by_its_own_links() {
        let mut module = Module::new();
        let two = module.add_integer_constant(Type::Integer(32), 2).unwrap();
        let three = module.add_integer_constant(Type::Integer(32), 3).unwrap();
        for key in [b"a", b"b", b"c"] {
            module
                .add_module_flag(
                    ModuleFlagBehavior::Error,
                    key.to_vec(),
                    ModuleFlagValue::Value(two),
                )
                .unwrap();
        }
        let slots: Vec<_> = module.uses(two).unwrap().collect();
        assert_eq!(slots.len(), 3);
        for &slot in &slots {
            assert_eq!(module.is_use_of(two, slot), Ok(true));
            assert_eq!(module.is_use_of(three, slot), Ok(false));
        }
        // First, middle and last: each is found until it leaves the list, and only it is lost.
        for removed in 0..3 {
            let unlinked = module.unlink_use_logged(two, slots[removed]).unwrap();
            for (index, &slot) in slots.iter().enumerate() {
                assert_eq!(module.is_use_of(two, slot), Ok(index != removed));
            }
            assert_eq!(module.module_flags(), Err(IrError::BrokenLink));
            module.relink_use(unlinked);
        }
        assert_eq!(module.module_flags().unwrap().len(), 3);
    }
}
