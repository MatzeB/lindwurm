//! Queries and edits of the state that orders side effects (Python's `mir/mistate.py` and
//! `mir/state_join.py`). An effectful operation reads one state operand and defines one state
//! result; pure operations have neither.
use super::{
    Context, GenericOp, GenericProps, OperationProperties, Type, add_mi_operand, generic::Plain,
    new_mi_operation,
};
use crate::ir::{BlockId, OperandId, OperationId, ValueId, ValueProducer};
use std::collections::HashSet;

fn is_state(context: &Context, operand: OperandId) -> bool {
    context
        .operand(operand)
        .value
        .is_some_and(|v| context.value(v).ty == Type::State)
}

/// The unique input state operand of an operation.
pub fn state_operand(context: &Context, op: OperationId) -> OperandId {
    optional_state_operand(context, op).expect("an operation with one state operand")
}

/// The state operand of an operation, if it has one.
pub fn optional_state_operand(context: &Context, op: OperationId) -> Option<OperandId> {
    let mut states = context
        .operation(op)
        .operands()
        .iter()
        .copied()
        .filter(|&o| is_state(context, o));
    let first = states.next();
    debug_assert!(states.next().is_none(), "more than one state operand");
    first
}

/// The state the operation reads.
pub fn input_state(context: &Context, op: OperationId) -> ValueId {
    context
        .operand(state_operand(context, op))
        .value
        .expect("a state operand has a value")
}

/// The state the operation reads, or `None` for a pure operation.
pub fn optional_input_state(context: &Context, op: OperationId) -> Option<ValueId> {
    optional_state_operand(context, op).and_then(|o| context.operand(o).value)
}

/// The state result of an effectful operation.
pub fn state_result(context: &Context, op: OperationId) -> ValueId {
    optional_state_result(context, op).expect("an operation with a state result")
}

pub fn optional_state_result(context: &Context, op: OperationId) -> Option<ValueId> {
    context
        .operation(op)
        .results()
        .iter()
        .copied()
        .find(|&r| context.value(r).ty == Type::State)
}

/// Whether the value is the result of an `arbitrary` operation.
pub fn is_arbitrary(context: &Context, value: ValueId) -> bool {
    match context.value(value).owner {
        ValueProducer::Operation(op) => context.opcode(op) == GenericOp::Arbitrary.id(),
        ValueProducer::Block(_) => false,
    }
}

/// Combine states, flattening joins in `block` and dropping repeated inputs, in encounter
/// order. With no inputs `fallback` is the result; one distinct input needs no node. A new node
/// goes before the terminator, or at the end of an unfinished block.
pub fn join_states(
    context: &mut Context,
    block: BlockId,
    states: &[ValueId],
    fallback: Option<ValueId>,
) -> ValueId {
    let mut inputs: Vec<ValueId> = Vec::new();
    let mut visited = HashSet::new();
    let mut pending: Vec<_> = states.iter().rev().copied().collect();
    while let Some(value) = pending.pop() {
        if !visited.insert(value) {
            continue;
        }
        assert!(
            context.value(value).ty == Type::State,
            "a state join requires state inputs"
        );
        if let ValueProducer::Operation(owner) = context.value(value).owner
            && context.opcode(owner) == GenericOp::StateJoin.id()
            && context.operation(owner).block == Some(block)
        {
            for &operand in context.operation(owner).operands().iter().rev() {
                pending.push(context.operand(operand).value.expect("a join input"));
            }
            continue;
        }
        inputs.push(value);
    }
    if inputs.is_empty() {
        return fallback.expect("an empty state join needs a fallback");
    }
    if let [only] = inputs[..] {
        return only;
    }
    let operation = new_mi_operation(
        context,
        block,
        GenericOp::StateJoin,
        OperationProperties::new(GenericProps::Plain(Plain)),
    );
    for input in inputs {
        add_mi_operand(context, operation, Some(input), Some(Type::State));
    }
    context.add_result(operation, Type::State)
}

/// The function's `arbitrary` value of the state type, made at the start of its entry block if
/// it has none yet: an operation that reads it is ordered after nothing.
pub fn arbitrary_state(context: &mut Context, entry: BlockId) -> ValueId {
    for &op in context.block(entry).operations() {
        if context.opcode(op) == GenericOp::Arbitrary.id()
            && let Some(&first) = context.operation(op).results().first()
            && context.value(first).ty == Type::State
        {
            return first;
        }
    }
    let props =
        GenericProps::from_attributes(super::generic::PropsKind::Arbitrary, Default::default())
            .expect("arbitrary properties");
    let op = context.add_operation(
        entry,
        GenericOp::Arbitrary.id(),
        OperationProperties::new(props),
    );
    context.move_operation(op, entry, 0);
    context.add_result(op, Type::State)
}
