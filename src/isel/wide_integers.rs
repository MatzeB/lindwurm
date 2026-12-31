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
use super::rewrite::builder::{Const, replace_pure};
use super::rewrite::{RewriteContext, matchers};
use crate::hash::HashSet;
use crate::ir::{OperandOwner, OperationId, ValueId, ValueProducer};
use crate::isel::generic_build::{ResultType, build_values};
use crate::mir::generic::{Fields, GenericProps, Load, Plain, Predicate, Store};
use crate::mir::state::{input_state, join_states};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;
use num_traits::{One, ToPrimitive, Zero};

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

/// The limbs up to the one with the top bit; those above hold zero.
fn used_limbs(bits: u32) -> usize {
    ((bits - 1) / 64 + 1) as usize
}

fn constant<X>(cx: &mut RewriteContext<'_, X>, anchor: OperationId, value: &BigInt) -> ValueId {
    let modulus = BigInt::one() << 64;
    let mut value = modulo(value, &modulus);
    if value >= (BigInt::one() << 63) {
        value -= modulus;
    }
    let _block = cx.block_of(anchor);
    crate::isel::generic_build::build_constant(cx.context, cx.function, &Const::Int(I64, value))
}

fn small<X>(cx: &mut RewriteContext<'_, X>, anchor: OperationId, value: i64) -> ValueId {
    constant(cx, anchor, &BigInt::from(value))
}

fn int_of<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<BigInt> {
    matchers::int_constant(cx.context, value).cloned()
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
        words.push(cx.build_value(
            cx.block_of(anchor),
            GenericOp::ExtractInteger,
            &I64,
            &[value],
            crate::mir::generic::Indices::new(vec![index as i64]),
        ));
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
        words[top] = cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &I64,
            &[words[top], mask],
            crate::mir::generic::BinOp::new(),
        );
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
        let shifted = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Shl,
            &I64,
            &[words[top], count],
            crate::mir::generic::BinOp::new(),
        );
        words[top] = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Ashr,
            &I64,
            &[shifted, count],
            crate::mir::generic::BinOp::new(),
        );
    }
    if top + 1 < words.len() {
        let sixty_three = small(cx, anchor, 63);
        let sign = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Ashr,
            &I64,
            &[words[top], sixty_three],
            crate::mir::generic::BinOp::new(),
        );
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
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::JoinIntegers,
        &ty,
        &words,
        crate::mir::generic::Plain,
    ))
}

/// An integer operation of two limbs.
fn limb<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    name: GenericOp,
    lhs: ValueId,
    rhs: ValueId,
) -> ValueId {
    cx.build_value(
        cx.block_of(anchor),
        name,
        &I64,
        &[lhs, rhs],
        crate::mir::generic::BinOp::new(),
    )
}

fn cmp<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    pred: Predicate,
    lhs: ValueId,
    rhs: ValueId,
) -> R<ValueId> {
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        &I1,
        &[lhs, rhs],
        crate::mir::generic::Compare::new(pred),
    ))
}

fn select<X>(
    cx: &mut RewriteContext<'_, X>,
    a: OperationId,
    c: ValueId,
    yes: ValueId,
    no: ValueId,
) -> R<ValueId> {
    Ok(cx.build_value(
        cx.block_of(a),
        GenericOp::Select,
        &I64,
        &[c, yes, no],
        crate::mir::generic::Select::new(),
    ))
}

/// The i128 bit intrinsics expanded on limbs, and the i64 intrinsic of each.
const I128_BIT_INTRINSICS: [(&str, &str); 4] = [
    ("llvm.ctlz.i128", "llvm.ctlz.i64"),
    ("llvm.cttz.i128", "llvm.cttz.i64"),
    ("llvm.bswap.i128", "llvm.bswap.i64"),
    ("llvm.bitreverse.i128", "llvm.bitreverse.i64"),
];

fn limb_intrinsic<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    name: &str,
    inputs: &[ValueId],
) -> ValueId {
    let signature = LlvmType::Function {
        result: Box::new(I64),
        parameters: inputs.iter().map(|&input| cx.value_type(input)).collect(),
        variadic: false,
    };
    cx.declare_function(name, &signature);
    let mut fields = Fields::new()
        .function_type(&signature)
        .num_arguments(inputs.len());
    fields.set("callee_name", name.to_string());
    fields.set(
        "attributes",
        crate::isel::call_state::unordered_attributes(),
    );
    let properties =
        crate::isel::calls::build_call_properties(GenericOp::BuiltinCall, fields, None)
            .expect("a builtin call");
    let block = cx.block_of(anchor);
    cx.build_value(block, GenericOp::BuiltinCall, &I64, inputs, properties)
}

/// Expose the two scalar limbs while the target can still lower i64 calls.
pub fn expand_i128_bit_intrinsic<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> R<Option<ValueId>> {
    let Some(callee) =
        matchers::builtin_record(cx.context, operation).map(|record| record.callee_name.to_text())
    else {
        return Ok(None);
    };
    let Some(&(_, name)) = I128_BIT_INTRINSICS.iter().find(|(wide, _)| *wide == callee) else {
        return Ok(None);
    };
    let wide = LlvmType::Integer(128);
    let args = cx.call_arguments(operation);
    let scans = name == "llvm.ctlz.i64" || name == "llvm.cttz.i64";
    let (result, variadic) =
        match matchers::call_view(cx.context, operation).map(|view| view.function_type) {
            Some(Type::Llvm(text)) => match LlvmType::from_mir_text(text) {
                LlvmType::Function {
                    result, variadic, ..
                } => (*result, variadic),
                _ => (LlvmType::Void, false),
            },
            _ => (LlvmType::Void, false),
        };
    if result != wide
        || variadic
        || args.len() != if scans { 2 } else { 1 }
        || cx.value_type(args[0]) != wide
    {
        return Err(format!("Invalid signature for {callee}"));
    }
    if scans && (cx.value_type(args[1]) != I1 || int_of(cx, args[1]).is_none()) {
        return Err(format!(
            "Invalid {callee}: expected a constant i1 zero flag"
        ));
    }

    // Splitting an undef must choose one input for both limbs and the scan's zero test. The wide
    // freeze legalizes into independent freezes of its limbs.
    let block = cx.block_of(operation);
    let value = cx.build_value(block, GenericOp::Freeze, &wide, &[args[0]], Plain);
    let words = parts(cx, operation, value)?;
    let (lo, hi) = (words[0], words[1]);
    if name == "llvm.bswap.i64" || name == "llvm.bitreverse.i64" {
        let high = limb_intrinsic(cx, operation, name, &[hi]);
        let low = limb_intrinsic(cx, operation, name, &[lo]);
        return join(cx, operation, vec![high, low]).map(Some);
    }
    let (first, second) = if name == "llvm.ctlz.i64" {
        (hi, lo)
    } else {
        (lo, hi)
    };
    let zero = small(cx, operation, 0);
    let nonzero = cmp(cx, operation, Predicate::Ne, first, zero)?;
    // The first count is only selected for a nonzero word. The second can see zero on that
    // path's complement, exactly when all i128 bits are zero; retain the input's zero-is-poison
    // policy there.
    let truth = crate::isel::generic_build::build_iconst(cx.context, cx.function, &I1, 1);
    let near = limb_intrinsic(cx, operation, name, &[first, truth]);
    let far = limb_intrinsic(cx, operation, name, &[second, args[1]]);
    let sixty_four = small(cx, operation, 64);
    let far = limb(cx, operation, GenericOp::Add, far, sixty_four);
    let count = select(cx, operation, nonzero, near, far)?;
    let zero = small(cx, operation, 0);
    join(cx, operation, vec![count, zero]).map(Some)
}

