//! After-allocation tail duplication (Python `scheduler/tail_duplication.py`, `x86/passes.py`):
//! `x86_duplicate_return_blocks` (the second one, with registers assigned) and
//! `x86_duplicate_jump_targets`.
use std::collections::{HashMap, HashSet};

use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::generic::GenericOp;
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{ControlFlow, OperandSpec, traits};
use crate::x86::passes::{
    DuplicateOptions, clonable, copy_into, duplicate_return_blocks_with, instruction_count, remove_block, self_contained, shape,
};

/// The state that `operation` reads, if it emits nothing, passes that state on as its only
/// result with uses, and is no terminator (Python `_passed_state`).
fn passed_state(cx: &Context, operation: OperationId) -> Option<ValueId> {
    let opcode = opcode_of(cx, operation)?;
    let info = opcode.info();
    if !info.has_trait(traits::NO_CODE) || info.control_flow != ControlFlow::None {
        return None;
    }
    let mut reads = info.operands().iter().filter_map(|s| match s {
        OperandSpec::ReadState { operand } => Some(usize::from(*operand)),
        _ => None,
    });
    let mut writes = info.operands().iter().filter_map(|s| match s {
        OperandSpec::WriteState { result } => Some(usize::from(*result)),
        _ => None,
    });
    let (read, write) = (reads.next()?, writes.next()?);
    if reads.next().is_some() || writes.next().is_some() {
        return None;
    }
    let results = cx.operation(operation).results();
    if results.iter().enumerate().any(|(i, &r)| i != write && !cx.value(r).uses().is_empty()) {
        return None;
    }
    cx.operand(cx.operation(operation).operands()[read]).value
}

/// What an edge that bypasses the jump-only `block` passes for `value`, which the edge out of
/// `block` passes: the state read by the operations that `forwarding_blocks` let stay in it.
pub fn forwarded_value(cx: &Context, mut value: ValueId, block: BlockId) -> ValueId {
    while let ValueProducer::Operation(owner) = cx.value(value).owner {
        if cx.operation(owner).block != Some(block) {
            break;
        }
        value = passed_state(cx, owner).expect("a passed state");
    }
    value
}

fn local_use(cx: &Context, use_: crate::ir::OperandId, block: BlockId) -> bool {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => cx.edge(edge).source == block,
        OperandOwner::Operation(owner) => cx.operation(owner).block == Some(block),
    }
}

/// Blocks that hold nothing but a jump, each mapped to where following such jumps ends up
/// (Python `forwarding_blocks`).
fn forwarding_blocks(cx: &Context, function: &MIFunction) -> HashMap<BlockId, BlockId> {
    let entry = function.entry(cx);
    let mut jumps: HashMap<BlockId, BlockId> = HashMap::new();
    for &block in function.blocks(cx) {
        let data = cx.block(block);
        if Some(block) == entry || data.outgoing().len() != 1 || data.operations().is_empty() {
            continue;
        }
        if data.properties.landing_pad || data.properties.block_address.is_some() {
            continue;
        }
        if shape(cx, block) != Some(ControlFlow::Jump) {
            continue;
        }
        let operations = data.operations();
        let terminator = *operations.last().unwrap();
        if !cx.operation(terminator).results().is_empty()
            || !operations[..operations.len() - 1].iter().all(|&o| passed_state(cx, o).is_some())
        {
            continue;
        }
        let definitions = data
            .arguments()
            .iter()
            .copied()
            .chain(operations.iter().flat_map(|&o| cx.operation(o).results().iter().copied()));
        let mut local = true;
        for value in definitions {
            if cx.value(value).uses().iter().any(|&u| !local_use(cx, u, block)) {
                local = false;
                break;
            }
        }
        if !local {
            continue;
        }
        jumps.insert(block, cx.edge(data.outgoing()[0]).dest);
    }
    // Resolve each jump once, including paths into rings.
    let mut resolved: HashMap<BlockId, Option<BlockId>> = HashMap::new();
    for &block in function.blocks(cx) {
        if !jumps.contains_key(&block) || resolved.contains_key(&block) {
            continue;
        }
        let mut seen: Vec<BlockId> = Vec::new();
        let mut seen_set = HashSet::new();
        let mut target = block;
        while jumps.contains_key(&target) && !resolved.contains_key(&target) && !seen_set.contains(&target) {
            seen.push(target);
            seen_set.insert(target);
            target = jumps[&target];
        }
        let destination = if seen_set.contains(&target) { None } else { resolved.get(&target).copied().unwrap_or(Some(target)) };
        for member in seen {
            resolved.insert(member, destination);
        }
    }
    jumps.keys().filter_map(|&b| resolved[&b].map(|t| (b, t))).collect()
}

pub fn duplicate_return_blocks_allocated(cx: &mut Context, function: &mut MIFunction, limit: usize) -> Result<(), String> {
    if !function.properties.contains(&FunctionProperty::RegistersAssigned) {
        return Err("x86_duplicate_return_blocks@2 needs registers_assigned".into());
    }
    let options =
        DuplicateOptions { min_predecessors: 1, with_arguments: false, calls: true, forward: forwarding_blocks(cx, function) };
    duplicate_return_blocks_with(cx, function, limit, &options);
    Ok(())
}

/// Whether `block` ends in an unconditional jump without results.
fn jumps(cx: &Context, block: BlockId) -> bool {
    cx.block(block).outgoing().len() == 1
        && shape(cx, block) == Some(ControlFlow::Jump)
        && cx.operation(*cx.block(block).operations().last().unwrap()).results().is_empty()
}

/// Whether only the never-taken edge of a `LOOP_INFINITE` leads to `block`.
fn never_reached(cx: &Context, block: BlockId) -> bool {
    let incoming = cx.block(block).incoming();
    if incoming.len() != 1 {
        return false;
    }
    let edge = incoming[0];
    let source = cx.edge(edge).source;
    cx.block(source).operations().last().is_some_and(|&t| cx.operation(t).name == GenericOp::LoopInfinite.id())
        && cx.block(source).outgoing().get(1) == Some(&edge)
}

pub fn duplicate_jump_targets(cx: &mut Context, function: &mut MIFunction, limit: usize) -> Result<(), String> {
    if !function.properties.contains(&FunctionProperty::BlocksLayouted) {
        return Err("x86_duplicate_jump_targets needs blocks_layouted".into());
    }
    if limit == 0 {
        return Ok(());
    }
    let entry = function.entry(cx).expect("an entry block");
    let blocks = function.blocks(cx).to_vec();
    let layout: Vec<BlockId> = blocks[..blocks.len().saturating_sub(1)].iter().copied().filter(|&b| !never_reached(cx, b)).collect();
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
        let values: Vec<Option<ValueId>> =
            cx.edge(edge).operands().iter().map(|&o| cx.operand(o).value).collect();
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
