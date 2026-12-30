//! Which low bits of an integer value its users can tell apart (Python's
//! `isel/generic_analysis/demanded_bits.py`).
//!
//! [`demanded_low_bits`] follows a value's users through arithmetic and logic whose low result
//! bits depend on the low operand bits alone, up to a mask, a truncation or a constant shift that
//! bounds the input bits; a narrow form of LLVM's SimplifyDemandedBits.
//!
//! A user with poison flags (`trunc nuw`, `add nsw`, `lshr exact`, `or disjoint`) can observe the
//! bits above: by default it reads them all. A rewrite that passes a `flagged` list walks through
//! such users as through unflagged ones and receives them in the list; if it then changes the
//! value, it has to clear their flags with [`drop_poison_flags`], as LLVM's SimplifyDemandedBits
//! drops the poison-generating flags of the instructions it simplifies through.
use crate::ir::{OperandOwner, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::generic::GenericProps;
use crate::mir::{Context, GenericOp, LlvmType, Type};
use num_bigint::BigInt;

/// How far [`demanded_low_bits`] follows a value's users.
pub const DEMAND_DEPTH: u32 = 4;

/// The integer flags that make a result poison where they do not hold: nsw, nuw, exact and
/// disjoint.
pub const POISON_FLAGS: u32 = 1 | 2 | 4 | 8;

/// Logical integer width, or the legalized carrier width.
pub(crate) fn value_bits(context: &Context, value: ValueId) -> u32 {
    if let LlvmType::Integer(bits) = matchers::value_type(context, value) {
        return bits;
    }
    match context.value(value).ty.unconstrained() {
        Type::Scalar { bits, .. } => *bits,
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

fn reverses(context: &Context, user: OperationId, name: GenericOp) -> bool {
    name == GenericOp::Bswap
        || (name == GenericOp::BuiltinCall
            && matchers::builtin_record(context, user).is_some_and(|call| {
                call.callee_name.starts_with(b"llvm.bswap.i")
                    || call.callee_name.starts_with(b"llvm.bitreverse.i")
            }))
}

/// Low bits discarded by every user, rounded down to whole bytes.
/// An exact shift observes the discarded bits, too.
fn discarded_low_bits(context: &Context, value: ValueId) -> u32 {
    let width = value_bits(context, value);
    let mut discarded = width;
    for &use_ in context.value(value).uses() {
        let OperandOwner::Operation(user) = context.operand(use_).owner else {
            return 0;
        };
        if context.opcode(user) != GenericOp::Lshr.id()
            || context.operation(user).operands()[0] != use_
            || matches!(matchers::generic(context,user),GenericProps::BinOp(record) if record.flags.0 & POISON_FLAGS != 0)
        {
            return 0;
        }
        let Some(count) = constant(context, matchers::data_inputs(context, user)[1])
            .and_then(|c| u32::try_from(c).ok())
            .filter(|&c| c < width)
        else {
            return 0;
        };
        discarded = discarded.min(count & !7);
    }
    discarded
}

/// How many low bits of integer `value` its users can tell apart, at most its width. Any user
/// but those of the module description reads all.
pub fn demanded_low_bits(context: &Context, value: ValueId, depth: u32) -> u32 {
    demanded_low_bits_through(context, value, depth, None)
}

/// [`demanded_low_bits`] that, with `flagged`, counts users with poison flags by their operation
/// alone and appends them to the list, which a rewrite that changes the bits above the result
/// has to pass to [`drop_poison_flags`]. Its contents mean nothing when the result is the full
/// width. Without `flagged`, such a user reads all bits.
pub fn demanded_low_bits_through(
    context: &Context,
    value: ValueId,
    depth: u32,
    mut flagged: Option<&mut Vec<OperationId>>,
) -> u32 {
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
            GenericProps::BinOp(record) if record.flags.0 & POISON_FLAGS != 0
        ) || matches!(
            matchers::generic(context, user),
            GenericProps::Cast(record) if record.flags.0 & POISON_FLAGS != 0
        ) {
            match flagged.as_deref_mut() {
                None => return width,
                Some(flagged) => flagged.push(user),
            }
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
                let mut read = demanded_low_bits_through(
                    context,
                    result.expect("a result"),
                    depth - 1,
                    flagged.as_deref_mut(),
                );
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
                let output = demanded_low_bits_through(
                    context,
                    result.expect("a result"),
                    depth - 1,
                    flagged.as_deref_mut(),
                );
                if name == GenericOp::Shl {
                    output.saturating_sub(count)
                } else {
                    width.min(output + count)
                }
            }
            _ if reverses(context, user, name) => {
                width - discarded_low_bits(context, result.expect("a reversal result"))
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

/// Clear the poison flags of the users [`demanded_low_bits_through`] walked through: the value
/// they read changes above the bits they pass on, and `trunc nuw` of `x - q * 255` rewritten to
/// `x + q` would be poison.
pub fn drop_poison_flags(context: &mut Context, users: &[OperationId]) {
    for &user in users {
        let properties = context
            .properties_mut::<crate::mir::OperationProperties>(user)
            .expect("MIR properties");
        match properties.generic_mut() {
            GenericProps::BinOp(record) => record.flags.0 &= !POISON_FLAGS,
            GenericProps::Cast(record) => record.flags.0 &= !POISON_FLAGS,
            _ => unreachable!("a flagged binary operation or cast"),
        }
    }
}

/// `constant` as a signed number of `bits` bits: what a multiplication by it does to the low
/// `bits` bits of a product. 255 is -1 in 8 bits (Python's `signed_low_bits`, which the
/// simplifier shares).
pub use crate::isel::generic_rewrite::signed_low_bits;
