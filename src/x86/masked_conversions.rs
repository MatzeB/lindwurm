//! Bring the AVX-512 masked conversion intrinsics to the one form selection takes: all lanes, in
//! the current rounding mode (Python's `x86/isel/masked_conversions.py`).
//!
//! `llvm.x86.avx512.mask.cvtps2dq.512(a, src, mask, rounding)` converts the `float` lanes of `a`
//! to i32 lanes where the i16 `mask` has their bit set and keeps `src`'s elsewhere, rounding as
//! `rounding` says: 4 in the current mode, 8 to nearest (the default mode, which code is compiled
//! for: `fpext` and the others assume it too), 9 down, 10 up, 11 towards zero, the last three
//! suppressing exceptions. That is
//!
//! ```text
//!     %r = call @llvm.x86.avx512.mask.cvtps2dq.512(round(a), poison, -1, 4)
//!     select (bitcast mask to <16 x i1>), %r, src
//! ```
//!
//! with `round` `llvm.floor`, `llvm.ceil` or `llvm.trunc` for 9, 10 and 11, whose result converts
//! exactly; the select goes where the mask has a clear bit. Selection takes that form as
//! `vcvtps2dq` of a ZMM register (`select/simd.rs`), and a graph without ZMM pieces as two
//! `llvm.x86.avx.cvt.ps2dq.256` (`x86/wide_intrinsics.rs`), as Clang's `_mm512_cvtps_epi32()` and
//! `_mm512_cvt_roundps_epi32()` call it.
//!
//! `llvm.x86.avx512bf16.mask.cvtneps2bf16.128(a, src, mask)`, which Clang emits for
//! `_mm_cvtneps_pbh()` too, becomes `llvm.x86.vcvtneps2bf16128(a)` and the select of its four low
//! lanes; the four high ones are zero in either.
use num_bigint::BigInt;

use super::features::FeatureAVX512;
use super::policy::X86Policy;
use super::simd_intrinsics::{
    classifications, masked_conversion_rounds, masked_conversions, simd_intrinsic,
};
use crate::ir::{OperandId, OperandOwner, OperationId, ValueId};
use crate::isel::generic_build::{Const, build_constant, build_iconst, build_poison, build_splat};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::Context;
use crate::mir::generic::{Cast, Plain, Select};
use crate::mir::{GenericOp, LlvmType, Type};

/// The current mode, and to nearest, which is the current mode.
const CURRENT: i64 = 4;
const NEAREST: i64 = 8;
/// The exact conversion, which becomes an `fpext`.
const EXTEND: &str = "llvm.x86.avx512.mask.cvtps2pd.512";

fn vector(element: LlvmType, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    }
}

/// The rounding intrinsic of static rounding `rounding`, 9 to 11.
fn rounding_intrinsic(rounding: i64) -> Option<&'static str> {
    match rounding {
        9 => Some("llvm.floor"),
        10 => Some("llvm.ceil"),
        11 => Some("llvm.trunc"),
        _ => None,
    }
}

/// The rule (Python's `masked_conversion_rule`), for the masked conversions of
/// `simd_intrinsics.rs`: those with a pass-through and a mask after the source.
pub fn masked_conversion_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("masked conversions", move |cx, call| {
        rewrite(&policy, cx, call)
    })
    .on_callees(&masked_conversions())
}

const NARROW_MASKED: &str = "llvm.x86.avx512bf16.mask.cvtneps2bf16.128";
const NARROW: &str = "llvm.x86.vcvtneps2bf16128";

/// The rule for the masked `vcvtneps2bf16` of 128 bits (Python's `narrow_masked_bfloat_rule`).
pub fn narrow_masked_bfloat_rule<X: 'static>() -> RewriteRule<X> {
    RewriteRule::new("_narrow_bfloat", |cx, call| narrow_bfloat(cx, call))
        .on_callees(&[NARROW_MASKED])
}

/// `llvm.x86.avx512.fpclass.ps.512` for the `Classify` intrinsic of the `mask` family.
fn classify_name(name: &str) -> String {
    name.replace(".mask.", ".")
}

/// The rule for `llvm.x86.avx512.fpclass.*` (Python's `classify_rule`).
pub fn classify_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    let names: Vec<String> = classifications().into_iter().map(classify_name).collect();
    let names: Vec<&str> = names.iter().map(String::as_str).collect();
    RewriteRule::new("_classify", move |cx, call| classify(&policy, cx, call)).on_callees(&names)
}

