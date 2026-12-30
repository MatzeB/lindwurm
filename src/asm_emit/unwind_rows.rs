//! Forward dataflow for call frame rows.
use crate::graph::dfs::postorder;
use crate::ir::{BlockId, IdMap};
use crate::mir::Context;

/// Both fixed points visit reachable blocks in reverse postorder. The
/// emitted layout can have a different order and include unreachable blocks.
pub(crate) struct Order {
    pub(crate) blocks: Vec<BlockId>,
    pub(crate) index: IdMap<BlockId, usize>,
}

impl Order {
    pub(crate) fn new(cx: &Context, entry: BlockId) -> Self {
        let mut blocks = postorder([entry], |b| cx.successors_iter(b));
        blocks.reverse();
        let index = blocks.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        Self { blocks, index }
    }
}

/// Start optimistically from what the first path brings. None means no
/// path has reached this block yet, distinct from a frame of unknown offsets.
pub(crate) fn solve<T: Clone + PartialEq>(
    cx: &Context,
    order: &Order,
    entry: T,
    step: impl Fn(usize, &T) -> T,
    meet: impl Fn(&T, &T) -> T,
) -> Vec<Option<T>> {
    let mut at_entry = vec![None; order.blocks.len()];
    at_entry[0] = Some(entry);
    let mut changed = true;
    while changed {
        changed = false;
        for (i, &block) in order.blocks.iter().enumerate() {
            let Some(value) = &at_entry[i] else { continue };
            let value = step(i, value);
            for successor in cx.successors_iter(block) {
                let slot = &mut at_entry[order.index[&successor]];
                let merged = match slot.as_ref() {
                    None => value.clone(),
                    Some(known) => meet(known, &value),
                };
                if slot.as_ref() != Some(&merged) {
                    *slot = Some(merged);
                    changed = true;
                }
            }
        }
    }
    at_entry
}
