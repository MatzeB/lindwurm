//! Lower integers wider than 64 bits to i64 limbs before scalar legalization (Python's
//! `isel/wide_integers.py`).
//!
//! As LLVM's LegalizeTypes: a width is promoted to the next power of two (at least 128) and
//! expanded into that many i64 limbs, low first; the bits above the width are zero in every
//! limb. Up to [`MAX_WIDE_BITS`], wider is rejected.
//!
//! Join/extract operations retain logical values at CFG and ABI boundaries; a target must select
//! those boundaries as limbs, low first; intrinsics of more than two limbs are rejected. Memory is
//! little-endian, accesses exactly the store size, with the original access attributes; the pieces
//! of a volatile load or of any store pass state serially, those of other loads, with
//! `parallel_loads`, read in parallel. Atomic accesses are not split. Multiplication stops at 128
//! bits.
//!
//! With `carry_operations`, addition and subtraction chain g.add_carry and g.sub_borrow, which
//! the target must select; without, they compute each carry with unsigned comparisons.
//!
//! (Wide integer bitcasts of constant expressions are not handled yet.)
use super::rewrite::builder::{Arg, Const, as_value, replace_pure};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::state::{input_state, join_states};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};
use std::collections::HashSet;

const I1: LlvmType = LlvmType::Integer(1);
const I64: LlvmType = LlvmType::Integer(64);

/// The widest integer lowered. Bitwise operations, memory and comparisons grow linearly with the
/// limbs, shifts with limbs times their logarithm; beyond this an expansion would be a block of
/// thousands of operations.
pub const MAX_WIDE_BITS: u32 = 4096;

type R<T> = Result<T, String>;

/// `x` modulo a positive `m`, never negative (Python's `%`).
fn modulo(x: &BigInt, m: &BigInt) -> BigInt {
    ((x % m) + m) % m
}

fn wide_bits<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<u32> {
    if cx.context.value(value).ty == Type::State {
        return None;
    }
    match cx.value_type(value) {
        LlvmType::Integer(bits) if bits > 64 => Some(bits),
        _ => None,
    }
}

/// How many i64 limbs an integer wider than 64 bits takes: as LLVM's LegalizeTypes, the next
/// power of two, promoted, then halved until the halves are legal.
fn limbs(bits: u32) -> usize {
    (128usize).max(1usize << (usize::BITS - (bits as usize - 1).leading_zeros())) / 64
}

fn constant<X>(cx: &mut RewriteContext<'_, X>, anchor: OperationId, value: &BigInt) -> ValueId {
    let modulus = BigInt::one() << 64;
    let mut value = modulo(value, &modulus);
    if value >= (BigInt::one() << 63) {
        value -= modulus;
    }
    let block = cx.block_of(anchor);
    as_value(cx.context, block, &Arg::Const(Const::Int(I64, value)))
}

fn small<X>(cx: &mut RewriteContext<'_, X>, anchor: OperationId, value: i64) -> ValueId {
    constant(cx, anchor, &BigInt::from(value))
}

fn int_of<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<BigInt> {
    matchers::int_constant(cx.context, value).cloned()
}

/// A limb operation with a zero or all-ones constant operand, which the limbs above a value's
/// width and extensions make common: nothing after this pass simplifies them.
fn fold<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    inputs: &[ValueId],
) -> Option<ValueId> {
    use GenericOp::*;
    let [left, right] = inputs[..] else {
        return None;
    };
    let (a, b) = (int_of(cx, left), int_of(cx, right));
    let is = |v: &Option<BigInt>, n: i64| v.as_ref().is_some_and(|v| *v == BigInt::from(n));
    if matches!(op, Shl | Lshr | Ashr) {
        return (is(&b, 0) || is(&a, 0)).then_some(left);
    }
    if op == Mul {
        // The cross products with the zero limbs of an extended factor.
        if is(&a, 0) || is(&b, 0) {
            return Some(small(cx, anchor, 0));
        }
        if is(&b, 1) {
            return Some(left);
        }
        if is(&a, 1) {
            return Some(right);
        }
        return None;
    }
    if !matches!(op, And | Or | Xor | Add | Sub) {
        return None;
    }
    if is(&b, 0) && op != And {
        return Some(left);
    }
    if is(&a, 0) && matches!(op, Or | Xor | Add) {
        return Some(right);
    }
    if op == And {
        if is(&a, 0) || is(&b, 0) {
            return Some(small(cx, anchor, 0));
        }
        if is(&b, -1) {
            return Some(left);
        }
        if is(&a, -1) {
            return Some(right);
        }
    }
    None
}

/// Make an operation in front of `anchor` on its inputs, an i64 unless `ty` says otherwise; the
/// result is a word that inherits nothing of the wide operation's flags or value facts.
fn emit<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    inputs: &[ValueId],
    ty: Option<&LlvmType>,
    fields: Fields,
) -> R<ValueId> {
    if ty.is_none()
        && let Some(folded) = fold(cx, anchor, op, inputs)
    {
        return Ok(folded);
    }
    let operation = cx
        .build(op)
        .before(anchor)
        .fresh()
        .ty(ty.unwrap_or(&I64))
        .operands(inputs.iter().copied())
        .fields(fields)
        .emit()?;
    Ok(cx.result(operation))
}

fn e<X>(
    cx: &mut RewriteContext<'_, X>,
    a: OperationId,
    op: GenericOp,
    inputs: &[ValueId],
) -> R<ValueId> {
    emit(cx, a, op, inputs, None, Fields::new())
}

fn is_join<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<OperationId> {
    match cx.context.value(value).owner {
        ValueProducer::Operation(op) if cx.context.opcode(op) == GenericOp::JoinIntegers.id() => {
            Some(op)
        }
        _ => None,
    }
}

