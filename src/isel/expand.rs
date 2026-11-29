//! Generic expression builders used by MIR rewrites before legalization (Python's
//! `isel/expand.py`).
//!
//! Each builder returns the replacement in the anchor's real block, or none when no rule applies.
//! The caller replaces data uses and erases the original operation. Intrinsic builders require a
//! builtin call; the registered call dispatcher enforces that. Callee/type checks still select
//! among the expansion families.
use super::rewrite::builder::{Arg, Const};
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{build_constant, build_iconst};
use crate::mir::generic::{Fields, Flags, GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};
use num_bigint::BigInt;

type R<T> = Result<T, String>;

const SATURATING: [&str; 4] = [
    "llvm.uadd.sat",
    "llvm.usub.sat",
    "llvm.sadd.sat",
    "llvm.ssub.sat",
];

fn i1() -> LlvmType {
    LlvmType::Integer(1)
}

/// A new operation in front of the anchor; constants among the operands are defined as the
/// builder needs them, each use its own.
fn eb<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    ty: &LlvmType,
    operands: Vec<Arg>,
    fields: Fields,
) -> R<ValueId> {
    let block = cx.block_of(anchor);
    let operands: Vec<ValueId> = operands
        .iter()
        .map(|operand| crate::isel::rewrite::builder::as_value(cx.context, block, operand))
        .collect();
    let properties = crate::mir::generic::generic_properties(op, fields)?;
    Ok(cx.build_value(block, op, ty, &operands, properties))
}

fn int<X>(cx: &mut RewriteContext<'_, X>, ty: &LlvmType, value: impl Into<BigInt>) -> Arg {
    Arg::Value(build_iconst(cx.context, cx.function, ty, value))
}

fn simple<X>(
    cx: &mut RewriteContext<'_, X>,
    a: OperationId,
    op: GenericOp,
    ty: &LlvmType,
    x: impl Into<Arg>,
    y: impl Into<Arg>,
) -> R<ValueId> {
    eb(cx, a, op, ty, vec![x.into(), y.into()], Fields::new())
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    a: OperationId,
    predicate: Predicate,
    x: impl Into<Arg>,
    y: impl Into<Arg>,
) -> R<ValueId> {
    eb(
        cx,
        a,
        GenericOp::Icmp,
        &i1(),
        vec![x.into(), y.into()],
        Fields::new().pred(predicate),
    )
}

/// The return type, argument values and variadic flag of a builtin call.
struct CallInfo {
    result: LlvmType,
    variadic: bool,
    name: String,
    arguments: Vec<ValueId>,
}

fn call_info<X>(cx: &RewriteContext<'_, X>, value: OperationId) -> Option<CallInfo> {
    let view = matchers::call_view(cx.context, value)?;
    let Type::Llvm(text) = view.function_type else {
        return None;
    };
    let LlvmType::Function {
        result, variadic, ..
    } = LlvmType::from_mir_text(text)
    else {
        return None;
    };
    Some(CallInfo {
        result: *result,
        variadic,
        name: matchers::builtin_record(cx.context, value)?
            .callee_name
            .clone(),
        arguments: cx.call_arguments(value),
    })
}

