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
        self.move_instruction_before_and_verify_scope(instruction, anchor, false)
    }

    /// As [`Module::move_instruction_before_and_verify`] within one function that is valid: it
    /// verifies what the move can break ([`Module::verify_moved`]) instead of the whole module.
    /// Where passes are verified, the whole function is, before and after.
    pub fn move_instruction_before_and_verify_function(
        &mut self,
        instruction: InstructionId,
        anchor: InstructionId,
    ) -> Result<(), IrError> {
        self.move_instruction_before_and_verify_scope(instruction, anchor, true)
    }

    fn move_instruction_before_and_verify_scope(
        &mut self,
        instruction: InstructionId,
        anchor: InstructionId,
        local: bool,
    ) -> Result<(), IrError> {
        let source = self.instruction(instruction)?.parent;
        let target = self.instruction(anchor)?.parent;
        let function = self.block(source)?.parent;
        let scope = (local && self.block(target)?.parent == function).then_some(function);
        let each = cfg!(debug_assertions) || crate::driver::verify_between_passes();
        if each || scope.is_none() {
            self.verify_scope(scope)?;
        }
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
            .and_then(|()| match scope {
                Some(function) => {
                    let result = self.verify_moved(function, instruction, anchor);
                    if each {
                        let whole = self.verify_function(function);
                        assert_eq!(result.is_ok(), whole.is_ok(), "{result:?}, {whole:?}");
                    }
                    result
                }
                None => self.verify(),
            });
        if result.is_err() {
            let block = self.blocks[source.slot()].as_mut().unwrap();
            block.instructions = source_order;
            block.items = source_items;
            if let Some((instructions, items)) = target_layout {
                let block = self.blocks[target.slot()].as_mut().unwrap();
                block.instructions = instructions;
                block.items = items;
            }
            self.instructions[instruction.slot()]
                .as_mut()
                .unwrap()
                .parent = source;
            for (order, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                order.discarded = discarded;
            }
        }
        result
    }

    /// Verify `function`, valid before `instruction` moved in front of `anchor`: that the
    /// operands of the instruction are available there and its result where it is read. The
    /// whole function for instructions that have their place in a block, and in front of those.
    /// Strength reduction moves an increment in most loops, so that verifying the function
    /// each time is quadratic in a function of many loops.
    fn verify_moved(
        &self,
        function: FunctionId,
        instruction: InstructionId,
        anchor: InstructionId,
    ) -> Result<(), IrError> {
        let moved = self.instruction(instruction)?;
        let plain = |opcode: &Opcode| {
            matches!(
                opcode,
                Opcode::Add | Opcode::Sub | Opcode::GetElementPtr | Opcode::ICmp
            )
        };
        let before = &self.instruction(anchor)?.opcode;
        if !plain(&moved.opcode)
            || matches!(
                before,
                Opcode::Phi
                    | Opcode::LandingPad
                    | Opcode::CatchPad
                    | Opcode::CleanupPad
                    | Opcode::CatchSwitch
                    | Opcode::Ret
            )
        {
            return self.verify_function(function);
        }
        let dominance = self.dominance_info(function)?;
        for &slot in moved.operands() {
            let value = self.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
            if !dominance.value_dominates_use(value, slot)? {
                return Err(IrError::NonDominatingUse);
            }
        }
        let Some(result) = moved.result else {
            return Ok(());
        };
        for slot in self.uses(result)? {
            if matches!(self.operand(slot)?.owner, OperandOwner::Instruction(_))
                && !dominance.value_dominates_use(result, slot)?
            {
                return Err(IrError::NonDominatingUse);
            }
        }
        Ok(())
    }
}
