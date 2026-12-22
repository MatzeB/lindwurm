//! An order of the operations of unscheduled MIR that the graph gives (Python
//! `mir/definition_order.py`).
//!
//! A block of a function that is not scheduled holds its operations in no order that means
//! anything: where a pass happened to insert one. [`definition_order`] derives an order from
//! the graph instead, definitions in front of their uses:
//!
//! - Each block is walked from its terminator, depth first: the states an operation or an edge
//!   reads come first, then the other operands in their order, and an operation follows once
//!   everything it reads has. The effects of a block so follow their state chain, and a
//!   computation stands right in front of the first operation that reads it.
//! - An operation that only other blocks read is reached from the first of them, in the order
//!   of the function's blocks, and stands behind what its own block reads.
//! - What nothing reaches, dead code and records without results, follows in the order of the
//!   list, and the terminator comes last.
//!
//! It is the order a dump shows ([`printed_operations`]). A pass whose result follows the order
//! in which it visits operations puts the lists into it first
//! ([`sort_into_definition_order`]), so that it does the same before and after a dump was read
//! back. The incoming edges of a block are in no order either, but that in which they were made;
//! [`sort_incoming_edges`] puts them into the order of their sources.
use smallvec::SmallVec;

use crate::hash::HashMap;

use crate::ir::{BlockId, IdSet, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, FunctionProperty, MIFunction, Type};

/// The values an operation reads: nearly always a few.
type Reads = SmallVec<[ValueId; 6]>;

/// What `operation` reads, states first; a terminator also reads what its block hands to the
/// edges.
fn read_values(cx: &Context, operation: OperationId) -> Reads {
    let data = cx.operation(operation);
    // Partition once in operand and then edge order. Appending to both lists
    // keeps this linear even when a state join has many inputs.
    let mut states = Reads::new();
    let mut values = Reads::new();
    let mut read = |operand| {
        if let Some(value) = cx.operand(operand).value {
            if matches!(cx.value(value).ty, Type::State) {
                states.push(value);
            } else {
                values.push(value);
            }
        }
    };
    for &operand in data.operands() {
        read(operand);
    }
    if cx.has_trait(operation, &Trait::Terminator)
        && let Some(block) = data.block
    {
        for &edge in cx.block(block).outgoing() {
            for &operand in cx.edge(edge).operands() {
                read(operand);
            }
        }
    }
    if states.is_empty() {
        return values;
    }
    states.extend(values);
    states
}

/// Add `root` and what it reads to the lists of their blocks, each behind everything it reads.
/// Terminators are held back for the end. `stack` is room for the walk, empty between walks.
fn walk(
    cx: &Context,
    root: OperationId,
    order: &mut HashMap<BlockId, Vec<OperationId>>,
    seen: &mut IdSet<OperationId>,
    terminators: &IdSet<OperationId>,
    stack: &mut Vec<(OperationId, Reads, usize)>,
) {
    if !seen.insert(root) {
        return;
    }
    stack.push((root, read_values(cx, root), 0));
    while let Some((operation, values, next)) = stack.last_mut() {
        let mut found = None;
        while *next < values.len() {
            let value = values[*next];
            *next += 1;
            if let ValueProducer::Operation(owner) = cx.value(value).owner
                && !seen.contains(&owner)
                && cx
                    .operation(owner)
                    .block
                    .is_some_and(|block| order.contains_key(&block))
            {
                found = Some(owner);
                break;
            }
        }
        if let Some(owner) = found {
            seen.insert(owner);
            let values = read_values(cx, owner);
            stack.push((owner, values, 0));
            continue;
        }
        let operation = *operation;
        stack.pop();
        if !terminators.contains(&operation) {
            let block = cx.operation(operation).block.expect("a placed operation");
            order.get_mut(&block).expect("a block").push(operation);
        }
    }
}

