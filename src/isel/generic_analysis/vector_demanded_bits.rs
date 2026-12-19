//! Demanded bits shared across the lanes of a fixed integer vector (Python's
//! `isel/generic_analysis/vector_demanded_bits.py`).
use super::demanded_bits::POISON_FLAGS;
use super::known_bits::value_known_bits_without;
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::GenericProps;
use crate::mir::{Context, GenericOp, LlvmType, MIFunction};
use num_bigint::BigUint;
use num_traits::{ToPrimitive, Zero};

/// Union of the bits observable in any lane by any reader of the vector `value`.
///
/// An unrecognized reader, including an edge use, demands the whole lane. As with
/// `demanded_low_bits_through`, a caller that rewrites bits must clear the collected flags. Known
/// bits describe facts common to every lane; nothing counts as known of `changed`, the value the
/// caller rewrites.
pub fn demanded_lane_bits(
    context: &Context,
    function: &MIFunction,
    value: ValueId,
    flagged: &mut Vec<OperationId>,
    depth: u32,
    changed: ValueId,
) -> BigUint {
    let LlvmType::Vector { element, .. } = matchers::value_type(context, value) else {
        panic!("a vector");
    };
    let LlvmType::Integer(width) = *element else {
        panic!("a vector of integers");
    };
    let full = low_bits(u64::from(width));
    let known = |other| value_known_bits_without(context, Some(function), other, changed);
    let mut demanded = BigUint::zero();
    for &use_ in context.value(value).uses() {
        let operand = context.operand(use_);
        let OperandOwner::Operation(user) = operand.owner else {
            return full;
        };
        if depth == 0 {
            return full;
        }
        let flags = match matchers::generic(context, user) {
            GenericProps::BinOp(record) => record.flags.0,
            GenericProps::Cast(record) => record.flags.0,
            _ => 0,
        };
        if flags & POISON_FLAGS != 0 {
            flagged.push(user);
        }
        let mut output = || {
            let result = context.operation(user).results()[0];
            demanded_lane_bits(context, function, result, flagged, depth - 1, changed)
        };
        let input = |number: usize| {
            matchers::operand_value(context, context.operation(user).operands()[number])
        };
        use GenericOp::*;
        let read = match GenericOp::from_id(context.opcode(user)) {
            Some(Trunc) => output(),
            Some(name @ (Add | Sub | Mul | And | Or | Xor)) => {
                let read = output();
                match name {
                    And | Or => match known(input(1 - operand.number())) {
                        Some(known) => {
                            let fixed = if name == And { known.zero } else { known.one };
                            &read ^ (&read & fixed)
                        }
                        None => read,
                    },
                    // Carries, borrows and partial products come from the bits below.
                    Add | Sub | Mul => low_bits(read.bits()),
                    _ => read,
                }
            }
            Some(name @ (Shl | Lshr)) if operand.number() == 0 => {
                let amount = known(input(1))
                    .filter(|amount| amount.is_constant())
                    .and_then(|amount| amount.one.to_u32())
                    .filter(|&amount| amount < width);
                let Some(amount) = amount else {
                    return full;
                };
                if name == Shl {
                    output() >> amount
                } else {
                    output() << amount
                }
            }
            _ => return full,
        };
        demanded |= read & &full;
        if demanded == full {
            return full;
        }
    }
    demanded
}

/// The lowest `count` bits.
pub fn low_bits(count: u64) -> BigUint {
    (BigUint::from(1u8) << count) - 1u8
}
