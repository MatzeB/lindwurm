//! `half` and `bfloat` in and out of `float`, computed on their bits in generic MIR, for
//! operations on 16-bit floating-point values of a target that has no arithmetic of them (Python
//! `isel/half_bits.py`): the operation is done in `float` and rounded back, as LLVM promotes them.
//! For `fadd`, `fsub`, the minimums and the maximums this is exact, as `float` has more than twice
//! the precision plus two bits of either type, so rounding twice gives the result of rounding
//! once.
//!
//! ```text
//!     %f = to_float(%bits)            ; i16 -> float
//!     %sum = fadd float %f, %g
//!     %back = from_float(%sum)        ; float -> i16, to nearest, ties to even
//! ```
//!
//! `bfloat` is the upper half of a `float`: it is widened by a shift and narrowed by rounding the
//! lower half away; a NaN keeps its sign and upper payload and is made quiet. `half` follows
//! Fabian Giesen's conversions (`half_to_float_fast5`, `float_to_half_fast3_rtne`): normal numbers
//! move their exponent, and subnormal ones go through a `float` addition or subtraction of a power
//! of two, which shifts the mantissa and rounds it. A `half` NaN made from a `float` is the quiet
//! 0x7e00 with the sign.

use super::generic_build::{build_fconst, build_iconst};
use super::rewrite::RewriteContext;
use crate::ir::{BlockId, ValueId};
use crate::mir::generic::{BinOp, Cast, Compare, Predicate, Select};
use crate::mir::{GenericOp, LlvmType};

fn i16_type() -> LlvmType {
    LlvmType::Integer(16)
}
fn i32_type() -> LlvmType {
    LlvmType::Integer(32)
}

/// Whether `ty` is one of the 16-bit floating-point types this module converts.
pub fn is_half_type(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Half | LlvmType::BFloat)
}

fn binary<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    op: GenericOp,
    ty: &LlvmType,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(block, op, ty, &[a, b], BinOp::new())
}

/// An i32 constant of the unsigned `value`.
fn constant<X>(cx: &mut RewriteContext<'_, X>, value: u32) -> ValueId {
    build_iconst(cx.context, cx.function, i32_type(), value as i32)
}

fn cast<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    op: GenericOp,
    ty: &LlvmType,
    value: ValueId,
) -> ValueId {
    cx.build_value(block, op, ty, &[value], Cast::new())
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    predicate: Predicate,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[a, b],
        Compare::new(predicate),
    )
}

fn select<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    condition: ValueId,
    a: ValueId,
    b: ValueId,
) -> ValueId {
    cx.build_value(
        block,
        GenericOp::Select,
        i32_type(),
        &[condition, a, b],
        Select::new(),
    )
}

fn float_of<X>(cx: &mut RewriteContext<'_, X>, block: BlockId, bits: ValueId) -> ValueId {
    cast(cx, block, GenericOp::Bitcast, &LlvmType::Float, bits)
}

fn bits_of<X>(cx: &mut RewriteContext<'_, X>, block: BlockId, value: ValueId) -> ValueId {
    cast(cx, block, GenericOp::Bitcast, &i32_type(), value)
}

fn float_constant<X>(cx: &mut RewriteContext<'_, X>, bits: u32) -> ValueId {
    let text =
        crate::llvm_print::format_value_literal(&crate::llvm_ir::Type::Float, u128::from(bits))
            .expect("a float literal");
    build_fconst(cx.context, cx.function, &LlvmType::Float, text)
}

/// The `float` of the `half` or `bfloat` whose i16 bits are `bits`.
pub fn to_float<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &LlvmType,
    bits: ValueId,
) -> ValueId {
    let i32 = i32_type();
    let wide = cast(cx, block, GenericOp::Zext, &i32, bits);
    if *ty == LlvmType::BFloat {
        let sixteen = constant(cx, 16);
        let shifted = binary(cx, block, GenericOp::Shl, &i32, wide, sixteen);
        return float_of(cx, block, shifted);
    }
    assert_eq!(*ty, LlvmType::Half);
    // Exponent and mantissa in place: the exponent bias moves from 15 to 127.
    let low_mask = constant(cx, 0x7FFF);
    let low = binary(cx, block, GenericOp::And, &i32, wide, low_mask);
    let thirteen = constant(cx, 13);
    let magnitude = binary(cx, block, GenericOp::Shl, &i32, low, thirteen);
    let exponent_mask = constant(cx, 0x0F80_0000);
    let exponent = binary(cx, block, GenericOp::And, &i32, magnitude, exponent_mask);
    let bias = constant(cx, 112 << 23);
    let rebiased = binary(cx, block, GenericOp::Add, &i32, magnitude, bias);
    // Infinity and NaN: the largest exponent of `float`.
    let bias = constant(cx, 112 << 23);
    let special = binary(cx, block, GenericOp::Add, &i32, rebiased, bias);
    // Zero and subnormals: 2^-14 * (1 + m / 1024) - 2^-14 = m * 2^-24.
    let one = constant(cx, 1 << 23);
    let shifted_bits = binary(cx, block, GenericOp::Add, &i32, rebiased, one);
    let shifted = float_of(cx, block, shifted_bits);
    let smallest = float_constant(cx, 113 << 23);
    let difference = binary(
        cx,
        block,
        GenericOp::Fsub,
        &LlvmType::Float,
        shifted,
        smallest,
    );
    let renormalized = bits_of(cx, block, difference);
    let largest = constant(cx, 0x0F80_0000);
    let is_special = compare(cx, block, Predicate::Eq, exponent, largest);
    let result = select(cx, block, is_special, special, rebiased);
    let zero = constant(cx, 0);
    let is_small = compare(cx, block, Predicate::Eq, exponent, zero);
    let result = select(cx, block, is_small, renormalized, result);
    let sign_mask = constant(cx, 0x8000);
    let sign_bit = binary(cx, block, GenericOp::And, &i32, wide, sign_mask);
    let sixteen = constant(cx, 16);
    let sign = binary(cx, block, GenericOp::Shl, &i32, sign_bit, sixteen);
    let joined = binary(cx, block, GenericOp::Or, &i32, result, sign);
    float_of(cx, block, joined)
}