/// The name, the width and the arguments of a call of an intrinsic on integers of 65 to
/// [`MAX_WIDE_BITS`] bits.
fn wide_call<X>(
    cx: &RewriteContext<'_, X>,
    operation: OperationId,
) -> Option<(String, u32, Vec<ValueId>)> {
    let name = matchers::builtin_record(cx.context, operation)?
        .callee_name
        .to_text()
        .to_string();
    match cx.value_type(cx.result(operation)) {
        LlvmType::Integer(bits) if bits > 64 && bits <= MAX_WIDE_BITS => {
            Some((name, bits, cx.call_arguments(operation)))
        }
        _ => None,
    }
}

/// The sum of the limbs' population counts, of any wide integer.
pub fn expand_wide_population_count<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> R<Option<ValueId>> {
    let Some((name, bits, args)) = wide_call(cx, operation) else {
        return Ok(None);
    };
    let [value] = args[..] else {
        return Err(format!("Invalid signature for {name}"));
    };
    let words = parts(cx, operation, value)?;
    let mut count = None;
    for &word in &words[..used_limbs(bits)] {
        let part = limb_intrinsic(cx, operation, "llvm.ctpop.i64", &[word]);
        count = Some(match count {
            None => part,
            Some(count) => limb(cx, operation, GenericOp::Add, count, part),
        });
    }
    let zero = small(cx, operation, 0);
    let mut result = vec![zero; words.len()];
    result[0] = count.expect("a limb");
    join(cx, operation, result).map(Some)
}

/// `{u,s}{add,sub}.sat` of any wide integer, for a target with carry operations: the limbs'
/// carry chain, and the bound selected for each limb where it overflowed.
///
/// An unsigned difference overflows where it borrows, an unsigned sum where it carries out of its
/// last limb or sets a bit above the width there. A signed sum overflows where the result's sign
/// is neither operand's, a signed difference where the first operand's sign is neither the
/// second's nor the result's. The result's sign is then the wrong one, so the bound is that sign
/// in every bit, the top bit flipped.
pub fn expand_wide_saturating<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> R<Option<ValueId>> {
    let Some((name, bits, args)) = wide_call(cx, operation) else {
        return Ok(None);
    };
    let kind = name.split('.').nth(1).unwrap_or_default();
    let add = kind.ends_with("add");
    let [left, right] = args[..] else {
        return Err(format!("Invalid signature for {name}"));
    };
    // Both operands are read by the sum and by the test for overflow.
    let ty = LlvmType::Integer(bits);
    let mut operands = Vec::new();
    for value in [left, right] {
        let block = cx.block_of(operation);
        let frozen = cx.build_value(block, GenericOp::Freeze, &ty, &[value], Plain);
        let mut words = parts(cx, operation, frozen)?;
        words.truncate(used_limbs(bits));
        operands.push(words);
    }
    let (left, right) = (&operands[0], &operands[1]);
    let (words, carry) = carry_chain(cx, operation, left, right, add)?;
    let last = words.len() - 1;
    let top = words[last];
    let used = (bits - 1) % 64 + 1;
    let (overflow, bounds) = if kind.starts_with('u') {
        let overflow = if add && used < 64 {
            let most = constant(cx, operation, &((BigInt::one() << used) - 1));
            cmp(cx, operation, Predicate::Ugt, top, most)?
        } else {
            match carry {
                Some(carry) => carry,
                None => crate::isel::generic_build::build_iconst(cx.context, cx.function, &I1, 0),
            }
        };
        let bound = small(cx, operation, if add { -1 } else { 0 });
        (overflow, vec![bound; words.len()])
    } else {
        // The bits of the width's sign, moved to the limb's.
        let unused = small(cx, operation, i64::from(64 - used));
        let changed = limb(cx, operation, GenericOp::Xor, left[last], top);
        let other = if add { top } else { left[last] };
        let against = limb(cx, operation, GenericOp::Xor, right[last], other);
        let mut wrong = limb(cx, operation, GenericOp::And, changed, against);
        let mut sign = top;
        if used < 64 {
            wrong = limb(cx, operation, GenericOp::Shl, wrong, unused);
            sign = limb(cx, operation, GenericOp::Shl, top, unused);
        }
        let zero = small(cx, operation, 0);
        let overflow = cmp(cx, operation, Predicate::Slt, wrong, zero)?;
        let sixty_three = small(cx, operation, 63);
        let smeared = limb(cx, operation, GenericOp::Ashr, sign, sixty_three);
        let flipped = constant(cx, operation, &(BigInt::one() << (used - 1)));
        let mut bounds = vec![smeared; words.len()];
        bounds[last] = limb(cx, operation, GenericOp::Xor, smeared, flipped);
        (overflow, bounds)
    };
    let mut selected = Vec::new();
    for (bound, word) in bounds.into_iter().zip(words) {
        selected.push(select(cx, operation, overflow, bound, word)?);
    }
    let zero = small(cx, operation, 0);
    selected.resize(limbs(bits), zero);
    join(cx, operation, selected).map(Some)
}

