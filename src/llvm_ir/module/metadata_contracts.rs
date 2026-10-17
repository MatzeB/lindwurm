//! Shared publication/edit checks for known instruction metadata contracts.
use super::*;

impl Module {
    /// Fresh-reader construction only. Completed readers restore checked native
    /// editing before returning, including when final verification is omitted.
    pub(crate) fn defer_instruction_metadata_contracts(&mut self, defer: bool) {
        self.defer_instruction_metadata_contracts = defer;
    }
    pub(super) fn check_instruction_metadata_contracts(
        &self,
        instruction: &Instruction,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        if self.defer_instruction_metadata_contracts {
            return Ok(());
        }
        self.check_instruction_range_attachments(instruction, metadata, allow_pending)?;
        self.check_instruction_pointer_attachments(instruction, metadata, allow_pending)
    }

    pub(super) fn check_metadata_contract_users(
        &self,
        node: MetadataId,
        data: Option<&MetadataNodeData>,
        replacement: Option<(OperandId, ValueId)>,
    ) -> Result<(), IrError> {
        if self.defer_instruction_metadata_contracts {
            return Ok(());
        }
        for instruction in self.instructions.iter().flatten() {
            for attachment in instruction.metadata().iter().filter(|a| a.node == node) {
                if attachment.kind.as_bytes() == b"range" {
                    self.check_range_metadata_data(instruction, node, data, replacement)?;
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
