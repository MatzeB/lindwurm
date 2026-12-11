//! Shared publication/edit checks for known instruction metadata contracts.
use super::*;

impl Module {
    pub(super) fn metadata_payload_has_no_operands(data: &MetadataNodeData) -> bool {
        match data {
            MetadataNodeData::Tuple { operands } => operands.is_empty(),
            MetadataNodeData::Specialized { kind, .. } => matches!(
                kind,
                super::super::DebugNodeKind::Expression | super::super::DebugNodeKind::AssignId
            ),
        }
    }
    /// Fresh-reader construction only. Completed readers restore checked native
    /// editing before returning, including when final verification is omitted.
    pub(crate) fn defer_instruction_metadata_contracts(&mut self, defer: bool) {
        self.defer_instruction_metadata_contracts = defer;
    }
    /// Fresh-reader construction only: the reader runs `check_metadata_scopes` when done.
    pub(crate) fn defer_metadata_scopes(&mut self, defer: bool) {
        self.defer_metadata_scopes = defer;
    }
    pub(super) fn check_instruction_metadata_contracts(
        &self,
        instruction: InstructionRef<'_>,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        if self.defer_instruction_metadata_contracts {
            return Ok(());
        }
        self.check_instruction_range_attachments(instruction, metadata, allow_pending)?;
        self.check_instruction_pointer_attachments(instruction, metadata, allow_pending)?;
        self.check_instruction_profile_attachments(instruction, metadata, allow_pending)?;
        self.check_alias_scope_attachments(metadata, allow_pending)
    }

    pub(super) fn check_metadata_contract_users(
        &self,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        if self.defer_instruction_metadata_contracts || self.unreferenced_metadata == Some(node) {
            return Ok(());
        }
        self.check_alias_scope_consumers(node)?;
        self.check_noalias_scope_declaration_consumers(node)?;
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            for attachment in instruction.metadata().iter().filter(|a| a.node == node) {
                if attachment.kind.as_bytes() == b"range" {
                    self.check_range_metadata_data(instruction, node, data, replacement)?;
                } else if attachment.kind.as_bytes() == b"prof" {
                    self.check_profile_metadata_data(instruction, node, data, true, replacement)?;
                } else {
                    self.check_pointer_metadata_data(
                        instruction,
                        attachment.kind.as_bytes(),
                        node,
                        data,
                        replacement,
                    )?;
                }
            }
        }
        Ok(())
    }
}
