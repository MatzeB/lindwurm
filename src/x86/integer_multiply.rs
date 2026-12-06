//! Packed multiply idioms before vector legalization splits them (Python's
//! `x86/isel/integer_multiply.py`): `pmaddwd` for the sum of complementary even/odd signed word
//! products, and `pmulhw`/`pmulhuw` for the high halves of word products.
use super::features::{FeatureAVX2, FeatureBWI, Features};
use super::vector_policy::zmm_registers;
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{Const, build_constant, build_poison};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::isel::vector_intrinsics::builtin_with;
use crate::mir::generic::Plain;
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

/// The PMADDWD intrinsics by the dword lanes of their result (Python's `PMADD_INTRINSICS`).
pub const PMADD_INTRINSICS: [(&str, u64); 3] = [
    ("llvm.x86.sse2.pmadd.wd", 4),
    ("llvm.x86.avx2.pmadd.wd", 8),
    ("llvm.x86.avx512.pmaddw.d.512", 16),
];

/// The dword lanes of the PMADDWD intrinsic `name`.
pub fn pmadd_lanes(name: &str) -> Option<u64> {
    PMADD_INTRINSICS
        .iter()
        .find(|(n, _)| *n == name)
        .map(|&(_, lanes)| lanes)
}

/// The dword lanes of the widest PMADDWD of the target: that of ZMM registers where vector
/// legalization uses them, of YMM ones with AVX2.
fn widest_pmadd(policy: &super::policy::X86Policy) -> u64 {
    if policy.features.contains(FeatureBWI) && zmm_registers(policy) {
        16
    } else if policy.features.contains(FeatureAVX2) {
        8
    } else {
        4
    }
}

/// The mask of a shuffle that takes `lanes`, an `<N x i32>` constant.
fn lanes_mask(cx: Cx<'_, '_>, lanes: std::ops::Range<u64>) -> ValueId {
    let indices: Vec<String> = lanes.clone().map(|i| format!("i32 {i}")).collect();
    let constant = Const::Text(
        vector_of(lanes.end - lanes.start, 32),
        format!("<{}>", indices.join(", ")),
    );
    build_constant(cx.context, cx.function, &constant)
}

/// The lower or upper half of the lanes of `value`, by a shuffle.
fn half(cx: Cx<'_, '_>, anchor: OperationId, value: ValueId, upper: bool) -> ValueId {
    let ty = cx.value_type(value);
    let LlvmType::Vector { count, element, .. } = &ty else {
        panic!("a vector")
    };
    let half = count / 2;
    let start = if upper { half } else { 0 };
    let half_type = LlvmType::Vector {
        count: half,
        scalable: false,
        element: element.clone(),
    };
    let poison = build_poison(cx.context, cx.function, &ty);
    let mask = lanes_mask(cx, start..start + half);
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::ShuffleVector,
        &half_type,
        &[value, poison, mask],
        Plain,
    )
}

/// The lanes of `low`, then those of `high`, by a shuffle.
fn joined(cx: Cx<'_, '_>, anchor: OperationId, low: ValueId, high: ValueId) -> ValueId {
    let LlvmType::Vector { count, element, .. } = cx.value_type(low) else {
        panic!("a vector")
    };
    let lanes = 2 * count;
    let ty = LlvmType::Vector {
        count: lanes,
        scalable: false,
        element,
    };
    let mask = lanes_mask(cx, 0..lanes);
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::ShuffleVector,
        &ty,
        &[low, high, mask],
        Plain,
    )
}

/// PMADDWD of the words `a` and `b` into `lanes` dwords: one intrinsic of at most `widest` lanes,
/// or the halves of wider ones joined.
fn pmadd(
    cx: Cx<'_, '_>,
    anchor: OperationId,
    a: ValueId,
    b: ValueId,
    lanes: u64,
    widest: u64,
) -> ValueId {
    if lanes <= widest {
        let name = PMADD_INTRINSICS
            .iter()
            .find(|&&(_, l)| l == lanes)
            .expect("a PMADDWD of these lanes")
            .0;
        return builtin_with(cx, anchor, name, &vector_of(lanes, 32), vec![a, b], true);
    }
    let mut halves = Vec::new();
    for upper in [false, true] {
        let (a, b) = (half(cx, anchor, a, upper), half(cx, anchor, b, upper));
        halves.push(pmadd(cx, anchor, a, b, lanes / 2, widest));
    }
    joined(cx, anchor, halves[0], halves[1])
}

/// Replace complementary even/odd signed word products with PMADDWD.
///
/// Whole XMM, YMM and ZMM shapes are matched, wider ones in pieces of the widest form the target
/// has (`widest_pmadd()`), as LLVM's `matchPMADDWD_2()` splits them. Unsupported shapes and zero
/// extensions retain their original arithmetic and legalization.
fn combine_word_product(cx: Cx<'_, '_>, operation: OperationId, widest: u64) -> bool {
    let ty = cx.value_type(cx.result(operation));
    let LlvmType::Vector { count, element, .. } = &ty else {
        return false;
    };
    if **element != LlvmType::Integer(32) || *count < 4 || !count.is_power_of_two() {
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
    let call = pmadd(cx, operation, a.0, a.1, *count, widest);
    replace_pure(cx.context, operation, call);
    discard_dead_products(cx, products);
    true
}

/// Split a PMADDWD intrinsic of more than `widest` dword lanes into intrinsics of `widest`, the
/// pieces of its operands in and those of its result joined: for a graph that vector legalization
/// gives narrower pieces than the intrinsic's vectors, which a target intrinsic must not have
/// (`narrow_target_intrinsics()` in `x86/vector_zmm.rs`).
pub fn narrow_word_intrinsic(cx: Cx<'_, '_>, operation: OperationId, widest: u64) -> bool {
    let name = cx.callee_name(operation).unwrap_or_default();
    let Some(lanes) = pmadd_lanes(&name) else {
        return false;
    };
    if lanes <= widest {
        return false;
    }
    let arguments = cx.call_arguments(operation);
    let replacement = pmadd(cx, operation, arguments[0], arguments[1], lanes, widest);
    replace_pure(cx.context, operation, replacement);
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
    let call = builtin_with(cx, operation, name, &ty, vec![a, b], true);
    replace_pure(cx.context, operation, call);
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
            let low = cx.build_value(
                cx.block_of(user),
                GenericOp::Mul,
                &ty,
                &[a, b],
                crate::mir::generic::BinOp::new(),
            );
            replace_pure(cx.context, user, low);
        }
    }
    true
}

/// PMADDWD for the sums of complementary word products.
pub fn word_product_rule(policy: &super::policy::X86Policy) -> RewriteRule<()> {
    let widest = widest_pmadd(policy);
    RewriteRule::new("combine_word_product", move |cx, op| {
        combine_word_product(cx, op, widest)
    })
    .on_operations(&[GenericOp::Add])
}

/// PMULHW and PMULHUW for the high halves of word products.
pub fn word_high_product_rule(features: &Features) -> RewriteRule<()> {
    let features = features.clone();
    RewriteRule::new("combine_word_high_product", move |cx, op| {
        combine_word_high_product(cx, op, &features)
    })
    .on_operations(&[GenericOp::Trunc])
}