/// `fshl`/`fshr` of any wide integer by a variable count, as LLVM's LegalizeTypes expands them.
///
/// The two inputs side by side are twice as many limbs as the result. The bits of the count from
/// 64 up choose the run of limbs the result comes from, its highest first, each halving what is
/// left to choose from: one limb more than the result has remains, and every pair of neighbors
/// takes an i64 funnel shift by the count's low six bits.
///
/// A width between powers of two is promoted: `fshl iN x, y, n` is the promoted
/// `fshl iM x, y << (M - N), n`, and `fshr` shifts by `M - N` more, for a count modulo N.
pub fn expand_wide_funnel_shift<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> R<Option<ValueId>> {
    let Some((name, bits, args)) = wide_call(cx, operation) else {
        return Ok(None);
    };
    let [first, second, count] = args[..] else {
        return Err(format!("Invalid signature for {name}"));
    };
    if int_of(cx, count).is_some() {
        return Ok(None);
    }
    let left = name.starts_with("llvm.fshl.");
    let ty = LlvmType::Integer(bits);
    let block = cx.block_of(operation);
    // All three are read more than once.
    let [first, mut second, count] = [first, second, count]
        .map(|value| cx.build_value(block, GenericOp::Freeze, &ty, &[value], Plain));
    let mut count = crate::isel::expand::count_in_width(cx, operation, count, bits);
    let limb_count = limbs(bits);
    let promoted_bits = 64 * limb_count as u32;
    if promoted_bits > bits {
        let added = promoted_bits - bits;
        let promoted = LlvmType::Integer(promoted_bits);
        second = cx.build_value(
            block,
            GenericOp::Zext,
            &promoted,
            &[second],
            crate::mir::generic::Cast::new(),
        );
        let distance =
            crate::isel::generic_build::build_iconst(cx.context, cx.function, &promoted, added);
        second = cx.build_value(
            block,
            GenericOp::Shl,
            &promoted,
            &[second, distance],
            crate::mir::generic::BinOp::new(),
        );
        if !left {
            let added = small(cx, operation, i64::from(added));
            count = limb(cx, operation, GenericOp::Add, count, added);
        }
    }
    // The limbs of the result at a count of zero first: for fshl from the top down, for fshr
    // from the bottom up.
    let mut words = parts(cx, operation, second)?;
    words.extend(parts(cx, operation, first)?);
    if left {
        words.reverse();
    }
    let mut step = limb_count / 2;
    while step > 0 {
        let mask = small(cx, operation, 64 * step as i64);
        let bit = limb(cx, operation, GenericOp::And, count, mask);
        let zero = small(cx, operation, 0);
        let further = cmp(cx, operation, Predicate::Ne, bit, zero)?;
        let mut chosen = Vec::new();
        for index in 0..limb_count + step {
            chosen.push(select(
                cx,
                operation,
                further,
                words[index + step],
                words[index],
            )?);
        }
        words = chosen;
        step /= 2;
    }
    if left {
        words.reverse();
    }
    let shift = if left {
        "llvm.fshl.i64"
    } else {
        "llvm.fshr.i64"
    };
    let result = words
        .windows(2)
        .map(|pair| limb_intrinsic(cx, operation, shift, &[pair[1], pair[0], count]))
        .collect();
    join(cx, operation, result).map(Some)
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
        words.push(
            cx.build_value(
                cx.block_of(operation),
                name,
                &I64,
                &[a, b],
                crate::mir::generic::generic_properties(name, Fields::new())
                    .expect("a well-formed record"),
            ),
        );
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
    let add = opcode_of(cx, operation) == GenericOp::Add;
    let result = cx.result(operation);
    let LlvmType::Integer(bits) = cx.value_type(result) else {
        return Err("an integer".into());
    };
    // The limbs above the one with the top bit keep nothing (join).
    let count = used_limbs(bits);
    let (left, right) = (parts(cx, operation, lhs)?, parts(cx, operation, rhs)?);
    let mut words = add_sub_words(
        cx,
        operation,
        &left[..count],
        &right[..count],
        add,
        carry_operations,
    )?;
    words.extend_from_slice(&left[count..]);
    join(cx, operation, words)
}

/// The limbs of `left` plus or minus `right`, of as many limbs.
fn add_sub_words<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    left: &[ValueId],
    right: &[ValueId],
    add: bool,
    carry_operations: bool,
) -> R<Vec<ValueId>> {
    if left.is_empty() {
        return Ok(Vec::new());
    }
    if carry_operations {
        return Ok(carry_chain(cx, operation, left, right, add)?.0);
    }
    let name = if add { GenericOp::Add } else { GenericOp::Sub };
    let mut sums = Vec::new();
    for index in 0..left.len() {
        sums.push(
            cx.build_value(
                cx.block_of(operation),
                name,
                &I64,
                &[left[index], right[index]],
                crate::mir::generic::generic_properties(name, Fields::new())
                    .expect("a well-formed record"),
            ),
        );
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
            out = cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &I1,
                &[out, through],
                crate::mir::generic::BinOp::new(),
            );
        }
        let widened = cx.build_value(
            cx.block_of(operation),
            GenericOp::Zext,
            &I64,
            &[out],
            crate::mir::generic::Cast::new(),
        );
        carry = Some(widened);
        words.push(
            cx.build_value(
                cx.block_of(operation),
                name,
                &I64,
                &[sums[index], widened],
                crate::mir::generic::generic_properties(name, Fields::new())
                    .expect("a well-formed record"),
            ),
        );
    }
    Ok(words)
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
) -> R<(Vec<ValueId>, Option<ValueId>)> {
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
                let _block = cx.block_of(operation);
                crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &Const::Int(I1, BigInt::zero()),
                )
            }
        };
        let block = cx.block_of(operation);
        let [word, out] = build_values(
            cx.context,
            block,
            name,
            [&I64, &I1],
            &[a, b, incoming],
            Plain,
        )[..] else {
            unreachable!("a word and its carry")
        };
        carry = Some(out);
        words.push(word);
    }
    Ok((words, carry))
}

