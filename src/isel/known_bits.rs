//! Known bits and sign bits of generic MIR integer values, after LLVM's computeKnownBits and
//! ComputeNumSignBits (Python's `isel/simplify/known_bits.py`).
//!
//! [`known_bits`] returns which bits of an integer, or of every lane of an integer vector, are
//! known zero and known one. It understands constants, the bitwise operations, extensions,
//! truncation, shifts, `add`, `sub`, selects and PHIs; anything else is unknown.
//! [`num_sign_bits`] counts the top bits known to equal the sign bit. Like LLVM both stop at
//! depth 6. (Integers wider than 128 bits are not understood.)
use super::rewrite::matchers::{self, IntLane};
use crate::ir::{ValueId, ValueProducer};
use crate::mir::{Context, GenericOp, LlvmType, Type};

pub const MAX_DEPTH: usize = 6;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct KnownBits {
    pub bits: u32,
    pub zero: u128,
    pub one: u128,
}

impl KnownBits {
    pub fn unknown(bits: u32) -> Self {
        Self {
            bits,
            zero: 0,
            one: 0,
        }
    }
    pub fn mask(&self) -> u128 {
        if self.bits >= 128 {
            u128::MAX
        } else {
            (1u128 << self.bits) - 1
        }
    }
    pub fn is_constant(&self) -> bool {
        self.zero | self.one == self.mask()
    }
    /// The smallest unsigned value.
    pub fn minimum(&self) -> u128 {
        self.one
    }
    /// The largest unsigned value.
    pub fn maximum(&self) -> u128 {
        self.mask() & !self.zero
    }
    /// What holds for both: the facts they share.
    /// The bits the value needs at most: its width less its known leading zeros.
    pub fn count_max_active_bits(&self) -> u32 {
        128 - self.maximum().leading_zeros()
    }
    pub fn intersect(&self, other: &Self) -> Self {
        Self {
            bits: self.bits,
            zero: self.zero & other.zero,
            one: self.one & other.one,
        }
    }
}

fn bits_of(context: &Context, value: ValueId) -> Option<u32> {
    if context.value(value).ty == Type::State {
        return None;
    }
    match matchers::value_type(context, value) {
        LlvmType::Integer(bits) if bits <= 128 => Some(bits),
        LlvmType::Vector {
            element,
            scalable: false,
            ..
        } => match *element {
            LlvmType::Integer(bits) if bits <= 128 => Some(bits),
            _ => None,
        },
        _ => None,
    }
}

fn constant(context: &Context, value: ValueId, bits: u32) -> KnownBits {
    let Some(lanes) = matchers::int_lanes(context, value) else {
        return KnownBits::unknown(bits);
    };
    let mask = KnownBits::unknown(bits).mask();
    let (mut zero, mut one) = (mask, mask);
    for lane in lanes {
        match lane {
            IntLane::Poison => {}
            IntLane::Undef => return KnownBits::unknown(bits),
            IntLane::Value(v) => {
                zero &= !v & mask;
                one &= v;
            }
        }
    }
    if zero & one != 0 {
        // Only poison lanes: nothing is known.
        return KnownBits::unknown(bits);
    }
    KnownBits { bits, zero, one }
}

/// LLVM's computeForAddCarry with a known carry in.
fn add_carry(left: KnownBits, right: KnownBits, carry: u128) -> KnownBits {
    let mask = left.mask();
    let possible_zero = left
        .maximum()
        .wrapping_add(right.maximum())
        .wrapping_add(carry)
        & mask;
    let possible_one = left
        .minimum()
        .wrapping_add(right.minimum())
        .wrapping_add(carry)
        & mask;
    let carry_zero = !(possible_zero ^ left.zero ^ right.zero) & mask;
    let carry_one = (possible_one ^ left.one ^ right.one) & mask;
    let known = (left.zero | left.one) & (right.zero | right.one) & (carry_zero | carry_one);
    KnownBits {
        bits: left.bits,
        zero: !possible_zero & known & mask,
        one: possible_one & known,
    }
}

