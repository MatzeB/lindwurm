//! Packed multiply idioms before vector legalization splits them (Python's
//! `x86/isel/integer_multiply.py`): `pmaddwd` for the sum of complementary even/odd signed word
//! products, and `pmulhw`/`pmulhuw` for the high halves of word products.
use super::features::{FeatureAVX2, Features};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::builder::{Arg, replace_pure};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::isel::vector_intrinsics::{builtin_with, eb};
use crate::mir::generic::Fields;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

fn vector_of(count: u64, bits: u32) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

/// The source of the sign extension of a shuffle of its even (`parity` 0) or odd lanes.
fn word_lanes(cx: &RewriteContext<'_, ()>, value: ValueId, lanes: u64) -> Option<(ValueId, usize)> {
    let extend = matchers::defining_op(cx.context, value)?;
    if cx.context.opcode(extend) != GenericOp::Sext.id() {
        return None;
    }
    let shuffled = matchers::data_inputs(cx.context, extend)[0];
    if cx.value_type(shuffled) != vector_of(lanes, 16) {
        return None;
    }
    let shuffle = matchers::defining_op(cx.context, shuffled)?;
    if cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let source = matchers::data_inputs(cx.context, shuffle)[0];
    if cx.value_type(source) != vector_of(2 * lanes, 16) {
        return None;
    }
    let mask = matchers::vector_mask(cx.context, shuffled)?;
    for parity in [0usize, 1] {
        let expected: Vec<Option<usize>> =
            (0..lanes as usize).map(|i| Some(2 * i + parity)).collect();
        if mask == expected {
            return Some((source, parity));
        }
    }
    None
}

fn word_product(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    lanes: u64,
) -> Option<(ValueId, ValueId, usize)> {
    let multiply = matchers::defining_op(cx.context, value)?;
    if cx.context.opcode(multiply) != GenericOp::Mul.id() {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, multiply);
    let a = word_lanes(cx, inputs[0], lanes)?;
    let b = word_lanes(cx, inputs[1], lanes)?;
    (a.1 == b.1).then_some((a.0, b.0, a.1))
}

/// Remove covered pure nodes so they no longer keep load uses alive.
fn discard_dead_products(cx: Cx<'_, '_>, mut pending: Vec<ValueId>) {
    while let Some(value) = pending.pop() {
        let Some(operation) = matchers::defining_op(cx.context, value) else {
            continue;
        };
        if !cx.context.is_live(operation)
            || ![GenericOp::Mul, GenericOp::Sext, GenericOp::ShuffleVector]
                .iter()
                .any(|o| o.id() == cx.context.opcode(operation))
            || cx
                .context
                .operation(operation)
                .results()
                .iter()
                .any(|&r| !cx.context.value(r).uses().is_empty())
        {
            continue;
        }
        pending.extend(matchers::data_inputs(cx.context, operation));
        cx.context.invalidate_operation(operation);
    }
}

/// Replace complementary even/odd signed word products with PMADDWD (whole XMM/YMM shapes only).
fn combine_word_product(cx: Cx<'_, '_>, operation: OperationId, features: &Features) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector { count, element, .. } = &ty else {
        return false;
    };
    if **element != LlvmType::Integer(32)
        || ![4, 8].contains(count)
        || (*count == 8 && !features.contains(FeatureAVX2))
    {
        return false;
    }
    let products = matchers::data_inputs(cx.context, operation);
    let (Some(a), Some(b)) = (
        word_product(cx, products[0], *count),
        word_product(cx, products[1], *count),
    ) else {
        return false;
    };
    if a.2 == b.2 || !((a.0 == b.0 && a.1 == b.1) || (a.0 == b.1 && a.1 == b.0)) {
        return false;
    }
    let name = if *count == 4 {
        "llvm.x86.sse2.pmadd.wd"
    } else {
        "llvm.x86.avx2.pmadd.wd"
    };
    let call = builtin_with(
        cx,
        operation,
        name,
        &ty,
        vec![Arg::Value(a.0), Arg::Value(a.1)],
        true,
    );
    replace_pure(cx.context, operation, &Arg::Value(call));
    discard_dead_products(cx, products);
    true
}

