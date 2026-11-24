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
//! - An operation that has to lead its block (the landing pad marker) stays first.
//!
//! It is the order a dump shows ([`printed_operations`]). A pass whose result follows the order
//! in which it visits operations puts the lists into it first
//! ([`sort_into_definition_order`]), so that it does the same before and after a dump was read
//! back.
use std::collections::{HashMap, HashSet};

use crate::ir::{BlockId, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{Context, FunctionProperty, GenericOp, MIFunction, Type};

/// What `operation` reads, states first; a terminator also reads what its block hands to the
/// edges.
fn read_values(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    let data = cx.operation(operation);
    let mut values: Vec<ValueId> = data
        .operands()
        .iter()
        .filter_map(|&operand| cx.operand(operand).value)
        .collect();
    if cx.has_trait(operation, &Trait::Terminator)
        && let Some(block) = data.block
    {
        for &edge in cx.block(block).outgoing() {
            values.extend(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .filter_map(|&operand| cx.operand(operand).value),
            );
        }
    }
    let (mut states, others): (Vec<ValueId>, Vec<ValueId>) = values
        .into_iter()
        .partition(|&value| cx.value(value).ty == Type::State);
    states.extend(others);
    states
}

/// Add `root` and what it reads to the lists of their blocks, each behind everything it reads.
/// Terminators are held back for the end.
fn walk(
    cx: &Context,
    root: OperationId,
    order: &mut HashMap<BlockId, Vec<OperationId>>,
    seen: &mut HashSet<OperationId>,
    terminators: &HashSet<OperationId>,
) {
    if !seen.insert(root) {
        return;
    }
    let mut stack: Vec<(OperationId, Vec<ValueId>, usize)> = vec![(root, read_values(cx, root), 0)];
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

/// Whether `operation` has to be the first of its block, wherever a pass puts the others: the
/// landing pad of an unwind destination, which selection takes from there (Python's
/// `LEADS_BLOCK`).
fn leads_block(cx: &Context, operation: OperationId) -> bool {
    GenericOp::from_id(cx.opcode(operation)) == Some(GenericOp::LandingPad)
}

/// The operations of each of a function's blocks, every one behind what it reads of its block
/// (see the module documentation).
pub fn definition_order(cx: &Context, blocks: &[BlockId]) -> HashMap<BlockId, Vec<OperationId>> {
    let mut order: HashMap<BlockId, Vec<OperationId>> =
        blocks.iter().map(|&block| (block, Vec::new())).collect();
    let mut seen: HashSet<OperationId> = HashSet::new();
    let last_terminator = |block: BlockId| {
        cx.block(block)
            .operations()
            .last()
            .copied()
            .filter(|&last| cx.has_trait(last, &Trait::Terminator))
    };
    let terminators: HashSet<OperationId> =
        blocks.iter().filter_map(|&b| last_terminator(b)).collect();
    for &block in blocks {
        if let Some(&first) = cx.block(block).operations().first()
            && leads_block(cx, first)
        {
            walk(cx, first, &mut order, &mut seen, &terminators);
        }
    }
    for &block in blocks {
        if let Some(last) = last_terminator(block) {
            walk(cx, last, &mut order, &mut seen, &terminators);
        }
    }
    for &block in blocks {
        for &operation in cx.block(block).operations() {
            walk(cx, operation, &mut order, &mut seen, &terminators);
        }
    }
    for &block in blocks {
        if let Some(last) = last_terminator(block) {
            order.get_mut(&block).expect("a block").push(last);
        }
    }
    order
}

/// Put the operation list of each of a function's blocks into [`definition_order`].
pub fn sort_into_definition_order(cx: &mut Context, function: &MIFunction) {
    let blocks = function.blocks(cx).to_vec();
    let mut order = definition_order(cx, &blocks);
    for block in blocks {
        cx.reorder_operations(block, order.remove(&block).expect("a block"));
    }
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