fn int_bits(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

/// Reverse an odd-width scalar through the next supported byte width. Zero-extension puts the
/// input in the low bits. Reversal moves it to the high bits, so shift right by the added width
/// before truncation. Keep the widened intrinsic intact for target-specific bitreverse selection.
pub fn expand_odd_bitreverse<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    if [8, 16, 32, 64].contains(&bits) || info.name != format!("llvm.bitreverse.i{bits}") {
        return Ok(None);
    }
    if !(1..=64).contains(&bits)
        || info.arguments.len() != 1
        || cx.value_type(info.arguments[0]) != info.result
        || info.variadic
    {
        return Err(format!("Unsupported integer intrinsic {}", info.name));
    }
    let width = [8u32, 16, 32, 64].into_iter().find(|&w| w >= bits).unwrap();
    let wide = LlvmType::Integer(width);
    let operand = eb(
        cx,
        value,
        GenericOp::Zext,
        &wide,
        vec![Arg::Value(info.arguments[0])],
        Fields::new(),
    )?;
    let signature = LlvmType::Function {
        result: Box::new(wide.clone()),
        parameters: vec![wide.clone()],
        variadic: false,
    };
    let callee_name = format!("llvm.bitreverse.i{width}");
    cx.declare_function(&callee_name, &signature);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let constant = build_constant(
        cx.context,
        cx.function,
        &Const::Global(pointer, callee_name),
    );
    let properties = crate::isel::calls::build_call_properties(
        GenericOp::Call,
        Fields::new()
            .function_type(&signature)
            .num_arguments(1)
            .argument_attributes(vec![vec![]]),
        None,
    )?;
    let block = cx.block_of(value);
    let call = cx.build_call(block, &wide, &[constant, operand], properties)?;
    let reversed = cx.result(call);
    let constant = int(cx, &wide, width - bits);
    let shifted = simple(cx, value, GenericOp::Lshr, &wide, reversed, constant)?;
    Ok(Some(eb(
        cx,
        value,
        GenericOp::Trunc,
        &info.result,
        vec![Arg::Value(shifted)],
        Fields::new(),
    )?))
}

fn population_count<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    operand: ValueId,
    bits: u32,
) -> R<ValueId> {
    let ty = LlvmType::Integer(bits);
    let width = [8u32, 16, 32, 64].into_iter().find(|&w| w >= bits).unwrap();
    if width != bits {
        let wide = LlvmType::Integer(width);
        let widened = eb(
            cx,
            anchor,
            GenericOp::Zext,
            &wide,
            vec![Arg::Value(operand)],
            Fields::new(),
        )?;
        let counted = population_count(cx, anchor, widened, width)?;
        return eb(
            cx,
            anchor,
            GenericOp::Trunc,
            &ty,
            vec![Arg::Value(counted)],
            Fields::new(),
        );
    }
    let mut result = operand;
    let mut shift = 1u32;
    while shift < bits {
        let mut mask = BigInt::from(0);
        let mut i = 0;
        while i < bits {
            mask += ((BigInt::from(1) << shift) - 1) << i;
            i += 2 * shift;
        }
        let constant = int(cx, &ty, shift);
        let upper = simple(cx, anchor, GenericOp::Lshr, &ty, result, constant)?;
        let constant = int(cx, &ty, mask.clone());
        let lower = simple(cx, anchor, GenericOp::And, &ty, result, constant)?;
        let constant = int(cx, &ty, mask);
        let upper = simple(cx, anchor, GenericOp::And, &ty, upper, constant)?;
        result = simple(cx, anchor, GenericOp::Add, &ty, lower, upper)?;
        shift *= 2;
    }
    Ok(result)
}

// Python's parameters.
#[allow(clippy::too_many_arguments)]
fn select_of<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    predicate: Predicate,
    lhs: Arg,
    rhs: Arg,
    chosen: Arg,
    other: Arg,
    ty: &LlvmType,
) -> R<ValueId> {
    let condition = compare(cx, anchor, predicate, lhs, rhs)?;
    eb(
        cx,
        anchor,
        GenericOp::Select,
        ty,
        vec![Arg::Value(condition), chosen, other],
        Fields::new(),
    )
}