/// An i128 result and overflow bit of `llvm.{kind}.with.overflow.i128` with carry operations
/// (Python's `i128_overflow_parts`).
pub fn i128_overflow_parts<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    kind: &str,
    first: ValueId,
    second: ValueId,
) -> R<(ValueId, ValueId)> {
    if kind == "umul" {
        return i128_unsigned_product(cx, operation, first, second);
    }
    if kind == "smul" {
        return i128_signed_product(cx, operation, first, second);
    }
    let (left, right) = (parts(cx, operation, first)?, parts(cx, operation, second)?);
    let add = kind.ends_with("add");
    let (words, carry) = carry_chain(cx, operation, &left, &right, add)?;
    let result = cx.build_value(
        cx.block_of(operation),
        GenericOp::JoinIntegers,
        LlvmType::Integer(128),
        &words,
        Plain,
    );
    if kind.starts_with('u') {
        let carry = match carry {
            Some(carry) => carry,
            None => crate::isel::generic_build::build_iconst(cx.context, cx.function, &I1, 0),
        };
        return Ok((result, carry));
    }
    // Signed addition overflows if the inputs agree in sign and the result disagrees. Signed
    // subtraction requires the inputs to differ in sign.
    let (a, b, top) = (left[1], right[1], words[1]);
    let different_inputs = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &I64,
        &[a, b],
        crate::mir::generic::BinOp::new(),
    );
    let different_result = cx.build_value(
        cx.block_of(operation),
        GenericOp::Xor,
        &I64,
        &[a, top],
        crate::mir::generic::BinOp::new(),
    );
    let zero = small(cx, operation, 0);
    let input_condition = cmp(
        cx,
        operation,
        if add { Predicate::Sge } else { Predicate::Slt },
        different_inputs,
        zero,
    )?;
    let result_condition = cmp(cx, operation, Predicate::Slt, different_result, zero)?;
    let overflow = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &I1,
        &[input_condition, result_condition],
        crate::mir::generic::BinOp::new(),
    );
    Ok((result, overflow))
}

/// Multiply the unsigned magnitudes and check the result's signed limit (Python's
/// `_i128_signed_product`).
fn i128_signed_product<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    first: ValueId,
    second: ValueId,
) -> R<(ValueId, ValueId)> {
    let typ = LlvmType::Integer(128);
    let zero = crate::isel::generic_build::build_iconst(cx.context, cx.function, &typ, 0);
    let mut signs = Vec::new();
    for value in [first, second] {
        signs.push(cmp(cx, anchor, Predicate::Slt, value, zero)?);
    }
    let mut magnitudes = Vec::new();
    for (value, sign) in [first, second].into_iter().zip(signs.iter().copied()) {
        let negated = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Sub,
            &typ,
            &[zero, value],
            crate::mir::generic::BinOp::new(),
        );
        magnitudes.push(cx.build_value(
            cx.block_of(anchor),
            GenericOp::Select,
            &typ,
            &[sign, negated, value],
            crate::mir::generic::Select::new(),
        ));
    }
    let negative = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        &I1,
        &signs,
        crate::mir::generic::BinOp::new(),
    );
    let (magnitude, excess) = i128_unsigned_product(cx, anchor, magnitudes[0], magnitudes[1])?;
    let minimum = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        &typ,
        -(BigInt::one() << 127u32),
    );
    let maximum = crate::isel::generic_build::build_iconst(
        cx.context,
        cx.function,
        &typ,
        (BigInt::one() << 127u32) - 1,
    );
    let limit = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Select,
        &typ,
        &[negative, minimum, maximum],
        crate::mir::generic::Select::new(),
    );
    let beyond = cmp(cx, anchor, Predicate::Ugt, magnitude, limit)?;
    let overflow = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Or,
        &I1,
        &[excess, beyond],
        crate::mir::generic::BinOp::new(),
    );
    let negated = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Sub,
        &typ,
        &[zero, magnitude],
        crate::mir::generic::BinOp::new(),
    );
    let result = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Select,
        &typ,
        &[negative, negated, magnitude],
        crate::mir::generic::Select::new(),
    );
    Ok((result, overflow))
}

/// A two-limb product overflows if any partial product or carry reaches limb two (Python's
/// `_i128_unsigned_product`).
fn i128_unsigned_product<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    first: ValueId,
    second: ValueId,
) -> R<(ValueId, ValueId)> {
    let a = parts(cx, operation, first)?;
    let b = parts(cx, operation, second)?;
    let (alo, ahi, blo, bhi) = (a[0], a[1], b[0], b[1]);
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &I64,
        &[alo, blo],
        crate::mir::generic::BinOp::new(),
    );
    let mut high = cx.build_value(
        cx.block_of(operation),
        GenericOp::UmulHigh,
        &I64,
        &[alo, blo],
        crate::mir::generic::Plain,
    );
    let zero = small(cx, operation, 0);
    let zero_bit = crate::isel::generic_build::build_iconst(cx.context, cx.function, &I1, 0);
    let high_a = cmp(cx, operation, Predicate::Ne, ahi, zero)?;
    let high_b = cmp(cx, operation, Predicate::Ne, bhi, zero)?;
    let mut overflow = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &I1,
        &[high_a, high_b],
        crate::mir::generic::BinOp::new(),
    );
    for (left, right) in [(ahi, blo), (alo, bhi)] {
        let cross_low = cx.build_value(
            cx.block_of(operation),
            GenericOp::Mul,
            &I64,
            &[left, right],
            crate::mir::generic::BinOp::new(),
        );
        let cross_high = cx.build_value(
            cx.block_of(operation),
            GenericOp::UmulHigh,
            &I64,
            &[left, right],
            crate::mir::generic::Plain,
        );
        let block = cx.block_of(operation);
        let [sum, carry] = build_values(
            cx.context,
            block,
            GenericOp::AddCarry,
            [&I64, &I1],
            &[high, cross_low, zero_bit],
            Plain,
        )[..] else {
            unreachable!("a word and its carry")
        };
        high = sum;
        let nonzero = cmp(cx, operation, Predicate::Ne, cross_high, zero)?;
        for flag in [carry, nonzero] {
            overflow = cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &I1,
                &[overflow, flag],
                crate::mir::generic::BinOp::new(),
            );
        }
    }
    let product = cx.build_value(
        cx.block_of(operation),
        GenericOp::JoinIntegers,
        LlvmType::Integer(128),
        &[low, high],
        Plain,
    );
    Ok((product, overflow))
}

#[derive(Clone, Copy, Default)]
pub struct WideIntegerPolicy {
    pub carry_operations: bool,
    /// The target can select the high half of a signed limb product.
    pub signed_high: bool,
    /// Split program block arguments for targets that cannot select wide values on edges.
    pub limb_arguments: bool,
}

fn sign_copy<X>(cx: &RewriteContext<'_, X>, high: ValueId, low: ValueId) -> bool {
    let ValueProducer::Operation(op) = cx.context.value(high).owner else {
        return false;
    };
    if cx.context.opcode(op) != GenericOp::Ashr.id() {
        return false;
    }
    let inputs = matchers::data_inputs(cx.context, op);
    inputs[0] == low && matchers::int_constant(cx.context, inputs[1]) == Some(&BigInt::from(63))
}

