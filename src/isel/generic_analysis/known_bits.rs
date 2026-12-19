//! Known bits and sign bits of generic MIR integer terms, after LLVM's computeKnownBits and
//! ComputeNumSignBits (Python's `isel/generic_analysis/known_bits.py`).
//!
//! [`known_bits`] returns which bits of an integer, or of every lane of an integer vector, are
//! known zero and known one. It understands constants, the bitwise operations, extensions,
//! truncation, shifts, `add`, `sub`, selects and PHIs; anything else is unknown.
//! [`num_sign_bits`] counts the top bits known to equal the sign bit, and follows the lanes of a
//! `shufflevector` to its inputs as well. Like LLVM both stop at depth 6.
//!
//! Both work on [`Term`]s, MIR values or constants, read through [`Terms`]: the simplifier's
//! context, or [`Plain`] MIR for the rewrites and selection ([`value_known_bits`],
//! [`value_num_sign_bits`]).
use crate::ir::{BlockId, ValueId, ValueProducer};
use crate::isel::simplify::constant::{C, Const};
use crate::isel::simplify::context::{self, IntLane, Sx, Term, int_lanes, scalar};
use crate::mir::{Context, GenericOp, LlvmType, MIFunction};
use num_bigint::{BigInt, BigUint};
use num_traits::{ToPrimitive, Zero};

pub const MAX_DEPTH: usize = 6;

/// What the analyses read of terms: their constants, types and PHIs.
pub trait Terms {
    fn mir(&self) -> &Context;
    /// Python's `as_constant()`.
    fn as_constant(&self, term: &Term) -> Option<C>;
    /// Python's `term_type()`.
    fn term_type(&self, term: &Term) -> Option<LlvmType>;
    /// Python's `phi_block()`.
    fn phi_block(&self, term: &Term) -> Option<BlockId>;
}

impl Terms for Sx<'_> {
    fn mir(&self) -> &Context {
        self.mir
    }
    fn as_constant(&self, term: &Term) -> Option<C> {
        context::as_constant(self, term)
    }
    fn term_type(&self, term: &Term) -> Option<LlvmType> {
        context::term_type(self, term)
    }
    fn phi_block(&self, term: &Term) -> Option<BlockId> {
        context::phi_block(self, term)
    }
}

/// MIR without a simplification context; `function` tells the exit block, whose arguments are
/// no PHIs.
pub struct Plain<'a> {
    pub mir: &'a Context,
    pub function: Option<&'a MIFunction>,
}

impl Terms for Plain<'_> {
    fn mir(&self) -> &Context {
        self.mir
    }
    fn as_constant(&self, term: &Term) -> Option<C> {
        match term {
            Term::Const(constant) => Some(constant.clone()),
            Term::Value(value) => context::read_constant(self.mir, *value),
        }
    }
    fn term_type(&self, term: &Term) -> Option<LlvmType> {
        match term {
            Term::Const(constant) => Some(constant.ty().clone()),
            Term::Value(value) => context::logical_type(&self.mir.value(*value).ty),
        }
    }
    fn phi_block(&self, term: &Term) -> Option<BlockId> {
        context::phi_block_in(self.mir, self.function, term)
    }
}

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
    /// What holds for both: the facts they share.
    pub fn intersect(&self, other: &Self) -> Self {
        Self {
            bits: self.bits,
            zero: &self.zero & &other.zero,
            one: &self.one & &other.one,
        }
    }
    /// The bit length of the largest possible value.
    pub fn count_max_active_bits(&self) -> u32 {
        self.maximum().bits() as u32
    }
}