/// KnownBits::shl, lshr and ashr: the facts shared by every shift amount the amount's known bits
/// allow; all zero if none is valid.
pub fn shift_known(name: GenericOp, value: KnownBits, amount: KnownBits) -> KnownBits {
    let (bits, mask) = (value.bits, value.mask());
    let mut result: Option<KnownBits> = None;
    let limit = (u128::from(bits)).min(amount.maximum().saturating_add(1));
    for shift in 0..limit {
        if shift & amount.zero != 0 || (shift & amount.one) != amount.one {
            continue;
        }
        let known = if name == GenericOp::Shl {
            let low = (1u128 << shift) - 1;
            KnownBits {
                bits,
                zero: ((value.zero << shift) | low) & mask,
                one: (value.one << shift) & mask,
            }
        } else {
            let high = mask & !(mask >> shift);
            let (mut zero, mut one) = (value.zero >> shift, value.one >> shift);
            let sign = 1u128 << (bits - 1);
            if name == GenericOp::Lshr || value.zero & sign != 0 {
                zero |= high;
            } else if value.one & sign != 0 {
                one |= high;
            }
            KnownBits { bits, zero, one }
        };
        result = Some(match result {
            None => known,
            Some(r) => r.intersect(&known),
        });
    }
    // Always poison: LLVM returns zero rather than a conflict.
    result.unwrap_or(KnownBits {
        bits,
        zero: mask,
        one: 0,
    })
}

const UNDERSTOOD: [GenericOp; 12] = [
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
    GenericOp::Zext,
    GenericOp::Sext,
    GenericOp::Trunc,
    GenericOp::Shl,
    GenericOp::Lshr,
    GenericOp::Ashr,
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Select,
];

/// The block of which `value` is a data argument fed by edges, LLVM's PHI.
fn phi_block(
    context: &Context,
    function: Option<&crate::mir::MIFunction>,
    value: ValueId,
) -> Option<crate::ir::BlockId> {
    let ValueProducer::Block(block) = context.value(value).owner else {
        return None;
    };
    if context.value(value).number == 0 || context.block(block).incoming().is_empty() {
        return None;
    }
    if function.is_some_and(|f| f.exit(context) == Some(block)) {
        return None;
    }
    Some(block)
}

fn incoming(context: &Context, argument: ValueId) -> Vec<ValueId> {
    let ValueProducer::Block(block) = context.value(argument).owner else {
        return Vec::new();
    };
    let number = context.value(argument).number;
    context
        .block(block)
        .incoming()
        .iter()
        .filter_map(|&edge| context.operand(context.edge(edge).operands()[number]).value)
        .collect()
}

/// What is known of the bits of an integer value; none for other types. `function` tells the
/// exit block, whose arguments are no PHIs.
pub fn known_bits(
    context: &Context,
    function: Option<&crate::mir::MIFunction>,
    value: ValueId,
    depth: usize,
) -> Option<KnownBits> {
    let bits = bits_of(context, value)?;
    if matchers::int_lanes(context, value).is_some() {
        return Some(constant(context, value, bits));
    }
    let unknown = KnownBits::unknown(bits);
    if depth >= MAX_DEPTH {
        return Some(unknown);
    }
    let recurse = |v: ValueId, d: usize| known_bits(context, function, v, d).unwrap_or(unknown);
    if phi_block(context, function, value).is_some() {
        // As LLVM, the incoming values get the last level of the budget. A following PHI must
        // consume it too, including mutual PHI cycles.
        let mut result: Option<KnownBits> = None;
        for v in incoming(context, value) {
            if v == value {
                continue;
            }
            let known = recurse(v, (depth + 1).max(MAX_DEPTH - 1));
            result = Some(match result {
                None => known,
                Some(r) => r.intersect(&known),
            });
        }
        return Some(result.unwrap_or(unknown));
    }
    let ValueProducer::Operation(operation) = context.value(value).owner else {
        return Some(unknown);
    };
    let name = GenericOp::from_id(context.opcode(operation))?;
    if !UNDERSTOOD.contains(&name) {
        return Some(unknown);
    }
    let operand =
        |i: usize| matchers::operand_value(context, context.operation(operation).operands()[i]);
    use GenericOp::*;
    Some(match name {
        Select => recurse(operand(1), depth + 1).intersect(&recurse(operand(2), depth + 1)),
        And | Or | Xor => {
            let (l, r) = (
                recurse(operand(0), depth + 1),
                recurse(operand(1), depth + 1),
            );
            match name {
                And => KnownBits {
                    bits,
                    zero: l.zero | r.zero,
                    one: l.one & r.one,
                },
                Or => KnownBits {
                    bits,
                    zero: l.zero & r.zero,
                    one: l.one | r.one,
                },
                _ => KnownBits {
                    bits,
                    zero: (l.zero & r.zero) | (l.one & r.one),
                    one: (l.zero & r.one) | (l.one & r.zero),
                },
            }
        }
        Add | Sub => {
            let (l, r) = (
                recurse(operand(0), depth + 1),
                recurse(operand(1), depth + 1),
            );
            if name == Add {
                add_carry(l, r, 0)
            } else {
                // LHS - RHS is LHS + ~RHS + 1.
                add_carry(
                    l,
                    KnownBits {
                        bits,
                        zero: r.one,
                        one: r.zero,
                    },
                    1,
                )
            }
        }
        Zext | Sext | Trunc => {
            let Some(inner) = known_bits(context, function, operand(0), depth + 1) else {
                return Some(unknown);
            };
            let mask = unknown.mask();
            if name == Trunc {
                return Some(KnownBits {
                    bits,
                    zero: inner.zero & mask,
                    one: inner.one & mask,
                });
            }
            let high = mask & !inner.mask();
            let sign = 1u128 << (inner.bits - 1);
            if name == Zext || inner.zero & sign != 0 {
                KnownBits {
                    bits,
                    zero: inner.zero | high,
                    one: inner.one,
                }
            } else if inner.one & sign != 0 {
                KnownBits {
                    bits,
                    zero: inner.zero,
                    one: inner.one | high,
                }
            } else {
                KnownBits {
                    bits,
                    zero: inner.zero,
                    one: inner.one,
                }
            }
        }
        _ => shift_known(
            name,
            recurse(operand(0), depth + 1),
            recurse(operand(1), depth + 1),
        ),
    })
}

