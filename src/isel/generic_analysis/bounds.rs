//! Upper bounds of unsigned integer values, for cheaper code where a value is known to be small
//! (Python's `isel/generic_analysis/bounds.py`): constants, `urem`, `udiv`, `and`, `lshr` by
//! constants, `zext`, and `add`, `mul` and `shl` where the bounds of their operands rule out
//! wrapping; `select` and block arguments take the largest bound of their inputs. A cycle, and
//! anything else, is unbounded. The walk is limited in depth.
use crate::hash::HashSet;
use crate::ir::{ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, LlvmType};
use num_traits::ToPrimitive;

const DEPTH: u32 = 12;

fn unsigned_constant(context: &Context, value: ValueId) -> Option<u128> {
    let constant = matchers::int_constant(context, value)?;
    let LlvmType::Integer(bits) = matchers::value_type(context, value) else {
        return None;
    };
    let modulus = num_bigint::BigInt::from(1) << bits;
    let masked = ((constant % &modulus) + &modulus) % &modulus;
    masked.to_u128()
}

/// A number no unsigned value of `value` exceeds, at most `2^bits - 1` for an `iN`.
pub fn unsigned_upper_bound(context: &Context, value: ValueId) -> u128 {
    let LlvmType::Integer(bits) = matchers::value_type(context, value) else {
        return u128::MAX;
    };
    bound(context, value, bits, DEPTH, &mut HashSet::default())
}

fn bound(
    context: &Context,
    value: ValueId,
    bits: u32,
    depth: u32,
    visiting: &mut HashSet<ValueId>,
) -> u128 {
    let full = if bits >= 128 {
        u128::MAX
    } else {
        (1u128 << bits) - 1
    };
    if let Some(constant) = unsigned_constant(context, value) {
        return constant;
    }
    if depth == 0 || visiting.contains(&value) {
        return full;
    }
    visiting.insert(value);
    let depth = depth - 1;
    let result = (|| {
        let operation = match context.value(value).owner {
            ValueProducer::Block(block) => {
                let number = context.value(value).number;
                let incoming: Vec<ValueId> = context
                    .block(block)
                    .incoming()
                    .iter()
                    .filter_map(|&edge| {
                        context.operand(context.edge(edge).operands()[number]).value
                    })
                    .collect();
                return incoming
                    .into_iter()
                    .map(|v| bound(context, v, bits, depth, visiting))
                    .max()
                    .unwrap_or(full);
            }
            ValueProducer::Operation(operation) => operation,
        };
        let Some(op) = GenericOp::from_id(context.opcode(operation)) else {
            return full;
        };
        let operands = context.operation(operation).operands().to_vec();
        let input = |index: usize, visiting: &mut HashSet<ValueId>| {
            let inner = matchers::operand_value(context, operands[index]);
            match matchers::value_type(context, inner) {
                LlvmType::Integer(inner_bits) => bound(context, inner, inner_bits, depth, visiting),
                _ => full,
            }
        };
        let constant_at = |index: usize| {
            unsigned_constant(context, matchers::operand_value(context, operands[index]))
        };
        match op {
            GenericOp::Urem => match constant_at(1) {
                Some(divisor) if divisor != 0 => input(0, visiting).min(divisor - 1),
                _ => full,
            },
            GenericOp::Udiv => match constant_at(1) {
                Some(divisor) if divisor != 0 => input(0, visiting) / divisor,
                _ => full,
            },
            GenericOp::And => input(0, visiting).min(input(1, visiting)),
            GenericOp::Lshr => match constant_at(1) {
                Some(amount) if amount < u128::from(bits) => input(0, visiting) >> amount,
                _ => full,
            },
            GenericOp::Zext => input(0, visiting),
            GenericOp::Add => {
                let total = input(0, visiting).saturating_add(input(1, visiting));
                if total <= full { total } else { full }
            }
            GenericOp::Mul => match input(0, visiting).checked_mul(input(1, visiting)) {
                Some(product) if product <= full => product,
                _ => full,
            },
            GenericOp::Shl => match constant_at(1) {
                Some(amount) if amount < u128::from(bits) => {
                    match input(0, visiting)
                        .checked_shl(amount as u32)
                        .filter(|s| s >> amount == input(0, visiting))
                    {
                        Some(shifted) if shifted <= full => shifted,
                        _ => full,
                    }
                }
                _ => full,
            },
            GenericOp::Select => input(1, visiting).max(input(2, visiting)),
            _ => full,
        }
    })();
    visiting.remove(&value);
    result
}