fn multiply<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
    policy: WideIntegerPolicy,
) -> R<ValueId> {
    let result = cx.result(operation);
    let LlvmType::Integer(bits) = cx.value_type(result) else {
        return Err("an integer".into());
    };
    let (l, r) = (parts(cx, operation, lhs)?, parts(cx, operation, rhs)?);
    if limbs(bits) > 2 {
        return multiply_words(cx, operation, &l, &r, policy.carry_operations);
    }
    let (lo, hi, rlo, rhi) = (l[0], l[1], r[0], r[1]);
    let low = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &I64,
        &[lo, rlo],
        crate::mir::generic::BinOp::new(),
    );
    if policy.signed_high && sign_copy(cx, hi, lo) && sign_copy(cx, rhi, rlo) {
        let high = cx.build_value(
            cx.block_of(operation),
            GenericOp::SmulHigh,
            &I64,
            &[lo, rlo],
            Plain,
        );
        return join(cx, operation, vec![low, high]);
    }
    // Only the low 128 bits matter: the high*high product falls outside.
    let high = cx.build_value(
        cx.block_of(operation),
        GenericOp::UmulHigh,
        &I64,
        &[lo, rlo],
        crate::mir::generic::Plain,
    );
    let cross1 = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &I64,
        &[lo, rhi],
        crate::mir::generic::BinOp::new(),
    );
    let cross2 = cx.build_value(
        cx.block_of(operation),
        GenericOp::Mul,
        &I64,
        &[hi, rlo],
        crate::mir::generic::BinOp::new(),
    );
    let high = cx.build_value(
        cx.block_of(operation),
        GenericOp::Add,
        &I64,
        &[high, cross1],
        crate::mir::generic::BinOp::new(),
    );
    let high = cx.build_value(
        cx.block_of(operation),
        GenericOp::Add,
        &I64,
        &[high, cross2],
        crate::mir::generic::BinOp::new(),
    );
    join(cx, operation, vec![low, high])
}

/// Accumulate truncated schoolbook rows. A high partial product belongs one limb above its low
/// half. Neither contributes beyond the result.
fn multiply_words<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    left: &[ValueId],
    right: &[ValueId],
    carry_operations: bool,
) -> R<ValueId> {
    let block = cx.block_of(operation);
    let mut words = vec![small(cx, operation, 0); left.len()];
    for (index, &limb) in left.iter().enumerate() {
        let row = &right[..left.len() - index];
        let mut low = Vec::with_capacity(row.len());
        for &other in row {
            low.push(cx.build_value(
                block,
                GenericOp::Mul,
                &I64,
                &[limb, other],
                crate::mir::generic::BinOp::new(),
            ));
        }
        let sums = add_sub_words(cx, operation, &words[index..], &low, true, carry_operations)?;
        words.splice(index.., sums);
        let mut high = Vec::with_capacity(row.len());
        for &other in &row[..row.len() - 1] {
            high.push(cx.build_value(
                block,
                GenericOp::UmulHigh,
                &I64,
                &[limb, other],
                crate::mir::generic::Plain,
            ));
        }
        let above = index + 1;
        let sums = add_sub_words(
            cx,
            operation,
            &words[above..],
            &high,
            true,
            carry_operations,
        )?;
        words.splice(above.., sums);
    }
    join(cx, operation, words)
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
        return Ok(vec![
            cx.build_value(
                cx.block_of(operation),
                name,
                &I64,
                &[words[0], count],
                crate::mir::generic::generic_properties(name, Fields::new())
                    .expect("a well-formed record"),
            ),
        ]);
    }
    let half = words.len() / 2;
    let bits = 64 * half as i64;
    let zero = small(cx, anchor_of(operation), 0);
    let limit = small(cx, operation, bits);
    let below = cmp(cx, operation, Predicate::Ult, count, limit)?;
    let mask = small(cx, operation, bits - 1);
    let within = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &I64,
        &[count, mask],
        crate::mir::generic::BinOp::new(),
    );
    let inverse = cx.build_value(
        cx.block_of(operation),
        GenericOp::Sub,
        &I64,
        &[zero, within],
        crate::mir::generic::BinOp::new(),
    );
    let mask2 = small(cx, operation, bits - 1);
    let inverse = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &I64,
        &[inverse, mask2],
        crate::mir::generic::BinOp::new(),
    );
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
        joined.push(cx.build_value(
            cx.block_of(operation),
            GenericOp::Or,
            &I64,
            &[word, chosen],
            crate::mir::generic::BinOp::new(),
        ));
    }
    let fill = if name == GenericOp::Ashr {
        let sixty_three = small(cx, operation, 63);
        cx.build_value(
            cx.block_of(operation),
            GenericOp::Ashr,
            &I64,
            &[*high.last().unwrap(), sixty_three],
            crate::mir::generic::BinOp::new(),
        )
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
            cx.build_value(
                cx.block_of(operation),
                GenericOp::Ashr,
                &I64,
                &[*words.last().unwrap(), sixty_three],
                crate::mir::generic::BinOp::new(),
            )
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
            word = cx.build_value(
                cx.block_of(operation),
                near,
                &I64,
                &[word, amount],
                crate::mir::generic::generic_properties(near, Fields::new())
                    .expect("a well-formed record"),
            );
            if name != GenericOp::Shl && i64::from(demanded) <= 64 * index + 64 - bits {
                // The neighbor's bits come in above what is read.
                result.push(word);
                continue;
            }
            let rest = small(cx, operation, 64 - bits);
            let carried = cx.build_value(
                cx.block_of(operation),
                far,
                &I64,
                &[neighbor, rest],
                crate::mir::generic::generic_properties(far, Fields::new())
                    .expect("a well-formed record"),
            );
            word = cx.build_value(
                cx.block_of(operation),
                GenericOp::Or,
                &I64,
                &[word, carried],
                crate::mir::generic::BinOp::new(),
            );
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
        let demanded = super::generic_analysis::demanded_bits::demanded_low_bits(
            cx.context,
            cx.result(operation),
            super::generic_analysis::demanded_bits::DEMAND_DEPTH,
        );
        let shifted = shift_by_constant(cx, operation, name, &words, count, demanded)?;
        return join(cx, operation, shifted);
    }
    // Counts outside the type's width make poison, so may do anything.
    let count = parts(cx, operation, amount)?[0];
    let mask = small(cx, operation, 64 * words.len() as i64 - 1);
    let count = cx.build_value(
        cx.block_of(operation),
        GenericOp::And,
        &I64,
        &[count, mask],
        crate::mir::generic::BinOp::new(),
    );
    let shifted = shift_limbs(cx, operation, name, &words, count)?;
    join(cx, operation, shifted)
}

