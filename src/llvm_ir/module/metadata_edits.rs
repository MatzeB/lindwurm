//! Metadata graph input checks and atomic attachment-list edits.
use super::*;

impl Module {
    /// Check graph inputs before installing a metadata payload. Forward nodes
    /// and unfilled slots are permitted, but handles and sparse owner indices
    /// must already belong to this node and module.
    pub(super) fn check_metadata_inputs(
        &self,
        owner: MetadataId,
        data: &MetadataNodeData,
    ) -> Result<(), IrError> {
        let values: Vec<_> = match data {
            MetadataNodeData::Tuple { operands, .. } => operands.iter().collect(),
            MetadataNodeData::Specialized { fields, .. } => {
                fields.iter().map(|(_, value)| value).collect()
            }
        };
        for (index, value) in values.into_iter().enumerate() {
            match value {
                MetadataValue::Node(node) => {
                    self.metadata_node(*node)?;
                }
                MetadataValue::TypedValue { ty, operand } => {
                    let operand = self.operand(*operand)?;
                    if operand.owner != OperandOwner::Metadata(owner) || operand.index != index {
                        return Err(IrError::BrokenLink);
                    }
                    if let Some(value) = operand.value
                        && self.value(value)?.ty != *ty
                    {
                        return Err(IrError::TypeMismatch);
                    }
                }
                _ => {}
            }
        }
        Ok(())
    }

    /// Replace an instruction's ordered attachment list. Kinds must be nonempty
    /// and unique, nodes must belong to this module, and local values must fit
    /// the enclosing function. Shared nodes and their value operands remain
    /// alive when detached. Validation precedes mutation; no-ops retain hints.
    pub fn set_instruction_metadata(
        &mut self,
        instruction: InstructionId,
        metadata: Vec<MetadataAttachment>,
    ) -> Result<(), IrError> {
        let function = self.block(self.instruction(instruction)?.parent)?.parent;
        self.check_instruction_metadata_for_function(function, &metadata)?;
        if self.instruction(instruction)?.metadata() == metadata {
            return Ok(());
        }
        self.discard_use_list_orders();
        self.instructions[instruction.slot]
            .as_mut()
            .unwrap()
            .metadata = metadata;
        Ok(())
    }

    /// Replace one kind in place, append a new kind, or remove it with None.
    /// Removing an absent kind is a no-op. The complete resulting list uses
    /// set_instruction_metadata's validation and failure guarantees.
    pub fn set_instruction_metadata_attachment(
        &mut self,
        instruction: InstructionId,
        kind: MetadataName,
        node: Option<MetadataId>,
    ) -> Result<(), IrError> {
        if kind.is_empty() {
            return Err(IrError::InvalidMetadata);
        }
        let mut metadata = self.instruction(instruction)?.metadata.clone();
        match (metadata.iter().position(|entry| entry.kind == kind), node) {
            (Some(position), Some(node)) => metadata[position].node = node,
            (Some(position), None) => {
                metadata.remove(position);
            }
            (None, Some(node)) => metadata.push(MetadataAttachment { kind, node }),
            (None, None) => {}
        }
        self.set_instruction_metadata(instruction, metadata)
    }

    pub(super) fn check_instruction_metadata_for_function(
        &self,
        function: FunctionId,
        metadata: &[MetadataAttachment],
    ) -> Result<(), IrError> {
        self.function(function)?;
        let mut kinds = HashSet::new();
        for attachment in metadata {
            if attachment.kind.is_empty() || !kinds.insert(&attachment.kind) {
                return Err(IrError::InvalidMetadata);
            }
            self.metadata_node(attachment.node)?;
            self.check_metadata_attachment_scope(attachment.node, Some(function))?;
        }
        Ok(())
    }

    /// Replace a function's full ordered attachment list. Functions may carry
    /// repeated kinds (for example !type); order and multiplicity are retained.
    /// Nodes must be owned and have compatible local-value scope. This can
    /// repair signature-dependent metadata after parameter edits. Identical
    /// lists preserve formatting hints; failures leave the old list intact.
    pub fn set_function_metadata(
        &mut self,
        function: FunctionId,
        metadata: Vec<MetadataAttachment>,
    ) -> Result<(), IrError> {
        self.function(function)?;
        for attachment in &metadata {
            if attachment.kind.is_empty() {
                return Err(IrError::InvalidMetadata);
            }
            self.metadata_node(attachment.node)?;
            self.check_metadata_attachment_scope(attachment.node, Some(function))?;
        }
        if self.function(function)?.metadata == metadata {
            return Ok(());
        }
        self.discard_use_list_orders();
        self.functions[function.slot].as_mut().unwrap().metadata = metadata;
        Ok(())
    }
}
