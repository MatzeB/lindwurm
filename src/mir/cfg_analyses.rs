//! What the control flow analyses say about the printed MIR, for `--print-analysis=cfg.NAME`
//! (Python's `mir/cfg_analyses.py`, the same names and lines).
//!
//! - `cfg.frequency`: each block's frequency, the frequency of each edge into it, and the
//!   probability of each edge out of it, as every frequency-driven pass computes them.
//! - `cfg.dominators`: each block's immediate dominator, its children in the dominator tree and
//!   its dominance frontier.
//! - `cfg.postdominators`: the same for the reversed CFG, whose root stands for every block without
//!   successors, `^exit` and traps alike.
//!
//! Blocks by name, lists in the order of the function's blocks (edges in the order of the block's
//! edges), probabilities as reduced fractions of the integer weights they come from, frequencies
//! with six decimals.
use super::branch_probability::{
    mir_branch_probabilities, successor_probabilities, successor_weights,
};
use super::notes::{NoteItem, Notes};
use super::{Context, MIFunction};
use crate::bytes::ByteStrExt;
use crate::graph::NodeKey;
use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree, dominance_frontiers};
use crate::graph::loops::compute_loopinfo;
use crate::hash::HashMap;
use crate::ir::BlockId;

fn name(context: &Context, block: BlockId) -> String {
    format!("^{}", context.block(block).label.escaped())
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn probability_text(weight: u64, total: u64) -> String {
    let divisor = gcd(weight, total).max(1);
    let (numerator, denominator) = (weight / divisor, total / divisor);
    if denominator == 1 {
        numerator.to_string()
    } else {
        format!("{numerator}/{denominator}")
    }
}

/// Per block `block F`, then `in` with the frequency of each edge into it, and `out` with the
/// probability of each edge out of it, `recorded` when the block carries probabilities and
/// `estimated` when they are guessed. A block the entry does not reach is `unreachable`.
pub fn frequency_notes(context: &Context, function: &MIFunction) -> Notes {
    let mut notes = Notes::default();
    let entry = function.entry(context).expect("an entry block");
    let loops = compute_loopinfo(
        entry,
        |b| context.predecessors_iter(b),
        |b| context.successors_iter(b),
    );
    let branches = mir_branch_probabilities(context, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &branches);
    let exit = function.exit(context).expect("an exit block");
    for &block in function.blocks(context) {
        let item = NoteItem::Block(block);
        if !loops.node_to_loop.contains_key(&block) {
            notes.add(item, "unreachable");
            continue;
        }
        notes.add(item, format!("block {:.6}", frequencies.frequency(block)));
        let incoming: Vec<String> = context
            .block(block)
            .incoming()
            .iter()
            .map(|&edge| {
                let source = context.edge(edge).source;
                let frequency = match branches.probabilities.get(&source) {
                    None => 0.0,
                    Some(probabilities) => {
                        let index = context
                            .block(source)
                            .outgoing()
                            .iter()
                            .position(|&e| e == edge)
                            .expect("the edge");
                        let probability = probabilities[index];
                        if probability != 0.0 {
                            frequencies.frequency(source) * probability
                        } else {
                            0.0
                        }
                    }
                };
                format!("{} {frequency:.6}", name(context, source))
            })
            .collect();
        notes.add(
            item,
            format!("in {}", incoming.join(" ")).trim_end().to_string(),
        );
        let outs = context.block(block).outgoing();
        let (weights, source) = if outs.len() < 2 {
            (vec![1; outs.len()], "")
        } else {
            let recorded = successor_probabilities(context, block).is_some();
            (
                successor_weights(context, &loops, block, exit),
                if recorded { " recorded" } else { " estimated" },
            )
        };
        let total: u64 = weights.iter().sum();
        let outgoing: Vec<String> = outs
            .iter()
            .zip(&weights)
            .map(|(&edge, &weight)| {
                format!(
                    "{} {}",
                    name(context, context.edge(edge).dest),
                    probability_text(weight, total)
                )
            })
            .collect();
        notes.add(
            item,
            format!("out {}", outgoing.join(" ")).trim_end().to_string() + source,
        );
    }
    notes
}

/// The blocks by name in the function's order; a virtual root (none) is left out.
fn block_list(
    context: &Context,
    blocks: impl IntoIterator<Item = Option<BlockId>>,
    order: &HashMap<BlockId, usize>,
) -> String {
    let mut listed: Vec<BlockId> = blocks.into_iter().flatten().collect();
    listed.sort_by_key(|b| order[b]);
    listed
        .into_iter()
        .map(|b| name(context, b))
        .collect::<Vec<_>>()
        .join(" ")
}

#[allow(clippy::too_many_arguments)]
fn add_tree_notes<N: NodeKey>(
    context: &Context,
    notes: &mut Notes,
    block: BlockId,
    parent: &str,
    tree: &DominatorTree<N>,
    node: N,
    frontiers: &HashMap<N, Vec<N>>,
    order: &HashMap<BlockId, usize>,
    as_block: impl Fn(N) -> Option<BlockId>,
) {
    let item = NoteItem::Block(block);
    let idom = tree.immediate_dominator(node).and_then(&as_block);
    notes.add(
        item,
        format!(
            "{parent} {}",
            idom.map_or_else(|| "-".to_string(), |b| name(context, b))
        ),
    );
    let children = block_list(
        context,
        tree.children(node).iter().map(|&n| as_block(n)),
        order,
    );
    notes.add(item, format!("children {children}").trim_end().to_string());
    let frontier = block_list(
        context,
        frontiers[&node].iter().map(|&n| as_block(n)),
        order,
    );
    notes.add(item, format!("frontier {frontier}").trim_end().to_string());
}

/// Per block `idom` (`-` for the entry), `children` and `frontier`; a block the entry does not
/// reach is `unreachable`.
pub fn dominator_notes(context: &Context, function: &MIFunction) -> Notes {
    let entry = function.entry(context).expect("an entry block");
    let tree = compute_dominator_tree(
        entry,
        |b| context.predecessors_iter(b),
        |b| context.successors_iter(b),
    );
    let frontiers = dominance_frontiers(&tree, |b| context.predecessors_iter(b));
    let order: HashMap<BlockId, usize> = function
        .blocks(context)
        .iter()
        .enumerate()
        .map(|(i, &b)| (b, i))
        .collect();
    let mut notes = Notes::default();
    for &block in function.blocks(context) {
        if !tree.is_reachable(block) {
            notes.add(NoteItem::Block(block), "unreachable");
            continue;
        }
        add_tree_notes(
            context, &mut notes, block, "idom", &tree, block, &frontiers, &order, Some,
        );
    }
    notes
}

/// Per block `ipdom` (`-` where only the virtual root post-dominates it), `children` and
/// `frontier`, the blocks whose branches decide whether it runs; a block from which no path ends
/// is `no exit`.
pub fn postdominator_notes(context: &Context, function: &MIFunction) -> Notes {
    let blocks = function.blocks(context).to_vec();
    let sinks: Vec<Option<BlockId>> = blocks
        .iter()
        .copied()
        .filter(|&b| context.block(b).outgoing().is_empty())
        .map(Some)
        .collect();
    // The reversed CFG, with a virtual root (none) in front of the blocks without successors.
    let successors = |node: Option<BlockId>| -> Vec<Option<BlockId>> {
        match node {
            None => sinks.clone(),
            Some(b) => context.predecessors(b).into_iter().map(Some).collect(),
        }
    };
    let predecessors = |node: Option<BlockId>| -> Vec<Option<BlockId>> {
        match node {
            None => Vec::new(),
            Some(b) => {
                let mut result: Vec<Option<BlockId>> =
                    context.successors(b).into_iter().map(Some).collect();
                if result.is_empty() {
                    result.push(None);
                }
                result
            }
        }
    };
    let tree = compute_dominator_tree(None, predecessors, successors);
    let frontiers = dominance_frontiers(&tree, predecessors);
    let order: HashMap<BlockId, usize> = blocks.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    let mut notes = Notes::default();
    for &block in &blocks {
        if !tree.is_reachable(Some(block)) {
            notes.add(NoteItem::Block(block), "no exit");
            continue;
        }
        add_tree_notes(
            context,
            &mut notes,
            block,
            "ipdom",
            &tree,
            Some(block),
            &frontiers,
            &order,
            |n| n,
        );
    }
    notes
}
