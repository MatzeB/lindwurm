//! Merging block arguments that carry the same value (parts of Python's `generic_rewrite.py`:
//! `_merge_offset_arguments`, `_merge_congruent_arguments`).
use super::generic_rewrite::{Cx, GenericExtra, constant, constant_add, emit, signed_low_bits};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, ValueId};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

/// What one edge passes two arguments.
enum Difference {
    /// The constant difference.
    Constant(BigInt),
    /// Their own values plus one constant, which keeps the difference.
    Keeps,
}

fn edge_value(cx: &RewriteContext<'_, GenericExtra>, edge: crate::ir::EdgeId, number: usize) -> ValueId {
    matchers::operand_value(cx.context, cx.context.edge(edge).operands()[number])
}

fn difference(
    cx: &RewriteContext<'_, GenericExtra>,
    first: ValueId,
    second: ValueId,
    edge_first: ValueId,
    edge_second: ValueId,
    bits: u32,
) -> Option<Difference> {
    let (a, b) = (matchers::int_constant(cx.context, edge_first), matchers::int_constant(cx.context, edge_second));
    if let (Some(a), Some(b)) = (a, b) {
        return Some(Difference::Constant(signed_low_bits(&(b - a), bits)));
    }
    if edge_first == first && edge_second == second {
        return Some(Difference::Keeps);
    }
    let (first_add, second_add) = (constant_add(cx, edge_first)?, constant_add(cx, edge_second)?);
    (first_add.0 == first && second_add.0 == second && signed_low_bits(&(first_add.1 - second_add.1), bits) == BigInt::from(0))
        .then_some(Difference::Keeps)
}

/// d if `second` is always `first + d`.
fn offset(cx: &RewriteContext<'_, GenericExtra>, block: BlockId, first: ValueId, second: ValueId, bits: u32) -> Option<BigInt> {
    let (first_number, second_number) = (cx.context.value(first).number, cx.context.value(second).number);
    let mut result: Option<BigInt> = None;
    for &edge in cx.context.block(block).incoming() {
        let found = difference(
            cx,
            first,
            second,
            edge_value(cx, edge, first_number),
            edge_value(cx, edge, second_number),
            bits,
        )?;
        match found {
            Difference::Keeps => {}
            Difference::Constant(d) => {
                if result.as_ref().is_some_and(|r| *r != d) {
                    return None;
                }
                result = Some(d);
            }
        }
    }
    result
}

/// Replace a block argument that is always another of the same block plus a constant by that sum,
/// as LLVM's IndVarSimplify folds congruent induction variables: vector legalization unrolls a
/// vector induction variable `<i, i+1, i+2, i+3>` into one loop-carried argument per lane, each
/// with its own update, and the lanes become `i + k`, which fold into address displacements, or
/// past a multiplication by a stride. Wrapping arithmetic makes the sum exact. The update of the
/// replaced argument goes when nothing else reads it.
pub fn merge_offset_arguments(cx: Cx<'_, '_>) -> bool {
    let mut changed = false;
    let blocks = cx.blocks();
    let (entry, exit) = (blocks.first().copied(), blocks.last().copied());
    for block in blocks {
        if Some(block) == entry || Some(block) == exit || cx.context.block(block).incoming().is_empty() {
            continue;
        }
        let mut kept: Vec<ValueId> = Vec::new();
        for argument in cx.context.block(block).arguments().to_vec() {
            let ty = cx.context.value(argument).ty.clone();
            if !matches!(ty, crate::mir::Type::Llvm(_)) {
                continue;
            }
            let LlvmType::Integer(bits) = cx.value_type(argument) else { continue };
            let mut merged = false;
            for &first in &kept {
                if cx.context.value(first).ty != ty {
                    continue;
                }
                let Some(distance) = offset(cx, block, first, argument, bits) else { continue };
                let anchor = cx.context.block(block).operations()[0];
                let number = constant(cx, anchor, &LlvmType::Integer(bits), distance);
                let total = emit(cx, anchor, GenericOp::Add, &[first, number], &LlvmType::Integer(bits), 0, None);
                let argument_number = cx.context.value(argument).number;
                let updates: Vec<ValueId> =
                    cx.context.block(block).incoming().to_vec().iter().map(|&e| edge_value(cx, e, argument_number)).collect();
                cx.context.replace_uses_with(argument, Some(total));
                cx.context.remove_block_argument(argument);
                for update in updates {
                    if cx.context.value(update).uses().is_empty()
                        && constant_add(cx, update).is_some()
                        && let Some(producer) = matchers::defining_op(cx.context, update)
                        && cx.context.is_live(producer)
                    {
                        cx.context.invalidate_operation(producer);
                    }
                }
                if cx.context.value(total).uses().is_empty() {
                    let producer = matchers::defining_op(cx.context, total).expect("a sum");
                    cx.context.invalidate_operation(producer);
                }
                changed = true;
                merged = true;
                break;
            }
            if !merged {
                kept.push(argument);
            }
        }
    }
    changed
}

/// Whether every edge into `block` passes `replaced` what it passes `kept`, or undef or poison.
fn covers(cx: &RewriteContext<'_, GenericExtra>, block: BlockId, kept: ValueId, replaced: ValueId) -> bool {
    let (kept_number, replaced_number) = (cx.context.value(kept).number, cx.context.value(replaced).number);
    cx.context.block(block).incoming().iter().all(|&edge| {
        let value = edge_value(cx, edge, replaced_number);
        value == edge_value(cx, edge, kept_number) || matchers::is_undef_or_poison(cx.context, value)
    })
}

/// Replace a block argument by an earlier one of the same block that every incoming edge passes
/// the same value, or passes where it passes undef or poison, which may become any value. The
/// loop vectorizer's epilogue join has two: the sum for the exit, poison on the edge that cannot
/// leave, and the same sum for the unrolled loop, the row's start value on that edge. Kept apart,
/// they get two registers and a copy on each way in.
pub fn merge_congruent_arguments(cx: Cx<'_, '_>) -> bool {
    let mut changed = false;
    let blocks = cx.blocks();
    let entry = blocks.first().copied();
    for block in blocks {
        if Some(block) == entry || cx.context.block(block).incoming().is_empty() {
            continue;
        }
        let mut kept: Vec<ValueId> = Vec::new();
        for argument in cx.context.block(block).arguments().to_vec() {
            if !matches!(cx.context.value(argument).ty, crate::mir::Type::Llvm(_)) {
                continue;
            }
            let mut merged = false;
            for index in 0..kept.len() {
                let first = kept[index];
                if cx.context.value(first).ty != cx.context.value(argument).ty {
                    continue;
                }
                if covers(cx, block, first, argument) {
                    cx.context.replace_uses_with(argument, Some(first));
                    cx.context.remove_block_argument(argument);
                } else if covers(cx, block, argument, first) {
                    cx.context.replace_uses_with(first, Some(argument));
                    cx.context.remove_block_argument(first);
                    kept[index] = argument;
                } else {
                    continue;
                }
                changed = true;
                merged = true;
                break;
            }
            if !merged {
                kept.push(argument);
            }
        }
    }
    changed
}
