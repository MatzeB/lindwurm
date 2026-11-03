//! Small queries on operations and values that the x86 passes share.

use crate::ir::{BlockId, OperandId, OperationId, ValueId, ValueProducer};
use crate::mir::Context;

/// The value operand `index` of `operation` reads.
pub fn operand_value(cx: &Context, operation: OperationId, index: usize) -> ValueId {
    value_of_operand(cx, cx.operation(operation).operands()[index])
}

/// The value `operand` reads.
pub fn value_of_operand(cx: &Context, operand: OperandId) -> ValueId {
    cx.operand(operand).value.expect("a resolved operand")
}

/// The values the operands of `operation` read.
pub fn operand_values(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation).operands().iter().map(|&o| value_of_operand(cx, o)).collect()
}

/// The operation that computes `value`, if it is not a block argument.
pub fn owner_of(cx: &Context, value: ValueId) -> Option<OperationId> {
    match cx.value(value).owner {
        ValueProducer::Operation(operation) => Some(operation),
        ValueProducer::Block(_) => None,
    }
}

/// The block of a placed operation.
pub fn block_of(cx: &Context, operation: OperationId) -> BlockId {
    cx.operation(operation).block.expect("an operation in a block")
}