/// The limbs of a wide value, low first, with the bits above its width zero: those of a join, or
/// extracted from a boundary value, whose upper bits are unspecified.
fn parts<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    value: ValueId,
) -> R<Vec<ValueId>> {
    if let Some(join) = is_join(cx, value) {
        return Ok(matchers::data_inputs(cx.context, join));
    }
    let bits = wide_bits(cx, value).ok_or("a wide integer")?;
    let mut words = Vec::new();
    for index in 0..limbs(bits) {
        words.push(emit(
            cx,
            anchor,
            GenericOp::ExtractInteger,
            &[value],
            None,
            Fields::new().indices(vec![index as i64]),
        )?);
    }
    mask_top(cx, anchor, words, bits)
}

/// Clear the bits above the type's width: in the limb holding its top bit, and every limb above,
/// which the promotion to a power of two added.
fn mask_top<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    mut words: Vec<ValueId>,
    bits: u32,
) -> R<Vec<ValueId>> {
    let (mut top, used) = ((bits / 64) as usize, bits % 64);
    if used != 0 {
        let mask = constant(cx, anchor, &((BigInt::one() << used) - 1));
        words[top] = e(cx, anchor, GenericOp::And, &[words[top], mask])?;
        top += 1;
    }
    for word in &mut words[top..] {
        *word = small(cx, anchor, 0);
    }
    Ok(words)
}

/// The limbs of `value` sign-extended over the bits above its width.
fn signed_top<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    mut words: Vec<ValueId>,
    value: ValueId,
) -> R<Vec<ValueId>> {
    let bits = wide_bits(cx, value).ok_or("a wide integer")?;
    let (top, used) = (((bits - 1) / 64) as usize, (bits - 1) % 64);
    if used != 63 {
        let count = small(cx, anchor, 63 - i64::from(used));
        let shifted = e(cx, anchor, GenericOp::Shl, &[words[top], count])?;
        words[top] = e(cx, anchor, GenericOp::Ashr, &[shifted, count])?;
    }
    if top + 1 < words.len() {
        let sixty_three = small(cx, anchor, 63);
        let sign = e(cx, anchor, GenericOp::Ashr, &[words[top], sixty_three])?;
        for word in &mut words[top + 1..] {
            *word = sign;
        }
    }
    Ok(words)
}

fn join<X>(cx: &mut RewriteContext<'_, X>, anchor: OperationId, words: Vec<ValueId>) -> R<ValueId> {
    let result = cx.result(anchor);
    let ty = cx.value_type(result);
    let LlvmType::Integer(bits) = ty else {
        return Err("a wide integer result".into());
    };
    assert_eq!(words.len(), limbs(bits));
    let words = mask_top(cx, anchor, words, bits)?;
    emit(
        cx,
        anchor,
        GenericOp::JoinIntegers,
        &words,
        Some(&ty),
        Fields::new(),
    )
}

fn cmp<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    pred: Predicate,
    lhs: ValueId,
    rhs: ValueId,
) -> R<ValueId> {
    emit(
        cx,
        anchor,
        GenericOp::Icmp,
        &[lhs, rhs],
        Some(&I1),
        Fields::new().pred(pred),
    )
}

fn select<X>(
    cx: &mut RewriteContext<'_, X>,
    a: OperationId,
    c: ValueId,
    yes: ValueId,
    no: ValueId,
) -> R<ValueId> {
    e(cx, a, GenericOp::Select, &[c, yes, no])
}

fn opcode_of<X>(cx: &RewriteContext<'_, X>, op: OperationId) -> GenericOp {
    GenericOp::from_id(cx.context.opcode(op)).expect("a generic operation")
}

fn bitwise<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
) -> R<ValueId> {
    let name = opcode_of(cx, operation);
    let (left, right) = (parts(cx, operation, lhs)?, parts(cx, operation, rhs)?);
    let mut words = Vec::new();
    for (a, b) in left.into_iter().zip(right) {
        words.push(e(cx, operation, name, &[a, b])?);
    }
    join(cx, operation, words)
}

/// A carry chain over the limbs up to the one with the top bit: each carry or borrow comes from an
/// unsigned comparison, the incoming one is added to the next limb; or, as the policy allows, the
/// target's carry operations.
fn add_sub<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
    carry_operations: bool,
) -> R<ValueId> {
    let name = opcode_of(cx, operation);
    let add = name == GenericOp::Add;
    let result = cx.result(operation);
    let LlvmType::Integer(bits) = cx.value_type(result) else {
        return Err("an integer".into());
    };
    // The limbs above the one with the top bit keep nothing (join).
    let count = ((bits - 1) / 64 + 1) as usize;
    let (left, right) = (parts(cx, operation, lhs)?, parts(cx, operation, rhs)?);
    if carry_operations {
        let mut words = carry_chain(cx, operation, &left[..count], &right[..count], add)?;
        words.extend_from_slice(&left[count..]);
        return join(cx, operation, words);
    }
    let mut sums = Vec::new();
    for index in 0..count {
        sums.push(e(cx, operation, name, &[left[index], right[index]])?);
    }
    let mut words = vec![sums[0]];
    let mut carry: Option<ValueId> = None;
    for index in 1..sums.len() {
        let (a, b, before) = (left[index - 1], right[index - 1], sums[index - 1]);
        // Out of the previous limb: of its own two operands, then of adding (subtracting) the
        // carry it received.
        let mut out = if add {
            cmp(cx, operation, Predicate::Ult, before, a)?
        } else {
            cmp(cx, operation, Predicate::Ult, a, b)?
        };
        if let Some(carry) = carry {
            let through = if add {
                cmp(
                    cx,
                    operation,
                    Predicate::Ult,
                    *words.last().unwrap(),
                    before,
                )?
            } else {
                cmp(cx, operation, Predicate::Ult, before, carry)?
            };
            out = emit(
                cx,
                operation,
                GenericOp::Or,
                &[out, through],
                Some(&I1),
                Fields::new(),
            )?;
        }
        let widened = e(cx, operation, GenericOp::Zext, &[out])?;
        carry = Some(widened);
        words.push(e(cx, operation, name, &[sums[index], widened])?);
    }
    words.extend_from_slice(&left[count..]);
    join(cx, operation, words)
}

