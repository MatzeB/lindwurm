//! Rewrite the AVX and AVX2 masked move intrinsics as `llvm.masked.*` (Python's
//! `x86/isel/maskmov_intrinsics.py`).
//!
//! `llvm.x86.avx.maskload.ps.256(ptr, <8 x i32> mask)` loads lane `i` of a `<8 x float>` where
//! lane `i` of `mask` has its sign bit set and gives zero elsewhere, without touching the memory
//! of the other lanes: `llvm.masked.load(ptr, mask, zeroinitializer)` with the integer mask that
//! the masked calls read after the mask pass. A constant mask becomes the `<N x i1>` of its sign
//! bits instead, which the masked memory rewrite turns into plain or per-lane accesses. The
//! stores, `llvm.x86.avx.maskstore.ps.256(ptr, mask, data)`, are `llvm.masked.store` of `data`
//! under the same mask. The name gives the data lanes (`ps`, `pd` of AVX, `d`, `q` of AVX2) and
//! `.256` a YMM register. The masked memory rewrite (`isel/masked_memory.rs`) then keeps them for
//! `vmaskmov*` and `vpmaskmov*`, the instructions LLVM's x86 lowering selects for these
//! intrinsics.
use super::features::{FeatureAVX, FeatureAVX2};
use super::policy::X86Policy;
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{Const, build_constant};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::state::{optional_input_state, state_result};
use crate::mir::{DataValue, GenericOp, GenericProps, LlvmType, Type};

fn vector(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

/// The rule (Python's `maskmov_intrinsic_rule`).
pub fn maskmov_intrinsic_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("masked move intrinsics", move |cx, call| {
        rewrite(&policy, cx, call)
    })
    .on_callee_prefixes(&[
        "llvm.x86.avx.maskload.",
        "llvm.x86.avx.maskstore.",
        "llvm.x86.avx2.maskload.",
        "llvm.x86.avx2.maskstore.",
    ])
}

/// The parts of `name`, `llvm\.x86\.(avx2?)\.mask(load|store)\.(ps|pd|d|q)(\.256)?`: the family,
/// whether it loads, the data letters and whether it is of 256 bits.
fn parse_name(name: &str) -> Option<(&str, bool, &str, bool)> {
    let rest = name.strip_prefix("llvm.x86.")?;
    let (family, rest) = rest.split_once('.')?;
    if !matches!(family, "avx" | "avx2") {
        return None;
    }
    let (kind, rest) = rest.split_once('.')?;
    let load = match kind {
        "maskload" => true,
        "maskstore" => false,
        _ => return None,
    };
    let (letters, wide) = match rest.strip_suffix(".256") {
        Some(letters) => (letters, true),
        None => (rest, false),
    };
    matches!(letters, "ps" | "pd" | "d" | "q").then_some((family, load, letters, wide))
}

/// The sign bits of the lanes of the constant `mask`: none for a mask that is no constant
/// vector or `zeroinitializer`; a lane that is no integer (poison, undef, an expression) has
/// none set.
fn constant_signs<X>(cx: &RewriteContext<'_, X>, mask: ValueId, lanes: u64) -> Option<Vec<bool>> {
    if !matchers::matches(cx.context, mask, &[GenericOp::Constant]) {
        return None;
    }
    let op = matchers::defining_op(cx.context, mask)?;
    let GenericProps::LlvmSource(source) = matchers::generic(cx.context, op) else {
        return None;
    };
    let Some(DataValue::String(text)) = source.attributes.get("constant") else {
        return None;
    };
    let rest = text.to_str()?.strip_prefix('<')?.split_once('>')?.1.trim();
    if rest == "zeroinitializer" {
        return Some(vec![false; lanes as usize]);
    }
    if !rest.starts_with('<') {
        return None;
    }
    Some(
        (0..lanes as usize)
            .map(|lane| {
                matchers::vector_constant_lane(cx.context, mask, lane)
                    .and_then(|(_, value)| value.parse::<num_bigint::BigInt>().ok())
                    .is_some_and(|value| value < num_bigint::BigInt::from(0))
            })
            .collect(),
    )
}

