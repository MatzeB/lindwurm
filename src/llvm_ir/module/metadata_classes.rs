//! Ordinary global MDNode contracts versus local DIArgList metadata.
use super::*;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum MetadataClass {
    Node,
    ArgumentList,
}

impl Module {
    /// Known metadata class; forward shells return None. This is independent
    /// of source numbering and does not require an executable, verified module.
    pub fn metadata_class(&self, node: MetadataId) -> Result<Option<MetadataClass>, IrError> {
        Ok(self
            .metadata_node(node)?
            .data
            .as_ref()
            .map(MetadataNodeData::class))
    }

    pub(super) fn check_metadata_node_class(
        &self,
        node: MetadataId,
        allow_pending: bool,
    ) -> Result<(), IrError> {
        match self.metadata_class(node)? {
            Some(MetadataClass::Node) => Ok(()),
            None if allow_pending => Ok(()),
            _ => Err(IrError::InvalidMetadata),
        }
    }

    pub(super) fn check_metadata_class_users(&self, node: MetadataId) -> Result<(), IrError> {
        // A fresh reader checks every argument list at once (`check_argument_list_users`): a
        // module-wide scan of uses per inline argument list is quadratic.
        if !self.defer_metadata_scopes
            && self.metadata_class(node)? == Some(MetadataClass::ArgumentList)
            && (self.metadata_node(node)?.number.is_some()
                || self
                    .metadata_uses(node)?
                    .iter()
                    .any(|use_| !matches!(use_.owner, MetadataUseOwner::MetadataAsValue(_))))
        {
            return Err(IrError::InvalidMetadata);
        }
        Ok(())
    }

    /// `check_metadata_class_users` for every argument list of the module at once: none is
    /// numbered, and none is used but by a wrapper (not by a node, named metadata or an
    /// attachment).
    pub(crate) fn check_argument_list_users(&self) -> Result<(), IrError> {
        let argument_list = |node: MetadataId| -> Result<bool, IrError> {
            Ok(self.metadata_class(node)? == Some(MetadataClass::ArgumentList))
        };
        let mut roots: Vec<MetadataId> = Vec::new();
        for (node, metadata) in self.metadata_nodes() {
            if metadata.number.is_some() && argument_list(node)? {
                return Err(IrError::InvalidMetadata);
            }
            if let Some(data) = &metadata.data {
                roots.extend(data.values().filter_map(|value| match value {
                    MetadataValue::Node(child) => Some(*child),
                    _ => None,
                }));
            }
        }
        for (_, root) in self.named_metadata_entries() {
            roots.extend(root.operands.iter().copied());
        }
        for (_, global) in self.globals() {
            roots.extend(global.metadata.iter().map(|a| a.node));
        }
        for (_, symbol) in self.indirect_symbols() {
            roots.extend(symbol.metadata.iter().map(|a| a.node));
        }
        for (_, function) in self.functions() {
            roots.extend(function.metadata.iter().map(|a| a.node));
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            roots.extend(
                self.payloads
                    .metadata(instruction.metadata)
                    .iter()
                    .map(|a| a.node),
            );
        }
        for node in roots {
            if argument_list(node)? {
                return Err(IrError::InvalidMetadata);
            }
        }
        Ok(())
    }

    /// Final verification only: native construction may retain provisional
    /// local tuples/forward nodes until clients finish or repair the graph.
    pub(super) fn verify_metadata_classes(&self) -> Result<(), IrError> {
        for (_, node) in self.metadata_nodes() {
            let data = node.data.as_ref().ok_or(IrError::InvalidMetadata)?;
            let class = data.class();
            if class == MetadataClass::ArgumentList && node.number.is_some() {
                return Err(IrError::InvalidMetadata);
            }
            for value in data.values() {
                match value {
                    MetadataValue::Node(child) => self.check_metadata_node_class(*child, false)?,
                    MetadataValue::TypedValue { operand, .. } => {
                        let value = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                        if self.value(value)?.ty == TypeRef::METADATA
                            || class == MetadataClass::Node && self.value_function(value)?.is_some()
                        {
                            return Err(IrError::InvalidMetadata);
                        }
                    }
                    _ => {}
                }
            }
        }
        for item in &self.items {
            if let ModuleItem::Metadata(node) = *item {
                self.check_metadata_node_class(node, false)?;
            }
        }
        for (_, root) in self.named_metadata_entries() {
            for &node in &root.operands {
                self.check_metadata_node_class(node, false)?;
            }
        }
        for (_, global) in self.globals() {
            for attachment in &global.metadata {
                self.check_metadata_node_class(attachment.node, false)?;
            }
        }
        for (_, symbol) in self.indirect_symbols() {
            for attachment in &symbol.metadata {
                self.check_metadata_node_class(attachment.node, false)?;
            }
        }
        for (_, function) in self.functions() {
            for attachment in &function.metadata {
                self.check_metadata_node_class(attachment.node, false)?;
            }
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            for attachment in self.payloads.metadata(instruction.metadata) {
                self.check_metadata_node_class(attachment.node, false)?;
            }
        }
        // Metadata-as-value wrappers can hold either class. Existing input and
        // publication-scope checks enforce their local-function contracts.
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reciprocal_graphs_with_argument_lists_in_node_positions_fail_final_verification() {
        let mut module = Module::new();
        let node = module
            .add_inline_metadata(false, MetadataNodeData::Tuple { operands: vec![] })
            .unwrap();
        let list = module
            .add_inline_metadata(
                false,
                MetadataNodeData::Specialized {
                    kind: super::super::super::DebugNodeKind::ArgumentList,
                    fields: vec![],
                },
            )
            .unwrap();
        let root = module
            .add_named_metadata("root".into(), vec![node])
            .unwrap();
        // Bypass the checked publication APIs to exercise the verifier itself.
        module.named_metadata[root.slot()]
            .as_mut()
            .unwrap()
            .operands[0] = list;
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
        module.named_metadata[root.slot()]
            .as_mut()
            .unwrap()
            .operands[0] = node;
        module.metadata_nodes[node.slot()].data = Some(MetadataNodeData::Tuple {
            operands: vec![MetadataValue::Node(list)],
        });
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidMetadata));
    }
}