/// The limbs of `left` plus or minus `right` as a chain of g.add_carry or g.sub_borrow. While no
/// carry can come in, a zero limb leaves the other operand as it is: adding it, or taking it
/// away, carries nothing.
fn carry_chain<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    left: &[ValueId],
    right: &[ValueId],
    add: bool,
) -> R<Vec<ValueId>> {
    let name = if add {
        GenericOp::AddCarry
    } else {
        GenericOp::SubBorrow
    };
    let mut carry: Option<ValueId> = None;
    let mut words = Vec::new();
    for (&a, &b) in left.iter().zip(right) {
        if carry.is_none() && int_of(cx, b).is_some_and(|v| v.is_zero()) {
            words.push(a);
            continue;
        }
        if carry.is_none() && add && int_of(cx, a).is_some_and(|v| v.is_zero()) {
            words.push(b);
            continue;
        }
        let incoming = match carry {
            Some(carry) => carry,
            None => {
                let block = cx.block_of(operation);
                as_value(
                    cx.context,
                    block,
                    &Arg::Const(Const::Int(I1, BigInt::zero())),
                )
            }
        };
        let link = cx
            .build(name)
            .before(operation)
            .ty(&I64)
            .operands([a, b, incoming])
            .emit()?;
        let out = cx.context.add_result(link, Type::Llvm(I1.mir_text()));
        carry = Some(out);
        words.push(cx.result(link));
    }
    Ok(words)
}

fn multiply<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
) -> R<ValueId> {
    let result = cx.result(operation);
    let LlvmType::Integer(bits) = cx.value_type(result) else {
        return Err("an integer".into());
    };
    if limbs(bits) != 2 {
        return Err(format!(
            "Unsupported i{bits} multiplication: wide integers multiply only up to 128 bits (TODO.md, wide integers)"
        ));
    }
    let (l, r) = (parts(cx, operation, lhs)?, parts(cx, operation, rhs)?);
    let (lo, hi, rlo, rhi) = (l[0], l[1], r[0], r[1]);
    let low = e(cx, operation, GenericOp::Mul, &[lo, rlo])?;
    // Only the low 128 bits matter: the high*high product falls outside.
    let high = e(cx, operation, GenericOp::UmulHigh, &[lo, rlo])?;
    let cross1 = e(cx, operation, GenericOp::Mul, &[lo, rhi])?;
    let cross2 = e(cx, operation, GenericOp::Mul, &[hi, rlo])?;
    let high = e(cx, operation, GenericOp::Add, &[high, cross1])?;
    let high = e(cx, operation, GenericOp::Add, &[high, cross2])?;
    join(cx, operation, vec![low, high])
}

/// Shift limbs by `count`, below their total width, by halves as LLVM's
/// ExpandShiftWithUnknownAmountBit: whether the count reaches the low half picks between the
/// halves shifted by the rest of it, each shift of a half expanded the same way down to single
/// limbs.
fn shift_limbs<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    name: GenericOp,
    words: &[ValueId],
    count: ValueId,
) -> R<Vec<ValueId>> {
    if words.len() == 1 {
        return Ok(vec![e(cx, operation, name, &[words[0], count])?]);
    }
    let half = words.len() / 2;
    let bits = 64 * half as i64;
    let zero = small(cx, anchor_of(operation), 0);
    let limit = small(cx, operation, bits);
    let below = cmp(cx, operation, Predicate::Ult, count, limit)?;
    let mask = small(cx, operation, bits - 1);
    let within = e(cx, operation, GenericOp::And, &[count, mask])?;
    let inverse = e(cx, operation, GenericOp::Sub, &[zero, within])?;
    let mask2 = small(cx, operation, bits - 1);
    let inverse = e(cx, operation, GenericOp::And, &[inverse, mask2])?;
    let nonzero = cmp(cx, operation, Predicate::Ne, within, zero)?;
    let left = name == GenericOp::Shl;
    let (low, high) = (&words[..half], &words[half..]);
    let outgoing = if left { low } else { high };
    let incoming = if left { high } else { low };
    let shifted_out = shift_limbs(cx, operation, name, outgoing, within)?;
    let shifted_in = shift_limbs(
        cx,
        operation,
        if left {
            GenericOp::Shl
        } else {
            GenericOp::Lshr
        },
        incoming,
        within,
    )?;
    // A zero count shifts by the whole half the other way, which is no shift: the select drops
    // that.
    let crossed = shift_limbs(
        cx,
        operation,
        if left {
            GenericOp::Lshr
        } else {
            GenericOp::Shl
        },
        outgoing,
        inverse,
    )?;
    let mut joined = Vec::new();
    for (&word, &cross) in shifted_in.iter().zip(&crossed) {
        let chosen = select(cx, operation, nonzero, cross, zero)?;
        joined.push(e(cx, operation, GenericOp::Or, &[word, chosen])?);
    }
    let fill = if name == GenericOp::Ashr {
        let sixty_three = small(cx, operation, 63);
        e(
            cx,
            operation,
            GenericOp::Ashr,
            &[*high.last().unwrap(), sixty_three],
        )?
    } else {
        zero
    };
    let mut out = Vec::new();
    for &word in &shifted_out {
        out.push(select(cx, operation, below, word, fill)?);
    }
    let mut into = Vec::new();
    for (&word, &other) in joined.iter().zip(&shifted_out) {
        into.push(select(cx, operation, below, word, other)?);
    }
    Ok(if left {
        out.into_iter().chain(into).collect()
    } else {
        into.into_iter().chain(out).collect()
    })
}