/// The single local reader of a comparison or its extension (Python `_comparison_user`).
fn comparison_user<X>(
    cx: &RewriteContext<'_, X>,
    value: ValueId,
    name: GenericOp,
) -> Option<OperationId> {
    let &[use_] = cx.context.value(value).uses() else {
        return None;
    };
    let OperandOwner::Operation(user) = cx.context.operand(use_).owner else {
        return None;
    };
    let ValueProducer::Operation(producer) = cx.context.value(value).owner else {
        return None;
    };
    (opcode_of(cx, user) == name
        && cx.context.operation(user).block == cx.context.operation(producer).block)
        .then_some(user)
}

/// Count a two-limb unsigned comparison without materializing its result (Python
/// `_accumulate_comparison`).
fn accumulate_comparison<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
    carry_operations: bool,
) -> R<bool> {
    if !carry_operations || cx.value_type(lhs) != LlvmType::Integer(128) {
        return Ok(false);
    }
    let GenericProps::Compare(compare) = matchers::generic(cx.context, operation) else {
        return Ok(false);
    };
    let pred = compare.pred;
    if !matches!(
        pred,
        Predicate::Ult | Predicate::Uge | Predicate::Ugt | Predicate::Ule
    ) {
        return Ok(false);
    }
    let result = cx.context.operation(operation).results()[0];
    let Some(extension) = comparison_user(cx, result, GenericOp::Zext) else {
        return Ok(false);
    };
    let extended = cx.context.operation(extension).results()[0];
    if cx.value_type(extended) != I64 {
        return Ok(false);
    }
    let Some(add) = comparison_user(cx, extended, GenericOp::Add) else {
        return Ok(false);
    };
    let inputs = matchers::data_inputs(cx.context, add);
    let count = if inputs[0] == extended {
        inputs[1]
    } else {
        inputs[0]
    };
    let (lhs, rhs) = if matches!(pred, Predicate::Ugt | Predicate::Ule) {
        (rhs, lhs)
    } else {
        (lhs, rhs)
    };
    let left = parts(cx, operation, lhs)?;
    let right = parts(cx, operation, rhs)?;
    // The low comparison produces a borrow. Subtract the high limbs with it and keep only the
    // second borrow, which is the full unsigned <.
    let low = cmp(cx, operation, Predicate::Ult, left[0], right[0])?;
    let block = cx.block_of(operation);
    let [_, borrow] = build_values(
        cx.context,
        block,
        GenericOp::SubBorrow,
        [&I64, &I1],
        &[left[1], right[1], low],
        Plain,
    )[..] else {
        unreachable!("a word and its borrow")
    };
    let invert = matches!(pred, Predicate::Uge | Predicate::Ule);
    // For the complement, count - (-1) - borrow is count + (1 - borrow).
    let constant = small(cx, operation, -i64::from(invert));
    let block = cx.block_of(operation);
    let [counted, _] = build_values(
        cx.context,
        block,
        if invert {
            GenericOp::SubBorrow
        } else {
            GenericOp::AddCarry
        },
        [&I64, &I1],
        &[count, constant, borrow],
        Plain,
    )[..] else {
        unreachable!("a word and its carry")
    };
    replace_pure(cx.context, add, counted);
    cx.context.invalidate_operation(extension);
    cx.context.invalidate_operation(operation);
    Ok(true)
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
    lhs: ValueId,
    rhs: ValueId,
    carry_operations: bool,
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
            let word = cx.build_value(
                cx.block_of(operation),
                GenericOp::Xor,
                &I64,
                &[a, b],
                crate::mir::generic::BinOp::new(),
            );
            difference = Some(match difference {
                None => word,
                Some(d) => cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Or,
                    &I64,
                    &[d, word],
                    crate::mir::generic::BinOp::new(),
                ),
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
    if carry_operations {
        // The last borrow tests < or >=. Reverse both operands for > and <=.
        let (borrow, swap) = match pred {
            Ult | Uge | Slt | Sge => (pred, false),
            Ugt => (Ult, true),
            Ule => (Uge, true),
            Sgt => (Slt, true),
            Sle => (Sge, true),
            _ => return Err("expected an ordered integer comparison".into()),
        };
        if swap {
            std::mem::swap(&mut left, &mut right);
        }
        left.extend(right);
        return Ok(cx.build_value(
            cx.block_of(operation),
            GenericOp::WideCompare,
            &I1,
            &left,
            crate::mir::generic::Compare::new(borrow),
        ));
    }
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
        let tied = cx.build_value(
            cx.block_of(operation),
            GenericOp::And,
            &I1,
            &[equal, result],
            crate::mir::generic::BinOp::new(),
        );
        result = cx.build_value(
            cx.block_of(operation),
            GenericOp::Or,
            &I1,
            &[decided, tied],
            crate::mir::generic::BinOp::new(),
        );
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
            .abi_alignment(&llvm.types, llvm.get())
            .map_err(|e| format!("{e:?}"))?
    };
    let size = cx
        .layout
        .store_size(&llvm.types, llvm.get())
        .map_err(|e| format!("{e:?}"))?;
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
            cx.build_value(
                cx.block_of(operation),
                GenericOp::PtrAdd,
                &pointer_type,
                &[pointer, amount],
                crate::mir::generic::Plain,
            )
        };
        let block = cx.block_of(operation);
        let (align, volatile) = (gcd(alignment, offset) as i64, volatile);
        let (part, part_state) = if load {
            let [value, after] = build_values(
                cx.context,
                block,
                opcode,
                [(&piece_type).result_type(), Type::State],
                &[address, state],
                Load {
                    align,
                    volatile,
                    ..Load::new()
                },
            )[..] else {
                unreachable!("a load's value and state")
            };
            (Some(value), after)
        } else {
            let mut word = words.as_ref().unwrap()[index];
            if shift_bits != 0 {
                let amount = small(cx, operation, shift_bits);
                word = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Lshr,
                    &I64,
                    &[word, amount],
                    crate::mir::generic::BinOp::new(),
                );
            }
            if piece_type != I64 {
                word = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Trunc,
                    &piece_type,
                    &[word],
                    crate::mir::generic::Cast::new(),
                );
            }
            let after = build_values(
                cx.context,
                block,
                opcode,
                [Type::State],
                &[word, address, state],
                Store {
                    align,
                    volatile,
                    ..Store::new()
                },
            )[0];
            (None, after)
        };
        state = part_state;
        if parallel {
            reads.push(state);
            state = incoming;
        }
        if let Some(mut word) = part {
            if piece_type != I64 {
                word = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Zext,
                    &I64,
                    &[word],
                    crate::mir::generic::Cast::new(),
                );
            }
            if shift_bits != 0 {
                let amount = small(cx, operation, shift_bits);
                word = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Shl,
                    &I64,
                    &[word, amount],
                    crate::mir::generic::BinOp::new(),
                );
            }
            results[index] = Some(match results[index] {
                None => word,
                Some(previous) => cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Or,
                    &I64,
                    &[previous, word],
                    crate::mir::generic::BinOp::new(),
                ),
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
    policy: WideIntegerPolicy,
    parallel_loads: bool,
) -> R<()> {
    let carry_operations = policy.carry_operations;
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
    if matches!(name, InsertValue | ExtractValue) {
        // A member of a struct or array that crosses a boundary: its limbs are among those the
        // target passes for the whole.
        return Ok(());
    }
    if matches!(name, JoinIntegers | ExtractInteger | Arbitrary) {
        // An ARBITRARY feeds an argument the target sets, as the result of a second return is
        // (doc/returns_twice.md): it stays one value.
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
        Mul => multiply(cx, operation, inputs[0], inputs[1], policy)?,
        Shl | Lshr | Ashr => shift(cx, operation, inputs[0], inputs[1])?,
        Icmp => {
            if accumulate_comparison(cx, operation, inputs[0], inputs[1], carry_operations)? {
                return Ok(());
            }
            compare(cx, operation, inputs[0], inputs[1], carry_operations)?
        }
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
                words.push(
                    cx.build_value(
                        cx.block_of(operation),
                        GenericOp::Select,
                        &I64,
                        &[c, x, y],
                        crate::mir::generic::generic_properties(GenericOp::Select, hints.clone())
                            .expect("a well-formed record"),
                    ),
                );
            }
            join(cx, operation, words)?
        }
        Freeze => {
            let mut words = Vec::new();
            for word in parts(cx, operation, inputs[0])? {
                words.push(cx.build_value(
                    cx.block_of(operation),
                    Freeze,
                    &I64,
                    &[word],
                    crate::mir::generic::Plain,
                ));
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
                    cx.build_value(
                        cx.block_of(operation),
                        name,
                        &I64,
                        &[inputs[0]],
                        crate::mir::generic::generic_properties(name, Fields::new())
                            .expect("a well-formed record"),
                    )
                };
                vec![word]
            };
            if words.len() < limbs(bits) {
                let fill = if name == Sext {
                    let sixty_three = small(cx, operation, 63);
                    cx.build_value(
                        cx.block_of(operation),
                        Ashr,
                        &I64,
                        &[*words.last().unwrap(), sixty_three],
                        crate::mir::generic::BinOp::new(),
                    )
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
                cx.build_value(
                    cx.block_of(operation),
                    name,
                    &ty,
                    &[words[0]],
                    crate::mir::generic::generic_properties(name, Fields::new())
                        .expect("a well-formed record"),
                )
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
    replace_pure(cx.context, operation, result);
    Ok(())
}

/// Expand computations on integers wider than 64 bits into i64 limbs; leave joins of limbs for
/// target boundaries. `parallel_loads` as for llvm2mir: whether the pieces of a load read from
/// the same state.
pub fn lower_wide_integers<X>(
    cx: &mut RewriteContext<'_, X>,
    policy: WideIntegerPolicy,
    parallel_loads: bool,
) -> R<bool> {
    super::phases::GenericPhase::WideIntegersLowered.enter(cx.function)?;
    // The operations are expanded in their definition order: the limbs come out in the order
    // in which the wide operations are visited.
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let mut arguments = Vec::new();
    let mut operations = Vec::new();
    for block in cx.blocks() {
        operations.extend_from_slice(cx.context.block(block).operations());
        if policy.limb_arguments {
            for argument in cx.context.block(block).arguments().to_vec() {
                if let Some(bits) = wide_bits(cx, argument)
                    && super::aggregates::program_argument(cx.context, cx.function, block, argument)
                {
                    arguments.push((argument, limb_arguments(cx, block, argument, bits)));
                }
            }
        }
    }
    // Include the new joins even if no original operation used a wide integer.
    let with_joins;
    let candidates = if arguments.is_empty() {
        &operations
    } else {
        with_joins = cx
            .blocks()
            .into_iter()
            .flat_map(|b| cx.context.block(b).operations().iter().copied())
            .collect::<Vec<_>>();
        &with_joins
    };
    let wide: Vec<OperationId> = candidates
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
            rewrite(cx, operation, policy, parallel_loads)?;
        }
    }
    for (argument, limbs) in arguments {
        feed_limbs(cx, argument, &limbs)?;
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
                replace_pure(cx.context, operation, limb);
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

/// Replace readers with a join before connecting any edges, including back edges.
fn limb_arguments<X>(
    cx: &mut RewriteContext<'_, X>,
    block: crate::ir::BlockId,
    argument: ValueId,
    bits: u32,
) -> Vec<ValueId> {
    let words: Vec<_> = (0..limbs(bits))
        .map(|_| cx.context.add_argument(block, Type::Llvm(I64.mir_text())))
        .collect();
    let joined = cx.build_value(
        block,
        GenericOp::JoinIntegers,
        &LlvmType::Integer(bits),
        &words,
        Plain,
    );
    cx.context.replace_uses_with(argument, Some(joined));
    words
}

/// Pass zero-padded limbs in argument order, then remove the original argument.
fn feed_limbs<X>(cx: &mut RewriteContext<'_, X>, argument: ValueId, words: &[ValueId]) -> R<()> {
    let ValueProducer::Block(block) = cx.context.value(argument).owner else {
        panic!("a block argument")
    };
    for edge in cx.context.block(block).incoming().to_vec() {
        let source = cx.context.edge(edge).source;
        let value = super::aggregates::passed(cx.context, edge, argument);
        let anchor = cx.context.block(source).terminator().expect("edge source");
        let passed = parts(cx, anchor, value)?;
        assert_eq!(words.len(), passed.len());
        for (&word, value) in words.iter().zip(passed) {
            let operand = cx
                .context
                .add_operand(OperandOwner::Edge(edge), Some(value));
            assert_eq!(
                cx.context.operand(operand).number(),
                cx.context.value(word).number()
            );
        }
    }
    cx.context.remove_block_argument(argument);
    Ok(())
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
                        Some(crate::mir::DataValue::String(t)) => t.to_text(),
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
        let Some(bits) = wide_bitcast_integer(&source_type, &ty) else {
            continue;
        };
        let to_vector = matches!(ty, LlvmType::Vector { .. });
        let limbs = bits / 64;
        let words = LlvmType::Vector {
            count: u64::from(limbs),
            scalable: false,
            element: Box::new(I64),
        };
        if !cx.layout.little_endian() {
            return Err("Wide integer/vector bitcasts require little endian".into());
        }
        let source = match constant_source {
            Some(operand) => {
                let _block = cx.block_of(operation);
                let value =
                    crate::isel::generic_build::build_constant(cx.context, cx.function, &operand);
                if let Some(producer) = matchers::defining_op(cx.context, value) {
                    pending.push(producer);
                }
                value
            }
            None => source.expect("a bitcast source"),
        };
        let result;
        if to_vector {
            let mut value = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Poison(words.clone()),
            );
            for (index, part) in parts(cx, operation, source)?.into_iter().enumerate() {
                let position = crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &Const::Int(LlvmType::Integer(64), BigInt::from(index)),
                );
                value = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::InsertElement,
                    &words,
                    &[value, part, position],
                    crate::mir::generic::Plain,
                );
            }
            result = if ty != words {
                cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Bitcast,
                    &ty,
                    &[value],
                    crate::mir::generic::Cast::new(),
                )
            } else {
                value
            };
        } else {
            let mut vector = source;
            if source_type != words {
                vector = cx.build_value(
                    cx.block_of(operation),
                    GenericOp::Bitcast,
                    &words,
                    &[vector],
                    crate::mir::generic::Cast::new(),
                );
            }
            let mut pair = Vec::new();
            for index in 0..limbs {
                let position = crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &Const::Int(LlvmType::Integer(64), BigInt::from(index)),
                );
                pair.push(cx.build_value(
                    cx.block_of(operation),
                    GenericOp::ExtractElement,
                    &I64,
                    &[vector, position],
                    crate::mir::generic::Plain,
                ));
            }
            result = join(cx, operation, pair)?;
        }
        crate::isel::rewrite::builder::replace_pure(cx.context, operation, result);
        changed = true;
    }
    Ok(changed)
}

