//! The function-local values in metadata nodes, checked for a whole module at once.
use super::*;

/// The roots that reach a metadata node: those of one function, or others too (a module-level
/// root, or the roots of several functions).
#[derive(Clone, Copy, PartialEq, Eq)]
enum Reach {
    Function(FunctionId),
    Module,
}

impl Module {
    /// Whether every function-local value in a metadata node belongs to the function of every
    /// root that reaches the node: the condition of `metadata_local_scope` for each node with
    /// such a value and of `check_metadata_attachment_scope` for each root, in one pass over the
    /// graph instead of one per value or root. Roots are the wrappers (scoped to their function,
    /// if any), named metadata, numbered definitions, and the attachments of globals, indirect
    /// symbols, functions and instructions (scoped to the function). Nodes no root reaches are
    /// not checked, as `metadata_local_scope` does not.
    pub(crate) fn check_metadata_scopes(&self) -> Result<(), IrError> {
        let mut reach: Vec<Option<Reach>> = vec![None; self.metadata_nodes.len()];
        let mut pending: Vec<(MetadataId, Reach)> = Vec::new();
        for wrapper in self.metadata_values.iter().flatten() {
            if let MetadataAsValueData::Node(node) = wrapper.data {
                pending.push((node, wrapper.scope.map_or(Reach::Module, Reach::Function)));
            }
        }
        for named in self.named_metadata.iter().flatten() {
            pending.extend(named.operands.iter().map(|&node| (node, Reach::Module)));
        }
        for item in &self.items {
            if let ModuleItem::Metadata(node) = *item {
                pending.push((node, Reach::Module));
            }
        }
        for global in self.globals.iter().flatten() {
            pending.extend(global.metadata.iter().map(|a| (a.node, Reach::Module)));
        }
        for symbol in self.indirect_symbols.iter().flatten() {
            pending.extend(symbol.metadata().iter().map(|a| (a.node, Reach::Module)));
        }
        for (id, function) in self.functions() {
            pending.extend(
                function
                    .metadata()
                    .iter()
                    .map(|a| (a.node, Reach::Function(id))),
            );
        }
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            let function = Reach::Function(self.block(instruction.parent)?.parent);
            pending.extend(
                self.payloads
                    .metadata(instruction.metadata)
                    .iter()
                    .map(|a| (a.node, function)),
            );
        }
        // A node's reach only rises (none, one function, the module), so each node is entered at
        // most twice.
        while let Some((node, from)) = pending.pop() {
            let current = &mut reach[node.slot()];
            let joined = match *current {
                None => from,
                Some(old) if old == from => continue,
                Some(_) => Reach::Module,
            };
            if *current == Some(joined) {
                continue;
            }
            *current = Some(joined);
            let Some(data) = self.metadata_node(node)?.data.as_ref() else {
                continue;
            };
            for value in data.values() {
                if let MetadataValue::Node(child) = value {
                    pending.push((*child, joined));
                }
            }
        }
        for (node, metadata) in self.metadata_nodes() {
            let Some(reach) = reach[node.slot()] else {
                continue;
            };
            let Some(data) = metadata.data.as_ref() else {
                continue;
            };
            for value in data.values() {
                let MetadataValue::TypedValue { operand, .. } = value else {
                    continue;
                };
                let operand = self.operand(*operand)?;
                if operand.owner != OperandOwner::Metadata(node) {
                    continue;
                }
                let Some(value) = operand.value else { continue };
                if let Some(local) = self.value_function(value)?
                    && reach != Reach::Function(local)
                {
                    return Err(IrError::CrossFunction);
                }
            }
        }
        Ok(())
    }
}