fn constant_sign_bits(context: &Context, value: ValueId, bits: u32) -> Option<u32> {
    let lanes = matchers::int_lanes(context, value)?;
    let mut result = bits;
    for lane in lanes {
        match lane {
            IntLane::Poison => {}
            IntLane::Undef => return Some(1),
            IntLane::Value(v) => {
                let sign = v >> (bits - 1);
                let flipped = if sign != 0 {
                    v ^ KnownBits::unknown(bits).mask()
                } else {
                    v
                };
                result = result.min(bits - (128 - flipped.leading_zeros()));
            }
        }
    }
    Some(result)
}

/// How many top bits are known to be copies of the sign bit, at least 1 (LLVM's
/// ComputeNumSignBits).
pub fn num_sign_bits(
    context: &Context,
    function: Option<&crate::mir::MIFunction>,
    value: ValueId,
    depth: usize,
) -> u32 {
    let Some(bits) = bits_of(context, value) else {
        return 1;
    };
    if matchers::int_lanes(context, value).is_some() {
        return constant_sign_bits(context, value, bits).unwrap_or(1).max(1);
    }
    let first = if depth < MAX_DEPTH {
        operation_sign_bits(context, function, value, bits, depth)
    } else {
        1
    };
    let mut from_known = 1;
    if let Some(known) = known_bits(context, function, value, depth) {
        let sign = 1u128 << (bits - 1);
        let mask = known.mask();
        if known.zero & sign != 0 {
            from_known = bits - (128 - ((!known.zero) & mask).leading_zeros());
        } else if known.one & sign != 0 {
            from_known = bits - (128 - ((!known.one) & mask).leading_zeros());
        }
    }
    first.max(from_known).max(1)
}

fn operation_sign_bits(
    context: &Context,
    function: Option<&crate::mir::MIFunction>,
    value: ValueId,
    bits: u32,
    depth: usize,
) -> u32 {
    if phi_block(context, function, value).is_some() {
        let values: Vec<ValueId> = incoming(context, value)
            .into_iter()
            .filter(|&v| v != value)
            .collect();
        return values
            .into_iter()
            .map(|v| num_sign_bits(context, function, v, (depth + 1).max(MAX_DEPTH - 1)))
            .min()
            .unwrap_or(1);
    }
    let ValueProducer::Operation(operation) = context.value(value).owner else {
        return 1;
    };
    let Some(name) = GenericOp::from_id(context.opcode(operation)) else {
        return 1;
    };
    if !UNDERSTOOD.contains(&name) {
        return 1;
    }
    let operand =
        |i: usize| matchers::operand_value(context, context.operation(operation).operands()[i]);
    let signs = |v: ValueId| num_sign_bits(context, function, v, depth + 1);
    use GenericOp::*;
    match name {
        Sext => {
            let source = operand(0);
            let source_bits = bits_of(context, source).unwrap_or(bits);
            bits - source_bits + signs(source)
        }
        Trunc => {
            let source = operand(0);
            let source_bits = bits_of(context, source).unwrap_or(bits);
            (signs(source) as i64 - i64::from(source_bits - bits)).max(1) as u32
        }
        Ashr | Shl => {
            let Some(amount_known) = known_bits(context, function, operand(1), depth + 1) else {
                return 1;
            };
            if !amount_known.is_constant() {
                return 1;
            }
            let amount = amount_known.one;
            if amount >= u128::from(bits) {
                return 1;
            }
            let inner = signs(operand(0));
            if name == Ashr {
                bits.min(inner + amount as u32)
            } else if (amount as u32) < inner {
                inner - amount as u32
            } else {
                1
            }
        }
        And | Or | Xor => signs(operand(0)).min(signs(operand(1))),
        Select => signs(operand(1)).min(signs(operand(2))),
        _ => 1,
    }
}