/// The operations of each of a function's blocks, every one behind what it reads of its block
/// (see the module documentation).
pub fn definition_order(cx: &Context, blocks: &[BlockId]) -> HashMap<BlockId, Vec<OperationId>> {
    let mut order: HashMap<BlockId, Vec<OperationId>> =
        blocks.iter().map(|&block| (block, Vec::new())).collect();
    let mut seen = IdSet::with_bound(cx.operation_bound());
    let mut stack = Vec::new();
    let last_terminator = |block: BlockId| {
        cx.block(block)
            .operations()
            .last()
            .copied()
            .filter(|&last| cx.has_trait(last, &Trait::Terminator))
    };
    let mut terminators = IdSet::with_bound(cx.operation_bound());
    for &block in blocks {
        if let Some(last) = last_terminator(block) {
            terminators.insert(last);
        }
    }
    for &block in blocks {
        if let Some(last) = last_terminator(block) {
            walk(cx, last, &mut order, &mut seen, &terminators, &mut stack);
        }
    }
    for &block in blocks {
        for &operation in cx.block(block).operations() {
            walk(
                cx,
                operation,
                &mut order,
                &mut seen,
                &terminators,
                &mut stack,
            );
        }
    }
    for &block in blocks {
        if let Some(last) = last_terminator(block) {
            order.get_mut(&block).expect("a block").push(last);
        }
    }
    order
}

/// Put the operation list of each of a function's blocks into [`definition_order`], and their
/// incoming edges into the order of their sources: what reading a dump gives.
pub fn sort_into_definition_order(cx: &mut Context, function: &MIFunction) {
    let blocks = function.blocks(cx).to_vec();
    let mut order = definition_order(cx, &blocks);
    for block in blocks {
        cx.reorder_operations(block, order.remove(&block).expect("a block"));
    }
    sort_incoming_edges(cx, function);
}

/// Order the incoming edges of each of a function's blocks by their sources, in the order of the
/// blocks, and by their place there. A pass that visits predecessors and whose result follows that
/// order sorts them first: a pass that splits a block or moves an edge changes it, and reading a dump
/// gives this one.
pub fn sort_incoming_edges(cx: &mut Context, function: &MIFunction) {
    let blocks = function.blocks(cx).to_vec();
    cx.sort_incoming_edges(&blocks);
}

/// The operations of each block in the order a dump shows them: that of the lists once the
/// function is scheduled, and before that an order with definitions in front of their uses,
/// since the lists of unscheduled MIR mean nothing (Python `printed_operations`).
pub fn printed_operations(
    cx: &Context,
    function: &MIFunction,
) -> HashMap<BlockId, Vec<OperationId>> {
    let blocks = function.blocks(cx);
    if function.properties.contains(&FunctionProperty::Scheduled) {
        return blocks
            .iter()
            .map(|&block| (block, cx.block(block).operations().to_vec()))
            .collect();
    }
    definition_order(cx, blocks)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ir::OperandOwner;
    use crate::mir::{GenericOp, new_context};

    #[test]
    fn sparse_ids_and_long_reads_keep_states_and_data_in_order() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "order");
        let block = cx.add_block(function.body, "start", Default::default());
        let exit = cx.add_block(function.body, "exit", Default::default());
        let data = cx.add_operation(block, GenericOp::Iconst.id(), ());
        let first = cx.add_result(data, Type::int(32));
        for _ in 0..65536 {
            let hole = cx.add_operation(block, GenericOp::Iconst.id(), ());
            cx.invalidate_operation(hole);
        }
        let mut states = Vec::new();
        for _ in 0..1024 {
            let op = cx.add_operation(block, GenericOp::StateJoin.id(), ());
            states.push((op, cx.add_result(op, Type::State)));
        }
        let other = cx.add_operation(block, GenericOp::Iconst.id(), ());
        let second = cx.add_result(other, Type::int(32));
        let ret = cx.add_operation(block, GenericOp::Return.id(), ());
        let owner = OperandOwner::Operation(ret);
        cx.add_operand(owner, Some(second));
        for &(_, state) in states[1..].iter().rev() {
            cx.add_operand(owner, Some(state));
        }
        cx.add_successor(block, exit, &[first, states[0].1]);
        let mut expected: Vec<_> = states.iter().rev().map(|&(op, _)| op).collect();
        expected.extend([other, data, ret]);
        assert_eq!(definition_order(&cx, &[block, exit])[&block], expected);
    }
}
