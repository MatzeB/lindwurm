//! Merging block arguments that carry the same value (parts of Python's `generic_rewrite.py`:
//! `_merge_offset_arguments`, `_merge_congruent_arguments`).
use super::generic_rewrite::{
    Cx, GenericExtra, constant_add, ensure_loops, signed_low_bits, value_block,
};
use super::rewrite::RewriteRule;
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, ValueId};
use crate::ir::{OperationId, ValueProducer};
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

/// What one edge passes two arguments.
enum Difference {
    /// The constant difference.
    Constant(BigInt),
    /// Their own values plus one constant, which keeps the difference.
    Keeps,
}

fn edge_value(
    cx: &RewriteContext<'_, GenericExtra>,
    edge: crate::ir::EdgeId,
    number: usize,
) -> ValueId {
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
    let (a, b) = (
        matchers::int_constant(cx.context, edge_first),
        matchers::int_constant(cx.context, edge_second),
    );
    if let (Some(a), Some(b)) = (a, b) {
        return Some(Difference::Constant(signed_low_bits(&(b - a), bits)));
    }
    if edge_first == first && edge_second == second {
        return Some(Difference::Keeps);
    }
    let (first_add, second_add) = (
        constant_add(cx, edge_first)?,
        constant_add(cx, edge_second)?,
    );
    (first_add.0 == first
        && second_add.0 == second
        && signed_low_bits(&(first_add.1 - second_add.1), bits) == BigInt::from(0))
    .then_some(Difference::Keeps)
}

