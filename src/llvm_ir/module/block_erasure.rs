//! Checked removal of blocks while preserving arena handle identities.
use super::*;

impl Module {
    /// Erase non-entry blocks and their instructions/debug records as one set.
    /// Every use of a selected block label or instruction result must belong
    /// to an instruction/debug record in the set. Outside CFG/PHI, blockaddress,
    /// metadata, and debug-wrapper references must be repaired by the caller.
    ///
    /// All checks precede mutation. Repeated IDs are ignored; the result counts
    /// distinct erased blocks. Surviving handles and block order remain stable.
    /// Erased block, result, instruction, and operand handles become invalid.
    pub fn erase_blocks(&mut self, blocks: &[BlockId]) -> Result<usize, IrError> {
        let mut selected = HashSet::default();
        let mut ordered = Vec::new();
        let mut instructions = Vec::new();
        let mut records = Vec::new();
        let mut values = Vec::new();
        let mut parents = HashSet::default();
        for &id in blocks {
            let block = self.block(id)?;
            if self.function(block.parent)?.blocks.first() == Some(&id) {
                return Err(IrError::InvalidEntryBlock);
            }
            if !selected.insert(id) {
                continue;
            }
            ordered.push(id);
            parents.insert(block.parent);
            values.push(block.value);
            for &instruction in block.instructions() {
                if let Some(result) = self.instruction(instruction)?.result {
                    values.push(result);
                }
                instructions.push(instruction);
            }
            for item in block.items() {
                if let BlockItem::DebugRecord(record) = *item {
                    self.debug_record(record)?;
                    records.push(record);
                }
            }
        }
        let selected_instructions: HashSet<_> = instructions.iter().copied().collect();
        let selected_records: HashSet<_> = records.iter().copied().collect();
        for value in values {
            for &slot in self.value(value)?.uses() {
                let operand = self.operand(slot)?;
                if operand.value != Some(value) {
                    return Err(IrError::BrokenLink);
                }
                let internal = match operand.owner {
                    OperandOwner::Instruction(id) => selected_instructions.contains(&id),
                    OperandOwner::DebugRecord(id) => selected_records.contains(&id),
                    _ => false,
                };
                if !internal {
                    return Err(IrError::LiveUses);
                }
            }
        }
        // Validate inputs too, so teardown cannot discover an invalid slot or
        // stale referenced value after another selected owner was removed.
        for slots in instructions
            .iter()
            .map(|&id| self.instruction(id).map(InstructionRef::operands))
            .chain(
                records
                    .iter()
                    .map(|&id| self.debug_record(id).map(DebugRecord::operands)),
            )
        {
            for &slot in slots? {
                if let Some(value) = self.operand(slot)?.value {
                    self.value(value)?;
                }
            }
        }
        if ordered.is_empty() {
            return Ok(0);
        }
        for record in records {
            self.erase_debug_record(record)?;
        }
        self.erase_instructions(&instructions)?;
        self.discard_use_list_orders();
        for &id in &ordered {
            let block = self.blocks[id.slot()].take().unwrap();
            self.names.remove(&block.value);
            self.values[block.value.slot()].kind = ValueKind::Erased;
        }
        for parent in parents {
            self.functions[parent.slot()]
                .as_mut()
                .unwrap()
                .blocks
                .retain(|block| !selected.contains(block));
        }
        Ok(ordered.len())
    }

    /// Erase one non-entry block with no outside references.
    pub fn erase_block(&mut self, block: BlockId) -> Result<(), IrError> {
        self.erase_blocks(&[block]).map(|_| ())
    }
}
