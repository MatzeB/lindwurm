//! Known bits and sign bits of generic MIR integer values, after LLVM's computeKnownBits and
//! ComputeNumSignBits (Python's `isel/simplify/known_bits.py`).
//!
//! [`known_bits`] returns which bits of an integer, or of every lane of an integer vector, are
//! known zero and known one. It understands constants, the bitwise operations, extensions,
//! truncation, shifts, `add`, `sub`, selects and PHIs; anything else is unknown.
//! [`num_sign_bits`] counts the top bits known to equal the sign bit, and follows the lanes of a
//! `shufflevector` to its inputs as well. Like LLVM both stop at depth 6. Integers of any width
//! are understood, as in Python (vector constants with lanes wider than 128 bits read as
//! unknown).
use super::rewrite::matchers::{self, IntLane};
use crate::ir::{ValueId, ValueProducer};
use crate::mir::{Context, GenericOp, LlvmType, Type};
use num_bigint::{BigUint, Sign};

pub const MAX_DEPTH: usize = 6;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct KnownBits {
    pub bits: u32,
    pub zero: BigUint,
    pub one: BigUint,
}

/// `2^bits - 1`.
fn ones(bits: u32) -> BigUint {
    (BigUint::from(1u8) << bits) - 1u8
}

/// `!x & mask`.
fn not(x: &BigUint, mask: &BigUint) -> BigUint {
    mask ^ (x & mask)
}

fn is_zero(x: &BigUint) -> bool {
    x.bits() == 0
}

impl KnownBits {
    pub fn unknown(bits: u32) -> Self {
        Self {
            bits,
            zero: BigUint::default(),
            one: BigUint::default(),
        }
    }
    pub fn mask(&self) -> BigUint {
        ones(self.bits)
    }
    pub fn is_constant(&self) -> bool {
        (&self.zero | &self.one) == self.mask()
    }
    /// The smallest unsigned value.
    pub fn minimum(&self) -> BigUint {
        self.one.clone()
    }
    /// The largest unsigned value.
    pub fn maximum(&self) -> BigUint {
        not(&self.zero, &self.mask())
    }
    /// The bits the value needs at most: its width less its known leading zeros.
    pub fn count_max_active_bits(&self) -> u32 {
        self.maximum().bits() as u32
    }
    /// What holds for both: the facts they share.
    pub fn intersect(&self, other: &Self) -> Self {
        Self {
            bits: self.bits,
            zero: &self.zero & &other.zero,
            one: &self.one & &other.one,
        }
    }
}

fn bits_of(context: &Context, value: ValueId) -> Option<u32> {
    if context.value(value).ty == Type::State {
        return None;
    }
    match matchers::value_type(context, value) {
        LlvmType::Integer(bits) => Some(bits),
        LlvmType::Vector {
            element,
            scalable: false,
            ..
        } => match *element {
            LlvmType::Integer(bits) => Some(bits),
            _ => None,
        },
        _ => None,
    }
}

/// The lanes of an integer constant, each modulo 2^bits.
fn lanes(context: &Context, value: ValueId, bits: u32) -> Option<Vec<Option<BigUint>>> {
    let undef = |lane: IntLane| match lane {
        IntLane::Value(v) => Some(Some(BigUint::from(v))),
        IntLane::Undef => Some(None),
        IntLane::Poison => None,
    };
    if bits <= 128 {
        // `None` lanes are undef; poison lanes are left out.
        return matchers::int_lanes(context, value)
            .map(|lanes| lanes.into_iter().filter_map(undef).collect());
    }
    if !matches!(matchers::value_type(context, value), LlvmType::Integer(_)) {
        return None;
    }
    let constant = matchers::int_constant(context, value)?;
    let modulus = BigUint::from(1u8) << bits;
    let (sign, magnitude) = constant.clone().into_parts();
    let magnitude = magnitude % &modulus;
    let reduced = if sign == Sign::Minus && !is_zero(&magnitude) {
        modulus - magnitude
    } else {
        magnitude
    };
    Some(vec![Some(reduced)])
}

fn constant(lanes: Vec<Option<BigUint>>, bits: u32) -> KnownBits {
    let mask = ones(bits);
    let (mut zero, mut one) = (mask.clone(), mask.clone());
    let mut any = false;
    for lane in lanes {
        let Some(v) = lane else {
            return KnownBits::unknown(bits);
        };
        any = true;
        zero &= not(&v, &mask);
        one &= &v;
    }
    if !any {
        // Only poison lanes: nothing is known.
        return KnownBits::unknown(bits);
    }
    KnownBits { bits, zero, one }
}

/// LLVM's computeForAddCarry with a known carry in.
fn add_carry(left: &KnownBits, right: &KnownBits, carry: u8) -> KnownBits {
    let mask = left.mask();
    let possible_zero = (left.maximum() + right.maximum() + carry) & &mask;
    let possible_one = (left.minimum() + right.minimum() + carry) & &mask;
    let carry_zero = not(&(&possible_zero ^ &left.zero ^ &right.zero), &mask);
    let carry_one = (&possible_one ^ &left.one ^ &right.one) & &mask;
    let known = (&left.zero | &left.one) & (&right.zero | &right.one) & (carry_zero | carry_one);
    KnownBits {
        bits: left.bits,
        zero: not(&possible_zero, &mask) & &known,
        one: possible_one & known,
    }
}

