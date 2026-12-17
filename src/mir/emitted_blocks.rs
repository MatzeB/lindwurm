//! Which blocks of a laid-out function code is emitted for (Python's `mir/emitted_blocks.py`).
//!
//! [`emitted_blocks`] filters the block order by what emission leaves out:
//!
//! - the trap behind an infinite loop's never-taken exit, which nothing can reach
//!   ([`never_reached`]);
//! - the dispatch block of abnormal edges, which no instruction takes (`mir/returns_twice.rs`);
//! - a landing pad that only jumps on. The unwinder can as well land where the jump leads,
//!   [`landing_block`], with the same registers:
//!
//!   ```text
//!   ^pad(%exception:x.gr64[x.rax], ...) landing_pad(cleanup):
//!     x.JMP_1
//!     > ^cleanup %exception
//!   ```
//!
//!   MIR keeps such a pad, as every invoke has one of its own; in the exception table the pads
//!   that lead to one cleanup become one.
//!
//! [`is_empty`] is for a function of which no instruction is left at all.
//!
//! A pass that asks what comes next in the code uses the filtered order.
use crate::ir::{BlockId, OperationId, Trait};
use crate::mir::returns_twice::is_dispatch;
use crate::mir::{Context, GenericOp, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::ControlFlow;

/// Whether only the never-taken edge of a `loop_infinite` leads to `block`: its trap is not
/// emitted (Python's `mir/infinite_loops.py`).
pub fn never_reached(cx: &Context, block: BlockId) -> bool {
    let &[edge] = cx.block(block).incoming() else {
        return false;
    };
    let source = cx.block(cx.edge(edge).source);
    source
        .operations()
        .last()
        .is_some_and(|&t| cx.operation(t).name == GenericOp::LoopInfinite.id())
        && source.outgoing().get(1) == Some(&edge)
}

/// Whether emission writes no instruction for this operation.
pub fn emits_nothing(cx: &Context, operation: OperationId) -> bool {
    let name = cx.operation(operation).name;
    name == GenericOp::Arbitrary.id()
        || name == GenericOp::ArbitraryState.id()
        || cx.has_trait(operation, &Trait::NoCode)
        || cx.has_trait(operation, &Trait::Unscheduled)
}

fn only_jumps(cx: &Context, block: BlockId) -> bool {
    let Some((&terminator, body)) = cx.block(block).operations().split_last() else {
        return false;
    };
    opcode_of(cx, terminator).is_some_and(|o| o.info().control_flow == ControlFlow::Jump)
        && body.iter().all(|&operation| emits_nothing(cx, operation))
}

/// Where the unwinder lands for `pad`, a landing pad: the pad, or the block it jumps to if it holds
/// nothing else.
pub fn landing_block(cx: &Context, pad: BlockId) -> BlockId {
    if only_jumps(cx, pad) {
        cx.edge(cx.block(pad).outgoing()[0]).dest
    } else {
        pad
    }
}

/// The blocks of a laid-out function that code is emitted for, in their order; not its exit block.
pub fn emitted_blocks(cx: &Context, function: &MIFunction) -> Vec<BlockId> {
    let blocks = function.blocks(cx);
    blocks[..blocks.len().saturating_sub(1)]
        .iter()
        .copied()
        .filter(|&block| {
            let skipped_pad = cx.block(block).properties.landing_pad && only_jumps(cx, block);
            !never_reached(cx, block) && !is_dispatch(cx, block) && !skipped_pad
        })
        .collect()
}

/// Whether emission writes no instruction for a laid-out function: LLVM ended it in `unreachable`
/// before anything else.
pub fn is_empty(cx: &Context, function: &MIFunction) -> bool {
    emitted_blocks(cx, function)
        .iter()
        .flat_map(|&block| cx.block(block).operations())
        .all(|&operation| emits_nothing(cx, operation))
}
