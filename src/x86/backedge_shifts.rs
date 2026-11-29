//! Expose hot conditional loop latches after physical register assignment (Python
//! `x86/backedge_shifts.py`).
//!
//! A split back edge may contain only a constant right shift and a jump. Moving that shift before
//! its predecessor's comparison lets ordinary block layout forward the empty edge and make the
//! comparison the latch. The exit may execute one additional shift, so this requires a strongly
//! biased back edge and proves that the shifted register is dead on the other path. Every query
//! uses the existing physical assignments.
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::ir::{BlockId, Trait, ValueProducer};
use crate::mir::{Context, MIFunction};
use crate::x86::access::value_of_operand;
use crate::x86::extension_analysis::{int_property, opcode_of};
use crate::x86::instructions::*;
use crate::x86::post_regalloc_liveness::RegisterLivenessQuery;
use crate::x86::regalloc::alloc::assigned_register;
use crate::x86::registers::{CLS_GR64, R_EFLAGS, R_RSP};

const COMPARISONS: [Opcode; 6] = [CMP32rr, CMP64rr, CMP32ri, CMP64ri32, TEST32rr, TEST64rr];

fn hoist_shift(cx: &mut Context, block: BlockId, dominators: &DominatorTree<BlockId>) -> bool {
    if cx.block(block).incoming().len() != 1 || cx.block(block).outgoing().len() != 1 {
        return false;
    }
    let operations: Vec<_> = cx
        .block(block)
        .operations()
        .iter()
        .copied()
        .filter(|&o| !cx.has_trait(o, &Trait::Unscheduled))
        .collect();
    if operations.len() != 2
        || !matches!(opcode_of(cx, operations[0]), Some(SHR32ri | SHR64ri))
        || opcode_of(cx, operations[1]) != Some(JMP_1)
    {
        return false;
    }
    let shift = operations[0];
    let results = cx.operation(shift).results().to_vec();
    if cx.operation(shift).operands().len() != 1
        || results.len() != 2
        || !cx.value(results[1]).uses().is_empty()
    {
        return false;
    }
    let width = if opcode_of(cx, shift) == Some(SHR64ri) {
        64
    } else {
        32
    };
    if int_property(cx, shift, "src2")
        .unwrap_or(0)
        .rem_euclid(width)
        == 0
    {
        return false;
    }
    let incoming = cx.block(block).incoming()[0];
    let source = cx.edge(incoming).source;
    let header = cx.edge(cx.block(block).outgoing()[0]).dest;
    if !dominators.is_reachable(source)
        || !dominators.is_reachable(header)
        || !dominators.dominates(header, source)
        || cx.block(source).outgoing().len() != 2
    {
        return false;
    }
    let Some(&branch) = cx.block(source).operations().last() else {
        return false;
    };
    if opcode_of(cx, branch) != Some(JCC_1) {
        return false;
    }
    let Some(probabilities) = crate::mir::branch_probability::successor_probabilities(cx, source)
    else {
        return false;
    };
    let slot = cx
        .block(source)
        .outgoing()
        .iter()
        .position(|&e| e == incoming)
        .expect("an edge of its source");
    if probabilities[slot] * 4 <= 3 * (1u64 << 31) {
        return false;
    }
    let source_operations = cx.block(source).operations().to_vec();
    if source_operations.len() < 2 {
        return false;
    }
    let comparison = source_operations[source_operations.len() - 2];
    if !opcode_of(cx, comparison).is_some_and(|o| COMPARISONS.contains(&o))
        || value_of_operand(cx, cx.operation(branch).operands()[0])
            != cx.operation(comparison).results()[0]
    {
        return false;
    }
    let Some(register) = assigned_register(cx, results[0]) else {
        return false;
    };
    if !CLS_GR64.contains(register) || register == R_RSP {
        return false;
    }
    let units = register.units();
    let old_input = value_of_operand(cx, cx.operation(shift).operands()[0]);
    let value = match cx.value(old_input).owner {
        ValueProducer::Block(owner) if owner == block => {
            value_of_operand(cx, cx.edge(incoming).operands()[cx.value(old_input).number])
        }
        _ => old_input,
    };
    if matches!(cx.value(value).owner, ValueProducer::Operation(o) if cx.operation(o).block == Some(block))
    {
        return false;
    }
    if assigned_register(cx, value) != Some(register) {
        return false;
    }
    let overlaps =
        |cx: &Context, v| assigned_register(cx, v).is_some_and(|r| r.units().intersects(&units));
    if cx
        .operation(comparison)
        .operands()
        .iter()
        .any(|&o| overlaps(cx, value_of_operand(cx, o)))
    {
        return false;
    }
    let other = cx.block(source).outgoing()[1 - slot];
    let other_dest = cx.edge(other).dest;
    // Retain edge-value reads and argument definitions explicitly, even when an unused argument
    // would not contribute to physical liveness.
    if cx
        .edge(other)
        .operands()
        .iter()
        .any(|&o| overlaps(cx, value_of_operand(cx, o)))
        || cx
            .block(other_dest)
            .arguments()
            .iter()
            .any(|&a| overlaps(cx, a))
    {
        return false;
    }
    let mut query = RegisterLivenessQuery::new([register]);
    let mut live = query.live_out(cx, other_dest);
    for &operation in cx.block(other_dest).operations().iter().rev() {
        live = crate::x86::edge_moves::step_backward(cx, operation, live);
        live = live.without(&live.without(&units));
    }
    if live.intersects(&units) {
        return false;
    }
    // Every comparison here replaces all arithmetic flags and reads none. The shift's flags are
    // unused, so their earlier definition cannot escape.
    debug_assert_eq!(assigned_register(cx, results[1]), Some(R_EFLAGS));
    let operand = cx.operation(shift).operands()[0];
    cx.set_operand(operand, Some(value));
    let index = cx
        .block(source)
        .operations()
        .iter()
        .position(|&o| o == comparison)
        .expect("in its block");
    cx.move_operation(shift, source, index);
    for argument in cx.block(block).arguments().to_vec().into_iter().rev() {
        if cx.value(argument).uses().is_empty() {
            cx.remove_block_argument(argument);
        }
    }
    true
}

/// Hoist only guarded edge shifts, before cached liveness is constructed (Python
/// `hoist_hot_backedge_shifts`).
pub fn hoist_hot_backedge_shifts(cx: &mut Context, function: &MIFunction) {
    let blocks = function.blocks(cx).to_vec();
    if !blocks.iter().any(|&b| {
        cx.block(b).incoming().len() == 1
            && cx.block(b).outgoing().len() == 1
            && cx
                .block(b)
                .operations()
                .iter()
                .any(|&o| matches!(opcode_of(cx, o), Some(SHR32ri | SHR64ri)))
    }) {
        return;
    }
    let Some(entry) = function.entry(cx) else {
        return;
    };
    let dominators = compute_dominator_tree(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    for block in blocks {
        hoist_shift(cx, block, &dominators);
    }
}