/// KnownBits::shl, lshr and ashr: the facts shared by every shift amount the amount's known bits
/// allow; all zero if none is valid.
pub fn shift_known(name: GenericOp, value: &KnownBits, amount: &KnownBits) -> KnownBits {
    let (bits, mask) = (value.bits, value.mask());
    let mut result: Option<KnownBits> = None;
    let limit = BigUint::from(bits).min(amount.maximum() + 1u8);
    let limit = u32::try_from(&limit).expect("below the width");
    for shift in 0..limit {
        let wide = BigUint::from(shift);
        if !is_zero(&(&wide & &amount.zero)) || (&wide & &amount.one) != amount.one {
            continue;
        }
        let known = if name == GenericOp::Shl {
            let low = ones(shift);
            KnownBits {
                bits,
                zero: ((&value.zero << shift) | low) & &mask,
                one: (&value.one << shift) & &mask,
            }
        } else {
            let high = &mask ^ (&mask >> shift);
            let (mut zero, mut one) = (&value.zero >> shift, &value.one >> shift);
            let sign = u64::from(bits - 1);
            if name == GenericOp::Lshr || value.zero.bit(sign) {
                zero |= high;
            } else if value.one.bit(sign) {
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
        one: BigUint::default(),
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
    if let Some(lanes) = lanes(context, value, bits) {
        return Some(constant(lanes, bits));
    }
    let unknown = KnownBits::unknown(bits);
    if depth >= MAX_DEPTH {
        return Some(unknown);
    }
    let recurse = |v: ValueId, d: usize| {
        known_bits(context, function, v, d).unwrap_or_else(|| unknown.clone())
    };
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
        return Some(result.unwrap_or_else(|| unknown.clone()));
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
                    zero: &l.zero | &r.zero,
                    one: &l.one & &r.one,
                },
                Or => KnownBits {
                    bits,
                    zero: &l.zero & &r.zero,
                    one: &l.one | &r.one,
                },
                _ => KnownBits {
                    bits,
                    zero: (&l.zero & &r.zero) | (&l.one & &r.one),
                    one: (&l.zero & &r.one) | (&l.one & &r.zero),
                },
            }
        }
        Add | Sub => {
            let (l, r) = (
                recurse(operand(0), depth + 1),
                recurse(operand(1), depth + 1),
            );
            if name == Add {
                add_carry(&l, &r, 0)
            } else {
                // LHS - RHS is LHS + ~RHS + 1.
                add_carry(
                    &l,
                    &KnownBits {
                        bits,
                        zero: r.one.clone(),
                        one: r.zero.clone(),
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
                    zero: &inner.zero & &mask,
                    one: &inner.one & &mask,
                });
            }
            let high = not(&inner.mask(), &mask);
            let sign = u64::from(inner.bits - 1);
            if name == Zext || inner.zero.bit(sign) {
                KnownBits {
                    bits,
                    zero: inner.zero | high,
                    one: inner.one,
                }
            } else if inner.one.bit(sign) {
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
            &recurse(operand(0), depth + 1),
            &recurse(operand(1), depth + 1),
        ),
    })
}

fn constant_sign_bits(lanes: Vec<Option<BigUint>>, bits: u32) -> u32 {
    let mut result = bits;
    for lane in lanes {
        let Some(v) = lane else {
            return 1;
        };
        let flipped = if v.bit(u64::from(bits - 1)) {
            v ^ ones(bits)
        } else {
            v
        };
        result = result.min(bits - flipped.bits() as u32);
    }
    result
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
    if let Some(lanes) = lanes(context, value, bits) {
        return constant_sign_bits(lanes, bits).max(1);
    }
    let first = if depth < MAX_DEPTH {
        operation_sign_bits(context, function, value, bits, depth)
    } else {
        1
    };
    let mut from_known = 1;
    if let Some(known) = known_bits(context, function, value, depth) {
        let sign = u64::from(bits - 1);
        let mask = known.mask();
        if known.zero.bit(sign) {
            from_known = bits - not(&known.zero, &mask).bits() as u32;
        } else if known.one.bit(sign) {
            from_known = bits - not(&known.one, &mask).bits() as u32;
        }
    }
    first.max(from_known).max(1)
}

/// A lane of a shuffle is a lane of one of its inputs: the fewer sign bits of the inputs its mask
/// reads. A lane the mask leaves poison takes part in nothing.
fn shuffle_sign_bits(
    context: &Context,
    function: Option<&crate::mir::MIFunction>,
    value: ValueId,
    bits: u32,
    depth: usize,
) -> u32 {
    let ValueProducer::Operation(operation) = context.value(value).owner else {
        return 1;
    };
    let operand =
        |i: usize| matchers::operand_value(context, context.operation(operation).operands()[i]);
    let LlvmType::Vector {
        count,
        scalable: false,
        ..
    } = matchers::value_type(context, operand(0))
    else {
        return 1;
    };
    let Some(mask) = matchers::vector_mask(context, value) else {
        return 1;
    };
    let lanes = count as usize;
    let mut result = bits;
    if mask.iter().any(|index| index.is_some_and(|i| i < lanes)) {
        result = result.min(num_sign_bits(context, function, operand(0), depth + 1));
    }
    if mask.iter().any(|index| index.is_some_and(|i| i >= lanes)) {
        result = result.min(num_sign_bits(context, function, operand(1), depth + 1));
    }
    result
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
    if name == GenericOp::ShuffleVector {
        return shuffle_sign_bits(context, function, value, bits, depth);
    }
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
            let Some(amount) = u32::try_from(&amount_known.one).ok().filter(|&a| a < bits) else {
                return 1;
            };
            let inner = signs(operand(0));
            if name == Ashr {
                bits.min(inner + amount)
            } else if amount < inner {
                inner - amount
            } else {
                1
            }
        }
        And | Or | Xor => signs(operand(0)).min(signs(operand(1))),
        Select => signs(operand(1)).min(signs(operand(2))),
        _ => 1,
    }
}