fn saturating<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    stem: &str,
    lhs: ValueId,
    rhs: ValueId,
    ty: &LlvmType,
    bits: u32,
) -> R<ValueId> {
    let signed = stem.starts_with("llvm.s");
    let adding = stem.ends_with("add.sat");
    let arithmetic = if adding {
        GenericOp::Add
    } else {
        GenericOp::Sub
    };
    let result = simple(cx, anchor, arithmetic, ty, lhs, rhs)?;
    if !signed {
        // The sum wrapped if it is below an operand, the difference if the subtrahend exceeds
        // the minuend.
        return if adding {
            let constant = int(cx, ty, -1);
            select_of(
                cx,
                anchor,
                Predicate::Ult,
                result.into(),
                lhs.into(),
                constant,
                result.into(),
                ty,
            )
        } else {
            let constant = int(cx, ty, 0);
            select_of(
                cx,
                anchor,
                Predicate::Ult,
                lhs.into(),
                rhs.into(),
                constant,
                result.into(),
                ty,
            )
        };
    }
    // Overflow if the operands' signs agree (for a sum) or differ (for a difference) and the
    // result's sign differs from the first operand's.
    let flipped = simple(cx, anchor, GenericOp::Xor, ty, lhs, result)?;
    let other = if adding {
        simple(cx, anchor, GenericOp::Xor, ty, rhs, result)?
    } else {
        simple(cx, anchor, GenericOp::Xor, ty, lhs, rhs)?
    };
    let overflow = simple(cx, anchor, GenericOp::And, ty, flipped, other)?;
    let constant = int(cx, ty, bits - 1);
    // The bound on the first operand's side: its sign smeared, the largest value flipped by it.
    let sign = simple(cx, anchor, GenericOp::Ashr, ty, lhs, constant)?;
    let constant = int(cx, ty, (BigInt::from(1) << (bits - 1)) - 1);
    let bound = simple(cx, anchor, GenericOp::Xor, ty, sign, constant)?;
    let constant = int(cx, ty, 0);
    select_of(
        cx,
        anchor,
        Predicate::Slt,
        overflow.into(),
        constant,
        bound.into(),
        result.into(),
        ty,
    )
}

/// Baseline expansions for saturating addition and subtraction and for population count, of
/// integers up to 64 bits. A population count of an odd width counts the zero-extended value at
/// the next byte width. Saturating arithmetic wraps and then selects the bound where it
/// overflowed: the unsigned forms compare the result with an operand, the signed ones derive
/// overflow from the signs, as LLVM's expandAddSubSat() does. Operands read twice are frozen.
pub fn expand_integer_intrinsic<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    let stem = info
        .name
        .rsplit_once('.')
        .map_or(info.name.as_str(), |(s, _)| s)
        .to_string();
    if info.name != format!("{stem}.i{bits}")
        || !(stem == "llvm.ctpop" || SATURATING.contains(&stem.as_str()))
    {
        return Ok(None);
    }
    let count = if stem == "llvm.ctpop" { 1 } else { 2 };
    if !(1..=64).contains(&bits)
        || info.arguments.len() != count
        || info
            .arguments
            .iter()
            .any(|&v| cx.value_type(v) != info.result)
        || info.variadic
    {
        return Err(format!("Unsupported integer intrinsic {}", info.name));
    }
    let mut operands = Vec::new();
    for &argument in &info.arguments {
        operands.push(eb(
            cx,
            value,
            GenericOp::Freeze,
            &info.result,
            vec![Arg::Value(argument)],
            Fields::new(),
        )?);
    }
    if stem == "llvm.ctpop" {
        return Ok(Some(population_count(cx, value, operands[0], bits)?));
    }
    Ok(Some(saturating(
        cx,
        value,
        &stem,
        operands[0],
        operands[1],
        &info.result,
        bits,
    )?))
}

/// Expand scalar integer min/max to a comparison and select. Width legalization follows this
/// expansion. Malformed recognized intrinsics are rejected before allocating expressions.
pub fn expand_minmax<X>(cx: &mut RewriteContext<'_, X>, value: OperationId) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let stem = info
        .name
        .rsplit_once('.')
        .map_or(info.name.as_str(), |(s, _)| s);
    let predicate = match stem {
        "llvm.smin" => Predicate::Slt,
        "llvm.smax" => Predicate::Sgt,
        "llvm.umin" => Predicate::Ult,
        "llvm.umax" => Predicate::Ugt,
        _ => return Ok(None),
    };
    let stem = stem.to_string();
    let bits = int_bits(&info.result);
    if bits.is_none_or(|b| info.name != format!("{stem}.i{b}"))
        || info.arguments.len() != 2
        || info
            .arguments
            .iter()
            .any(|&a| cx.value_type(a) != info.result)
        || info.variadic
    {
        return Err(format!("Invalid integer min/max intrinsic {}", info.name));
    }
    let mut operands = Vec::new();
    for &argument in &info.arguments {
        // The comparison and select must see the same choice for undef. Keep integer constants
        // visible to immediate-operand matching.
        operands.push(if matchers::int_constant(cx.context, argument).is_none() {
            eb(
                cx,
                value,
                GenericOp::Freeze,
                &info.result,
                vec![Arg::Value(argument)],
                Fields::new(),
            )?
        } else {
            argument
        });
    }
    let condition = compare(cx, value, predicate, operands[0], operands[1])?;
    Ok(Some(eb(
        cx,
        value,
        GenericOp::Select,
        &info.result,
        vec![
            Arg::Value(condition),
            Arg::Value(operands[0]),
            Arg::Value(operands[1]),
        ],
        Fields::new(),
    )?))
}

