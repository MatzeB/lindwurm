//! Verified movement with exact layout/use-order-hint rollback.
use super::*;

impl Module {
    /// Move a complete instruction and verify the whole module before commit.
    /// On failure, both blocks' instruction/debug-item order, the instruction's
    /// parent and active use-order hints are restored exactly. Result, operand
    /// and debug-record handles never change. This checks structural/SSA
    /// legality; the caller still proves reordering execution is valid.
    pub fn move_instruction_before_and_verify(
        &mut self,
        instruction: InstructionId,
        anchor: InstructionId,
    ) -> Result<(), IrError> {
        let source = self.instruction(instruction)?.parent;
        let target = self.instruction(anchor)?.parent;
        self.verify()?;
        let source_order = self.block(source)?.instructions.clone();
        let source_items = self.block(source)?.items.clone();
        let target_layout = (source != target).then(|| {
            let block = self.block(target).unwrap();
            (block.instructions.clone(), block.items.clone())
        });
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|order| order.discarded)
            .collect();
        let result = self
            .move_instruction_before(instruction, anchor)
            .and_then(|()| self.verify());
        if result.is_err() {
            let block = self.blocks[source.slot].as_mut().unwrap();
            block.instructions = source_order;
            block.items = source_items;
            if let Some((instructions, items)) = target_layout {
                let block = self.blocks[target.slot].as_mut().unwrap();
                block.instructions = instructions;
                block.items = items;
            }
            self.instructions[instruction.slot].as_mut().unwrap().parent = source;
            for (order, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                order.discarded = discarded;
            }
        }
        result
    }
}