fn bits_of<S: Terms + ?Sized>(source: &S, term: &Term) -> Option<u32> {
    match scalar(&source.term_type(term)?) {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

fn constant(constant: &Const, bits: u32) -> KnownBits {
    let Some(lanes) = int_lanes(constant) else {
        return KnownBits::unknown(bits);
    };
    let mask = ones(bits);
    let (mut zero, mut one) = (mask.clone(), mask.clone());
    for lane in lanes {
        let value = match lane {
            IntLane::Poison => continue,
            IntLane::Undef => return KnownBits::unknown(bits),
            IntLane::Int(value) => value.to_biguint().expect("a lane modulo 2^bits"),
        };
        zero &= not(&value, &mask);
        one &= value;
    }
    if !is_zero(&(&zero & &one)) {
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

/// What each edge into the block of a block argument feeds it (Python's `incoming()`, without
/// the predecessors).
fn incoming_values(mir: &Context, argument: ValueId) -> Vec<ValueId> {
    let ValueProducer::Block(block) = mir.value(argument).owner else {
        return Vec::new();
    };
    let number = mir.value(argument).number();
    mir.block(block)
        .incoming()
        .iter()
        .filter_map(|&edge| mir.operand(mir.edge(edge).operands()[number]).value)
        .collect()
}

/// The defining operation of a term understood by name, and its operand values.
fn operation_of(mir: &Context, term: &Term) -> Option<(GenericOp, Vec<ValueId>)> {
    let ValueProducer::Operation(operation) = mir.value(term.value()?).owner else {
        return None;
    };
    let name = GenericOp::from_id(mir.opcode(operation))?;
    let operands = mir
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| crate::isel::rewrite::matchers::operand_value(mir, o))
        .collect();
    Some((name, operands))
}

/// What is known of the bits of an integer term; None for other types.
pub fn known_bits<S: Terms + ?Sized>(source: &S, term: &Term, depth: usize) -> Option<KnownBits> {
    known_bits_without(source, term, depth, None)
}

/// [`known_bits`] with nothing known of `unknown_value`, for a caller that plans to change it.
fn known_bits_without<S: Terms + ?Sized>(
    source: &S,
    term: &Term,
    depth: usize,
    unknown_value: Option<ValueId>,
) -> Option<KnownBits> {
    let bits = bits_of(source, term)?;
    if matches!(term, Term::Value(value) if Some(*value) == unknown_value) {
        return Some(KnownBits::unknown(bits));
    }
    if let Some(c) = source.as_constant(term) {
        return Some(constant(&c, bits));
    }
    let unknown = KnownBits::unknown(bits);
    let Term::Value(value) = term else {
        return Some(unknown);
    };
    if depth >= MAX_DEPTH {
        return Some(unknown);
    }
    let recurse = |v: ValueId, d: usize| {
        known_bits_without(source, &Term::Value(v), d, unknown_value)
            .unwrap_or_else(|| unknown.clone())
    };
    if source.phi_block(term).is_some() {
        // As LLVM, the incoming values get the last level of the budget. A following PHI must
        // consume it too, including mutual PHI cycles.
        let mut result: Option<KnownBits> = None;
        for v in incoming_values(source.mir(), *value) {
            if v == *value {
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
    let Some((name, operands)) = operation_of(source.mir(), term) else {
        return Some(unknown);
    };
    if !UNDERSTOOD.contains(&name) {
        return Some(unknown);
    }
    use GenericOp::*;
    Some(match name {
        Select => recurse(operands[1], depth + 1).intersect(&recurse(operands[2], depth + 1)),
        And | Or | Xor => {
            let (l, r) = (
                recurse(operands[0], depth + 1),
                recurse(operands[1], depth + 1),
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
                recurse(operands[0], depth + 1),
                recurse(operands[1], depth + 1),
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
            let Some(inner) =
                known_bits_without(source, &Term::Value(operands[0]), depth + 1, unknown_value)
            else {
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
        // Shifts
        _ => shift_known(
            name,
            &recurse(operands[0], depth + 1),
            &recurse(operands[1], depth + 1),
        ),
    })
}

fn constant_sign_bits(constant: &Const, bits: u32) -> Option<u32> {
    let lanes = int_lanes(constant)?;
    let mut result = bits;
    for lane in lanes {
        let value = match lane {
            IntLane::Poison => continue,
            IntLane::Undef => return Some(1),
            IntLane::Int(value) => value,
        };
        let flipped = if value.bit(u64::from(bits - 1)) {
            value ^ context::mask(bits)
        } else {
            value
        };
        result = result.min(bits - flipped.bits() as u32);
    }
    Some(result)
}

/// How many top bits are known to be copies of the sign bit, at least 1 (LLVM's
/// ComputeNumSignBits).
pub fn num_sign_bits<S: Terms + ?Sized>(source: &S, term: &Term, depth: usize) -> u32 {
    let Some(bits) = bits_of(source, term) else {
        return 1;
    };
    if let Some(c) = source.as_constant(term) {
        return match constant_sign_bits(&c, bits) {
            Some(0) | None => 1,
            Some(result) => result,
        };
    }
    let mut first = 1;
    if depth < MAX_DEPTH && matches!(term, Term::Value(_)) {
        first = operation_sign_bits(source, term, bits, depth);
    }
    let mut from_known = 1;
    if let Some(known) = known_bits(source, term, depth) {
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

/// What Python's `shuffle_mask` raises ValueError for: a value that is no valid mask.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct InvalidMask;

/// Decode the mask operand of a shufflevector, as Python's `llvm_ir.instructions.shuffle_mask`:
/// `Err` where Python raises ValueError, `Ok(None)` for a scalable mask.
pub fn shuffle_mask(mask: &Const) -> Result<Option<Vec<Option<BigInt>>>, InvalidMask> {
    let LlvmType::Vector {
        count,
        scalable,
        element,
    } = mask.ty()
    else {
        return Err(InvalidMask);
    };
    if **element != LlvmType::Integer(32) {
        return Err(InvalidMask);
    }
    let element = match mask {
        Const::Zero { .. } => Some(BigInt::zero()),
        Const::Undef { .. } | Const::Poison { .. } => None,
        Const::Vector { lanes, .. } if !*scalable => {
            return lanes
                .iter()
                .map(|lane| match &**lane {
                    Const::Int { value, .. } => Ok(Some(value.clone())),
                    Const::Undef { .. } | Const::Poison { .. } => Ok(None),
                    _ => Err(InvalidMask),
                })
                .collect::<Result<Vec<_>, InvalidMask>>()
                .map(Some);
        }
        _ => return Err(InvalidMask),
    };
    if *scalable {
        return Ok(None);
    }
    Ok(Some(vec![element; *count as usize]))
}

/// A lane of a shuffle is a lane of one of its inputs: the fewer sign bits of the inputs its mask
/// reads. A lane the mask leaves poison takes part in nothing.
fn shuffle_sign_bits<S: Terms + ?Sized>(
    source: &S,
    operands: &[ValueId],
    bits: u32,
    depth: usize,
) -> u32 {
    let input = source.term_type(&Term::Value(operands[0]));
    let mask_constant = source.as_constant(&Term::Value(operands[2]));
    let (
        Some(LlvmType::Vector {
            count,
            scalable: false,
            ..
        }),
        Some(mask_constant),
    ) = (input, mask_constant)
    else {
        return 1;
    };
    // Python raises ValueError for an invalid mask; there is none in valid MIR.
    let Ok(Some(mask)) = shuffle_mask(&mask_constant) else {
        return 1;
    };
    let lanes = BigInt::from(count);
    let mut result = bits;
    if mask
        .iter()
        .any(|index| index.as_ref().is_some_and(|i| *i < lanes))
    {
        result = result.min(num_sign_bits(source, &Term::Value(operands[0]), depth + 1));
    }
    if mask
        .iter()
        .any(|index| index.as_ref().is_some_and(|i| *i >= lanes))
    {
        result = result.min(num_sign_bits(source, &Term::Value(operands[1]), depth + 1));
    }
    result
}

fn operation_sign_bits<S: Terms + ?Sized>(source: &S, term: &Term, bits: u32, depth: usize) -> u32 {
    let value = term.value().expect("not a constant");
    if source.phi_block(term).is_some() {
        return incoming_values(source.mir(), value)
            .into_iter()
            .filter(|&v| v != value)
            .map(|v| num_sign_bits(source, &Term::Value(v), (depth + 1).max(MAX_DEPTH - 1)))
            .min()
            .unwrap_or(1);
    }
    let Some((name, operands)) = operation_of(source.mir(), term) else {
        return 1;
    };
    if name == GenericOp::ShuffleVector {
        return shuffle_sign_bits(source, &operands, bits, depth);
    }
    if !UNDERSTOOD.contains(&name) {
        return 1;
    }
    let signs = |v: ValueId| num_sign_bits(source, &Term::Value(v), depth + 1);
    use GenericOp::*;
    match name {
        Sext => {
            let input = operands[0];
            let source_bits = bits_of(source, &Term::Value(input)).unwrap_or(bits);
            bits - source_bits + signs(input)
        }
        Trunc => {
            let input = operands[0];
            let source_bits = bits_of(source, &Term::Value(input)).unwrap_or(bits);
            (i64::from(signs(input)) - (i64::from(source_bits) - i64::from(bits))).max(1) as u32
        }
        Ashr | Shl => {
            let Some(amount_known) = known_bits(source, &Term::Value(operands[1]), depth + 1)
            else {
                return 1;
            };
            if !amount_known.is_constant() {
                return 1;
            }
            let Some(amount) = amount_known.one.to_u32().filter(|&a| a < bits) else {
                return 1;
            };
            let inner = signs(operands[0]);
            if name == Ashr {
                bits.min(inner + amount)
            } else if amount < inner {
                inner - amount
            } else {
                1
            }
        }
        And | Or | Xor => signs(operands[0]).min(signs(operands[1])),
        Select => signs(operands[1]).min(signs(operands[2])),
        _ => 1,
    }
}

/// [`known_bits`] of a MIR value outside the simplifier.
pub fn value_known_bits(
    mir: &Context,
    function: Option<&MIFunction>,
    value: ValueId,
    depth: usize,
) -> Option<KnownBits> {
    known_bits(&Plain { mir, function }, &Term::Value(value), depth)
}

/// [`value_known_bits`] with nothing known of `unknown_value`, for a caller that plans to change it.
pub fn value_known_bits_without(
    mir: &Context,
    function: Option<&MIFunction>,
    value: ValueId,
    unknown_value: ValueId,
) -> Option<KnownBits> {
    let term = Term::Value(value);
    known_bits_without(&Plain { mir, function }, &term, 0, Some(unknown_value))
}

/// [`num_sign_bits`] of a MIR value outside the simplifier.
pub fn value_num_sign_bits(
    mir: &Context,
    function: Option<&MIFunction>,
    value: ValueId,
    depth: usize,
) -> u32 {
    num_sign_bits(&Plain { mir, function }, &Term::Value(value), depth)
}
