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
use num_bigint::BigInt;

use super::features::FeatureAVX512;
use super::policy::X86Policy;
use crate::ir::OperationId;
use crate::isel::generic_build::{build_iconst, build_poison};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::Context;
use crate::mir::generic::{Cast, Select};
use crate::mir::{GenericOp, LlvmType, Type};

/// The current mode, and to nearest, which is the current mode.
const CURRENT: i64 = 4;
const NEAREST: i64 = 8;

fn floats() -> LlvmType {
    vector(LlvmType::Float, 16)
}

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
        9 => Some("llvm.floor.v16f32"),
        10 => Some("llvm.ceil.v16f32"),
        11 => Some("llvm.trunc.v16f32"),
        _ => None,
    }
}

/// The source and result lanes of conversion `name`, and whether it rounds: VCVTPH2PS is exact,
/// its rounding argument only suppresses exceptions (8).
fn conversion(name: &str) -> Option<(LlvmType, LlvmType, bool)> {
    match name {
        "llvm.x86.avx512.mask.cvtps2dq.512" => {
            Some((floats(), vector(LlvmType::Integer(32), 16), true))
        }
        "llvm.x86.avx512.mask.vcvtph2ps.512" => {
            Some((vector(LlvmType::Integer(16), 16), floats(), false))
        }
        _ => None,
    }
}

/// The rule (Python's `masked_conversion_rule`).
pub fn masked_conversion_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("masked conversions", move |cx, call| {
        rewrite(&policy, cx, call)
    })
    .on_callees(&[
        "llvm.x86.avx512.mask.cvtps2dq.512",
        "llvm.x86.avx512.mask.vcvtph2ps.512",
    ])
}

/// Whether `call` converts all lanes in the current rounding mode.
pub fn canonical_conversion(context: &Context, call: OperationId) -> bool {
    let arguments = matchers::call_arguments(context, call);
    matchers::int_constant(context, arguments[2]) == Some(&BigInt::from(-1))
        && matchers::int_constant(context, arguments[3]) == Some(&BigInt::from(CURRENT))
}

fn rewrite<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    if !policy.features.contains(FeatureAVX512) {
        crate::raise::value_error(format!("{name} requires the avx512f target feature"));
    }
    let (source_type, result_type, rounds) = conversion(&name).expect("a masked conversion");
    let i16 = LlvmType::Integer(16);
    let i32 = LlvmType::Integer(32);
    let expected = LlvmType::Function {
        result: Box::new(result_type.clone()),
        parameters: vec![
            source_type.clone(),
            result_type.clone(),
            i16.clone(),
            i32.clone(),
        ],
        variadic: false,
    };
    let function_type = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    if function_type.as_ref() != Some(&expected) {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    if canonical_conversion(cx.context, call) {
        return false;
    }
    let arguments = cx.call_arguments(call);
    let (mut source, passthru, mask, rounding_value) =
        (arguments[0], arguments[1], arguments[2], arguments[3]);
    let rounding = matchers::int_constant(cx.context, rounding_value)
        .and_then(num_traits::ToPrimitive::to_i64);
    let rounding = match rounding {
        Some(value)
            if value == CURRENT
                || value == NEAREST
                || (rounds && rounding_intrinsic(value).is_some()) =>
        {
            value
        }
        _ => crate::raise::value_error(format!("{name} needs a constant rounding of 4 or 8 to 11")),
    };
    let block = cx.block_of(call);
    if let Some(intrinsic) = rounding_intrinsic(rounding) {
        let signature = LlvmType::Function {
            result: Box::new(source_type.clone()),
            parameters: vec![source_type.clone()],
            variadic: false,
        };
        let rounded = cx.build_external_call(
            block,
            intrinsic,
            &signature,
            &[source],
            None,
            Some(crate::isel::call_state::unordered_attributes()),
        );
        source = cx.result(rounded);
    }
    let canonical = [
        source,
        build_poison(cx.context, cx.function, &result_type),
        build_iconst(cx.context, cx.function, i16, -1),
        build_iconst(cx.context, cx.function, i32, CURRENT),
    ];
    let operands = cx.context.operation(call).operands().to_vec();
    for (operand, value) in operands.into_iter().zip(canonical) {
        cx.context.set_operand(operand, Some(value));
    }
    if matchers::int_constant(cx.context, mask) == Some(&BigInt::from(-1)) {
        return true;
    }
    let converted = cx.result(call);
    let lanes = cx.build_value(
        block,
        GenericOp::Bitcast,
        vector(LlvmType::Integer(1), 16),
        &[mask],
        Cast::new(),
    );
    let select = cx.build_value(
        block,
        GenericOp::Select,
        &result_type,
        &[lanes, converted, passthru],
        Select::new(),
    );
    cx.context.replace_uses_with(converted, Some(select));
    let select_operation = matchers::defining_op(cx.context, select).expect("the select");
    let operand = cx.context.operation(select_operation).operands()[1];
    cx.context.set_operand(operand, Some(converted));
    true
}
