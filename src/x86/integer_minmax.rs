//! Packed integer minimum/maximum and absolute value forms shared by legality and selection
//! (Python's `x86/isel/integer_minmax.py`), without the folded-saturation clamp analysis.
use super::features::{
    FeatureAVX512, FeatureSSE41, FeatureSSE42, FeatureSSSE3, FeatureVLX, Features,
};

pub const MINMAX_KINDS: [&str; 4] = ["smin", "smax", "umin", "umax"];

/// Whether an instruction computes the lane-wise min/max of `width`-bit lanes: qwords have no
/// packed min/max before AVX-512 and stay unrolled.
pub fn has_minmax_opcode(kind: &str, width: u32, features: &Features) -> bool {
    if !MINMAX_KINDS.contains(&kind) || ![8, 16, 32].contains(&width) {
        return false;
    }
    let signed = kind.starts_with('s');
    if !matches!((signed, width), (true, 16) | (false, 8)) && !features.contains(FeatureSSE41) {
        return false;
    }
    true
}

pub fn has_abs_opcode(width: u32, features: &Features) -> bool {
    if width == 64 && features.contains(FeatureAVX512) && features.contains(FeatureVLX) {
        return true;
    }
    [8, 16, 32].contains(&width) && features.contains(FeatureSSSE3)
}

/// Whether `llvm.abs` on `width`-bit lanes without its own instruction becomes `(x ^ s) - s`.
pub fn expands_abs(width: u32, features: &Features) -> bool {
    !has_abs_opcode(width, features) && [32, 64].contains(&width)
}

/// Whether a lane-wise min/max without its own instruction becomes a compare and a select.
pub fn expands_minmax(kind: &str, width: u32, features: &Features) -> bool {
    MINMAX_KINDS.contains(&kind)
        && !has_minmax_opcode(kind, width, features)
        && ([8, 16, 32].contains(&width) || (width == 64 && features.contains(FeatureSSE42)))
}

/// Whether a lane-wise min/max of `width`-bit lanes stays packed.
pub fn packed_minmax(kind: &str, width: u32, features: &Features) -> bool {
    MINMAX_KINDS.contains(&kind)
        && (has_minmax_opcode(kind, width, features) || expands_minmax(kind, width, features))
}

use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

fn int_vector(ty: &LlvmType) -> Option<(u64, u32)> {
    match ty {
        LlvmType::Vector { count, element, .. } => match **element {
            LlvmType::Integer(bits) => Some((*count, bits)),
            _ => None,
        },
        _ => None,
    }
}

/// The nonconstant input and signed splat bound of an integer min/max call.
fn clamp_operand(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
    kind: &str,
) -> Option<(ValueId, BigInt)> {
    let operation = matchers::defining_op(cx.context, value)?;
    if cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return None;
    }
    let ty = cx.value_type(value);
    let (count, bits) = int_vector(&ty)?;
    if cx.callee_name(operation)? != format!("llvm.{kind}.v{count}i{bits}") {
        return None;
    }
    let variadic =
        matchers::call_view(cx.context, operation).is_some_and(|v| match v.function_type {
            Type::Llvm(text) => matches!(
                LlvmType::from_mir_text(text),
                LlvmType::Function { variadic: true, .. }
            ),
            _ => false,
        });
    let arguments = cx.call_arguments(operation);
    if variadic || arguments.len() != 2 || arguments.iter().any(|&a| cx.value_type(a) != ty) {
        return None;
    }
    for (constant, other) in [(arguments[0], arguments[1]), (arguments[1], arguments[0])] {
        if matchers::matches(cx.context, constant, &[GenericOp::Constant])
            && !matchers::is_zeroinitializer(cx.context, constant)
        {
            if let Some(bound) = matchers::splat_int(cx.context, constant) {
                return Some((other, bound));
            }
        }
    }
    None
}

/// The source and bounds of a two-sided signed min/max clamp.
pub fn clamp_bounds(
    cx: &RewriteContext<'_, ()>,
    value: ValueId,
) -> Option<(ValueId, BigInt, BigInt)> {
    for (outer, inner) in [("smin", "smax"), ("smax", "smin")] {
        let Some(clamped) = clamp_operand(cx, value, outer) else {
            continue;
        };
        if let Some(nested) = clamp_operand(cx, clamped.0, inner) {
            let (low, high) = if outer == "smin" {
                (nested.1, clamped.1)
            } else {
                (clamped.1, nested.1)
            };
            return Some((nested.0, low, high));
        }
    }
    None
}

/// Unsupported packed min/max may survive only inside a folded clamp: SSE2 i32 clamps stay packed
/// until selection can consume them as one PACKSSDW. Every use must belong to such a chain; at
/// most two calls are visited.
pub fn folded_saturation_only(
    cx: &RewriteContext<'_, ()>,
    operation: OperationId,
    depth: u32,
) -> bool {
    if depth > 1 || cx.context.opcode(operation) != GenericOp::BuiltinCall.id() {
        return false;
    }
    let Some(&result) = cx.context.operation(operation).results().first() else {
        return false;
    };
    if cx.context.value(result).ty == Type::State {
        return false;
    }
    let ty = cx.value_type(result);
    let Some((lanes, 32)) = int_vector(&ty) else {
        return false;
    };
    // Non-power-of-two and one-lane casts may widen to a different lane count.
    if lanes < 2 || lanes & (lanes - 1) != 0 {
        return false;
    }
    let target = cx.callee_name(operation).unwrap_or_default();
    if target != format!("llvm.smin.v{lanes}i32") && target != format!("llvm.smax.v{lanes}i32") {
        return false;
    }
    let uses = cx.context.value(result).uses();
    if uses.len() != 1 {
        return false;
    }
    let OperandOwner::Operation(consumer) = cx.context.operand(uses[0]).owner else {
        return false;
    };
    if cx.context.opcode(consumer) == GenericOp::Trunc.id() {
        let narrowed = cx.value_type(cx.result(consumer));
        let outer = matchers::data_inputs(cx.context, consumer)[0];
        let Some((_, low, high)) = clamp_bounds(cx, outer) else {
            return false;
        };
        if int_vector(&narrowed) != Some((lanes, 16))
            || low != BigInt::from(-32768)
            || high != BigInt::from(32767)
        {
            return false;
        }
        let Some(inner) =
            clamp_operand(cx, outer, "smin").or_else(|| clamp_operand(cx, outer, "smax"))
        else {
            return false;
        };
        // Keeping an unsupported outer call packed is only safe if legalization also keeps its
        // inner clamp.
        if cx.context.value(outer).uses().len() != 1 || cx.context.value(inner.0).uses().len() != 1
        {
            return false;
        }
        true
    } else {
        folded_saturation_only(cx, consumer, depth + 1)
    }
}
