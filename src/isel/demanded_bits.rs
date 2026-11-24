//! Which low bits of an integer value its users can tell apart (Python's `isel/demanded_bits.py`).
//!
//! [`demanded_low_bits`] follows a value's users through arithmetic and logic whose low result
//! bits depend on the low operand bits alone, up to a mask, a truncation or a constant shift that
//! bounds the input bits; a narrow form of LLVM's SimplifyDemandedBits.
use super::rewrite::matchers;
use crate::ir::{OperandOwner, ValueId};
use crate::mir::generic::GenericProps;
use crate::mir::{Context, GenericOp, LlvmType, Type};
use num_bigint::BigInt;

/// How far [`demanded_low_bits`] follows a value's users.
pub const DEMAND_DEPTH: u32 = 4;

/// Logical integer width, or the legalized carrier width.
fn value_bits(context: &Context, value: ValueId) -> u32 {
    if let LlvmType::Integer(bits) = matchers::value_type(context, value) {
        return bits;
    }
    match context.value(value).ty.unconstrained() {
        Type::Scalar { bits, .. } => *bits as u32,
        _ => panic!("Expected an integer or legalized scalar value"),
    }
}

fn constant(context: &Context, value: ValueId) -> Option<BigInt> {
    // Any value does for undef and poison.
    if matchers::is_undef_or_poison(context, value) {
        return Some(BigInt::from(0));
    }
    matchers::int_constant(context, value).cloned()
}

/// How many low bits of integer `value` its users can tell apart, at most its width. Any user
/// but those of the module description reads all.
pub fn demanded_low_bits(context: &Context, value: ValueId, depth: u32) -> u32 {
    let width = value_bits(context, value);
    let mut demanded = 0;
    for &use_ in context.value(value).uses() {
        let OperandOwner::Operation(user) = context.operand(use_).owner else {
            return width;
        };
        if depth == 0 {
            return width;
        }
        let Some(name) = GenericOp::from_id(context.opcode(user)) else {
            return width;
        };
        // Poison promises can observe discarded bits: trunc nsw observes sign-extension bits and
        // sub nuw observes unsigned underflow.
        if matches!(
            matchers::generic(context, user),
            GenericProps::BinOp(record) if record.flags.0 != 0
        ) || matches!(
            matchers::generic(context, user),
            GenericProps::Cast(record) if record.flags.0 != 0
        ) {
            return width;
        }
        let result = context.operation(user).results().first().copied();
        let read = match name {
            GenericOp::Trunc => value_bits(context, result.expect("a result")),
            GenericOp::Add
            | GenericOp::Sub
            | GenericOp::Mul
            | GenericOp::And
            | GenericOp::Or
            | GenericOp::Xor => {
                let mut read = demanded_low_bits(context, result.expect("a result"), depth - 1);
                if name == GenericOp::And {
                    let inputs = matchers::data_inputs(context, user);
                    let other = if inputs[0] == value {
                        inputs[1]
                    } else {
                        inputs[0]
                    };
                    if let Some(mask) = constant(context, other) {
                        let masked: BigInt = mask & ((BigInt::from(1) << width) - 1);
                        read = read.min(masked.bits() as u32);
                    }
                }
                read
            }
            GenericOp::Shl | GenericOp::Lshr if context.operation(user).operands()[0] == use_ => {
                let count = constant(context, matchers::data_inputs(context, user)[1]);
                let Some(count) = count
                    .and_then(|c| u32::try_from(c).ok())
                    .filter(|&c| c < width)
                else {
                    return width;
                };
                let output = demanded_low_bits(context, result.expect("a result"), depth - 1);
                if name == GenericOp::Shl {
                    output.saturating_sub(count)
                } else {
                    width.min(output + count)
                }
            }
            _ => return width,
        };
        demanded = demanded.max(read);
        if demanded >= width {
            return width;
        }
    }
    demanded
}