/// Expand scalar `llvm.scmp`/`llvm.ucmp` to `zext(a > b) - zext(a < b)`: 1, 0 or -1 in the result
/// type, as LLVM's expandCMP() does. Both comparisons must see the same choice for undef, so
/// non-constant operands are frozen. Width legalization follows this expansion.
pub fn expand_three_way_compare<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    if !info.name.starts_with("llvm.scmp.") && !info.name.starts_with("llvm.ucmp.") {
        return Ok(None);
    }
    let signed = info.name.starts_with("llvm.scmp.");
    let invalid = || format!("Invalid three-way comparison {}", info.name);
    let Some(bits) = int_bits(&info.result) else {
        return Err(invalid());
    };
    if info.arguments.len() != 2 {
        return Err(invalid());
    }
    let operand_type = cx.value_type(info.arguments[0]);
    let Some(operand_bits) = int_bits(&operand_type) else {
        return Err(invalid());
    };
    let stem = info.name.rsplitn(3, '.').nth(2).unwrap_or("");
    if bits < 2
        || info.name != format!("{stem}.i{bits}.i{operand_bits}")
        || cx.value_type(info.arguments[1]) != operand_type
        || info.variadic
    {
        return Err(invalid());
    }
    let mut operands = Vec::new();
    for &argument in &info.arguments {
        operands.push(if matchers::int_constant(cx.context, argument).is_none() {
            eb(
                cx,
                value,
                GenericOp::Freeze,
                &operand_type,
                vec![Arg::Value(argument)],
                Fields::new(),
            )?
        } else {
            argument
        });
    }
    let predicates = if signed {
        [Predicate::Sgt, Predicate::Slt]
    } else {
        [Predicate::Ugt, Predicate::Ult]
    };
    let mut flags = Vec::new();
    for predicate in predicates {
        let condition = compare(cx, value, predicate, operands[0], operands[1])?;
        flags.push(eb(
            cx,
            value,
            GenericOp::Zext,
            &info.result,
            vec![Arg::Value(condition)],
            Fields::new(),
        )?);
    }
    Ok(Some(simple(
        cx,
        value,
        GenericOp::Sub,
        &info.result,
        flags[0],
        flags[1],
    )?))
}

