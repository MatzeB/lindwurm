//! Move generic MIR negations to multiply-add operands that absorb them (Python's
//! `isel/negation.py`).
//!
//! Targets with signed fused multiply-add forms request this before lowering `fneg`. The operands
//! of `llvm.fma` absorb them as those of `llvm.fmuladd` do: a sign flip is exact, so the single
//! rounding stays the same. Multiplication and lane splats commute with sign flips; other uses
//! keep the original negation. No reassociation of floating-point arithmetic is involved.
use super::rewrite::{RewriteContext, matchers};
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::mir::GenericOp;

/// The operation using a value and the operand's position.
fn user_of<X>(
    cx: &RewriteContext<'_, X>,
    use_: crate::ir::OperandId,
) -> Option<(OperationId, usize)> {
    let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
        return None;
    };
    let index = cx
        .context
        .operation(user)
        .operands()
        .iter()
        .position(|&o| o == use_)?;
    Some((user, index))
}

fn is_fmuladd_operand<X>(cx: &RewriteContext<'_, X>, user: OperationId, index: usize) -> bool {
    if cx.context.opcode(user) != GenericOp::BuiltinCall.id() || index > 2 {
        return false;
    }
    cx.callee_name(user)
        .is_some_and(|name| name.starts_with("llvm.fmuladd.") || name.starts_with("llvm.fma."))
}

/// The shuffle that makes a lane splat of the value inserted by `insert`.
fn splat_of<X>(
    cx: &RewriteContext<'_, X>,
    insert: OperationId,
    index: usize,
) -> Option<OperationId> {
    if cx.context.opcode(insert) != GenericOp::InsertElement.id() || index != 1 {
        return None;
    }
    let operands = cx.context.operation(insert).operands().to_vec();
    let result = cx.result(insert);
    if !matchers::is_undef_or_poison(cx.context, matchers::operand_value(cx.context, operands[0]))
        || matchers::int_constant(cx.context, matchers::operand_value(cx.context, operands[2]))
            != Some(&num_bigint::BigInt::from(0))
        || cx.context.value(result).uses().len() != 1
    {
        return None;
    }
    let (shuffle, number) = user_of(cx, cx.context.value(result).uses()[0])?;
    if cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id() || number != 0 {
        return None;
    }
    let second = matchers::operand_value(cx.context, cx.context.operation(shuffle).operands()[1]);
    let mask = matchers::vector_mask(cx.context, cx.result(shuffle))?;
    (matchers::is_undef_or_poison(cx.context, second) && mask.iter().all(|&lane| lane == Some(0)))
        .then_some(shuffle)
}

/// Every use must lead to a fused multiply-add operand, without phi cycles.
fn absorbed<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    let mut pending = vec![value];
    let mut visited = HashSet::default();
    while let Some(current) = pending.pop() {
        if !visited.insert(current) {
            continue;
        }
        for &use_ in cx.context.value(current).uses() {
            let Some((user, index)) = user_of(cx, use_) else {
                return false;
            };
            if is_fmuladd_operand(cx, user, index) {
                continue;
            }
            if cx.context.opcode(user) == GenericOp::Fmul.id() {
                pending.push(cx.result(user));
            } else if let Some(shuffle) = splat_of(cx, user, index) {
                pending.push(cx.result(shuffle));
            } else {
                return false;
            }
        }
    }
    true
}

/// A negation of the result of `operation` takes over its uses. The old negation's nnan/ninf
/// promises do not move to a product that might overflow or become NaN.
fn negate_result<X>(cx: &mut RewriteContext<'_, X>, operation: OperationId) -> OperationId {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    let replacement = cx
        .build(GenericOp::Fneg)
        .before(operation)
        .fresh()
        .ty(&ty)
        .emit()
        .expect("an fneg");
    let negated = cx.result(replacement);
    cx.context.replace_uses_with(result, Some(negated));
    crate::mir::add_mi_operand(cx.context, replacement, Some(result), None);
    replacement
}

