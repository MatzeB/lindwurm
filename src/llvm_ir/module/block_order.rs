//! Function block layout and entry-sensitive validation.
use super::*;

impl Module {
    /// Replace function block layout with an exact permutation of its blocks.
    /// Handles, instructions, links, PHIs, names, and metadata remain intact.
    /// A changed entry must have no incoming CFG edges, no live blockaddress,
    /// and no EH pad. Entry changes require linked terminators for the CFG
    /// check; unchanged-entry layout edits permit staged construction.
    ///
    /// All validation precedes mutation. Identical layout preserves formatting
    /// hints. Real layout changes invalidate use-list directives. The caller
    /// proves semantics and repairs dominance after an entry change.
    pub fn set_block_order(
        &mut self,
        function: FunctionId,
        blocks: &[BlockId],
    ) -> Result<(), IrError> {
        let original = self.function(function)?.blocks();
        let mut proposed = HashSet::default();
        for &block in blocks {
            if self.block(block)?.parent != function {
                return Err(IrError::CrossFunction);
            }
            if !proposed.insert(block) {
                return Err(IrError::InvalidBlockOrder);
            }
        }
        if blocks.len() != original.len() || original.iter().any(|block| !proposed.contains(block))
        {
            return Err(IrError::InvalidBlockOrder);
        }
        if original == blocks {
            return Ok(());
        }
        if original.first() != blocks.first() {
            let entry = *blocks.first().ok_or(IrError::InvalidBlockOrder)?;
            if !self
                .control_flow_graph(function)?
                .predecessors(entry)?
                .is_empty()
            {
                return Err(IrError::InvalidEntryBlock);
            }
            self.check_entry_block_constraints(entry)?;
        }
        self.discard_use_list_orders();
        self.functions[function.slot()].as_mut().unwrap().blocks = blocks.to_vec();
        Ok(())
    }

    /// Move a block immediately before another block in the same function.
    /// Entry changes obey set_block_order's checks and caller obligations.
    pub fn move_block_before(&mut self, block: BlockId, anchor: BlockId) -> Result<(), IrError> {
        let function = self.block(block)?.parent;
        if self.block(anchor)?.parent != function {
            return Err(IrError::CrossFunction);
        }
        if block == anchor {
            return Ok(());
        }
        let mut order = self.function(function)?.blocks().to_vec();
        let position = order
            .iter()
            .position(|&id| id == block)
            .ok_or(IrError::BrokenLink)?;
        order.remove(position);
        let position = order
            .iter()
            .position(|&id| id == anchor)
            .ok_or(IrError::BrokenLink)?;
        order.insert(position, block);
        if self.function(function)?.blocks().first() != order.first() {
            return self.set_block_order(function, &order);
        }
        // Behind the same entry, with the same blocks: nothing to check.
        self.discard_use_list_orders();
        self.functions[function.slot()].as_mut().unwrap().blocks = order;
        Ok(())
    }

    /// Move a block to the end of its function's layout.
    pub fn move_block_to_end(&mut self, block: BlockId) -> Result<(), IrError> {
        let function = self.block(block)?.parent;
        let mut order = self.function(function)?.blocks().to_vec();
        let position = order
            .iter()
            .position(|&id| id == block)
            .ok_or(IrError::BrokenLink)?;
        order.remove(position);
        order.push(block);
        self.set_block_order(function, &order)
    }

    pub(super) fn check_entry_block_constraints(&self, entry: BlockId) -> Result<(), IrError> {
        let block = self.block(entry)?;
        for &id in block.instructions() {
            let instruction = self.instruction(id)?;
            if instruction.opcode == Opcode::Phi {
                continue;
            }
            if matches!(
                instruction.opcode,
                Opcode::LandingPad | Opcode::CatchSwitch | Opcode::CatchPad | Opcode::CleanupPad
            ) {
                return Err(IrError::InvalidException);
            }
            break;
        }
        for slot in self.uses(block.value)? {
            if let OperandOwner::Constant(user) = self.operand(slot)?.owner
                && matches!(
                    self.value(user)?.constant(),
                    Some(Constant::BlockAddress(_))
                )
                && self.constant_is_used(user)?
            {
                return Err(IrError::InvalidBlockAddress);
            }
        }
        Ok(())
    }
}