fn anchor_of(operation: OperationId) -> OperationId {
    operation
}

/// The value of a wide constant, or of the limbs it became.
fn wide_constant<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<BigInt> {
    if let Some(c) = int_of(cx, value) {
        return Some(c);
    }
    let join = is_join(cx, value)?;
    let mut result = BigInt::zero();
    for (index, limb) in matchers::data_inputs(cx.context, join)
        .into_iter()
        .enumerate()
    {
        let word = int_of(cx, limb)?;
        result |= modulo(&word, &(BigInt::one() << 64)) << (64 * index);
    }
    Some(result)
}

/// Shift limbs by a constant below their total width, as LLVM's ExpandShiftByConstant: whole
/// limbs move, and each takes the bits the rest of the count carries over from its neighbor.
fn shift_by_constant<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    name: GenericOp,
    words: &[ValueId],
    count: u64,
    demanded: u32,
) -> R<Vec<ValueId>> {
    let (whole, bits) = ((count / 64) as usize, (count % 64) as i64);
    let zero = small(cx, operation, 0);
    let (extended, base, step): (Vec<ValueId>, i64, i64) = if name == GenericOp::Shl {
        // Below the limbs, zeros come in.
        let mut extended = vec![zero; words.len()];
        extended.extend_from_slice(words);
        (extended, (words.len() - whole) as i64, -1)
    } else {
        let fill = if name == GenericOp::Ashr {
            let sixty_three = small(cx, operation, 63);
            e(
                cx,
                operation,
                GenericOp::Ashr,
                &[*words.last().unwrap(), sixty_three],
            )?
        } else {
            zero
        };
        let mut extended = words.to_vec();
        extended.extend(vec![fill; words.len()]);
        (extended, whole as i64, 1)
    };
    let mut result = Vec::new();
    for index in 0..words.len() as i64 {
        let mut word = extended[(base + index) as usize];
        if bits != 0 {
            let neighbor = extended[(base + index + step) as usize];
            let (near, far) = if name == GenericOp::Shl {
                (GenericOp::Shl, GenericOp::Lshr)
            } else {
                (GenericOp::Lshr, GenericOp::Shl)
            };
            let amount = small(cx, operation, bits);
            word = e(cx, operation, near, &[word, amount])?;
            if name != GenericOp::Shl && i64::from(demanded) <= 64 * index + 64 - bits {
                // The neighbor's bits come in above what is read.
                result.push(word);
                continue;
            }
            let rest = small(cx, operation, 64 - bits);
            let carried = e(cx, operation, far, &[neighbor, rest])?;
            word = e(cx, operation, GenericOp::Or, &[word, carried])?;
        }
        result.push(word);
    }
    Ok(result)
}

fn shift<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    value: ValueId,
    amount: ValueId,
) -> R<ValueId> {
    let name = opcode_of(cx, operation);
    let mut words = parts(cx, operation, value)?;
    if name == GenericOp::Ashr {
        words = signed_top(cx, operation, words, value)?;
    }
    if let Some(constant) = wide_constant(cx, amount) {
        // A count beyond the width makes poison, so may do anything.
        let count = modulo(&constant, &BigInt::from(64 * words.len()))
            .to_u64()
            .unwrap();
        let demanded = super::demanded_bits::demanded_low_bits(
            cx.context,
            cx.result(operation),
            super::demanded_bits::DEMAND_DEPTH,
        );
        let shifted = shift_by_constant(cx, operation, name, &words, count, demanded)?;
        return join(cx, operation, shifted);
    }
    // Counts outside the type's width make poison, so may do anything.
    let count = parts(cx, operation, amount)?[0];
    let mask = small(cx, operation, 64 * words.len() as i64 - 1);
    let count = e(cx, operation, GenericOp::And, &[count, mask])?;
    let shifted = shift_limbs(cx, operation, name, &words, count)?;
    join(cx, operation, shifted)
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
) -> R<ValueId> {
    let LlvmType::Integer(bits) = cx.value_type(lhs) else {
        return Err("an integer".into());
    };
    // The limbs above the one with the top bit are zero, or copies of the sign once restored,
    // and decide nothing.
    let used = (bits as usize).div_ceil(64);
    let mut left = parts(cx, operation, lhs)?[..used].to_vec();
    let mut right = parts(cx, operation, rhs)?[..used].to_vec();
    let GenericProps::Compare(compare) = matchers::generic(cx.context, operation) else {
        return Err("a comparison".into());
    };
    let pred = compare.pred;
    if matches!(pred, Predicate::Eq | Predicate::Ne) {
        // As LLVM: the differences of the limbs or-ed together, compared with zero once (in a
        // chain, where LLVM's halves make a tree: selection folds loads into it alike).
        let mut difference: Option<ValueId> = None;
        for (&a, &b) in left.iter().zip(&right) {
            let word = e(cx, operation, GenericOp::Xor, &[a, b])?;
            difference = Some(match difference {
                None => word,
                Some(d) => e(cx, operation, GenericOp::Or, &[d, word])?,
            });
        }
        let zero = small(cx, operation, 0);
        return cmp(cx, operation, pred, difference.expect("a limb"), zero);
    }
    if matches!(
        pred,
        Predicate::Slt | Predicate::Sle | Predicate::Sgt | Predicate::Sge
    ) {
        left = signed_top(cx, operation, left, lhs)?;
        right = signed_top(cx, operation, right, rhs)?;
    }
    use Predicate::*;
    let strict = match pred {
        Slt | Sle => Slt,
        Sgt | Sge => Sgt,
        Ult | Ule => Ult,
        Ugt | Uge => Ugt,
        other => other,
    };
    let unsigned = match pred {
        Slt => Ult,
        Sle => Ule,
        Sgt => Ugt,
        Sge => Uge,
        other => other,
    };
    let unsigned_strict = match strict {
        Slt => Ult,
        Sgt => Ugt,
        other => other,
    };
    // A higher limb decides unless it is equal; only the top one compares signed, the lowest
    // with the original predicate's equality.
    let mut decisions = Vec::new();
    for index in (1..left.len()).rev() {
        let decided = cmp(
            cx,
            operation,
            if index == left.len() - 1 {
                strict
            } else {
                unsigned_strict
            },
            left[index],
            right[index],
        )?;
        let equal = cmp(cx, operation, Eq, left[index], right[index])?;
        decisions.push((decided, equal));
    }
    let mut result = cmp(cx, operation, unsigned, left[0], right[0])?;
    for (decided, equal) in decisions.into_iter().rev() {
        let tied = emit(
            cx,
            operation,
            GenericOp::And,
            &[equal, result],
            Some(&I1),
            Fields::new(),
        )?;
        result = emit(
            cx,
            operation,
            GenericOp::Or,
            &[decided, tied],
            Some(&I1),
            Fields::new(),
        )?;
    }
    Ok(result)
}

