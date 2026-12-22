//! After-allocation tail duplication (Python `scheduler/tail_duplication.py`, `x86/passes.py`):
//! `x86_duplicate_return_blocks` (the second one, with registers assigned),
//! `x86_duplicate_indirect_branches`, `x86_duplicate_branch_tails` and
//! `x86_duplicate_jump_targets`.
use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::hash::{HashMap, HashSet};

use crate::ir::ssa_construction::SSAConstruct;
use crate::ir::{BlockId, OperandId, OperandOwner, ValueId};
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::definition_order::sort_incoming_edges;
use crate::mir::emitted_blocks::emitted_blocks;
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::block_layout::forwarding_blocks;
use crate::x86::instructions::ControlFlow;
use crate::x86::passes::{
    DuplicateOptions, clonable, copy_into, duplicate_return_blocks_with, instruction_count,
    is_block_address_branch, jump_predecessors, self_contained, shape,
};
use crate::x86::stack_ssa::remove_stack_contents;

pub fn duplicate_return_blocks_allocated(
    cx: &mut Context,
    function: &mut MIFunction,
    limit: usize,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("x86_duplicate_return_blocks@2 needs registers_assigned".into());
    }
    let options = DuplicateOptions {
        min_predecessors: 1,
        calls: true,
        forward: forwarding_blocks(cx, function),
        min_frequency: 0.0,
    };
    if !duplicate_return_blocks_with(cx, function, limit, &options, am) {
        crate::mir::analyses::preserve_flow(am);
    }
    crate::x86::regalloc::support::localize_unallocated_arbitrary(cx, function);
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
    // The order of the copies.
    sort_incoming_edges(cx, function);
    let entry = function.entry(cx).expect("an entry block");
    let layout = emitted_blocks(cx, function);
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
            && !cx.block(target).properties.abnormal_entry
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
            crate::mir::unreachable::remove_blocks(cx, function, &[target]);
        }
    }
    crate::x86::regalloc::support::localize_unallocated_arbitrary(cx, function);
    Ok(())
}

/// Repair definitions used beyond a copied tail, including loop reads.
///
/// A predecessor's old reads precede its newly appended definitions. Read those entry versions
/// while construction is unsealed, then publish every final write before sealing. This
/// distinguishes an iteration's input from the next iteration's value even when both belong to
/// the same block.
///
/// Every value has a definition in the same blocks, the copies' and `block` while it is still
/// entered, so which of them reaches a read is found once for all of them: a tail that loads one
/// of many pointers hands all the others on, too, through a region of hundreds of blocks.
fn repair_tail_uses(
    cx: &mut Context,
    block: BlockId,
    copies: &[(BlockId, HashMap<ValueId, ValueId>)],
) {
    let mut values: Vec<ValueId> = cx.block(block).arguments().to_vec();
    for &operation in cx.block(block).operations() {
        values.extend(cx.operation(operation).results().iter().copied());
    }
    let indices: HashMap<ValueId, usize> =
        values.iter().enumerate().map(|(i, &v)| (v, i)).collect();
    let mut construct = SSAConstruct::new();
    let mut defining: HashSet<BlockId> =
        copies.iter().map(|&(predecessor, _)| predecessor).collect();
    if !cx.block(block).incoming().is_empty() {
        defining.insert(block);
    }
    // The reads behind the definitions, for after the writes.
    let mut later: Vec<(BlockId, usize, OperandId)> = Vec::new();
    for (index, &value) in values.iter().enumerate() {
        for use_ in cx.value(value).uses().to_vec() {
            let operand = cx.operand(use_);
            let user = match operand.owner {
                OperandOwner::Edge(edge) => cx.edge(edge).source,
                OperandOwner::Operation(owner) => {
                    cx.operation(owner).block.expect("an operation in a block")
                }
            };
            if user == block {
                continue;
            }
            if defining.contains(&user) {
                let ty = cx.value(value).ty.clone();
                let read = construct.read(cx, user, index, ty);
                cx.set_operand(use_, Some(read));
            } else {
                later.push((user, index, use_));
            }
        }
    }
    let mut writes: Vec<(BlockId, usize, ValueId)> = Vec::new();
    for (predecessor, mapping) in copies {
        for (index, value) in values.iter().enumerate() {
            let mut replacement = mapping[value];
            if let Some(&at) = indices.get(&replacement) {
                let ty = cx.value(replacement).ty.clone();
                replacement = construct.read(cx, *predecessor, at, ty);
            }
            writes.push((*predecessor, index, replacement));
        }
    }
    for (predecessor, index, value) in writes {
        construct.write(predecessor, index, value);
    }
    if !cx.block(block).incoming().is_empty() {
        for (index, &value) in values.iter().enumerate() {
            construct.write(block, index, value);
        }
    } else {
        // The dead original must not contribute undefined incoming versions.
        for edge in cx.block(block).outgoing().to_vec() {
            cx.remove_edge(edge);
        }
    }
    // In the order of the uses and copies, not of a set.
    let mut readers: Vec<BlockId> = Vec::new();
    let mut listed: HashSet<BlockId> = HashSet::default();
    let users = later.iter().map(|&(user, _, _)| user);
    let predecessors = copies.iter().map(|&(predecessor, _)| predecessor);
    let entered = (!cx.block(block).incoming().is_empty()).then_some(block);
    // With no pre-write reads in the copies, these readers already close the region under
    // predecessors up to the definitions. Otherwise keep the full traversal and its order for
    // cyclic reads.
    let pending = predecessors
        .clone()
        .any(|predecessor| construct.has_pending_reads(predecessor));
    let definitions = predecessors.chain(entered).filter(|_| pending);
    for reader in users.chain(definitions) {
        if listed.insert(reader) {
            readers.push(reader);
        }
    }
    construct.share_definitions(cx, &defining, &readers);
    construct.seal_all(cx);
    for (user, index, use_) in later {
        let ty = cx.value(values[index]).ty.clone();
        let read = construct.read(cx, user, index, ty);
        cx.set_operand(use_, Some(read));
    }
}

