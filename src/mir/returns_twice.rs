//! Abnormal edges of returns-twice calls (Python's `mir/returns_twice.py`, doc/returns_twice.md).
//!
//! In a function with a call that returns twice (`setjmp`, `vfork`), each call that may jump back
//! ends its block as an invoke whose last edge, the second or the third behind a landing pad,
//! leads to the function's one dispatch block, which ends in `abnormal_dispatch` with an edge to
//! each *arrival*: the block where a second return lands. Both the dispatch block and the
//! arrivals are `abnormal_entry`: entered with every register clobbered. Being generic, the
//! operation is the same before and after instruction selection; emission writes nothing for the
//! dispatch block.

use crate::ir::BlockId;
use crate::mir::{Context, GenericOp, MIFunction};

/// Whether `block` is a function's dispatch block of abnormal edges.
pub fn is_dispatch(cx: &Context, block: BlockId) -> bool {
    cx.block(block)
        .terminator()
        .is_some_and(|t| cx.operation(t).name == GenericOp::AbnormalDispatch.id())
}

/// The dispatch block of `function`, if it has one.
pub fn dispatch_block(cx: &Context, function: &MIFunction) -> Option<BlockId> {
    function
        .blocks(cx)
        .iter()
        .copied()
        .find(|&block| is_dispatch(cx, block))
}

/// Whether the call ending `block` has an abnormal edge: one into the dispatch block.
pub fn has_abnormal_edge(cx: &Context, block: BlockId) -> bool {
    cx.block(block)
        .outgoing()
        .iter()
        .any(|&edge| is_dispatch(cx, cx.edge(edge).dest))
}

/// Whether the edge from `source` to `dest` is abnormal: into the dispatch block or out of it.
pub fn is_abnormal_edge(cx: &Context, source: BlockId, dest: BlockId) -> bool {
    is_dispatch(cx, source) || is_dispatch(cx, dest)
}