fn gcd(a: u64, b: u64) -> u64 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn memory<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    parallel_loads: bool,
) -> R<()> {
    let (words, state) = split_memory(cx, operation, parallel_loads)?;
    let replacement = match words {
        None => None,
        Some(words) => Some(join(cx, operation, words)?),
    };
    for result in cx.context.operation(operation).results().to_vec() {
        let value = if cx.context.value(result).ty == Type::State {
            state
        } else {
            replacement.ok_or("a loaded value")?
        };
        cx.context.replace_uses_with(result, Some(value));
    }
    cx.context.invalidate_operation(operation);
    Ok(())
}

/// Emit the word accesses of a wide load or store in front of it: the loaded words, low first,
/// or none for a store, and the state after them. With `parallel_loads`, the pieces of a load that
/// is not volatile read in parallel, from the load's own state, so that each may fold into its
/// reader.
fn split_memory<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    parallel_loads: bool,
) -> R<(Option<Vec<ValueId>>, ValueId)> {
    let inputs = matchers::data_inputs(cx.context, operation);
    let load = cx.context.opcode(operation) == GenericOp::Load.id();
    let value = if load {
        cx.result(operation)
    } else {
        inputs[0]
    };
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        return Err("an integer access".into());
    };
    let (align, volatile, ordering) = match matchers::generic(cx.context, operation) {
        GenericProps::Load(l) => (l.align, l.volatile, l.ordering.is_some()),
        GenericProps::Store(s) => (s.align, s.volatile, s.ordering.is_some()),
        _ => return Err("a memory access".into()),
    };
    if ordering {
        return Err(format!(
            "Atomic i{bits} accesses require atomic wide-integer lowering"
        ));
    }
    if !cx.layout.little_endian() {
        return Err("Wide integer memory legalization requires little endian".into());
    }
    let pointer = if load { inputs[0] } else { inputs[1] };
    let words = if load {
        None
    } else {
        Some(parts(cx, operation, inputs[0])?)
    };
    let incoming = input_state(cx.context, operation);
    let mut state = incoming;
    let parallel = parallel_loads && load && !volatile;
    let mut reads: Vec<ValueId> = Vec::new();
    let mut results: Vec<Option<ValueId>> = vec![None; (bits as usize).div_ceil(64)];
    let llvm = LlvmType::Integer(bits).to_llvm().expect("an integer type");
    let alignment = if align != 0 {
        align as u64
    } else {
        cx.layout
            .abi_alignment(&llvm)
            .map_err(|e| format!("{e:?}"))?
    };
    let size = cx.layout.store_size(&llvm).map_err(|e| format!("{e:?}"))?;
    let mut offset = 0u64;
    let opcode = opcode_of(cx, operation);
    while offset < size {
        // One full low word, then power-of-two pieces of the partial high word. Never read or
        // write the padding of the type's allocation.
        let piece_size = 8u64.min(1 << (63 - (size - offset).leading_zeros()));
        let piece_type = LlvmType::Integer(piece_size as u32 * 8);
        let (index, shift_bits) = ((offset / 8) as usize, ((offset % 8) * 8) as i64);
        let address = if offset == 0 {
            pointer
        } else {
            let amount = small(cx, operation, offset as i64);
            let pointer_type = cx.value_type(pointer);
            emit(
                cx,
                operation,
                GenericOp::PtrAdd,
                &[pointer, amount],
                Some(&pointer_type),
                Fields::new(),
            )?
        };
        let mut build = cx.build(opcode).before(operation).fresh().state(state);
        let fields = Fields::new()
            .align(gcd(alignment, offset) as i64)
            .volatile(volatile);
        let part = if load {
            build = build.ty(&piece_type).operand(address);
            build.fields(fields).emit()?
        } else {
            let mut word = words.as_ref().unwrap()[index];
            // (Operations made now go in front of the access, before it is emitted.)
            drop(build);
            if shift_bits != 0 {
                let amount = small(cx, operation, shift_bits);
                word = e(cx, operation, GenericOp::Lshr, &[word, amount])?;
            }
            if piece_type != I64 {
                word = emit(
                    cx,
                    operation,
                    GenericOp::Trunc,
                    &[word],
                    Some(&piece_type),
                    Fields::new(),
                )?;
            }
            cx.build(opcode)
                .before(operation)
                .fresh()
                .state(state)
                .operands([word, address])
                .fields(fields)
                .emit()?
        };
        let part_state = *cx.context.operation(part).results().last().unwrap();
        state = part_state;
        if parallel {
            reads.push(state);
            state = incoming;
        }
        if load {
            let mut word = cx.result(part);
            if piece_type != I64 {
                word = e(cx, operation, GenericOp::Zext, &[word])?;
            }
            if shift_bits != 0 {
                let amount = small(cx, operation, shift_bits);
                word = e(cx, operation, GenericOp::Shl, &[word, amount])?;
            }
            results[index] = Some(match results[index] {
                None => word,
                Some(previous) => e(cx, operation, GenericOp::Or, &[previous, word])?,
            });
        }
        offset += piece_size;
    }
    if !load {
        return Ok((None, state));
    }
    if parallel {
        let block = cx.block_of(operation);
        state = join_states(cx.context, block, &reads, None);
    }
    let mut words: Vec<ValueId> = results.into_iter().map(|w| w.expect("a limb")).collect();
    // The limbs the promotion to a power of two adds are zero.
    while words.len() < limbs(bits) {
        words.push(small(cx, operation, 0));
    }
    Ok((Some(words), state))
}