/// Unfactor computed-goto tails after allocation, repairing their SSA (Python
/// `duplicate_indirect_branches`).
///
/// Copies retain assigned registers and the shared landing labels. Calls may be copied now that
/// their preservation and frame work are fixed. Jump tables remain owned by their original
/// dispatch blocks.
pub fn duplicate_indirect_branches(
    cx: &mut Context,
    function: &mut MIFunction,
    limit: usize,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("x86_duplicate_indirect_branches needs registers_assigned".into());
    }
    if limit == 0 {
        crate::mir::analyses::preserve_flow(am);
        return Ok(());
    }
    // The order of the copies.
    sort_incoming_edges(cx, function);
    let mut pending: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&b| is_block_address_branch(cx, b))
        .collect();
    let mut changed = false;
    while let Some(block) = pending.pop() {
        let entry = function.entry(cx).expect("an entry block");
        if !function.blocks(cx).contains(&block)
            || block == entry
            || cx.block(block).properties.landing_pad
            || cx.block(block).properties.abnormal_entry
            || cx.block(block).properties.block_address.is_some()
            || cx.block(block).properties.jump_table.is_some()
            || instruction_count(cx, block) > limit
            || !clonable(cx, block)
        {
            continue;
        }
        let predecessors = jump_predecessors(cx, block, &HashMap::default());
        if predecessors.is_empty() {
            continue;
        }
        changed = true;
        let copies: Vec<(BlockId, HashMap<ValueId, ValueId>)> = predecessors
            .iter()
            .map(|(predecessor, values)| (*predecessor, copy_into(cx, block, *predecessor, values)))
            .collect();
        repair_tail_uses(cx, block, &copies);
        pending.extend(copies.iter().map(|(predecessor, _)| *predecessor));
        if cx.block(block).incoming().is_empty() {
            crate::mir::unreachable::remove_blocks(cx, function, &[block]);
        }
    }
    if !changed {
        crate::mir::analyses::preserve_flow(am);
    }
    crate::x86::regalloc::support::localize_unallocated_arbitrary(cx, function);
    Ok(())
}

/// After layout, copy each small block in a loop that ends in a two-way conditional branch into
/// the predecessors that jump to it, where it does not come next, and run at least `share` times
/// as often as it (Python `duplicate_branch_tails`, `x86_duplicate_branch_tails`).
///
/// The contents of stack slots end here: late combining and block merging, which read them, have
/// run. Copying a loop header makes its values, one per slot the loop stores to, need an argument in
/// every join behind it.
pub fn duplicate_branch_tails(
    cx: &mut Context,
    function: &mut MIFunction,
    limit: usize,
    share: f64,
) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::BlocksLayouted)
    {
        return Err("x86_duplicate_branch_tails needs blocks_layouted".into());
    }
    remove_stack_contents(cx, function);
    if limit == 0 {
        return Ok(());
    }
    // The order of the copies.
    sort_incoming_edges(cx, function);
    let entry = function.entry(cx).expect("an entry block");
    let blocks = function.blocks(cx).to_vec();
    let layout = emitted_blocks(cx, function);
    let following: HashMap<BlockId, BlockId> = layout.windows(2).map(|w| (w[0], w[1])).collect();
    let forward = forwarding_blocks(cx, function);
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let frequencies =
        compute_block_frequencies(&loops, &mir_branch_probabilities(cx, function, &loops));
    let mut changed = false;
    // Each iteration can remove only its own block. The snapshot has
    // each block once, and shape checks the block's terminator directly.
    for block in blocks {
        if block == entry
            || cx.block(block).properties.landing_pad
            || cx.block(block).properties.abnormal_entry
            || cx.block(block).properties.block_address.is_some()
            || loops
                .node_to_loop
                .get(&block)
                .is_none_or(|id| loops.loops[id.0].depth == 0)
            || shape(cx, block) != Some(ControlFlow::Conditional)
            || cx.block(block).outgoing().len() != 2
            || cx
                .block(block)
                .outgoing()
                .iter()
                .any(|&edge| cx.edge(edge).dest == block)
            || !cx
                .operation(*cx.block(block).operations().last().unwrap())
                .results()
                .is_empty()
            || instruction_count(cx, block) > limit
        {
            continue;
        }
        let threshold = share * frequencies.frequency(block);
        let predecessors: Vec<(BlockId, Vec<Option<ValueId>>)> =
            jump_predecessors(cx, block, &forward)
                .into_iter()
                .filter(|(predecessor, _)| {
                    frequencies.frequency(*predecessor) >= threshold
                        // A predecessor that falls into the block saves nothing.
                        && following.get(predecessor) != Some(&block)
                })
                .collect();
        if predecessors.is_empty() || !clonable(cx, block) {
            continue;
        }
        changed = true;
        let contained = self_contained(cx, block);
        let copies: Vec<(BlockId, HashMap<ValueId, ValueId>)> = predecessors
            .iter()
            .map(|(predecessor, values)| (*predecessor, copy_into(cx, block, *predecessor, values)))
            .collect();
        if !contained {
            repair_tail_uses(cx, block, &copies);
        }
        if cx.block(block).incoming().is_empty() {
            crate::mir::unreachable::remove_blocks(cx, function, &[block]);
        }
    }
    if changed && !forward.is_empty() {
        crate::mir::unreachable::remove_unreachable_blocks(cx, function);
    }
    crate::x86::regalloc::support::localize_unallocated_arbitrary(cx, function);
    Ok(())
}
