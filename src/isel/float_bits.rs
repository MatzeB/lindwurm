//! Floating-point values that are only bits on their way (Python `isel/float_bits.py`).
//!
//! [`select_float_constant_bits`] selects the bits of a floating-point select of two constants
//! that is only stored as an integer, where the target does such selects in integer registers:
//! `select c, 1.0, 0.0` becomes `bitcast (select c, 0x3ff0000000000000, 0)`, whose constants are
//! integer immediates rather than constant-pool loads moved to integer registers.
//! [`store_value_type`] stores the source of a bitcast instead of its result, and
//! [`store_float_constant_bits`] a floating-point constant whose bits fit a store immediate as
//! that integer.
use super::rewrite::builder::Arg;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::generic::Cast;
use crate::mir::generic::GenericProps;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

type Cx<'a, 'b, X> = &'a mut RewriteContext<'b, X>;

fn is_op<X>(cx: &RewriteContext<'_, X>, operation: OperationId, op: GenericOp) -> bool {
    cx.context.opcode(operation) == op.id()
}

/// The encoding of a floating-point constant, an `fconst` of a float or double.
fn float_constant_bits<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<u128> {
    let text = matchers::float_constant(cx.context, value)?;
    let ty = cx.value_type(value);
    let llvm = ty.to_llvm()?;
    crate::llvm_text::floating::parse_value_literal(&llvm, text)
}

/// `bits` of a `width`-bit integer, as a signed value.
fn signed(bits: u128, width: u32) -> i128 {
    if bits >> (width - 1) & 1 != 0 {
        bits as i128 - (1i128 << width)
    } else {
        bits as i128
    }
}

fn unordered_store<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> bool {
    is_op(cx, operation, GenericOp::Store)
        && matches!(
            matchers::generic(cx.context, operation),
            GenericProps::Store(access) if !access.volatile && access.ordering.is_none()
        )
}

/// `select c, FC1, FC2` of floats or doubles, on a condition that is not a floating-point
/// comparison and that only stores read, as the integer select of their bits, which the stores
/// then store. A value computed with would need moving to a vector register again, and its
/// integer select could become arithmetic on the condition that no branch replaces where a CMOV
/// of the arms would become one; with one arm computed, the select may become a branch that
/// computes the arm on its path alone.
pub fn select_float_constant_bits<X>(cx: Cx<'_, '_, X>, operation: OperationId) -> bool {
    if !is_op(cx, operation, GenericOp::Select) {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, operation);
    let [condition, if_true, if_false] = inputs[..] else {
        return false;
    };
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    if !matches!(ty, LlvmType::Float | LlvmType::Double)
        || matchers::matches(cx.context, condition, &[GenericOp::Fcmp])
    {
        // A select on a floating-point comparison stays in vector registers.
        return false;
    }
    for &use_ in cx.context.value(result).uses() {
        let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
            return false;
        };
        if !is_op(cx, user, GenericOp::Store) || cx.context.operation(user).operands()[0] != use_ {
            return false;
        }
    }
    let (Some(true_bits), Some(false_bits)) = (
        float_constant_bits(cx, if_true),
        float_constant_bits(cx, if_false),
    ) else {
        return false;
    };
    let width = if ty == LlvmType::Float { 32 } else { 64 };
    let integer = LlvmType::Integer(width);
    let arms = [true_bits, false_bits].map(|bits| {
        Arg::Value(crate::isel::generic_build::build_iconst(
            cx.context,
            cx.function,
            &integer,
            signed(bits, width),
        ))
    });
    let [true_arm, false_arm] = arms;
    let block = cx.block_of(operation);
    let properties = matchers::generic(cx.context, operation).clone();
    let true_arm = crate::isel::rewrite::builder::as_value(cx.context, block, &true_arm);
    let false_arm = crate::isel::rewrite::builder::as_value(cx.context, block, &false_arm);
    let select = cx.build_value(
        block,
        GenericOp::Select,
        &integer,
        &[condition, true_arm, false_arm],
        properties,
    );
    let cast = cx.build_value(
        cx.block_of(operation),
        GenericOp::Bitcast,
        &ty,
        &[select],
        Cast::new(),
    );
    cx.context.replace_uses_with(result, Some(cast));
    cx.context.invalidate_operation(operation);
    true
}

fn scalar(ty: &LlvmType) -> bool {
    matches!(
        ty,
        LlvmType::Integer(_) | LlvmType::Pointer { .. } | LlvmType::Float | LlvmType::Double
    )
}

/// `store (bitcast V), P` as `store V, P`: the same bytes, the cast's poison V's. Scalars only;
/// the store is neither volatile nor atomic.
pub fn store_value_type<X>(cx: Cx<'_, '_, X>, operation: OperationId) -> bool {
    if !unordered_store(cx, operation) {
        return false;
    }
    let slot = cx.context.operation(operation).operands()[0];
    let value = cx.context.operand(slot).value.expect("a stored value");
    if !matchers::matches(cx.context, value, &[GenericOp::Bitcast]) {
        return false;
    }
    let cast = matchers::defining_op(cx.context, value).expect("a bitcast");
    let source = matchers::data_inputs(cx.context, cast)[0];
    if !scalar(&cx.value_type(value)) || !scalar(&cx.value_type(source)) {
        return false;
    }
    cx.context.set_operand(slot, Some(source));
    if cx.context.value(value).uses().is_empty() {
        cx.context.invalidate_operation(cast);
    }
    true
}

/// `store FC, P` of a float or double constant as the store of the integer of its bits, where
/// those fit a signed immediate of `immediate_bits`, the widest the target stores directly: one
/// store of an immediate in place of a constant-pool load or a zeroing idiom and a store (LLVM's
/// DAGCombiner, replaceStoreOfFPConstant). Wider bits would need a register of their own, a
/// general register in place of an XMM one and no shorter. The store is neither volatile nor
/// atomic.
pub fn store_float_constant_bits<X>(
    cx: Cx<'_, '_, X>,
    operation: OperationId,
    immediate_bits: u32,
) -> bool {
    if !unordered_store(cx, operation) {
        return false;
    }
    let slot = cx.context.operation(operation).operands()[0];
    let value = cx.context.operand(slot).value.expect("a stored value");
    let ty = cx.value_type(value);
    if !matches!(ty, LlvmType::Float | LlvmType::Double) {
        return false;
    }
    let Some(bits) = float_constant_bits(cx, value) else {
        return false;
    };
    let width = if ty == LlvmType::Float { 32 } else { 64 };
    let bits = signed(bits, width);
    let limit = 1i128 << (immediate_bits - 1);
    if !(-limit..limit).contains(&bits) {
        return false;
    }
    let constant = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        LlvmType::Integer(width),
        BigInt::from(bits),
    );
    cx.context.set_operand(slot, Some(constant));
    true
}
