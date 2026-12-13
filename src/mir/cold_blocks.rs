//! Which blocks a profile calls cold (Python `mir/cold_blocks.py`).
//!
//! [`is_cold_frequency`] says whether a block that runs `frequency` times per call of the function
//! is one that training ran no more often than the module's cold count, as LLVM's
//! `ProfileSummaryInfo::isColdBlock()`: with `profile entry=100 cold=1` in the function's header, a
//! block of frequency 0.01 ran once and is cold, one of 0.02 ran twice and is not. Every block of a
//! `Cold` function is cold, none of a function without profile counts.
//!
//! [`cold_blocks`] computes the frequencies of the current CFG and gives the cold blocks; a pass
//! that has frequencies at hand asks [`is_cold_frequency`] instead. python/doc/cold_code.md lists
//! who asks.
use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::hash::HashSet;
use crate::ir::BlockId;
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::{Context, FunctionProperty, MIFunction};

pub fn is_cold_frequency(function: &MIFunction, frequency: f64) -> bool {
    if function.properties.contains(&FunctionProperty::Cold) {
        return true;
    }
    let Some(counts) = function.profile_counts else {
        return false;
    };
    // The count LLVM compares is rounded to the nearest integer.
    counts.entry == 0 || counts.entry as f64 * frequency < counts.cold as f64 + 0.5
}

/// The cold blocks of `function`.
pub fn cold_blocks(context: &Context, function: &MIFunction) -> HashSet<BlockId> {
    let blocks = function.blocks(context);
    if function.properties.contains(&FunctionProperty::Cold) {
        return blocks.iter().copied().collect();
    }
    if function.profile_counts.is_none() {
        return HashSet::default();
    }
    let Some(entry) = function.entry(context) else {
        return HashSet::default();
    };
    let loops = compute_loopinfo(
        entry,
        |b| context.predecessors_iter(b),
        |b| context.successors_iter(b),
    );
    let branches = mir_branch_probabilities(context, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &branches);
    blocks
        .iter()
        .copied()
        .filter(|&block| is_cold_frequency(function, frequencies.frequency(block)))
        .collect()
}
