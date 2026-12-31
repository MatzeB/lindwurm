//! Queries and edits of the state that orders side effects (Python's `mir/mistate.py`). An
//! effectful operation reads one state operand and defines one state result; pure operations
//! have neither.
use super::{
    Context, GenericOp, GenericProps, OperationProperties, Type, add_mi_operand, generic::Plain,
    new_mi_operation,
};
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandId, OperationId, ValueId, ValueProducer};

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

/// Whether the operation reads a state. A call may read two, of memory and of the stack.
pub fn reads_state(context: &Context, op: OperationId) -> bool {
    let operands = context.operation(op).operands();
    operands.iter().any(|&operand| is_state(context, operand))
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

/// The block a use reads in: an operation's, or an edge's source.
fn reader_block(context: &Context, use_: crate::ir::OperandId) -> Option<BlockId> {
    match context.operand(use_).owner {
        crate::ir::OperandOwner::Operation(owner) => context.operation(owner).block,
        crate::ir::OperandOwner::Edge(edge) => Some(context.edge(edge).source),
    }
}

/// Whether the `arbitrary` `value` has at most one reader, in its own block, and no register:
/// allocation gives committed instances one, and then replaces their readers one by one by reloads
/// (Python `is_uncommitted`).
pub fn is_uncommitted(context: &Context, value: ValueId) -> bool {
    if matches!(&context.value(value).ty, Type::Class(class) if class.assigned.is_some()) {
        return false;
    }
    let uses = context.value(value).uses();
    match uses {
        [] => true,
        [only] => {
            let ValueProducer::Operation(owner) = context.value(value).owner else {
                return false;
            };
            reader_block(context, *only) == context.operation(owner).block
        }
        _ => false,
    }
}

/// Whether reading `value` needs nothing of it: an uncommitted `arbitrary`, never live, or the
/// `arbitrary_state`, which orders nothing (Python `is_arbitrary`).
///
/// An `arbitrary` is an instance of `freeze(undef)`, all of whose readers see the same bits. One
/// with at most one reader, in its own block, is uncommitted: never live, without a register,
/// its read takes any bits. Any other is committed, an ordinary definition with a register but
/// no instruction, and stays so once it has the register.
pub fn is_arbitrary(context: &Context, value: ValueId) -> bool {
    match context.value(value).owner {
        ValueProducer::Operation(op) => {
            let opcode = context.opcode(op);
            opcode == GenericOp::ArbitraryState.id()
                || (opcode == GenericOp::Arbitrary.id() && is_uncommitted(context, value))
        }
        ValueProducer::Block(_) => false,
    }
}

/// Whether `value` is an `arbitrary`, committed or not (Python `is_arbitrary_instance`).
pub fn is_arbitrary_instance(context: &Context, value: ValueId) -> bool {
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
    let mut visited = HashSet::default();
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

/// The function's `arbitrary_state`, made at the start of its entry block if it has none yet: an
/// operation that reads it is ordered after nothing.
pub fn arbitrary_state(context: &mut Context, entry: BlockId) -> ValueId {
    for &op in context.block(entry).operations() {
        if context.opcode(op) == GenericOp::ArbitraryState.id() {
            return context.operation(op).results()[0];
        }
    }
    let op = context.add_operation(
        entry,
        GenericOp::ArbitraryState.id(),
        OperationProperties::new(GenericProps::Plain(Plain)),
    );
    context.move_operation(op, entry, 0);
    context.add_result(op, Type::State)
}