fn too_wide<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> Option<u32> {
    let values = cx
        .context
        .operation(operation)
        .results()
        .iter()
        .copied()
        .chain(matchers::data_inputs(cx.context, operation));
    values
        .filter_map(|v| wide_bits(cx, v))
        .find(|&bits| bits > MAX_WIDE_BITS)
}

/// The most limbs a wide value at a call or return takes.
fn boundary_limbs<X>(cx: &RewriteContext<'_, X>, operation: OperationId) -> usize {
    cx.context
        .operation(operation)
        .results()
        .iter()
        .copied()
        .chain(matchers::data_inputs(cx.context, operation))
        .filter_map(|v| wide_bits(cx, v))
        .map(limbs)
        .max()
        .unwrap_or(0)
}

fn rewrite<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    carry_operations: bool,
    parallel_loads: bool,
) -> R<()> {
    use GenericOp::*;
    let name = opcode_of(cx, operation);
    let inputs = matchers::data_inputs(cx.context, operation);
    if let Some(bits) = too_wide(cx, operation) {
        return Err(format!(
            "Unsupported i{bits} value: wide integers are lowered up to i{MAX_WIDE_BITS} (isel/wide_integers.py:MAX_WIDE_BITS)"
        ));
    }
    if matches!(name, Load | Store) {
        return memory(cx, operation, parallel_loads);
    }
    if matches!(name, JoinIntegers | ExtractInteger) {
        return Ok(());
    }
    if matches!(name, Call | BuiltinCall | InlineAsmCall | Invoke | Return) {
        // The target passes the limbs as its ABI says; an intrinsic of more than two limbs has
        // no expansion yet.
        if name == BuiltinCall && boundary_limbs(cx, operation) > 2 {
            let callee = cx.callee_name(operation).unwrap_or_default();
            return Err(format!(
                "Unsupported intrinsic @{callee}: intrinsics on integers wider than 128 bits are not expanded (TODO.md, wide integers)"
            ));
        }
        return Ok(());
    }
    let result_value = cx.context.operation(operation).results().first().copied();
    let result_bits = |cx: &RewriteContext<'_, X>| match result_value.map(|v| cx.value_type(v)) {
        Some(LlvmType::Integer(bits)) => Some(bits),
        _ => None,
    };
    let result = match name {
        Constant | Iconst => {
            let value = cx.result(operation);
            let Some(constant_value) = int_of(cx, value) else {
                return Err("Unsupported wide integer constant expression; a target expands constant expressions before lower_wide_integers (x86: lower_x86_mir)".into());
            };
            let bits = result_bits(cx).ok_or("an integer constant")?;
            let mut words = Vec::new();
            for shift in (0..64 * limbs(bits)).step_by(64) {
                words.push(constant(cx, operation, &(&constant_value >> shift)));
            }
            join(cx, operation, words)?
        }
        Undef | Poison => {
            let bits = result_bits(cx).ok_or("an integer")?;
            let words = (0..limbs(bits)).map(|_| small(cx, operation, 0)).collect();
            join(cx, operation, words)?
        }
        And | Or | Xor => bitwise(cx, operation, inputs[0], inputs[1])?,
        Add | Sub => add_sub(cx, operation, inputs[0], inputs[1], carry_operations)?,
        Mul => multiply(cx, operation, inputs[0], inputs[1])?,
        Shl | Lshr | Ashr => shift(cx, operation, inputs[0], inputs[1])?,
        Icmp => compare(cx, operation, inputs[0], inputs[1])?,
        Select => {
            let (c, yes, no) = (inputs[0], inputs[1], inputs[2]);
            let (a, b) = (parts(cx, operation, yes)?, parts(cx, operation, no)?);
            // A word select keeps the hints of the wide select it is a part of, which describe
            // the same condition.
            let mut hints = Fields::new();
            for (name, value) in matchers::generic(cx.context, operation).to_attributes() {
                if matches!(name, "probabilities" | "unpredictable" | "profiled") {
                    hints.0.insert(name.to_string(), value);
                }
            }
            let mut words = Vec::new();
            for (x, y) in a.into_iter().zip(b) {
                words.push(emit(
                    cx,
                    operation,
                    GenericOp::Select,
                    &[c, x, y],
                    None,
                    hints.clone(),
                )?);
            }
            join(cx, operation, words)?
        }
        Freeze => {
            let mut words = Vec::new();
            for word in parts(cx, operation, inputs[0])? {
                words.push(e(cx, operation, Freeze, &[word])?);
            }
            join(cx, operation, words)?
        }
        Zext | Sext | Ptrtoint | Ptrtoaddr => {
            let bits = result_bits(cx).ok_or("an integer")?;
            let mut words = if wide_bits(cx, inputs[0]).is_some() {
                let words = parts(cx, operation, inputs[0])?;
                if name == Sext {
                    signed_top(cx, operation, words, inputs[0])?
                } else {
                    words
                }
            } else {
                let word = if matches!(name, Zext | Sext) && cx.value_type(inputs[0]) == I64 {
                    inputs[0]
                } else {
                    e(cx, operation, name, &[inputs[0]])?
                };
                vec![word]
            };
            if words.len() < limbs(bits) {
                let fill = if name == Sext {
                    let sixty_three = small(cx, operation, 63);
                    e(cx, operation, Ashr, &[*words.last().unwrap(), sixty_three])?
                } else {
                    small(cx, operation, 0)
                };
                while words.len() < limbs(bits) {
                    words.push(fill);
                }
            }
            join(cx, operation, words)?
        }
        Trunc | Inttoptr => {
            let words = parts(cx, operation, inputs[0])?;
            let ty = cx.value_type(cx.result(operation));
            if wide_bits(cx, cx.result(operation)).is_some() {
                let LlvmType::Integer(bits) = ty else {
                    return Err("an integer".into());
                };
                join(cx, operation, words[..limbs(bits)].to_vec())?
            } else if ty == I64 {
                words[0]
            } else {
                emit(cx, operation, name, &[words[0]], Some(&ty), Fields::new())?
            }
        }
        Gep => {
            return Err("A wide GEP index: rewrite_generic_mir lowers GEPs, truncating their indices, before lower_wide_integers".into());
        }
        Bitcast => {
            return Err("A wide integer bitcast: lower_wide_integer_bitcasts() bridges them before vector legalization, which runs before lower_wide_integers".into());
        }
        other => {
            let mut widths: Vec<u32> = cx
                .context
                .operation(operation)
                .results()
                .iter()
                .copied()
                .chain(inputs.iter().copied())
                .filter_map(|v| wide_bits(cx, v))
                .collect();
            widths.sort();
            widths.dedup();
            let widths: Vec<String> = widths.iter().map(|b| format!("i{b}")).collect();
            return Err(format!(
                "Unsupported wide integer operation {} on {} (TODO.md, wide integers)",
                other.info().spelling,
                widths.join(", ")
            ));
        }
    };
    replace_pure(cx.context, operation, &Arg::Value(result));
    Ok(())
}

