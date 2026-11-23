//! After-allocation tail duplication (Python `scheduler/tail_duplication.py`, `x86/passes.py`):
//! `x86_duplicate_return_blocks` (the second one, with registers assigned) and
//! `x86_duplicate_jump_targets`.
use std::collections::HashMap;

use crate::ir::{BlockId, ValueId};
use crate::mir::generic::GenericOp;
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::block_layout::forwarding_blocks;
use crate::x86::instructions::ControlFlow;
use crate::x86::passes::{
    DuplicateOptions, clonable, copy_into, duplicate_return_blocks_with, instruction_count,
    remove_block, self_contained, shape,
};

pub fn duplicate_return_blocks_allocated(
    cx: &mut Context,
    function: &mut MIFunction,
    limit: usize,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("x86_duplicate_return_blocks@2 needs registers_assigned".into());
    }
    let options = DuplicateOptions {
        min_predecessors: 1,
        with_arguments: false,
        calls: true,
        forward: forwarding_blocks(cx, function),
    };
    duplicate_return_blocks_with(cx, function, limit, &options);
    Ok(())
}

/// Whether `block` ends in an unconditional jump without results.
fn jumps(cx: &Context, block: BlockId) -> bool {
    cx.block(block).outgoing().len() == 1
        && shape(cx, block) == Some(ControlFlow::Jump)
        && cx
            .operation(*cx.block(block).operations().last().unwrap())
            .results()
            .is_empty()
}

/// Whether only the never-taken edge of a `LOOP_INFINITE` leads to `block`.
fn never_reached(cx: &Context, block: BlockId) -> bool {
    let incoming = cx.block(block).incoming();
    if incoming.len() != 1 {
        return false;
    }
    let edge = incoming[0];
    let source = cx.edge(edge).source;
    cx.block(source)
        .operations()
        .last()
        .is_some_and(|&t| cx.operation(t).name == GenericOp::LoopInfinite.id())
        && cx.block(source).outgoing().get(1) == Some(&edge)
}

pub fn duplicate_jump_targets(
    cx: &mut Context,
    function: &mut MIFunction,
    limit: usize,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::BlocksLayouted)
    {
        return Err("x86_duplicate_jump_targets needs blocks_layouted".into());
    }
    if limit == 0 {
        return Ok(());
    }
    let entry = function.entry(cx).expect("an entry block");
    let blocks = function.blocks(cx).to_vec();
    let layout: Vec<BlockId> = blocks[..blocks.len().saturating_sub(1)]
        .iter()
        .copied()
        .filter(|&b| !never_reached(cx, b))
        .collect();
    let following: HashMap<BlockId, BlockId> = layout.windows(2).map(|w| (w[0], w[1])).collect();
    let mut targets: Vec<BlockId> = Vec::new();
    for &source in &layout {
        if !jumps(cx, source) {
            continue;
        }
        let edge = cx.block(source).outgoing()[0];
        let target = cx.edge(edge).dest;
        if target == source || target == entry || following.get(&source) == Some(&target) {
            continue;
        }
        // Whether a jump to `target` may take a copy of it after layout.
        let allowed = jumps(cx, target)
            && !cx.block(target).properties.landing_pad
            && cx.block(target).properties.block_address.is_none()
            && cx.edge(cx.block(target).outgoing()[0]).dest != target
            // A block that falls through saves nothing by being copied.
            && following.get(&target) != Some(&cx.edge(cx.block(target).outgoing()[0]).dest)
            && instruction_count(cx, target) <= limit
            && self_contained(cx, target)
            && clonable(cx, target);
        if !allowed {
            continue;
        }
        let values: Vec<Option<ValueId>> = cx
            .edge(edge)
            .operands()
            .iter()
            .map(|&o| cx.operand(o).value)
            .collect();
        copy_into(cx, target, source, &values);
        targets.push(target);
    }
    for target in targets {
        if function.blocks(cx).contains(&target) && cx.block(target).incoming().is_empty() {
            remove_block(cx, target);
        }
    }
    Ok(())
}
