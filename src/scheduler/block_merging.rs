//! Visit estimates for deciding whether to share common tails.
use crate::hash::HashMap;
use crate::ir::BlockId;
use crate::mir::{Context, MIFunction};

/// How often each block runs per call of `function` by the static frequencies: at most once
/// outside loops, and unknown in them, where the estimate may be off by a trip count (Python's
/// `_block_visits`).
pub(crate) fn block_visits(cx: &Context, function: &MIFunction) -> HashMap<BlockId, f64> {
    let entry = function.entry(cx).expect("an entry block");
    let loops = crate::graph::loops::compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let probabilities =
        crate::mir::branch_probability::mir_branch_probabilities(cx, function, &loops);
    let frequencies =
        crate::graph::block_frequency::compute_block_frequencies(&loops, &probabilities);
    function
        .blocks(cx)
        .iter()
        .map(|&block| {
            let visits = match loops.node_to_loop.get(&block) {
                Some(&loop_) if loops.loops[loop_.0].depth == 0 => frequencies.frequency(block),
                _ => f64::INFINITY,
            };
            (block, visits)
        })
        .collect()
}