pub(crate) fn wide_bitcast_integer(source: &LlvmType, result: &LlvmType) -> Option<u32> {
    match (source, result) {
        (LlvmType::Integer(bits), LlvmType::Vector { .. })
        | (LlvmType::Vector { .. }, LlvmType::Integer(bits))
            if (128..=MAX_WIDE_BITS).contains(bits) && bits.is_power_of_two() =>
        {
            Some(*bits)
        }
        _ => None,
    }
}

/// Boundaries and joins can still read or produce wide integers as limbs.
pub(crate) fn wide_computation(c: &crate::mir::Context, operation: OperationId) -> bool {
    use GenericOp::*;
    let op = c.operation(operation);
    if matches!(
        GenericOp::from_id(op.name),
        Some(
            Call | BuiltinCall
                | InlineAsmCall
                | Invoke
                | Return
                | InsertValue
                | ExtractValue
                | JoinIntegers
                | ExtractInteger
                | Arbitrary
        )
    ) {
        return false;
    }
    op.results()
        .iter()
        .copied()
        .chain(op.operands().iter().filter_map(|&o| c.operand(o).value))
        .any(|v| {
            matches!(&c.value(v).ty, Type::Llvm(text) if text.starts_with('i')
                && matches!(LlvmType::from_mir_text(text), LlvmType::Integer(bits) if bits > 64))
        })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lower(body: &str) -> crate::mir::Module {
        let mut module = crate::mir_parse::parse_file(format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
func @f {{
  ^entry(%s:state, %a:llvm<i128>, %b:llvm<i128>, %c:llvm<i1>):
{body}
}}"#
        ))
        .unwrap();
        let mut cx = RewriteContext::new(
            &mut module.contexts[0],
            &module.functions[0],
            &mut module.data,
            (),
        );
        assert!(
            lower_wide_integers(
                &mut cx,
                WideIntegerPolicy {
                    limb_arguments: true,
                    ..Default::default()
                },
                true
            )
            .unwrap()
        );
        module
    }

    #[test]
    fn back_edge_swaps_both_pairs_of_limbs() {
        let module = lower(
            "    g.br
    > ^loop %s, %a, %b
  ^loop(%t:state, %p:llvm<i128>, %q:llvm<i128>):
    g.br %c
    > ^loop %t, %q, %p
    > ^done %t
  ^done(%d:state):
    g.return
    > ^exit %d, %p
  ^exit(%e:state, %r:llvm<i128>):",
        );
        let cx = &module.contexts[0];
        let block = cx.block(module.functions[0].blocks(cx)[1]);
        let &[s, lo, hi, other_lo, other_hi] = block.arguments() else {
            panic!("two limb pairs")
        };
        let edge = cx.edge(block.incoming()[1]);
        let passed: Vec<_> = edge
            .operands()
            .iter()
            .map(|&o| matchers::operand_value(cx, o))
            .collect();
        assert_eq!(passed, [s, other_lo, other_hi, lo, hi]);
    }

    #[test]
    fn a_wide_phi_alone_or_unread_still_gets_limbs() {
        for (returned, exit) in [(", %p", ", %r:llvm<i128>"), ("", "")] {
            let module = lower(&format!(
                "    g.br %c
    > ^join %s, %a
    > ^join %s, %b
  ^join(%t:state, %p:llvm<i128>):
    g.return
    > ^exit %t{returned}
  ^exit(%e:state{exit}):"
            ));
            let cx = &module.contexts[0];
            let function = &module.functions[0];
            let block = cx.block(function.blocks(cx)[1]);
            // The final dead-code walk drops both limbs of an unread phi.
            let arity = if returned.is_empty() { 1 } else { 3 };
            assert_eq!(block.arguments().len(), arity);
            for &edge in block.incoming() {
                assert_eq!(cx.edge(edge).operands().len(), arity);
            }
            for &word in &block.arguments()[1..] {
                assert_eq!(cx.value(word).ty, Type::Llvm(I64.mir_text()));
            }
            assert_eq!(
                block
                    .operations()
                    .iter()
                    .filter(|&&op| cx.opcode(op) == GenericOp::JoinIntegers.id())
                    .count(),
                usize::from(!returned.is_empty())
            );
            assert_eq!(cx.block(function.entry(cx).unwrap()).arguments().len(), 4);
            assert_eq!(
                cx.block(function.exit(cx).unwrap()).arguments().len(),
                1 + usize::from(!returned.is_empty())
            );
        }
    }
}