/// Rewrite unscheduled generic MIR in place; return whether it changed.
pub fn push_negations<X>(cx: &mut RewriteContext<'_, X>) -> bool {
    let mut changed = false;
    let mut worklist: Vec<OperationId> = Vec::new();
    for block in cx.blocks() {
        for &operation in cx.context.block(block).operations() {
            if cx.context.opcode(operation) == GenericOp::Fneg.id() {
                worklist.push(operation);
            }
        }
    }
    while let Some(negation) = worklist.pop() {
        let source =
            matchers::operand_value(cx.context, cx.context.operation(negation).operands()[0]);
        let result = cx.result(negation);
        for use_ in cx.context.value(result).uses().to_vec() {
            let Some((user, index)) = user_of(cx, use_) else {
                continue;
            };
            let target = if cx.context.opcode(user) == GenericOp::Fmul.id()
                && absorbed(cx, cx.result(user))
            {
                user
            } else if let Some(shuffle) =
                splat_of(cx, user, index).filter(|&s| absorbed(cx, cx.result(s)))
            {
                shuffle
            } else {
                continue;
            };
            cx.context.set_operand(use_, Some(source));
            let replacement = negate_result(cx, target);
            worklist.push(replacement);
            changed = true;
        }
        if cx.context.value(result).uses().is_empty() {
            cx.context.invalidate_operation(negation);
            changed = true;
        }
    }
    changed
}

/// Put the sign of a sole subtracted quotient into its constant divisor: `C - (x / K)` becomes
/// `(x / -K) + C`. In the default FP environment, round-to-nearest is symmetric under negation,
/// including underflow and overflow, and the subtraction's signed-zero behavior is exactly
/// addition of the negated quotient. Shared quotients, variable divisors, vectors, non-finite
/// constants and zero divisors stay.
pub fn fold_subtracted_constant_divisions<X>(cx: &mut RewriteContext<'_, X>) -> bool {
    use crate::mir::LlvmType;
    let mut changed = false;
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if cx.context.opcode(operation) != GenericOp::Fsub.id() {
                continue;
            }
            let ty = cx.value_type(cx.result(operation));
            let (exponent_bits, mantissa_bits) = match ty {
                LlvmType::Float => (8u32, 23u32),
                LlvmType::Double => (11, 52),
                _ => continue,
            };
            let llvm = ty.to_llvm().expect("a float type");
            let inputs = matchers::data_inputs(cx.context, operation);
            let (constant, quotient) = (inputs[0], inputs[1]);
            let bits_of = |cx: &RewriteContext<'_, X>, value| {
                matchers::float_constant(cx.context, value)
                    .and_then(|text| crate::llvm_text::floating::parse_value_literal(&llvm, text))
            };
            let Some(bits) = bits_of(cx, constant) else {
                continue;
            };
            let Some(division) = matchers::defining_op(cx.context, quotient) else {
                continue;
            };
            if cx.context.opcode(division) != GenericOp::Fdiv.id()
                || cx.context.value(quotient).uses().len() != 1
            {
                continue;
            }
            let divisor =
                matchers::operand_value(cx.context, cx.context.operation(division).operands()[1]);
            let Some(divisor_bits) = bits_of(cx, divisor) else {
                continue;
            };
            let magnitude = (1u128 << (exponent_bits + mantissa_bits)) - 1;
            if divisor_bits & magnitude == 0 {
                continue;
            }
            let finite = |pattern: u128| {
                (pattern >> mantissa_bits) & ((1 << exponent_bits) - 1) != (1 << exponent_bits) - 1
            };
            if !finite(bits) || !finite(divisor_bits) {
                continue;
            }
            let sign = 1u128 << (exponent_bits + mantissa_bits);
            let text = crate::llvm_text::floating::format_value_literal(&llvm, divisor_bits ^ sign)
                .expect("a float literal");
            let negative = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &super::rewrite::builder::Const::Float(ty.clone(), text),
            );
            let slot = cx.context.operation(division).operands()[1];
            cx.context.set_operand(slot, Some(negative));
            cx.context
                .set_operation_name(operation, GenericOp::Fadd.id());
            let slots = cx.context.operation(operation).operands().to_vec();
            cx.context.set_operand(slots[0], Some(quotient));
            cx.context.set_operand(slots[1], Some(constant));
            changed = true;
        }
    }
    changed
}