/// The word vectors whose extensions `product` multiplies in dword lanes, and whether both are
/// sign extensions.
fn word_factors(
    cx: &RewriteContext<'_, ()>,
    product: ValueId,
    lanes: u64,
) -> Option<(ValueId, ValueId, bool)> {
    let multiply = matchers::defining_op(cx.context, product)?;
    if cx.context.opcode(multiply) != GenericOp::Mul.id() {
        return None;
    }
    let inputs = matchers::data_inputs(cx.context, multiply);
    let first = matchers::defining_op(cx.context, inputs[0])?;
    let second = matchers::defining_op(cx.context, inputs[1])?;
    let extension = |op: OperationId| {
        [GenericOp::Sext, GenericOp::Zext]
            .iter()
            .any(|o| o.id() == cx.context.opcode(op))
    };
    if !extension(first)
        || !extension(second)
        || cx.context.opcode(first) != cx.context.opcode(second)
    {
        return None;
    }
    let (a, b) = (
        matchers::data_inputs(cx.context, first)[0],
        matchers::data_inputs(cx.context, second)[0],
    );
    let word = vector_of(lanes, 16);
    (cx.value_type(a) == word && cx.value_type(b) == word).then_some((
        a,
        b,
        cx.context.opcode(first) == GenericOp::Sext.id(),
    ))
}

/// Replace the high halves of word products, `trunc(lshr(mul(ext a, ext b), 16))` in dword lanes
/// (or `ashr`), by PMULHW for sign extensions and PMULHUW for zero extensions, and the low halves
/// of the same products by a multiply of the words.
fn combine_word_high_product(cx: Cx<'_, '_>, operation: OperationId, features: &Features) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector { count, element, .. } = &ty else {
        return false;
    };
    if **element != LlvmType::Integer(16)
        || ![8, 16].contains(count)
        || (*count == 16 && !features.contains(FeatureAVX2))
    {
        return false;
    }
    let shift_input = matchers::data_inputs(cx.context, operation)[0];
    let Some(shift) = matchers::defining_op(cx.context, shift_input) else {
        return false;
    };
    if ![GenericOp::Lshr, GenericOp::Ashr]
        .iter()
        .any(|o| o.id() == cx.context.opcode(shift))
        || cx.value_type(cx.result(shift)) != vector_of(*count, 32)
    {
        return false;
    }
    let shift_inputs = matchers::data_inputs(cx.context, shift);
    let counts = matchers::splat_int(cx.context, shift_inputs[1]);
    if counts != Some(BigInt::from(16)) {
        return false;
    }
    let Some((a, b, signed)) = word_factors(cx, shift_inputs[0], *count) else {
        return false;
    };
    let name = match (signed, *count) {
        (true, 8) => "llvm.x86.sse2.pmulh.w",
        (false, 8) => "llvm.x86.sse2.pmulhu.w",
        (true, _) => "llvm.x86.avx2.pmulh.w",
        (false, _) => "llvm.x86.avx2.pmulhu.w",
    };
    let call = builtin_with(
        cx,
        operation,
        name,
        &ty,
        vec![Arg::Value(a), Arg::Value(b)],
        true,
    );
    replace_pure(cx.context, operation, &Arg::Value(call));
    // Multiply the words themselves for the low halves of the product: PMULLW to go with PMULHW.
    let product = shift_inputs[0];
    for use_ in cx.context.value(product).uses().to_vec() {
        let crate::ir::OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            continue;
        };
        if cx.context.is_live(user)
            && cx.context.opcode(user) == GenericOp::Trunc.id()
            && cx.value_type(cx.result(user)) == ty
        {
            let low = eb(
                cx,
                user,
                GenericOp::Mul,
                &ty,
                vec![Arg::Value(a), Arg::Value(b)],
                Fields::new(),
            );
            replace_pure(cx.context, user, &Arg::Value(low));
        }
    }
    true
}

/// PMADDWD for the sums of complementary word products.
pub fn word_product_rule(features: &Features) -> RewriteRule<()> {
    let features = features.clone();
    RewriteRule::new(move |cx, op| combine_word_product(cx, op, &features))
        .on_operations(&[GenericOp::Add])
}

/// PMULHW and PMULHUW for the high halves of word products.
pub fn word_high_product_rule(features: &Features) -> RewriteRule<()> {
    let features = features.clone();
    RewriteRule::new(move |cx, op| combine_word_high_product(cx, op, &features))
        .on_operations(&[GenericOp::Trunc])
}