/// `llvm.x86.avx512.fpclass.*` as the i1 lanes of the integer VFPCLASS gives.
fn classify<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    let classifications = classifications();
    let masked = classifications
        .into_iter()
        .find(|masked| classify_name(masked) == name)
        .expect("a classification");
    let intrinsic = simd_intrinsic(masked).expect("a classification");
    if !intrinsic.supported(&policy.features) {
        crate::raise::value_error(format!(
            "{name} requires the {} target feature",
            intrinsic.spelling
        ));
    }
    let LlvmType::Vector { count, .. } = intrinsic.arguments[0] else {
        unreachable!("a vector");
    };
    let signature = |result: LlvmType| LlvmType::Function {
        result: Box::new(result),
        parameters: intrinsic.arguments.clone(),
        variadic: false,
    };
    let function_type = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type != Some(signature(vector(LlvmType::Integer(1), count))) {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    let block = cx.block_of(call);
    let arguments = cx.call_arguments(call);
    let classified = cx.build_external_call(
        block,
        masked,
        &signature(intrinsic.result.clone()),
        &arguments,
        None,
        Some(crate::isel::call_state::unordered_attributes()),
    );
    let bits = cx.result(classified);
    let result = cx.result(call);
    for use_ in cx.context.value(result).uses().to_vec() {
        if let Some(integer) = integer_of(cx, use_, count) {
            replace_pure(cx.context, integer, bits);
        }
    }
    let lanes = mask_lanes(cx, call, bits, count);
    replace_pure(cx.context, call, lanes);
    true
}

/// The `bitcast` to an integer of the i1 `lanes` that `use_` reads, or of eight with zeros above
/// them, as Clang widens two or four for a `__mmask8`: the bits that VFPCLASS gives already.
fn integer_of<X>(cx: &RewriteContext<'_, X>, use_: OperandId, lanes: u64) -> Option<OperationId> {
    let context = &*cx.context;
    let reader_of = |use_: OperandId| match context.operand(use_).owner {
        OperandOwner::Operation(reader) => Some(reader),
        OperandOwner::Edge(_) => None,
    };
    let mut reader = reader_of(use_)?;
    if lanes < 8 {
        if context.opcode(reader) != GenericOp::ShuffleVector.id()
            || context.operation(reader).operands()[0] != use_
        {
            return None;
        }
        let widened = context.operation(reader).results()[0];
        let order = matchers::vector_mask(context, widened)?;
        let zeros = matchers::data_inputs(context, reader)[1];
        let expected = order.iter().enumerate().all(|(at, &lane)| {
            if (at as u64) < lanes {
                lane == Some(at)
            } else {
                lane.is_some_and(|lane| lane >= lanes as usize)
            }
        });
        if order.len() != 8 || !expected || !matchers::is_zeroinitializer(context, zeros) {
            return None;
        }
        let &[only] = context.value(widened).uses() else {
            return None;
        };
        reader = reader_of(only)?;
    }
    (context.opcode(reader) == GenericOp::Bitcast.id()
        && matchers::value_type(context, context.operation(reader).results()[0])
            == LlvmType::Integer(8.max(lanes as u32)))
    .then_some(reader)
}

/// The low `count` bits of the integer `mask` as i1 lanes.
fn mask_lanes<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    mask: ValueId,
    count: u64,
) -> ValueId {
    let block = cx.block_of(call);
    let LlvmType::Integer(bits) = cx.value_type(mask) else {
        unreachable!("an integer mask");
    };
    let ty = vector(LlvmType::Integer(1), u64::from(bits));
    let lanes = cx.build_value(block, GenericOp::Bitcast, &ty, &[mask], Cast::new());
    if u64::from(bits) == count {
        return lanes;
    }
    let above = build_poison(cx.context, cx.function, &ty);
    let indices: Vec<String> = (0..count).map(|i| format!("i32 {i}")).collect();
    let order = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32), count),
            format!("<{}>", indices.join(", ")),
        ),
    );
    cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector(LlvmType::Integer(1), count),
        &[lanes, above, order],
        Plain,
    )
}