/// Expand `llvm.fshl.i8`/`llvm.fshr.i8` of two different values, which x86 has no instruction
/// for, as LLVM does: the two bytes side by side in a 32-bit value, shifted by the count modulo 8;
/// a left funnel takes the second byte from the bottom. A rotate, of the same value twice, stays
/// for `rol`/`ror`.
pub fn expand_byte_funnel_shift<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    if info.name != "llvm.fshl.i8" && info.name != "llvm.fshr.i8" {
        return Ok(None);
    }
    let i8 = LlvmType::Integer(8);
    if info.arguments.len() != 3 || info.arguments.iter().any(|&a| cx.value_type(a) != i8) {
        return Err(format!("Invalid funnel shift intrinsic {}", info.name));
    }
    let (first, second, count) = (info.arguments[0], info.arguments[1], info.arguments[2]);
    if first == second {
        return Ok(None);
    }
    let wide = LlvmType::Integer(32);
    let high = eb(
        cx,
        value,
        GenericOp::Zext,
        &wide,
        vec![Arg::Value(first)],
        Fields::new(),
    )?;
    let constant = int(cx, &wide, 8);
    let high = simple(cx, value, GenericOp::Shl, &wide, high, constant)?;
    let low = eb(
        cx,
        value,
        GenericOp::Zext,
        &wide,
        vec![Arg::Value(second)],
        Fields::new(),
    )?;
    let both = simple(cx, value, GenericOp::Or, &wide, high, low)?;
    let amount: Arg = match matchers::int_constant(cx.context, count).cloned() {
        Some(constant) => int(cx, &wide, constant & BigInt::from(7)),
        None => {
            let widened = eb(
                cx,
                value,
                GenericOp::Zext,
                &wide,
                vec![Arg::Value(count)],
                Fields::new(),
            )?;
            let constant = int(cx, &wide, 7);
            Arg::Value(simple(cx, value, GenericOp::And, &wide, widened, constant)?)
        }
    };
    let shifted = if info.name == "llvm.fshl.i8" {
        let shifted = simple(cx, value, GenericOp::Shl, &wide, both, amount)?;
        let constant = int(cx, &wide, 8);
        simple(cx, value, GenericOp::Lshr, &wide, shifted, constant)?
    } else {
        simple(cx, value, GenericOp::Lshr, &wide, both, amount)?
    };
    Ok(Some(eb(
        cx,
        value,
        GenericOp::Trunc,
        &i8,
        vec![Arg::Value(shifted)],
        Fields::new(),
    )?))
}

/// Expand abs(sub nsw a, b) into a signed absolute-difference expression.
pub fn expand_abs_difference<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    if info.name != format!("llvm.abs.i{bits}") || info.arguments.len() != 2 {
        return Ok(None);
    }
    let difference = info.arguments[0];
    let nsw = matchers::matches(cx.context, difference, &[GenericOp::Sub])
        && matches!(
            matchers::generic(cx.context, matchers::defining_op(cx.context, difference).unwrap()),
            GenericProps::BinOp(b) if b.flags.0 & 1 != 0
        );
    if !nsw {
        return Ok(None);
    }
    let parts = matchers::data_inputs(
        cx.context,
        matchers::defining_op(cx.context, difference).unwrap(),
    );
    let ty = info.result.clone();
    // Duplicated operands must have consistent values even if they are undef.
    let lhs = eb(
        cx,
        value,
        GenericOp::Freeze,
        &ty,
        vec![Arg::Value(parts[0])],
        Fields::new(),
    )?;
    let rhs = eb(
        cx,
        value,
        GenericOp::Freeze,
        &ty,
        vec![Arg::Value(parts[1])],
        Fields::new(),
    )?;
    let forward = simple(cx, value, GenericOp::Sub, &ty, lhs, rhs)?;
    // The reverse subtraction must wrap: even a non-overflowing a-b may be INT_MIN, whose negation
    // is INT_MIN when abs's poison flag is false.
    let reverse = simple(cx, value, GenericOp::Sub, &ty, rhs, lhs)?;
    let constant = int(cx, &ty, 0);
    // Test the result's sign so selection can reuse the subtraction's flags. For INT_MIN both
    // differences are equal, so either arm is correct.
    let condition = compare(cx, value, Predicate::Slt, reverse, constant)?;
    Ok(Some(eb(
        cx,
        value,
        GenericOp::Select,
        &ty,
        vec![
            Arg::Value(condition),
            Arg::Value(forward),
            Arg::Value(reverse),
        ],
        Fields::new(),
    )?))
}