/// The i16 bits of the `half` or `bfloat` nearest to the `float` `value`, ties to even.
pub fn from_float<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    ty: &LlvmType,
    value: ValueId,
) -> ValueId {
    let i32 = i32_type();
    let bits = bits_of(cx, block, value);
    if *ty == LlvmType::BFloat {
        let mask = constant(cx, 0x7FFF_FFFF);
        let magnitude = binary(cx, block, GenericOp::And, &i32, bits, mask);
        let infinity = constant(cx, 0x7F80_0000);
        let nan = compare(cx, block, Predicate::Ugt, magnitude, infinity);
        let sixteen = constant(cx, 16);
        let upper = binary(cx, block, GenericOp::Lshr, &i32, bits, sixteen);
        let one = constant(cx, 1);
        let odd = binary(cx, block, GenericOp::And, &i32, upper, one);
        let half_ulp = constant(cx, 0x7FFF);
        let biased = binary(cx, block, GenericOp::Add, &i32, bits, half_ulp);
        let even = binary(cx, block, GenericOp::Add, &i32, biased, odd);
        let sixteen = constant(cx, 16);
        let rounded = binary(cx, block, GenericOp::Lshr, &i32, even, sixteen);
        let quiet_bit = constant(cx, 0x40);
        let quiet = binary(cx, block, GenericOp::Or, &i32, upper, quiet_bit);
        let chosen = select(cx, block, nan, quiet, rounded);
        return cast(cx, block, GenericOp::Trunc, &i16_type(), chosen);
    }
    assert_eq!(*ty, LlvmType::Half);
    let sign_mask = constant(cx, 0x8000_0000);
    let sign = binary(cx, block, GenericOp::And, &i32, bits, sign_mask);
    let mask = constant(cx, 0x7FFF_FFFF);
    let magnitude = binary(cx, block, GenericOp::And, &i32, bits, mask);
    // Beyond the largest half: infinity, or the quiet NaN.
    let infinity = constant(cx, 0x7F80_0000);
    let nan = compare(cx, block, Predicate::Ugt, magnitude, infinity);
    let quiet_nan = constant(cx, 0x7E00);
    let half_infinity = constant(cx, 0x7C00);
    let special = select(cx, block, nan, quiet_nan, half_infinity);
    let limit = constant(cx, 143 << 23);
    let overflows = compare(cx, block, Predicate::Uge, magnitude, limit);
    // Below the smallest normal half: adding 0.5 shifts the mantissa into the low bits and
    // rounds it.
    let smallest = constant(cx, 113 << 23);
    let small = compare(cx, block, Predicate::Ult, magnitude, smallest);
    let magnitude_float = float_of(cx, block, magnitude);
    let point_five = float_constant(cx, 126 << 23);
    let sum = binary(
        cx,
        block,
        GenericOp::Fadd,
        &LlvmType::Float,
        magnitude_float,
        point_five,
    );
    let sum_bits = bits_of(cx, block, sum);
    let point_five_bits = constant(cx, 126 << 23);
    let subnormal = binary(cx, block, GenericOp::Sub, &i32, sum_bits, point_five_bits);
    // Normal: rebias the exponent, round the 13 dropped bits to even.
    let thirteen = constant(cx, 13);
    let dropped = binary(cx, block, GenericOp::Lshr, &i32, magnitude, thirteen);
    let one = constant(cx, 1);
    let odd = binary(cx, block, GenericOp::And, &i32, dropped, one);
    // ((15 - 127) << 23) + 0xFFF, in 32 bits.
    let rebias = constant(cx, ((-112i32 << 23) + 0xFFF) as u32);
    let biased = binary(cx, block, GenericOp::Add, &i32, magnitude, rebias);
    let even = binary(cx, block, GenericOp::Add, &i32, biased, odd);
    let thirteen = constant(cx, 13);
    let normal = binary(cx, block, GenericOp::Lshr, &i32, even, thirteen);
    let result = select(cx, block, small, subnormal, normal);
    let result = select(cx, block, overflows, special, result);
    let sixteen = constant(cx, 16);
    let sign_low = binary(cx, block, GenericOp::Lshr, &i32, sign, sixteen);
    let result = binary(cx, block, GenericOp::Or, &i32, result, sign_low);
    cast(cx, block, GenericOp::Trunc, &i16_type(), result)
}
