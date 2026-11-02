//! Which rule selects which source operation (Python's `VALUE_RULES` and `STATE_RULES`).
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::GenericOp;

impl Selector<'_> {
    /// Select the source value `value`: a block argument, or the result of an operation.
    pub(super) fn select_value(&mut self, value: ValueId) -> Result<Selected> {
        let operation = match self.cx.value(value).owner {
            ValueProducer::Block(source_block) => {
                self.add_block_arguments(source_block)?;
                return match self.value_map.get(&value) {
                    Some(&new) => Ok(Selected::Value(new)),
                    None => Err("a block argument was not given a value".into()),
                };
            }
            ValueProducer::Operation(operation) => operation,
        };
        let opcode = self.cx.opcode(operation);
        let Some(op) = GenericOp::from_id(opcode) else {
            return Err(format!("No x86 value rewrite for {}", self.cx.op_name(opcode).name));
        };
        match op {
            GenericOp::Iconst => self.select_iconst(operation),
            GenericOp::Undef | GenericOp::Poison | GenericOp::Arbitrary => {
                self.select_undef(operation)
            }
            _ => Err(format!("No x86 value rewrite for g.{}", op.spelling())),
        }
    }

    /// Select the source instruction `instruction` for its state: a terminator hands on none.
    pub(super) fn select_state(&mut self, instruction: OperationId) -> Result<Selected> {
        let opcode = self.cx.opcode(instruction);
        let Some(op) = GenericOp::from_id(opcode) else {
            return Err(format!("No x86 state rewrite for {}", self.cx.op_name(opcode).name));
        };
        match op {
            GenericOp::Br => self.select_br(instruction),
            GenericOp::Return => self.select_return(instruction),
            _ => Err(format!("No x86 state rewrite for g.{}", op.spelling())),
        }
    }
}