/// Expand scalar fmuladd when the target chooses separate mul/add. The caller selects
/// llvm.fmuladd.f32/f64/f80. This is not valid for llvm.fma, which requires a single rounding.
pub fn expand_fmuladd<X>(cx: &mut RewriteContext<'_, X>, value: OperationId) -> R<ValueId> {
    let info = call_info(cx, value).ok_or("an fmuladd call")?;
    let ty = info.result.clone();
    let suffix = match &ty {
        LlvmType::Vector { count, element, .. } => match **element {
            LlvmType::Float => Some(format!("v{count}f32")),
            LlvmType::Double => Some(format!("v{count}f64")),
            _ => None,
        },
        LlvmType::Float => Some("f32".to_string()),
        LlvmType::Double => Some("f64".to_string()),
        LlvmType::X86Fp80 => Some("f80".to_string()),
        _ => None,
    };
    if suffix.is_none_or(|suffix| info.name != format!("llvm.fmuladd.{suffix}"))
        || info.arguments.len() != 3
        || info.arguments.iter().any(|&a| cx.value_type(a) != ty)
        || info.variadic
    {
        return Err(format!("Invalid floating-point intrinsic {}", info.name));
    }
    let (a, b, c) = (info.arguments[0], info.arguments[1], info.arguments[2]);
    // The call's fast-math flags hold for both halves, as LLVM's expansion.
    let flags = matchers::call_view(cx.context, value).map_or(0, |v| v.flags.0);
    let fields = || Fields::new().flags(Flags(flags));
    let product = eb(
        cx,
        value,
        GenericOp::Fmul,
        &ty,
        vec![Arg::Value(a), Arg::Value(b)],
        fields(),
    )?;
    eb(
        cx,
        value,
        GenericOp::Fadd,
        &ty,
        vec![Arg::Value(product), Arg::Value(c)],
        fields(),
    )
}

/// `llvm.pdep` and `llvm.pext` of a scalar integer up to 64 bits in shifts, ANDs and XORs, as
/// LLVM's expandPDEP() and expandPEXT() do (Hacker's Delight 7-4 and 7-5).
///
/// `pext` compresses the selected bits towards bit 0 in log2(width) rounds, moving the bits that
/// have to go an odd multiple of the round's distance; `pdep` computes the same move masks first,
/// then runs the rounds backwards, from the farthest distance down, moving bits up. A move mask
/// comes from the parallel suffix of the mask's complement, the XOR of all bits below each bit.
/// Operands read more than once are frozen.
pub fn expand_deposit_extract<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    let stem = info
        .name
        .rsplit_once('.')
        .map_or("", |(stem, _)| stem)
        .to_string();
    if info.name != format!("{stem}.i{bits}")
        || !["llvm.pdep", "llvm.pext"].contains(&stem.as_str())
    {
        return Ok(None);
    }
    if !(1..=64).contains(&bits)
        || info.arguments.len() != 2
        || info
            .arguments
            .iter()
            .any(|&a| cx.value_type(a) != info.result)
        || info.variadic
    {
        return Err(format!("Unsupported integer intrinsic {}", info.name));
    }
    let ty = info.result.clone();
    let mut frozen = Vec::new();
    for &argument in &info.arguments {
        frozen.push(eb(
            cx,
            value,
            GenericOp::Freeze,
            &ty,
            vec![Arg::Value(argument)],
            Fields::new(),
        )?);
    }
    let (source, mask) = (frozen[0], frozen[1]);
    // The powers of two below the width: one round per bit of `bits - 1`.
    let shifts: Vec<u32> = (0..u32::BITS - (bits - 1).leading_zeros())
        .map(|i| 1 << i)
        .collect();
    if stem == "llvm.pext" {
        extract_bits(cx, value, source, mask, &ty, &shifts).map(Some)
    } else {
        deposit_bits(cx, value, source, mask, &ty, &shifts).map(Some)
    }
}

fn not_value<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    operand: ValueId,
    ty: &LlvmType,
) -> R<ValueId> {
    let constant = int(cx, ty, -1);
    simple(cx, anchor, GenericOp::Xor, ty, operand, constant)
}

fn binary<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    lhs: ValueId,
    rhs: ValueId,
    ty: &LlvmType,
) -> R<ValueId> {
    simple(cx, anchor, op, ty, lhs, rhs)
}

fn shifted_by<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    lhs: ValueId,
    amount: u32,
    ty: &LlvmType,
) -> R<ValueId> {
    let constant = int(cx, ty, amount);
    simple(cx, anchor, op, ty, lhs, constant)
}

