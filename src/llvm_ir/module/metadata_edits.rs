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
        for (index, value) in data.values().enumerate() {
            match value {
                MetadataValue::Node(node) => {
                    self.check_metadata_node_class(*node, true)?;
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
        self.set_instruction_metadata_checking(instruction, metadata, true)
    }

    /// [`Self::set_instruction_metadata`] of attachments whose scopes are known to fit the
    /// function of `instruction`: dev builds check them still.
    pub(crate) fn set_instruction_metadata_scoped(
        &mut self,
        instruction: InstructionId,
        metadata: Vec<MetadataAttachment>,
    ) -> Result<(), IrError> {
        self.set_instruction_metadata_checking(instruction, metadata, cfg!(debug_assertions))
    }

    fn set_instruction_metadata_checking(
        &mut self,
        instruction: InstructionId,
        metadata: Vec<MetadataAttachment>,
        scopes: bool,
    ) -> Result<(), IrError> {
        let function = self.block(self.instruction(instruction)?.parent)?.parent;
        self.check_instruction_metadata_in(function, &metadata, scopes)?;
        self.check_instruction_metadata_contracts(self.instruction(instruction)?, &metadata, true)?;
        if self.instruction(instruction)?.metadata() == metadata {
            return Ok(());
        }
        self.discard_use_list_orders();
        self.instructions[instruction.slot()]
            .as_mut()
            .unwrap()
            .metadata = self.payloads.store_metadata(metadata);
        Ok(())
    }

    /// Replace one kind in place, append a new kind, or remove it with None.
    /// Removing an absent kind is a no-op. The complete resulting list uses
    /// set_instruction_metadata's validation and failure guarantees.
    pub fn set_instruction_metadata_attachment(
        &mut self,
        instruction: InstructionId,
        kind: MetadataKind,
        node: Option<MetadataId>,
    ) -> Result<(), IrError> {
        if !self.metadata_kinds.valid(kind) {
            return Err(IrError::InvalidMetadata);
        }
        let mut metadata = self.instruction(instruction)?.metadata().to_vec();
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
        self.check_instruction_metadata_in(function, metadata, true)
    }

    /// The attachments' kinds and node classes, and with `scopes` their local values' function.
    fn check_instruction_metadata_in(
        &self,
        function: FunctionId,
        metadata: &[MetadataAttachment],
        scopes: bool,
    ) -> Result<(), IrError> {
        self.function(function)?;
        for (index, attachment) in metadata.iter().enumerate() {
            // An instruction has few attachments.
            let repeated = |earlier: &MetadataAttachment| earlier.kind == attachment.kind;
            if !self.metadata_kinds.valid(attachment.kind) || metadata[..index].iter().any(repeated)
            {
                return Err(IrError::InvalidMetadata);
            }
            self.check_metadata_node_class(attachment.node, true)?;
            if scopes {
                self.check_metadata_attachment_scope(attachment.node, Some(function))?;
            }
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
            if !self.metadata_kinds.valid(attachment.kind) {
                return Err(IrError::InvalidMetadata);
            }
            self.check_metadata_node_class(attachment.node, true)?;
            self.check_metadata_attachment_scope(attachment.node, Some(function))?;
        }
        if self.function(function)?.metadata == metadata {
            return Ok(());
        }
        self.discard_use_list_orders();
        self.functions[function.slot()].as_mut().unwrap().metadata = metadata;
        Ok(())
    }

    /// Replace a global variable's full ordered attachment list (as
    /// set_function_metadata; a global has no local values).
    pub fn set_global_metadata(
        &mut self,
        global: GlobalId,
        metadata: Vec<MetadataAttachment>,
    ) -> Result<(), IrError> {
        self.global(global)?;
        for attachment in &metadata {
            if !self.metadata_kinds.valid(attachment.kind) {
                return Err(IrError::InvalidMetadata);
            }
            self.check_metadata_node_class(attachment.node, true)?;
            self.check_metadata_attachment_scope(attachment.node, None)?;
        }
        if self.global(global)?.metadata == metadata {
            return Ok(());
        }
        self.discard_use_list_orders();
        self.globals[global.slot()].as_mut().unwrap().metadata = metadata;
        Ok(())
    }
}

#[cfg(test)]
mod attachment_tests {
    #[test]
    fn replacing_a_list_keeps_the_marked_range_and_other_instructions_intact() {
        let mut module = crate::llvm_parse::parse_module(
            r#"
define void @f(ptr %p) {
  store i32 0, ptr %p, !first !0, !second !1
  store i32 1, ptr %p, !first !0, !second !1
  ret void
}
!0 = !{i32 0}
!1 = !{i32 1}
"#,
        )
        .unwrap();
        let (_, f) = module.functions().next().unwrap();
        let ids = module.block(f.blocks()[0]).unwrap().instructions();
        let (a, b) = (ids[0], ids[1]);
        let original = module.instruction(a).unwrap().metadata().to_vec();
        let saved = module.instruction(a).unwrap().metadata;
        let marks = module.payloads.marks();
        let mut reversed = original.clone();
        reversed.reverse();
        module
            .set_instruction_metadata(a, reversed.clone())
            .unwrap();
        assert_eq!(module.instruction(a).unwrap().metadata(), reversed);
        assert_eq!(module.instruction(b).unwrap().metadata(), original);
        assert_eq!(module.payloads.metadata(saved), original);
        module.instructions[a.slot()].as_mut().unwrap().metadata = saved;
        module.payloads.truncate(marks);
        assert_eq!(module.instruction(a).unwrap().metadata(), original);
    }
}
