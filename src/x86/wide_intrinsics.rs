//! Split lane-independent ZMM intrinsics into two YMM operations (Python
//! `x86/isel/wide_intrinsics.py`).
//!
//! `llvm.x86.pclmulqdq.512` and `llvm.x86.avx512.pternlog.{d,q}.512` become two `.256` calls on
//! the halves of their operands, whose results a shuffle joins: on a target without ZMM registers
//! in vector legalization (`zmm_registers()`) before legalization (`split_wide_intrinsic_rule()`),
//! and on one with them for a graph that takes narrower pieces (`narrow_target_intrinsics()` in
//! `x86/vector_zmm.rs`), which calls `split_wide_intrinsic()`.

use std::cell::RefCell;
use std::rc::Rc;

use super::features::{Feature, FeatureAVX512, FeatureVLX, FeatureVPCLMULQDQ, Features};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::{Const, ResultType, build, build_constant, build_poison};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::matchers;
use crate::isel::rewrite::{RewriteContext, RewriteRule};
use crate::mir::generic::Plain;
use crate::mir::state::{optional_input_state, state_result};
use crate::mir::{GenericOp, GenericProps, LlvmType, Type};

/// Intrinsics with N vector operands and an immediate unchanged by the split: lane bits, vector
/// operands, immediate bits, and the feature of the YMM form and its spelling.
pub const WIDE_INTRINSICS: [(&str, u32, usize, u32, Feature, &str); 3] = [
    (
        "llvm.x86.pclmulqdq.512",
        64,
        2,
        8,
        FeatureVPCLMULQDQ,
        "vpclmulqdq",
    ),
    (
        "llvm.x86.avx512.pternlog.d.512",
        32,
        3,
        32,
        FeatureVLX,
        "avx512vl",
    ),
    (
        "llvm.x86.avx512.pternlog.q.512",
        64,
        3,
        32,
        FeatureVLX,
        "avx512vl",
    ),
];

/// Register-only intrinsics that can share a block's read state (Python
/// `parallel_wide_intrinsics`).
pub fn parallel_wide_intrinsics(features: &Features) -> Vec<&'static str> {
    WIDE_INTRINSICS
        .iter()
        .filter(|&&(_, _, _, _, feature, _)| {
            features.contains(FeatureAVX512) && features.contains(feature)
        })
        .map(|&(name, ..)| name)
        .collect()
}

fn vector(bits: u32, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

fn shuffle(
    cx: &mut RewriteContext<'_, ()>,
    block: BlockId,
    sources: (ValueId, ValueId),
    ty: &LlvmType,
    count: u64,
    start: u64,
) -> ValueId {
    let lanes: Vec<String> = (start..start + count).map(|i| format!("i32 {i}")).collect();
    let mask = build_constant(
        cx.context,
        cx.function,
        &Const::Text(vector(32, count), format!("<{}>", lanes.join(", "))),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        ty,
        &[sources.0, sources.1, mask],
        Plain,
    )
}

/// Whether `name` is one of `WIDE_INTRINSICS`.
pub fn is_wide_intrinsic(name: &str) -> bool {
    WIDE_INTRINSICS.iter().any(|(n, ..)| *n == name)
}

fn split_intrinsic(
    policy: &super::policy::X86Policy,
    refused: &RefCell<Option<String>>,
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
) -> bool {
    if super::vector_policy::zmm_registers(policy) {
        // Kept whole, or split by vector legalization where their graph takes narrower pieces.
        return false;
    }
    match split_wide_intrinsic(cx, &policy.features, call) {
        Ok(()) => true,
        Err(message) => {
            refused.borrow_mut().get_or_insert(message);
            false
        }
    }
}

/// Replace the 512-bit `call` of `WIDE_INTRINSICS` by two of 256 bits.
pub fn split_wide_intrinsic(
    cx: &mut RewriteContext<'_, ()>,
    features: &Features,
    call: OperationId,
) -> Result<(), String> {
    let name = cx.callee_name(call).unwrap_or_default();
    let &(_, bits, arity, imm_bits, feature, spelling) = WIDE_INTRINSICS
        .iter()
        .find(|(n, ..)| *n == name)
        .expect("a wide intrinsic");
    let lanes = 512 / bits as u64;
    let wide = vector(bits, lanes);
    let half = vector(bits, lanes / 2);
    let imm = LlvmType::Integer(imm_bits);
    let signature = |ty: &LlvmType| LlvmType::Function {
        result: Box::new(ty.clone()),
        parameters: std::iter::repeat_n(ty.clone(), arity)
            .chain([imm.clone()])
            .collect(),
        variadic: false,
    };
    let arguments = matchers::call_arguments(cx.context, call);
    let view = matchers::call_view(cx.context, call).expect("a call");
    let function_type = match view.function_type {
        Type::Llvm(text) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type != Some(signature(&wide))
        || arguments.len() != arity + 1
        || matchers::int_constant(cx.context, arguments[arity]).is_none()
        || !view.bundles.is_empty()
    {
        return Err(format!("Invalid vector intrinsic: {name}"));
    }
    if !features.contains(FeatureAVX512) || !features.contains(feature) {
        return Err(format!(
            "{name} split lowering requires avx512f and {spelling}"
        ));
    }
    let (vectors, selector) = (&arguments[..arity], arguments[arity]);
    let block = cx.block_of(call);
    let poison = build_poison(cx.context, cx.function, &wide);
    let mut state = optional_input_state(cx.context, call);
    let mut properties = matchers::generic(cx.context, call).clone();
    if let GenericProps::BuiltinCall(record) = &mut properties {
        record.callee_name = format!("{}.256", name.strip_suffix(".512").unwrap_or(&name));
        record.function_type = Type::Llvm(signature(&half).mir_text());
    }

    let mut halves = Vec::new();
    for start in [0, lanes / 2] {
        let mut operands: Vec<ValueId> = vectors
            .iter()
            .map(|&v| shuffle(cx, block, (v, poison), &half, lanes / 2, start))
            .collect();
        operands.push(selector);
        if let Some(input) = state {
            operands.push(input);
        }
        let piece = build(
            cx.context,
            block,
            GenericOp::BuiltinCall,
            &operands,
            properties.clone(),
        );
        halves.push(cx.context.add_result(piece, (&half).result_type()));
        if state.is_some() {
            state = Some(cx.context.add_result(piece, Type::State));
        }
    }
    let combined = shuffle(cx, block, (halves[0], halves[1]), &wide, lanes, 0);
    if let Some(state) = state {
        let old = state_result(cx.context, call);
        cx.context.replace_uses_with(old, Some(state));
    }
    replace_pure(cx.context, call, combined);
    Ok(())
}

/// The rule splitting the ZMM forms (Python `split_wide_intrinsic_rule`); a refusal leaves its
/// message in `refused`.
pub fn split_wide_intrinsic_rule(
    policy: super::policy::X86Policy,
    refused: Rc<RefCell<Option<String>>>,
) -> RewriteRule<()> {
    let names: Vec<&str> = WIDE_INTRINSICS.iter().map(|(name, ..)| *name).collect();
    RewriteRule::new("split_intrinsic", move |cx, call| {
        split_intrinsic(&policy, &refused, cx, call)
    })
    .on_callees(&names)
}