/// Each bit the XOR of itself and all bits below it.
fn parallel_suffix<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    operand: ValueId,
    ty: &LlvmType,
) -> R<ValueId> {
    let bits = int_bits(ty).expect("an integer");
    let (mut result, mut shift) = (operand, 1);
    while shift < bits {
        let shifted = shifted_by(cx, anchor, GenericOp::Shl, result, shift, ty)?;
        result = binary(cx, anchor, GenericOp::Xor, result, shifted, ty)?;
        shift *= 2;
    }
    Ok(result)
}

/// The bits of `mask` that move by each of `shifts`, the powers of two below the width, in
/// compression towards bit 0.
fn move_masks<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    mut mask: ValueId,
    ty: &LlvmType,
    shifts: &[u32],
) -> R<Vec<ValueId>> {
    // The zeros of the mask, counted at the bit above each.
    let inverted = not_value(cx, anchor, mask, ty)?;
    let mut marks = shifted_by(cx, anchor, GenericOp::Shl, inverted, 1, ty)?;
    let mut moves = Vec::new();
    for (i, &shift) in shifts.iter().enumerate() {
        let prefix = parallel_suffix(cx, anchor, marks, ty)?;
        let step = binary(cx, anchor, GenericOp::And, prefix, mask, ty)?;
        moves.push(step);
        if i + 1 < shifts.len() {
            let kept = binary(cx, anchor, GenericOp::Xor, mask, step, ty)?;
            let moved = shifted_by(cx, anchor, GenericOp::Lshr, step, shift, ty)?;
            mask = binary(cx, anchor, GenericOp::Or, kept, moved, ty)?;
            let unprefixed = not_value(cx, anchor, prefix, ty)?;
            marks = binary(cx, anchor, GenericOp::And, marks, unprefixed, ty)?;
        }
    }
    Ok(moves)
}

fn extract_bits<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    source: ValueId,
    mask: ValueId,
    ty: &LlvmType,
    shifts: &[u32],
) -> R<ValueId> {
    let mut result = binary(cx, anchor, GenericOp::And, source, mask, ty)?;
    let moves = move_masks(cx, anchor, mask, ty, shifts)?;
    for (&shift, &step) in shifts.iter().zip(&moves) {
        let moving = binary(cx, anchor, GenericOp::And, result, step, ty)?;
        let kept = binary(cx, anchor, GenericOp::Xor, result, moving, ty)?;
        let moved = shifted_by(cx, anchor, GenericOp::Lshr, moving, shift, ty)?;
        result = binary(cx, anchor, GenericOp::Or, kept, moved, ty)?;
    }
    Ok(result)
}

fn deposit_bits<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    source: ValueId,
    mask: ValueId,
    ty: &LlvmType,
    shifts: &[u32],
) -> R<ValueId> {
    let moves = move_masks(cx, anchor, mask, ty, shifts)?;
    let mut result = source;
    for (&shift, &step) in shifts.iter().zip(&moves).rev() {
        let shifted = shifted_by(cx, anchor, GenericOp::Shl, result, shift, ty)?;
        let unmoved = not_value(cx, anchor, step, ty)?;
        let kept = binary(cx, anchor, GenericOp::And, result, unmoved, ty)?;
        let moved = binary(cx, anchor, GenericOp::And, shifted, step, ty)?;
        result = binary(cx, anchor, GenericOp::Or, kept, moved, ty)?;
    }
    binary(cx, anchor, GenericOp::And, result, mask, ty)
}

fn compare_bound<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    predicate: Predicate,
    lhs: ValueId,
    bound: u64,
) -> R<ValueId> {
    let ty = cx.value_type(lhs);
    let constant = int(cx, &ty, bound);
    compare(cx, anchor, predicate, lhs, constant)
}

/// `low <= value < high`, unsigned, as one comparison.
fn in_range<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    value: ValueId,
    low: u64,
    high: u64,
) -> R<ValueId> {
    let ty = cx.value_type(value);
    let constant = int(cx, &ty, low);
    let shifted = simple(cx, anchor, GenericOp::Sub, &ty, value, constant)?;
    compare_bound(cx, anchor, Predicate::Ult, shifted, high - low)
}