/// d if `second` is always `first + d`.
fn offset(
    cx: &RewriteContext<'_, GenericExtra>,
    block: BlockId,
    first: ValueId,
    second: ValueId,
    bits: u32,
) -> Option<BigInt> {
    let (first_number, second_number) = (
        cx.context.value(first).number(),
        cx.context.value(second).number(),
    );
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
        if Some(block) == entry
            || Some(block) == exit
            || cx.context.block(block).incoming().is_empty()
        {
            continue;
        }
        let mut kept: Vec<ValueId> = Vec::new();
        for argument in cx.context.block(block).arguments().to_vec() {
            let ty = cx.context.value(argument).ty.clone();
            if !matches!(ty, crate::mir::Type::Llvm(_)) {
                continue;
            }
            let LlvmType::Integer(bits) = cx.value_type(argument) else {
                continue;
            };
            let mut merged = false;
            for &first in &kept {
                if cx.context.value(first).ty != ty {
                    continue;
                }
                let Some(distance) = offset(cx, block, first, argument, bits) else {
                    continue;
                };
                let anchor = cx.context.block(block).operations()[0];
                let number = crate::isel::generic_build::build_iconst(
                    cx.context,
                    cx.function,
                    LlvmType::Integer(bits),
                    distance,
                );
                let total = cx.build_value(
                    cx.block_of(anchor),
                    GenericOp::Add,
                    LlvmType::Integer(bits),
                    &[first, number],
                    crate::mir::generic::BinOp::new(),
                );
                let argument_number = cx.context.value(argument).number();
                let updates: Vec<ValueId> = cx
                    .context
                    .block(block)
                    .incoming()
                    .to_vec()
                    .iter()
                    .map(|&e| edge_value(cx, e, argument_number))
                    .collect();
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
fn covers(
    cx: &RewriteContext<'_, GenericExtra>,
    block: BlockId,
    kept: ValueId,
    replaced: ValueId,
) -> bool {
    let (kept_number, replaced_number) = (
        cx.context.value(kept).number(),
        cx.context.value(replaced).number(),
    );
    cx.context.block(block).incoming().iter().all(|&edge| {
        let value = edge_value(cx, edge, replaced_number);
        value == edge_value(cx, edge, kept_number)
            || matchers::is_undef_or_poison(cx.context, value)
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
            for slot in &mut kept {
                let first = *slot;
                if cx.context.value(first).ty != cx.context.value(argument).ty {
                    continue;
                }
                if covers(cx, block, first, argument) {
                    cx.context.replace_uses_with(argument, Some(first));
                    cx.context.remove_block_argument(argument);
                } else if covers(cx, block, argument, first) {
                    cx.context.replace_uses_with(first, Some(argument));
                    cx.context.remove_block_argument(first);
                    *slot = argument;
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

fn folded(
    name: GenericOp,
    bits: u32,
    operands: &[ValueId],
    cx: &RewriteContext<'_, GenericExtra>,
) -> Option<BigInt> {
    let (left, right) = (
        matchers::int_constant(cx.context, operands[0])?.clone(),
        matchers::int_constant(cx.context, operands[1])?.clone(),
    );
    let value = match name {
        GenericOp::Add => left + right,
        GenericOp::Sub => left - right,
        GenericOp::Mul => left * right,
        GenericOp::And => left & right,
        GenericOp::Or => left | right,
        GenericOp::Xor => left ^ right,
        _ => return None,
    };
    Some(signed_low_bits(&value, bits))
}

/// Whether `value` is defined outside the loop, or is a constant.
fn invariant(
    cx: &RewriteContext<'_, GenericExtra>,
    value: ValueId,
    loop_id: crate::graph::loops::LoopId,
) -> bool {
    if matchers::int_constant(cx.context, value).is_some()
        || matchers::float_constant(cx.context, value).is_some()
    {
        return true;
    }
    let loops = cx.extra.loops.as_ref().expect("the loop tree");
    let mut inner = loops.node_to_loop.get(&value_block(cx, value)).copied();
    while let Some(id) = inner {
        if id == loop_id {
            return false;
        }
        inner = loops.loops[id.0].parent;
    }
    true
}

/// An argument of the operation's block that only the operation reads and that every edge passes a
/// loop invariant, not the same one each.
fn invariant_argument(
    cx: &RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    block: BlockId,
    loop_id: crate::graph::loops::LoopId,
) -> Option<ValueId> {
    for &operand in cx.context.operation(operation).operands() {
        let argument = matchers::operand_value(cx.context, operand);
        if cx.context.value(argument).owner != ValueProducer::Block(block) {
            continue;
        }
        if !cx
            .context
            .value(argument)
            .uses()
            .iter()
            .all(|&u| cx.context.operand(u).owner == crate::ir::OperandOwner::Operation(operation))
        {
            continue;
        }
        let number = cx.context.value(argument).number();
        let mut incoming: Vec<ValueId> = Vec::new();
        for &edge in cx.context.block(block).incoming() {
            let value = edge_value(cx, edge, number);
            if !incoming.contains(&value) {
                incoming.push(value);
            }
        }
        if incoming.len() < 2 {
            continue;
        }
        if incoming.iter().all(|&v| invariant(cx, v, loop_id)) {
            return Some(argument);
        }
    }
    None
}

/// Whether every operand of `operation` can be had at the end of each edge into its block.
fn available(
    cx: &RewriteContext<'_, GenericExtra>,
    operation: OperationId,
    block: BlockId,
) -> bool {
    let operands: Vec<ValueId> = cx
        .context
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| matchers::operand_value(cx.context, o))
        .collect();
    for &value in &operands {
        if cx.context.value(value).owner == ValueProducer::Block(block) {
            continue;
        }
        if value_block(cx, value) == block {
            return false;
        }
    }
    for &edge in cx.context.block(block).incoming() {
        let source = cx.context.edge(edge).source;
        let terminator = cx.context.block(source).terminator();
        for &value in &operands {
            let mut value = value;
            if cx.context.value(value).owner == ValueProducer::Block(block) {
                value = edge_value(cx, edge, cx.context.value(value).number());
            }
            if terminator
                .is_some_and(|t| cx.context.value(value).owner == ValueProducer::Operation(t))
            {
                return false;
            }
        }
    }
    true
}

/// An operation on a block argument of loop invariants, copied into the edges that feed it: where
/// it is the only user of an argument of loop invariants, each edge gets a copy of it, computed
/// at the end of the edge's source on the values the edge brings, and the argument takes the
/// copies and the operation's place. Each path then runs one operation, which can take a spilled
/// invariant from memory, instead of a copy and the operation.
fn duplicate_over_invariant_phi(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let name = GenericOp::from_id(cx.context.opcode(operation)).expect("arithmetic");
    let Some(block) = cx.context.operation(operation).block else {
        return false;
    };
    if cx.context.block(block).incoming().is_empty() {
        return false;
    }
    ensure_loops(cx);
    let Some(&loop_id) = cx.extra.loops.as_ref().unwrap().node_to_loop.get(&block) else {
        return false;
    };
    if cx.extra.loops.as_ref().unwrap().loops[loop_id.0].depth == 0 {
        return false;
    }
    let Some(argument) = invariant_argument(cx, operation, block, loop_id) else {
        return false;
    };
    if !available(cx, operation, block) {
        return false;
    }
    let inputs: Vec<ValueId> = cx
        .context
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| matchers::operand_value(cx.context, o))
        .collect();
    let result = cx.result(operation);
    let result_type = cx.value_type(result);
    let argument_number = cx.context.value(argument).number();
    for edge in cx.context.block(block).incoming().to_vec() {
        let source = cx.context.edge(edge).source;
        let operands: Vec<ValueId> = inputs
            .iter()
            .map(|&value| {
                if cx.context.value(value).owner == ValueProducer::Block(block) {
                    edge_value(cx, edge, cx.context.value(value).number())
                } else {
                    value
                }
            })
            .collect();
        let slot = cx.context.edge(edge).operands()[argument_number];
        let folded_value = match result_type {
            LlvmType::Integer(bits) => folded(name, bits, &operands, cx),
            _ => None,
        };
        if let Some(number) = folded_value {
            let LlvmType::Integer(bits) = result_type else {
                unreachable!()
            };
            let value = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Int(LlvmType::Integer(bits), number),
            );
            cx.context.set_operand(slot, Some(value));
            continue;
        }
        let terminator = cx.context.block(source).terminator().expect("a terminator");
        let _ = terminator;
        let properties = matchers::generic(cx.context, operation).clone();
        let copy =
            crate::isel::generic_build::build(cx.context, source, name, &operands, properties);
        let copied = cx.context.add_result(
            copy,
            crate::isel::generic_build::ResultType::result_type(&result_type),
        );
        cx.context.set_operand(slot, Some(copied));
    }
    // The argument carries the operation's value now, and its name.
    let (value_name, numbered) = {
        let value = cx.context.value(result);
        (value.name.clone(), value.numbered)
    };
    cx.context.replace_uses_with(result, Some(argument));
    cx.context.invalidate_operation(operation);
    if let Some(value_name) = value_name {
        if numbered {
            cx.context.set_numbered_value_name(argument, value_name);
        } else {
            cx.context.set_value_name(argument, value_name);
        }
    }
    // An argument that an earlier copy made for the other operand goes once these copies take
    // over its last use.
    let mut seen: Vec<ValueId> = Vec::new();
    for value in inputs {
        if seen.contains(&value) {
            continue;
        }
        seen.push(value);
        if value != argument
            && cx.context.value(value).owner == ValueProducer::Block(block)
            && cx.context.value(value).uses().is_empty()
        {
            cx.context.remove_block_argument(value);
        }
    }
    true
}

pub fn rule_duplicate_over_invariant_phi() -> RewriteRule<GenericExtra> {
    RewriteRule::new(
        "R_DUPLICATE_OVER_INVARIANT_PHI",
        duplicate_over_invariant_phi,
    )
    .on_operations(&[
        GenericOp::Add,
        GenericOp::Sub,
        GenericOp::Mul,
        GenericOp::And,
        GenericOp::Or,
        GenericOp::Xor,
        GenericOp::Fadd,
        GenericOp::Fsub,
        GenericOp::Fmul,
    ])
}

/// The lanes of a constant integer vector.
fn constant_lanes(cx: &RewriteContext<'_, GenericExtra>, value: ValueId) -> Option<Vec<BigInt>> {
    if !matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        return None;
    }
    let LlvmType::Vector { count, element, .. } = cx.value_type(value) else {
        return None;
    };
    if !matches!(*element, LlvmType::Integer(_)) {
        return None;
    }
    if matchers::is_zeroinitializer(cx.context, value) {
        return Some(vec![BigInt::from(0); count as usize]);
    }
    (0..count as usize)
        .map(|lane| {
            matchers::vector_constant_lane(cx.context, value, lane)?
                .1
                .parse::<BigInt>()
                .ok()
        })
        .collect()
}

/// A constant vector of the given lanes in front of `anchor`.
fn vector_constant(
    cx: Cx<'_, '_>,
    _anchor: OperationId,
    ty: &LlvmType,
    lanes: &[BigInt],
) -> ValueId {
    let LlvmType::Vector { element, .. } = ty else {
        panic!("a vector")
    };
    let LlvmType::Integer(bits) = **element else {
        panic!("integer lanes")
    };
    let text: Vec<String> = lanes
        .iter()
        .map(|v| format!("{} {}", element.mir_text(), signed_low_bits(v, bits)))
        .collect();
    crate::isel::generic_build::build_constant(
        cx.context,
        cx.function,
        &Const::Text(ty.clone(), format!("<{}>", text.join(", "))),
    )
}

/// What each incoming edge of a vector block argument passes: constant lanes, or the argument
/// plus a constant vector (its step, as the second item); None if any edge passes something else.
fn vector_recurrence(
    cx: &RewriteContext<'_, GenericExtra>,
    argument: ValueId,
    block: BlockId,
) -> Option<Vec<(Option<Vec<BigInt>>, ValueId)>> {
    let number = cx.context.value(argument).number();
    let mut incoming = Vec::new();
    for &edge in cx.context.block(block).incoming() {
        let value = edge_value(cx, edge, number);
        if let Some(lanes) = constant_lanes(cx, value) {
            incoming.push((Some(lanes), value));
            continue;
        }
        if !matchers::matches(cx.context, value, &[GenericOp::Add]) {
            return None;
        }
        let inputs = matchers::data_inputs(cx.context, matchers::defining_op(cx.context, value)?);
        let (mut left, mut right) = (inputs[0], inputs[1]);
        if right == argument {
            (left, right) = (right, left);
        }
        if left != argument || constant_lanes(cx, right).is_none() {
            return None;
        }
        incoming.push((None, value));
    }
    Some(incoming)
}

/// Give the multiple `v * c` of a vector induction variable `v` a loop argument of its own, as
/// loop strength reduction does for scalars: where every edge into `v`'s block passes constant
/// lanes or `v` plus constant lanes, the product starts at the constants times c and steps by the
/// step times c. A gather's index `v * 16000` is then one add per iteration, rather than a
/// multiplication of qwords. Only for lanes of 32 bits or more; wrapping arithmetic makes it exact.
pub fn scale_vector_inductions(cx: Cx<'_, '_>) -> bool {
    let mut changed = false;
    let blocks = cx.blocks();
    let (entry, exit) = (blocks.first().copied(), blocks.last().copied());
    for block in blocks {
        if Some(block) == entry
            || Some(block) == exit
            || cx.context.block(block).incoming().is_empty()
        {
            continue;
        }
        for argument in cx.context.block(block).arguments().to_vec() {
            if !matches!(cx.context.value(argument).ty, crate::mir::Type::Llvm(_)) {
                continue;
            }
            let ty = cx.value_type(argument);
            let LlvmType::Vector { element, .. } = &ty else {
                continue;
            };
            let LlvmType::Integer(lane_bits) = **element else {
                continue;
            };
            if !(32..=64).contains(&lane_bits) {
                continue;
            }
            let Some(incoming) = vector_recurrence(cx, argument, block) else {
                continue;
            };
            if incoming.iter().all(|(lanes, _)| lanes.is_some()) {
                continue;
            }
            let mut scaled: Vec<(BigInt, ValueId)> = Vec::new();
            for use_ in cx.context.value(argument).uses().to_vec() {
                let crate::ir::OperandOwner::Operation(multiply) = cx.context.operand(use_).owner
                else {
                    continue;
                };
                if !cx.context.is_live(multiply)
                    || cx.context.opcode(multiply) != GenericOp::Mul.id()
                {
                    continue;
                }
                let inputs = matchers::data_inputs(cx.context, multiply);
                let (left, right) = (inputs[0], inputs[1]);
                let Some(factor) =
                    matchers::splat_int(cx.context, if left == argument { right } else { left })
                else {
                    continue;
                };
                if (left == argument) == (right == argument) {
                    continue;
                }
                let product = match scaled.iter().find(|(f, _)| *f == factor) {
                    Some(&(_, product)) => product,
                    None => {
                        let product = cx
                            .context
                            .add_argument(block, cx.context.value(argument).ty.clone());
                        let edges = cx.context.block(block).incoming().to_vec();
                        for (&edge, (lanes, value)) in edges.iter().zip(&incoming) {
                            let source = cx.context.edge(edge).source;
                            if let Some(lanes) = lanes {
                                let anchor =
                                    cx.context.block(source).terminator().expect("a terminator");
                                let scaled_lanes: Vec<BigInt> =
                                    lanes.iter().map(|v| v * &factor).collect();
                                let start = vector_constant(cx, anchor, &ty, &scaled_lanes);
                                cx.context
                                    .add_operand(crate::ir::OperandOwner::Edge(edge), Some(start));
                                continue;
                            }
                            let step_add =
                                matchers::defining_op(cx.context, *value).expect("a step");
                            let step_inputs = matchers::data_inputs(cx.context, step_add);
                            let step = if step_inputs[0] == argument {
                                step_inputs[1]
                            } else {
                                step_inputs[0]
                            };
                            let step_lanes = constant_lanes(cx, step).expect("constant lanes");
                            let scaled_lanes: Vec<BigInt> =
                                step_lanes.iter().map(|v| v * &factor).collect();
                            let step_constant = vector_constant(cx, step_add, &ty, &scaled_lanes);
                            let next = cx.build_value(
                                cx.block_of(step_add),
                                GenericOp::Add,
                                &ty,
                                &[product, step_constant],
                                crate::mir::generic::BinOp::new(),
                            );
                            cx.context
                                .add_operand(crate::ir::OperandOwner::Edge(edge), Some(next));
                        }
                        scaled.push((factor.clone(), product));
                        product
                    }
                };
                super::generic_rewrite::replace(cx, multiply, product);
                changed = true;
            }
        }
    }
    changed
}