/// Expand computations on integers wider than 64 bits into i64 limbs; leave joins of limbs for
/// target boundaries. `parallel_loads` as for llvm2mir: whether the pieces of a load read from
/// the same state.
pub fn lower_wide_integers<X>(
    cx: &mut RewriteContext<'_, X>,
    carry_operations: bool,
    parallel_loads: bool,
) -> R<bool> {
    // The operations are expanded in their definition order: the limbs come out in the order
    // in which the wide operations are visited.
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let operations: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .collect();
    let wide: Vec<OperationId> = operations
        .iter()
        .copied()
        .filter(|&op| {
            cx.context
                .operation(op)
                .results()
                .iter()
                .copied()
                .chain(matchers::data_inputs(cx.context, op))
                .any(|v| wide_bits(cx, v).is_some())
        })
        .collect();
    if wide.is_empty() {
        return Ok(false);
    }
    let existing: HashSet<OperationId> = operations.into_iter().collect();
    for operation in wide {
        if cx.context.is_live(operation) {
            rewrite(cx, operation, carry_operations, parallel_loads)?;
        }
    }
    // A producer need not precede its consumer in unscheduled MIR. Resolve extractions after
    // every producer has acquired its explicit pair.
    for block in cx.blocks() {
        for operation in cx.context.block(block).operations().to_vec() {
            if cx.context.opcode(operation) != GenericOp::ExtractInteger.id() {
                continue;
            }
            let value =
                matchers::operand_value(cx.context, cx.context.operation(operation).operands()[0]);
            if let Some(join) = is_join(cx, value) {
                let GenericProps::Indices(indices) = matchers::generic(cx.context, operation)
                else {
                    return Err("indices".into());
                };
                let index = indices.indices[0] as usize;
                let limb = matchers::operand_value(
                    cx.context,
                    cx.context.operation(join).operands()[index],
                );
                replace_pure(cx.context, operation, &Arg::Value(limb));
            }
        }
    }
    remove_unread(cx, &existing);
    // Limbs nothing reads leave their loads unread: the lanes of a vector cast to a wide integer
    // that a shift and a truncation take only some of (n-body under full LTO). Unread-load
    // removal ran before.
    crate::isel::unread_loads::remove_unread_loads(cx.context, cx.function);
    Ok(true)
}