/// Expand scalar `llvm.is.fpclass` of a `float` or `double` into integer tests of its bits, as
/// LLVM's expandIS_FPCLASS() does: the magnitude compared with the bit patterns that bound zero,
/// the subnormals, the normals, infinity and the NaNs, quiet ones from the quiet bit on, and the
/// sign bit where a class is tested for one sign only.
pub fn expand_is_fpclass<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let (ty, bits, mantissa) = match info.name.as_str() {
        "llvm.is.fpclass.f32" => (LlvmType::Float, 32u32, 23u32),
        "llvm.is.fpclass.f64" => (LlvmType::Double, 64, 52),
        _ => return Ok(None),
    };
    let mask = if info.arguments.len() == 2 {
        matchers::int_constant(cx.context, info.arguments[1]).cloned()
    } else {
        None
    };
    let Some(mask) = mask.filter(|_| cx.value_type(info.arguments[0]) == ty) else {
        return Err(format!("Invalid {}", info.name));
    };
    let mask: u64 = u64::try_from(&mask).map_err(|_| format!("Invalid {}", info.name))?;
    let integer = LlvmType::Integer(bits);
    let boolean = i1();
    let infinity: u64 = ((1u64 << (bits - mantissa - 1)) - 1) << mantissa;
    let quiet: u64 = 1 << (mantissa - 1);
    let smallest_normal: u64 = 1 << mantissa;
    let pattern = eb(
        cx,
        value,
        GenericOp::Bitcast,
        &integer,
        vec![Arg::Value(info.arguments[0])],
        Fields::new(),
    )?;
    let constant = int(cx, &integer, (1u128 << (bits - 1)) - 1);
    let magnitude = simple(cx, value, GenericOp::And, &integer, pattern, constant)?;
    let (signaling_nan, quiet_nan) = (1u64, 2u64);
    let mut tests: Vec<ValueId> = Vec::new();
    let nans = mask & (signaling_nan | quiet_nan);
    if nans == signaling_nan | quiet_nan {
        tests.push(compare_bound(
            cx,
            value,
            Predicate::Ugt,
            magnitude,
            infinity,
        )?);
    } else if nans == quiet_nan {
        tests.push(compare_bound(
            cx,
            value,
            Predicate::Uge,
            magnitude,
            infinity | quiet,
        )?);
    } else if nans == signaling_nan {
        tests.push(in_range(
            cx,
            value,
            magnitude,
            infinity + 1,
            infinity | quiet,
        )?);
    }
    // inf, normal, subnormal, zero: each a pair of its negative and its positive test bit.
    let classes = [(2u32, 9u32), (3, 8), (4, 7), (5, 6)];
    let bounds = [
        (infinity, infinity + 1),
        (smallest_normal, infinity),
        (1, smallest_normal),
        (0, 1),
    ];
    for ((negative, positive), (low, high)) in classes.into_iter().zip(bounds) {
        let wanted = ((mask >> negative) & 1, (mask >> positive) & 1);
        if wanted == (0, 0) {
            continue;
        }
        let mut test = if high == low + 1 {
            compare_bound(cx, value, Predicate::Eq, magnitude, low)?
        } else {
            in_range(cx, value, magnitude, low, high)?
        };
        if wanted != (1, 1) {
            let predicate = if wanted.0 == 1 {
                Predicate::Slt
            } else {
                Predicate::Sge
            };
            let sign = compare_bound(cx, value, predicate, pattern, 0)?;
            test = simple(cx, value, GenericOp::And, &boolean, test, sign)?;
        }
        tests.push(test);
    }
    if tests.is_empty() {
        let constant = int(cx, &boolean, 0);
        return eb(
            cx,
            value,
            GenericOp::Freeze,
            &boolean,
            vec![constant],
            Fields::new(),
        )
        .map(Some);
    }
    let mut result = tests[0];
    for &test in &tests[1..] {
        result = simple(cx, value, GenericOp::Or, &boolean, result, test)?;
    }
    Ok(Some(result))
}
