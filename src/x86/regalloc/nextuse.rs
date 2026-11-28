//! Next-use analysis (Python `regalloc/nextuse.py`): the distance to a value's next use, with a
//! fixed penalty on loop exit edges so uses inside a loop win over uses after it.
//!
//! Public API:
//! - `NO_NEXT_USE`, `LOOP_EXIT_PENALTY`: i64 constants.
//! - `NextUseDistances = OrderedMap<ValueId, i64>` (insertion-ordered like the Python dict; a
//!   missing value is not used again).
//! - `NextUseInfo { block_entry_distances: HashMap<BlockId, NextUseDistances>, loop_info: Rc<LoopInfo<BlockId>> }`
//! - `distances_at_exit(cx, &NextUseInfo, block) -> NextUseDistances`
//! - `compute_next_uses(cx, function, loop_info: Rc<LoopInfo<BlockId>>) -> NextUseInfo`
//!
//! (`print_next_uses` is not ported.)

use super::ordered::OrderedMap;
use super::support::maps_equal;
use crate::graph::loops::LoopInfo;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction};
use crate::x86::access::value_of_operand;
use std::collections::VecDeque;
use std::rc::Rc;

pub const NO_NEXT_USE: i64 = 1 << 30;
pub const LOOP_EXIT_PENALTY: i64 = 1 << 20;

pub type NextUseDistances = OrderedMap<ValueId, i64>;

pub struct NextUseInfo {
    pub block_entry_distances: HashMap<BlockId, NextUseDistances>,
    pub loop_info: Rc<LoopInfo<BlockId>>,
}

/// How far the next use is from the end of `block`, down whichever path; the nearest successor
/// wins. Distances across loop exits include `LOOP_EXIT_PENALTY`.
pub fn distances_at_exit(
    cx: &Context,
    next_uses: &NextUseInfo,
    block: BlockId,
) -> NextUseDistances {
    let mut result = NextUseDistances::new();
    let loop_info = &next_uses.loop_info;
    let loop_id = loop_info
        .node_to_loop
        .get(&block)
        .copied()
        .unwrap_or(loop_info.root);
    let depth = loop_info.loops[loop_id.0].depth;
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            let value = value_of_operand(cx, operand);
            if !is_arbitrary(cx, value) {
                result.insert(value, 0);
            }
        }
        let successor = cx.edge(edge).dest;
        let mut successor_loop = loop_info
            .node_to_loop
            .get(&successor)
            .copied()
            .unwrap_or(loop_info.root);
        while loop_info.loops[successor_loop.0].depth > depth {
            successor_loop = loop_info.loops[successor_loop.0].parent.expect("a parent");
        }
        let penalty = if successor_loop != loop_id {
            LOOP_EXIT_PENALTY
        } else {
            0
        };
        for (&value, &distance) in next_uses.block_entry_distances[&successor].iter() {
            let distance = (distance + penalty).min(NO_NEXT_USE);
            if distance < result.get(&value).copied().unwrap_or(NO_NEXT_USE) {
                result.insert(value, distance);
            }
        }
    }
    result
}

/// Carry `at_exit` back to the top of `block`, past the uses on the way.
fn compute_block_entry(
    cx: &Context,
    block: BlockId,
    at_exit: &NextUseDistances,
) -> NextUseDistances {
    let operations = cx.block(block).operations();
    let length = operations
        .iter()
        .filter(|&&o| !cx.has_trait(o, &Trait::NoCode))
        .count() as i64;
    let mut distances: NextUseDistances = at_exit
        .iter()
        .map(|(&value, &distance)| (value, (distance + length).min(NO_NEXT_USE)))
        .collect();
    let mut index = length;
    for &operation in operations.iter().rev() {
        if !cx.has_trait(operation, &Trait::NoCode) {
            index -= 1;
        }
        for &result in cx.operation(operation).results() {
            distances.remove(&result);
        }
        for &operand in cx.operation(operation).operands() {
            let value = value_of_operand(cx, operand);
            if !is_arbitrary(cx, value) {
                distances.insert(value, index);
            }
        }
    }
    for &argument in cx.block(block).arguments() {
        distances.remove(&argument);
    }
    distances
}

/// Next-use distance for every value live at every block's entry. `loop_info` must describe the
/// function's current CFG.
pub fn compute_next_uses(
    cx: &Context,
    function: &MIFunction,
    loop_info: Rc<LoopInfo<BlockId>>,
) -> NextUseInfo {
    let blocks = function.blocks(cx);
    let mut next_uses = NextUseInfo {
        block_entry_distances: blocks
            .iter()
            .map(|&b| (b, NextUseDistances::new()))
            .collect(),
        loop_info,
    };
    let mut worklist: VecDeque<BlockId> = blocks.iter().copied().collect();
    let mut in_worklist: HashSet<BlockId> = blocks.iter().copied().collect();
    while let Some(block) = worklist.pop_front() {
        in_worklist.remove(&block);
        let at_entry = compute_block_entry(cx, block, &distances_at_exit(cx, &next_uses, block));
        if maps_equal(&at_entry, &next_uses.block_entry_distances[&block]) {
            continue;
        }
        next_uses.block_entry_distances.insert(block, at_entry);
        for predecessor in cx.predecessors(block) {
            if in_worklist.insert(predecessor) {
                worklist.push_back(predecessor);
            }
        }
    }
    next_uses
}