/// Remove the pure operations the pass made that nothing reads: limb constants that folding or
/// the bits above a width left unused, and the joins and masks of limbs whose readers took the
/// limbs. Such a read would keep a load from folding into the instruction that uses it.
fn remove_unread<X>(cx: &mut RewriteContext<'_, X>, existing: &HashSet<OperationId>) {
    let mut pending: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .filter(|op| !existing.contains(op))
        .collect();
    while let Some(operation) = pending.pop() {
        if !cx.context.is_live(operation) {
            continue;
        }
        let results = cx.context.operation(operation).results().to_vec();
        let operands: Vec<ValueId> = cx
            .context
            .operation(operation)
            .operands()
            .iter()
            .filter_map(|&o| cx.context.operand(o).value)
            .collect();
        if results
            .iter()
            .any(|&r| !cx.context.value(r).uses().is_empty())
            || results
                .iter()
                .any(|&r| cx.context.value(r).ty == Type::State)
            || operands
                .iter()
                .any(|&v| cx.context.value(v).ty == Type::State)
        {
            continue;
        }
        let producers: Vec<OperationId> = operands
            .iter()
            .filter_map(|&v| match cx.context.value(v).owner {
                ValueProducer::Operation(op) => Some(op),
                _ => None,
            })
            .collect();
        cx.context.invalidate_operation(operation);
        pending.extend(producers.into_iter().filter(|p| !existing.contains(p)));
    }
}

/// Bridge i128 and vectors through two i64 lanes before vector legalization. Keeping the
/// vector-to-vector bitcast lets that legalizer regroup unusual lanes and masks. (Bitcasts of
/// constant expressions are not handled.)
pub fn lower_wide_integer_bitcasts<X>(cx: &mut RewriteContext<'_, X>) -> R<bool> {
    let i128_type = LlvmType::Integer(128);
    let words = LlvmType::Vector {
        count: 2,
        scalable: false,
        element: Box::new(I64),
    };
    let mut changed = false;
    let mut pending: Vec<OperationId> = cx
        .blocks()
        .into_iter()
        .flat_map(|b| cx.context.block(b).operations().to_vec())
        .collect();
    while let Some(operation) = pending.pop() {
        if !cx.context.is_live(operation) {
            continue;
        }
        // A bitcast, or a constant that is one: the constant's operand is defined first.
        let mut constant_source: Option<Const> = None;
        let source_type;
        let source: Option<ValueId>;
        if cx.context.opcode(operation) == GenericOp::Bitcast.id() {
            let input = matchers::data_inputs(cx.context, operation)[0];
            source = Some(input);
            source_type = cx.value_type(input);
        } else if cx.context.opcode(operation) == GenericOp::Constant.id() {
            let text = match matchers::generic(cx.context, operation) {
                crate::mir::generic::GenericProps::LlvmSource(l) => {
                    match l.attributes.get("constant") {
                        Some(crate::mir::DataValue::String(t)) => t.clone(),
                        _ => continue,
                    }
                }
                _ => continue,
            };
            let Some(expr) = crate::isel::constant_expr::parse_constant_expr(&text)
                .filter(|e| e.opcode == "bitcast")
            else {
                continue;
            };
            let Some((operand_type, operand_value)) = expr.operands.first().cloned() else {
                continue;
            };
            let Some(operand) =
                crate::isel::constant_expr::operand_const(&operand_type, &operand_value)
            else {
                continue;
            };
            source_type = operand_type;
            constant_source = Some(operand);
            source = None;
        } else {
            continue;
        }
        let ty = cx.value_type(cx.result(operation));
        let to_vector = source_type == i128_type && matches!(ty, LlvmType::Vector { .. });
        let from_vector = ty == i128_type && matches!(source_type, LlvmType::Vector { .. });
        if !(to_vector || from_vector) {
            continue;
        }
        if !cx.layout.little_endian() {
            return Err("Wide integer/vector bitcasts require little endian".into());
        }
        let source = match constant_source {
            Some(operand) => {
                let block = cx.block_of(operation);
                let value = as_value(cx.context, block, &Arg::Const(operand));
                if let Some(producer) = matchers::defining_op(cx.context, value) {
                    pending.push(producer);
                }
                value
            }
            None => source.expect("a bitcast source"),
        };
        let result;
        if to_vector {
            let pair = parts(cx, operation, source)?;
            let mut value = as_value(
                cx.context,
                cx.block_of(operation),
                &Arg::Const(Const::Poison(words.clone())),
            );
            for (index, part) in pair.into_iter().enumerate() {
                let position = as_value(
                    cx.context,
                    cx.block_of(operation),
                    &Arg::Const(Const::Int(LlvmType::Integer(64), BigInt::from(index))),
                );
                value = emit(
                    cx,
                    operation,
                    GenericOp::InsertElement,
                    &[value, part, position],
                    Some(&words),
                    Fields::new(),
                )?;
            }
            result = if ty != words {
                emit(
                    cx,
                    operation,
                    GenericOp::Bitcast,
                    &[value],
                    Some(&ty),
                    Fields::new(),
                )?
            } else {
                value
            };
        } else {
            let mut vector = source;
            if source_type != words {
                vector = emit(
                    cx,
                    operation,
                    GenericOp::Bitcast,
                    &[vector],
                    Some(&words),
                    Fields::new(),
                )?;
            }
            let mut pair = Vec::new();
            for index in 0..2 {
                let position = as_value(
                    cx.context,
                    cx.block_of(operation),
                    &Arg::Const(Const::Int(LlvmType::Integer(64), BigInt::from(index))),
                );
                pair.push(emit(
                    cx,
                    operation,
                    GenericOp::ExtractElement,
                    &[vector, position],
                    Some(&I64),
                    Fields::new(),
                )?);
            }
            result = join(cx, operation, pair)?;
        }
        crate::isel::rewrite::builder::replace_pure(cx.context, operation, &Arg::Value(result));
        changed = true;
    }
    Ok(changed)
}
