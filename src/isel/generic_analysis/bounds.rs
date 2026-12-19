//! Upper bounds of unsigned integer values, for cheaper code where a value is known to be small
//! (Python's `isel/generic_analysis/bounds.py`): constants, `urem`, `udiv`, `and`, `lshr` by
//! constants, `zext`, and `add`, `mul` and `shl` where the bounds of their operands rule out
//! wrapping; `select` and block arguments take the largest bound of their inputs. A cycle, and
//! anything else, is unbounded. The walk is limited in depth.
//!
//! `dominated_upper_bound(value, block)` sharpens that bound inside `block` by the unsigned
//! comparisons of `value` with a constant that the branches on its single-predecessor chain took
//! on the way there: a block reached only through the true edge of `icmp ult %d, 4097` gets 4096
//! for `%d`.
use crate::hash::HashSet;
use crate::ir::{BlockId, ValueId, ValueProducer};
use crate::isel::rewrite::matchers;
use crate::mir::generic::{GenericProps, Predicate};
use crate::mir::{Context, GenericOp, LlvmType};
use num_traits::ToPrimitive;

const DEPTH: u32 = 12;
/// Single-predecessor steps `dominated_upper_bound()` walks back.
const CHAIN: usize = 8;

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

/// [`unsigned_upper_bound`], sharpened by the unsigned comparisons with a constant that the
/// branches on `block`'s single-predecessor chain (up to [`CHAIN`] steps) took on the way there.
pub fn dominated_upper_bound(context: &Context, value: ValueId, mut block: BlockId) -> u128 {
    let mut bound = unsigned_upper_bound(context, value);
    for _ in 0..CHAIN {
        let incoming = context.block(block).incoming();
        if incoming.len() != 1 {
            break;
        }
        let edge = incoming[0];
        let source = context.edge(edge).source;
        let outgoing = context.block(source).outgoing();
        if let Some(branch) = context.block(source).terminator()
            && context.opcode(branch) == GenericOp::Br.id()
            && outgoing.len() == 2
        {
            let (true_edge, false_edge) = (outgoing[0], outgoing[1]);
            if context.edge(true_edge).dest != context.edge(false_edge).dest {
                let condition =
                    matchers::operand_value(context, context.operation(branch).operands()[0]);
                if let Some(limit) = branch_limit(context, condition, value, edge == true_edge) {
                    bound = bound.min(limit);
                }
            }
        }
        block = source;
    }
    bound
}

/// The largest `value` with which `condition` has the outcome `taken`, if `condition` compares
/// `value` unsigned with a constant.
fn branch_limit(
    context: &Context,
    condition: ValueId,
    value: ValueId,
    taken: bool,
) -> Option<u128> {
    if !matchers::matches(context, condition, &[GenericOp::Icmp]) {
        return None;
    }
    let compare = matchers::defining_op(context, condition)?;
    let GenericProps::Compare(properties) = matchers::generic(context, compare) else {
        return None;
    };
    let mut predicate = Some(properties.pred);
    let operands = context.operation(compare).operands();
    let mut first = matchers::operand_value(context, operands[0]);
    let mut second = matchers::operand_value(context, operands[1]);
    if second == value && first != value {
        std::mem::swap(&mut first, &mut second);
        predicate = predicate.and_then(swapped);
    }
    let mut predicate = predicate?;
    if first != value {
        return None;
    }
    let constant = unsigned_constant(context, second)?;
    if !taken {
        predicate = inverse(predicate)?;
    }
    match predicate {
        Predicate::Ult => constant.checked_sub(1),
        Predicate::Ule => Some(constant),
        _ => None,
    }
}

fn swapped(predicate: Predicate) -> Option<Predicate> {
    Some(match predicate {
        Predicate::Ult => Predicate::Ugt,
        Predicate::Ugt => Predicate::Ult,
        Predicate::Ule => Predicate::Uge,
        Predicate::Uge => Predicate::Ule,
        _ => return None,
    })
}

fn inverse(predicate: Predicate) -> Option<Predicate> {
    Some(match predicate {
        Predicate::Ult => Predicate::Uge,
        Predicate::Uge => Predicate::Ult,
        Predicate::Ule => Predicate::Ugt,
        Predicate::Ugt => Predicate::Ule,
        _ => return None,
    })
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
                let number = context.value(value).number();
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