/// `vcvtneps2bf16` of four lanes under a mask `<4 x i1>`.
fn narrow_bfloat<X>(cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let intrinsic = simd_intrinsic(NARROW).expect("the conversion of 128 bits");
    let result_type = intrinsic.result.clone();
    let masks = vector(LlvmType::Integer(1), 4);
    let mut parameters = intrinsic.arguments.clone();
    parameters.extend([result_type.clone(), masks.clone()]);
    let expected = LlvmType::Function {
        result: Box::new(result_type.clone()),
        parameters,
        variadic: false,
    };
    let function_type = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type.as_ref() != Some(&expected) {
        crate::raise::value_error(format!("Invalid signature for {NARROW_MASKED}"));
    }
    let arguments = cx.call_arguments(call);
    let (source, passthru, mask) = (arguments[0], arguments[1], arguments[2]);
    let block = cx.block_of(call);
    let signature = LlvmType::Function {
        result: Box::new(result_type.clone()),
        parameters: intrinsic.arguments.clone(),
        variadic: false,
    };
    let converted = cx.build_external_call(
        block,
        NARROW,
        &signature,
        &[source],
        None,
        Some(crate::isel::call_state::unordered_attributes()),
    );
    let converted = cx.result(converted);
    let ones = build_splat(cx.context, cx.function, &masks, 1);
    let indices: Vec<String> = (0..8).map(|i| format!("i32 {i}")).collect();
    let order = build_constant(
        cx.context,
        cx.function,
        &Const::Text(
            vector(LlvmType::Integer(32), 8),
            format!("<{}>", indices.join(", ")),
        ),
    );
    let lanes = cx.build_value(
        block,
        GenericOp::ShuffleVector,
        vector(LlvmType::Integer(1), 8),
        &[mask, ones, order],
        Plain,
    );
    let selected = cx.build_value(
        block,
        GenericOp::Select,
        &result_type,
        &[lanes, converted, passthru],
        Select::new(),
    );
    replace_pure(cx.context, call, selected);
    true
}

/// Whether `call` converts all lanes in the current rounding mode.
pub fn canonical_conversion(context: &Context, call: OperationId) -> bool {
    let arguments = matchers::call_arguments(context, call);
    matchers::int_constant(context, arguments[2]) == Some(&BigInt::from(-1))
        && arguments[3..]
            .iter()
            .all(|&value| matchers::int_constant(context, value) == Some(&BigInt::from(CURRENT)))
}

fn int_constant<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<i64> {
    matchers::int_constant(cx.context, value).and_then(num_traits::ToPrimitive::to_i64)
}

fn rewrite<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    if !policy.features.contains(FeatureAVX512) {
        crate::raise::value_error(format!("{name} requires the avx512f target feature"));
    }
    let intrinsic = simd_intrinsic(&name).expect("a masked conversion");
    let expected = LlvmType::Function {
        result: Box::new(intrinsic.result.clone()),
        parameters: intrinsic.arguments.clone(),
        variadic: false,
    };
    let function_type = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type.as_ref() != Some(&expected) {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    if name == EXTEND {
        return extend(cx, call);
    }
    if canonical_conversion(cx.context, call) {
        return false;
    }
    let arguments = cx.call_arguments(call);
    let (mut source, passthru, mask) = (arguments[0], arguments[1], arguments[2]);
    let rounding_values = arguments[3..].to_vec();
    let source_type = intrinsic.arguments[0].clone();
    let result_type = intrinsic.result.clone();
    let mask_type = intrinsic.arguments[2].clone();
    let rounding = match rounding_values.first() {
        Some(&value) => int_constant(cx, value),
        None => Some(CURRENT),
    };
    let rounds = masked_conversion_rounds(&name);
    let rounding = match rounding {
        Some(value)
            if value == CURRENT
                || value == NEAREST
                || (rounds && rounding_intrinsic(value).is_some()) =>
        {
            value
        }
        _ => crate::raise::value_error(format!(
            "{name} needs a constant rounding of 4 or 8{}",
            if rounds { " to 11" } else { "" }
        )),
    };
    let block = cx.block_of(call);
    if let Some(intrinsic) = rounding_intrinsic(rounding) {
        let LlvmType::Vector { count, element, .. } = &source_type else {
            unreachable!("a vector");
        };
        let element = if **element == LlvmType::Float {
            "f32"
        } else {
            "f64"
        };
        let signature = LlvmType::Function {
            result: Box::new(source_type.clone()),
            parameters: vec![source_type.clone()],
            variadic: false,
        };
        let rounded = cx.build_external_call(
            block,
            &format!("{intrinsic}.v{count}{element}"),
            &signature,
            &[source],
            None,
            Some(crate::isel::call_state::unordered_attributes()),
        );
        source = cx.result(rounded);
    }
    let mut canonical = vec![
        source,
        build_poison(cx.context, cx.function, &result_type),
        build_iconst(cx.context, cx.function, mask_type, -1),
    ];
    for _ in &rounding_values {
        canonical.push(build_iconst(
            cx.context,
            cx.function,
            LlvmType::Integer(32),
            CURRENT,
        ));
    }
    let operands = cx.context.operation(call).operands().to_vec();
    for (operand, value) in operands.into_iter().zip(canonical) {
        cx.context.set_operand(operand, Some(value));
    }
    if matchers::int_constant(cx.context, mask) == Some(&BigInt::from(-1)) {
        return true;
    }
    let converted = cx.result(call);
    let LlvmType::Vector {
        count: converted_lanes,
        ..
    } = source_type
    else {
        unreachable!("a vector");
    };
    let select = select(cx, call, converted, mask, passthru, converted_lanes);
    cx.context.replace_uses_with(converted, Some(select));
    let select_operation = matchers::defining_op(cx.context, select).expect("the select");
    let operand = cx.context.operation(select_operation).operands()[1];
    cx.context.set_operand(operand, Some(converted));
    true
}

