//! From LLVM transfer on, every block except the exit is reachable from
//! the entry along outgoing edges (Python's mir/unreachable.py). Abnormal
//! and indirect edges count too. The emitter still defines detached labels.

use super::{Context, MIFunction};
use crate::ir::BlockId;

/// Mark blocks when pushing them, including the entry itself.
pub fn reachable_blocks(c: &Context, function: &MIFunction) -> Vec<bool> {
    let mut reachable = vec![false; c.block_bound()];
    let Some(entry) = function.entry(c) else {
        return reachable;
    };
    reachable[entry.index()] = true;
    let mut pending = vec![entry];
    while let Some(block) = pending.pop() {
        for dest in c.successors_iter(block) {
            if !reachable[dest.index()] {
                reachable[dest.index()] = true;
                pending.push(dest);
            }
        }
    }
    reachable
}

/// Unreachable blocks in function order, excluding the synthetic exit.
pub fn unreachable_blocks(c: &Context, function: &MIFunction) -> Vec<BlockId> {
    let reachable = reachable_blocks(c, function);
    let exit = function.exit(c);
    function
        .blocks(c)
        .iter()
        .copied()
        .filter(|&b| Some(b) != exit && !reachable[b.index()])
        .collect()
}

pub fn remove_unreachable_blocks(c: &mut Context, function: &MIFunction) -> bool {
    let dead = unreachable_blocks(c, function);
    remove_blocks(c, function, &dead);
    !dead.is_empty()
}

pub fn remove_blocks(c: &mut Context, function: &MIFunction, blocks: &[BlockId]) {
    if blocks.is_empty() {
        return;
    }
    empty_blocks(c, blocks);
    if let &[block] = blocks {
        c.remove_block(block);
    } else {
        c.remove_blocks(function.body, &blocks.iter().copied().collect());
    }
}

/// Block merging and return duplication defer removal from the function's
/// block order until the end of a batch. Disconnect all uses before dropping
/// any definitions, since the removed blocks may form cycles.
pub(crate) fn empty_blocks(c: &mut Context, blocks: &[BlockId]) {
    for &block in blocks {
        for edge in c.block(block).outgoing().to_vec() {
            c.remove_edge(edge);
        }
        for i in 0..c.block(block).operations().len() {
            let operation = c.block(block).operations()[i];
            for j in 0..c.operation(operation).operands().len() {
                c.set_operand(c.operation(operation).operands()[j], None);
            }
        }
    }
    for &block in blocks {
        assert!(c.block(block).incoming().is_empty());
        for operation in c.block(block).operations().to_vec() {
            for i in 0..c.operation(operation).results().len() {
                c.clear_value_name(c.operation(operation).results()[i]);
            }
            c.invalidate_operation(operation);
        }
        c.clear_block_arguments(block);
    }
}