/// A constant `mask`'s sign bits as `<lanes x i1>`, for the masked memory rewrite to load or
/// store plainly or lane by lane; any other mask as it is, integer lanes of the data's width as
/// the masked calls read once the mask pass has run.
fn lane_mask<X>(cx: &mut RewriteContext<'_, X>, mask: ValueId, lanes: u64) -> ValueId {
    let Some(signs) = constant_signs(cx, mask, lanes) else {
        return mask;
    };
    let text: Vec<&str> = signs
        .iter()
        .map(|&sign| if sign { "i1 true" } else { "i1 false" })
        .collect();
    build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(1), lanes),
            format!("<{}>", text.join(", ")),
        ),
    )
}

fn rewrite<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    let unknown =
        || -> ! { crate::raise::value_error(format!("Unknown masked move intrinsic {name}")) };
    let Some((family, load, letters, wide)) = parse_name(&name) else {
        unknown()
    };
    let (element, bits, mangled) = match letters {
        "ps" => (LlvmType::Float, 32, "f32"),
        "pd" => (LlvmType::Double, 64, "f64"),
        "d" => (LlvmType::Integer(32), 32, "i32"),
        _ => (LlvmType::Integer(64), 64, "i64"),
    };
    if (family == "avx") != matches!(letters, "ps" | "pd") {
        unknown();
    }
    let feature = if family == "avx2" {
        FeatureAVX2
    } else {
        FeatureAVX
    };
    if !policy.features.contains(feature) {
        crate::raise::value_error(format!("{name} requires the {family} target feature"));
    }
    let lanes = (if wide { 256 } else { 128 }) / bits;
    let data = vector(element, lanes);
    let mask_type = vector(LlvmType::Integer(bits as u32), lanes);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let signature = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
            LlvmType::Function {
                result, variadic, ..
            } => Some((*result, variadic)),
            _ => None,
        },
        _ => None,
    };
    let arguments = cx.call_arguments(call);
    let argument_types: Vec<LlvmType> = arguments.iter().map(|&a| cx.value_type(a)).collect();
    let expected = if load {
        vec![pointer.clone(), mask_type]
    } else {
        vec![pointer.clone(), mask_type, data.clone()]
    };
    let returned = if load { data.clone() } else { LlvmType::Void };
    if signature != Some((returned.clone(), false)) || argument_types != expected {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    let (address, mask) = (arguments[0], arguments[1]);
    let lane_mask = lane_mask(cx, mask, lanes);
    let lane_type = cx.value_type(lane_mask);
    let suffix = format!("v{lanes}{mangled}");
    let (masked_name, masked_type, masked_arguments) = if load {
        let zero = build_constant(
            cx.context,
            cx.function,
            &Const::Text(data.clone(), "zeroinitializer".into()),
        );
        (
            format!("llvm.masked.load.{suffix}.p0"),
            LlvmType::Function {
                result: Box::new(data.clone()),
                parameters: vec![pointer.clone(), lane_type, data.clone()],
                variadic: false,
            },
            vec![address, lane_mask, zero],
        )
    } else {
        (
            format!("llvm.masked.store.{suffix}.p0"),
            LlvmType::Function {
                result: Box::new(LlvmType::Void),
                parameters: vec![data.clone(), pointer.clone(), lane_type],
                variadic: false,
            },
            vec![arguments[2], address, lane_mask],
        )
    };
    let state = optional_input_state(cx.context, call);
    let block = cx.block_of(call);
    let replacement = cx.build_external_call(
        block,
        &masked_name,
        &masked_type,
        &masked_arguments,
        state,
        None,
    );
    if state.is_some() {
        let old = state_result(cx.context, call);
        let new = state_result(cx.context, replacement);
        cx.context.replace_uses_with(old, Some(new));
    }
    if load {
        let old = cx.result(call);
        let new = cx.result(replacement);
        cx.context.replace_uses_with(old, Some(new));
    }
    cx.context.invalidate_operation(call);
    true
}