/// `cvtps2pd` is exact, so its rounding does not matter: an `fpext`.
fn extend<X>(cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let arguments = cx.call_arguments(call);
    let (source, passthru, mask, rounding) =
        (arguments[0], arguments[1], arguments[2], arguments[3]);
    if !matches!(int_constant(cx, rounding), Some(CURRENT | NEAREST)) {
        crate::raise::value_error(format!("{EXTEND} needs a constant rounding of 4 or 8"));
    }
    let result_type = cx.value_type(passthru);
    let block = cx.block_of(call);
    let mut value = cx.build_value(
        block,
        GenericOp::Fpext,
        &result_type,
        &[source],
        Cast::new(),
    );
    if matchers::int_constant(cx.context, mask) != Some(&BigInt::from(-1)) {
        value = select(cx, call, value, mask, passthru, u64::MAX);
    }
    replace_pure(cx.context, call, value);
    true
}

/// `value` where `mask` has a lane's bit set, `passthru` elsewhere. Only the low `converted` lanes
/// are under the mask, where there are fewer than lanes: those above, zero in `value`, are zero.
fn select<X>(
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    value: ValueId,
    mask: ValueId,
    passthru: ValueId,
    converted: u64,
) -> ValueId {
    let block = cx.block_of(call);
    let result_type = cx.value_type(value);
    let LlvmType::Vector { count, .. } = result_type else {
        unreachable!("a vector");
    };
    let LlvmType::Integer(mask_bits) = cx.value_type(mask) else {
        unreachable!("an integer mask");
    };
    let mut lanes = cx.build_value(
        block,
        GenericOp::Bitcast,
        vector(LlvmType::Integer(1), u64::from(mask_bits)),
        &[mask],
        Cast::new(),
    );
    let converted = converted.min(count);
    if u64::from(mask_bits) != count || converted != count {
        // An i8 mask of two or four lanes: its low bits. Above them, set.
        let lanes_type = cx.value_type(lanes);
        let above = if converted == count {
            build_poison(cx.context, cx.function, &lanes_type)
        } else {
            build_splat(cx.context, cx.function, &lanes_type, 1)
        };
        let indices: Vec<String> = (0..count)
            .map(|i| {
                if i < converted {
                    i
                } else {
                    u64::from(mask_bits)
                }
            })
            .map(|i| format!("i32 {i}"))
            .collect();
        let order = build_constant(
            cx.context,
            cx.function,
            &Const::Text(
                vector(LlvmType::Integer(32), count),
                format!("<{}>", indices.join(", ")),
            ),
        );
        lanes = cx.build_value(
            block,
            GenericOp::ShuffleVector,
            vector(LlvmType::Integer(1), count),
            &[lanes, above, order],
            Plain,
        );
    }
    cx.build_value(
        block,
        GenericOp::Select,
        &result_type,
        &[lanes, value, passthru],
        Select::new(),
    )
}
