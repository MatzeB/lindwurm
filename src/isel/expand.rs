//! Generic expression builders used by MIR rewrites before legalization (Python's
//! `isel/expand.py`).
//!
//! Each builder returns the replacement in the anchor's real block, or none when no rule applies.
//! The caller replaces data uses and erases the original operation. Intrinsic builders require a
//! builtin call; the registered call dispatcher enforces that. Callee/type checks still select
//! among the expansion families.
use super::rewrite::builder::Const;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::{ResultType, build_constant, build_iconst};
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
            .to_text(),
        arguments: cx.call_arguments(value),
    })
}

fn int_bits(ty: &LlvmType) -> Option<u32> {
    match ty {
        LlvmType::Integer(bits) => Some(*bits),
        _ => None,
    }
}

/// Promote ctlz/cttz to a supported width and preserve the zero case.
pub fn expand_odd_bit_count<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, operation) else {
        return Ok(None);
    };
    let widths = [8u32, 16, 32, 64, 128];
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    if widths.contains(&bits) || bits > 128 {
        return Ok(None);
    }
    let stem = info
        .name
        .rsplit_once('.')
        .map_or(info.name.as_str(), |(stem, _)| stem)
        .to_string();
    let boolean = LlvmType::Integer(1);
    let expected = LlvmType::Function {
        result: Box::new(info.result.clone()),
        parameters: vec![info.result.clone(), boolean.clone()],
        variadic: false,
    };
    let function_type =
        match matchers::call_view(cx.context, operation).map(|view| view.function_type) {
            Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
            _ => None,
        };
    if function_type != Some(expected) || info.arguments.len() != 2 {
        return Err(format!("Invalid signature for {}", info.name));
    }
    let (source, mut zero_poison) = (info.arguments[0], info.arguments[1]);
    let Some(poison) = matchers::int_constant(cx.context, zero_poison).map(|v| *v != 0.into())
    else {
        return Err(format!(
            "{} requires an immediate zero-poison flag",
            info.name
        ));
    };
    let width = widths.into_iter().find(|&w| w >= bits).unwrap();
    let wide = LlvmType::Integer(width);
    let mut operand = cx.build_value(
        cx.block_of(operation),
        GenericOp::Zext,
        &wide,
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let leading = stem == "llvm.ctlz";
    if !leading && !poison {
        // The first bit above the input makes cttz(0) equal the old width.
        let sentinel = build_iconst(cx.context, cx.function, &wide, BigInt::from(1) << bits);
        operand = binary(cx, operation, GenericOp::Or, operand, sentinel, &wide)?;
        zero_poison = build_iconst(cx.context, cx.function, &boolean, 1);
    }
    let signature = LlvmType::Function {
        result: Box::new(wide.clone()),
        parameters: vec![wide.clone(), boolean],
        variadic: false,
    };
    let callee_name = format!("{stem}.i{width}");
    cx.declare_function(&callee_name, &signature);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let constant = build_constant(
        cx.context,
        cx.function,
        &Const::Global(pointer, callee_name),
    );
    let properties = crate::isel::calls::build_call_properties(
        GenericOp::Call,
        Fields::new().function_type(&signature).num_arguments(2),
        None,
    )?;
    let block = cx.block_of(operation);
    let call = cx.build_call(block, &wide, &[constant, operand, zero_poison], properties)?;
    let mut counted = cx.result(call);
    if leading {
        let padding = build_iconst(cx.context, cx.function, &wide, width - bits);
        counted = binary(cx, operation, GenericOp::Sub, counted, padding, &wide)?;
    }
    Ok(Some(cx.build_value(
        cx.block_of(operation),
        GenericOp::Trunc,
        &info.result,
        &[counted],
        crate::mir::generic::Cast::new(),
    )))
}

/// Reverse bits or bytes through the next supported width up to i128. Zero-extension puts the
/// input in the low bits. Reversal moves it to the high bits, so shift right by the added width
/// before truncation. Keep the widened intrinsic intact for target-specific selection.
pub fn expand_odd_reversal<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    const WIDTHS: [u32; 5] = [8, 16, 32, 64, 128];
    if WIDTHS.contains(&bits) || bits > 128 {
        return Ok(None);
    }
    let Some((stem, _)) = info.name.rsplit_once('.') else {
        return Ok(None);
    };
    if !matches!(stem, "llvm.bitreverse" | "llvm.bswap") || info.name != format!("{stem}.i{bits}") {
        return Ok(None);
    }
    if info.arguments.len() != 1
        || cx.value_type(info.arguments[0]) != info.result
        || info.variadic
        || (stem == "llvm.bswap" && !bits.is_multiple_of(16))
    {
        return Err(format!("Unsupported integer intrinsic {}", info.name));
    }
    let width = WIDTHS.into_iter().find(|&w| w >= bits).unwrap();
    let wide = LlvmType::Integer(width);
    let operand = cx.build_value(
        cx.block_of(value),
        GenericOp::Zext,
        &wide,
        &[info.arguments[0]],
        crate::mir::generic::Cast::new(),
    );
    let signature = LlvmType::Function {
        result: Box::new(wide.clone()),
        parameters: vec![wide.clone()],
        variadic: false,
    };
    let callee_name = format!("{stem}.i{width}");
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
    let constant = build_iconst(cx.context, cx.function, &wide, width - bits);
    let shifted = cx.build_value(
        cx.block_of(value),
        GenericOp::Lshr,
        &wide,
        &[reversed, constant],
        crate::mir::generic::BinOp::new(),
    );
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Trunc,
        &info.result,
        &[shifted],
        crate::mir::generic::Cast::new(),
    )))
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
        let widened = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Zext,
            &wide,
            &[operand],
            crate::mir::generic::Cast::new(),
        );
        let counted = population_count(cx, anchor, widened, width)?;
        return Ok(cx.build_value(
            cx.block_of(anchor),
            GenericOp::Trunc,
            &ty,
            &[counted],
            crate::mir::generic::Cast::new(),
        ));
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
        let constant = build_iconst(cx.context, cx.function, &ty, shift);
        let upper = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Lshr,
            &ty,
            &[result, constant],
            crate::mir::generic::BinOp::new(),
        );
        let constant = build_iconst(cx.context, cx.function, &ty, mask.clone());
        let lower = cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &ty,
            &[result, constant],
            crate::mir::generic::BinOp::new(),
        );
        let constant = build_iconst(cx.context, cx.function, &ty, mask);
        let upper = cx.build_value(
            cx.block_of(anchor),
            GenericOp::And,
            &ty,
            &[upper, constant],
            crate::mir::generic::BinOp::new(),
        );
        result = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Add,
            &ty,
            &[lower, upper],
            crate::mir::generic::BinOp::new(),
        );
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
    lhs: ValueId,
    rhs: ValueId,
    chosen: ValueId,
    other: ValueId,
    ty: &LlvmType,
) -> R<ValueId> {
    let condition = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        i1(),
        &[lhs, rhs],
        crate::mir::generic::Compare::new(predicate),
    );
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::Select,
        ty,
        &[condition, chosen, other],
        crate::mir::generic::Select::new(),
    ))
}

/// `sadd.sat`/`ssub.sat` as the overflowing arithmetic and a select on its overflow flag: where it
/// overflowed, the wrapped result's sign is the opposite of the true one, so its sign smeared and
/// flipped by the minimum is the bound, `(s >> (n - 1)) ^ MIN`. x86 makes the arithmetic one
/// instruction whose overflow flag a CMOVO reads, as LLVM's expandAddSubSat() does where
/// SADDO/SSUBO are legal (Python `_signed_saturating_by_overflow`).
fn signed_saturating_by_overflow<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    adding: bool,
    lhs: ValueId,
    rhs: ValueId,
    ty: &LlvmType,
    bits: u32,
) -> R<ValueId> {
    let kind = if adding { "sadd" } else { "ssub" };
    let pair = LlvmType::Struct {
        fields: vec![ty.clone(), i1()],
        packed: false,
    };
    let signature = LlvmType::Function {
        result: Box::new(pair.clone()),
        parameters: vec![ty.clone(), ty.clone()],
        variadic: false,
    };
    let callee_name = format!("llvm.{kind}.with.overflow.i{bits}");
    cx.declare_function(&callee_name, &signature);
    let pointer = LlvmType::Pointer { address_space: 0 };
    let callee = build_constant(
        cx.context,
        cx.function,
        &Const::Global(pointer, callee_name),
    );
    let properties = crate::isel::calls::build_call_properties(
        GenericOp::Call,
        Fields::new()
            .function_type(&signature)
            .num_arguments(2)
            .argument_attributes(vec![vec![], vec![]]),
        None,
    )?;
    let block = cx.block_of(anchor);
    let call = cx.build_call(block, &pair, &[callee, lhs, rhs], properties)?;
    let aggregate = cx.result(call);
    let result = cx.build_value(
        cx.block_of(anchor),
        GenericOp::ExtractValue,
        ty,
        &[aggregate],
        crate::mir::generic::Indices::new(vec![0]),
    );
    let overflow = cx.build_value(
        cx.block_of(anchor),
        GenericOp::ExtractValue,
        i1(),
        &[aggregate],
        crate::mir::generic::Indices::new(vec![1]),
    );
    let constant = build_iconst(cx.context, cx.function, ty, bits - 1);
    let sign = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Ashr,
        ty,
        &[result, constant],
        crate::mir::generic::BinOp::new(),
    );
    let constant = build_iconst(
        cx.context,
        cx.function,
        ty,
        -(BigInt::from(1) << (bits - 1)),
    );
    let bound = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        ty,
        &[sign, constant],
        crate::mir::generic::BinOp::new(),
    );
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::Select,
        ty,
        &[overflow, bound, result],
        crate::mir::generic::Select::new(),
    ))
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
    if signed && matches!(bits, 8 | 16 | 32 | 64) {
        return signed_saturating_by_overflow(cx, anchor, adding, lhs, rhs, ty, bits);
    }
    let result = cx.build_value(
        cx.block_of(anchor),
        arithmetic,
        ty,
        &[lhs, rhs],
        crate::mir::generic::generic_properties(arithmetic, Fields::new())
            .expect("a well-formed record"),
    );
    if !signed {
        // The sum wrapped if it is below an operand, the difference if the subtrahend exceeds
        // the minuend.
        return if adding {
            let constant = build_iconst(cx.context, cx.function, ty, -1);
            select_of(
                cx,
                anchor,
                Predicate::Ult,
                result,
                lhs,
                constant,
                result,
                ty,
            )
        } else {
            let constant = build_iconst(cx.context, cx.function, ty, 0);
            select_of(cx, anchor, Predicate::Ult, lhs, rhs, constant, result, ty)
        };
    }
    // Overflow if the operands' signs agree (for a sum) or differ (for a difference) and the
    // result's sign differs from the first operand's.
    let flipped = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        ty,
        &[lhs, result],
        crate::mir::generic::BinOp::new(),
    );
    let other = if adding {
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::Xor,
            ty,
            &[rhs, result],
            crate::mir::generic::BinOp::new(),
        )
    } else {
        cx.build_value(
            cx.block_of(anchor),
            GenericOp::Xor,
            ty,
            &[lhs, rhs],
            crate::mir::generic::BinOp::new(),
        )
    };
    let overflow = cx.build_value(
        cx.block_of(anchor),
        GenericOp::And,
        ty,
        &[flipped, other],
        crate::mir::generic::BinOp::new(),
    );
    let constant = build_iconst(cx.context, cx.function, ty, bits - 1);
    // The bound on the first operand's side: its sign smeared, the largest value flipped by it.
    let sign = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Ashr,
        ty,
        &[lhs, constant],
        crate::mir::generic::BinOp::new(),
    );
    let constant = build_iconst(
        cx.context,
        cx.function,
        ty,
        (BigInt::from(1) << (bits - 1)) - 1,
    );
    let bound = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        ty,
        &[sign, constant],
        crate::mir::generic::BinOp::new(),
    );
    let constant = build_iconst(cx.context, cx.function, ty, 0);
    select_of(
        cx,
        anchor,
        Predicate::Slt,
        overflow,
        constant,
        bound,
        result,
        ty,
    )
}

/// Baseline expansions for saturating addition and subtraction and for population count, of
/// integers up to 64 bits. A population count of an odd width counts the zero-extended value at
/// the next byte width. Saturating arithmetic wraps and then selects the bound where it
/// overflowed: the unsigned forms compare the result with an operand; the signed ones of 8 to 64
/// bits take the overflow bit of `{s}{add,sub}.with.overflow` and the bound from the wrapped
/// result's sign, as LLVM's expandAddSubSat() does where SADDO/SSUBO are legal, and those of
/// other widths derive overflow from the signs. Operands read twice are frozen.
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
        operands.push(cx.build_value(
            cx.block_of(value),
            GenericOp::Freeze,
            &info.result,
            &[argument],
            crate::mir::generic::Plain,
        ));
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
            cx.build_value(
                cx.block_of(value),
                GenericOp::Freeze,
                &info.result,
                &[argument],
                crate::mir::generic::Plain,
            )
        } else {
            argument
        });
    }
    let condition = cx.build_value(
        cx.block_of(value),
        GenericOp::Icmp,
        i1(),
        &[operands[0], operands[1]],
        crate::mir::generic::Compare::new(predicate),
    );
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Select,
        &info.result,
        &[condition, operands[0], operands[1]],
        crate::mir::generic::Select::new(),
    )))
}

/// Shift back to test for lost bits. A count outside the width stays
/// poison. Freeze both repeated inputs so the two shifts agree on undef.
pub fn expand_shift_saturating<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    use crate::mir::generic::{BinOp, Compare, Plain, Select};
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let Some(bits) = int_bits(&info.result) else {
        return Ok(None);
    };
    let signed = info.name.starts_with("llvm.sshl.sat.");
    let stem = if signed { "sshl" } else { "ushl" };
    if info.name != format!("llvm.{stem}.sat.i{bits}") || info.arguments.len() != 2 {
        return Ok(None);
    }
    let block = cx.block_of(value);
    let ty = &info.result;
    let [first, count] = [info.arguments[0], info.arguments[1]].map(|arg| {
        if matchers::int_constant(cx.context, arg).is_some() {
            arg
        } else {
            cx.build_value(block, GenericOp::Freeze, ty, &[arg], Plain)
        }
    });
    let shifted = cx.build_value(block, GenericOp::Shl, ty, &[first, count], BinOp::new());
    let back = cx.build_value(
        block,
        if signed {
            GenericOp::Ashr
        } else {
            GenericOp::Lshr
        },
        ty,
        &[shifted, count],
        BinOp::new(),
    );
    let kept = cx.build_value(
        block,
        GenericOp::Icmp,
        i1(),
        &[back, first],
        Compare::new(Predicate::Eq),
    );
    let bound = if signed {
        let zero = build_iconst(cx.context, cx.function, ty, 0);
        let negative = cx.build_value(
            block,
            GenericOp::Icmp,
            i1(),
            &[first, zero],
            Compare::new(Predicate::Slt),
        );
        let sign = BigInt::from(1) << (bits - 1);
        let min = build_iconst(cx.context, cx.function, ty, -&sign);
        let max = build_iconst(cx.context, cx.function, ty, sign - 1);
        cx.build_value(
            block,
            GenericOp::Select,
            ty,
            &[negative, min, max],
            Select::new(),
        )
    } else {
        build_iconst(cx.context, cx.function, ty, -1)
    };
    Ok(Some(cx.build_value(
        block,
        GenericOp::Select,
        ty,
        &[kept, shifted, bound],
        Select::new(),
    )))
}

/// Expand scalar `llvm.scmp`/`llvm.ucmp` to `zext(a > b) - zext(a < b)`: 1, 0 or -1 in the result
/// type, as LLVM's expandCMP() does. Both comparisons must see the same choice for undef, so
/// non-constant operands are frozen. Width legalization follows this expansion. Vector forms are not
/// its (None).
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
    if matches!(info.result, LlvmType::Vector { .. }) {
        // A rule of vectors takes it, or the target refuses the call.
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
            cx.build_value(
                cx.block_of(value),
                GenericOp::Freeze,
                &operand_type,
                &[argument],
                crate::mir::generic::Plain,
            )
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
        let condition = cx.build_value(
            cx.block_of(value),
            GenericOp::Icmp,
            i1(),
            &[operands[0], operands[1]],
            crate::mir::generic::Compare::new(predicate),
        );
        flags.push(cx.build_value(
            cx.block_of(value),
            GenericOp::Zext,
            &info.result,
            &[condition],
            crate::mir::generic::Cast::new(),
        ));
    }
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Sub,
        &info.result,
        &[flags[0], flags[1]],
        crate::mir::generic::BinOp::new(),
    )))
}

/// Put a product and its overflow bit into the intrinsic's struct result.
pub fn build_overflow_result<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
    product: ValueId,
    overflow: ValueId,
) -> R<ValueId> {
    let info = call_info(cx, value).ok_or("an overflow intrinsic without its record")?;
    let ty = info.result;
    let empty = crate::isel::generic_build::build_poison(cx.context, cx.function, &ty);
    let low = cx.build_value(
        cx.block_of(value),
        GenericOp::InsertValue,
        &ty,
        &[empty, product],
        crate::mir::generic::Indices::new(vec![0]),
    );
    Ok(cx.build_value(
        cx.block_of(value),
        GenericOp::InsertValue,
        &ty,
        &[low, overflow],
        crate::mir::generic::Indices::new(vec![1]),
    ))
}

/// Compute the full unsigned product in a register wider than the operands.
pub fn expand_narrow_umul_overflow<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let arguments = cx.call_arguments(value);
    let [first, second] = arguments[..] else {
        return Err("Invalid multiply-with-overflow intrinsic".into());
    };
    let ty = cx.value_type(first);
    let Some(bits) = int_bits(&ty).filter(|&bits| bits < 32) else {
        return Ok(None);
    };
    let wide = LlvmType::Integer(if bits <= 16 { 32 } else { 64 });
    let mut inputs = Vec::new();
    for argument in [first, second] {
        inputs.push(cx.build_value(
            cx.block_of(value),
            GenericOp::Zext,
            &wide,
            &[argument],
            crate::mir::generic::Cast::new(),
        ));
    }
    let product = cx.build_value(
        cx.block_of(value),
        GenericOp::Mul,
        &wide,
        &inputs,
        crate::mir::generic::BinOp::new(),
    );
    let low = cx.build_value(
        cx.block_of(value),
        GenericOp::Trunc,
        &ty,
        &[product],
        crate::mir::generic::Cast::new(),
    );
    let max_value = build_iconst(
        cx.context,
        cx.function,
        &wide,
        (BigInt::from(1) << bits) - 1,
    );
    let overflow = cx.build_value(
        cx.block_of(value),
        GenericOp::Icmp,
        i1(),
        &[product, max_value],
        crate::mir::generic::Compare::new(Predicate::Ugt),
    );
    build_overflow_result(cx, value, low, overflow).map(Some)
}

/// `value` modulo a constant, which cannot trap (Python's `_unsigned_remainder`).
fn unsigned_remainder<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    value: ValueId,
    divisor: u32,
) -> ValueId {
    let ty = cx.value_type(value);
    let divisor = build_iconst(cx.context, cx.function, &ty, divisor);
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = crate::mir::state::arbitrary_state(cx.context, entry);
    let block = cx.block_of(anchor);
    crate::isel::generic_build::build_values(
        cx.context,
        block,
        GenericOp::Urem,
        [(&ty).result_type(), Type::State],
        &[value, divisor, state],
        crate::mir::generic::BinOp::new(),
    )[0]
}

/// `count`, an integer of `bits`, modulo `bits`: of the same width, or an i64 where that is wide.
/// A wide count is the sum of its 64-bit words, each times a power of 2**64, and so is its
/// remainder with the remainders of both, which stay far below 2**64. LLVM calls `__umodti3` up
/// to i128.
pub fn count_in_width<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    count: ValueId,
    bits: u32,
) -> ValueId {
    let binary = |cx: &mut RewriteContext<'_, X>,
                  name: GenericOp,
                  value: ValueId,
                  number: BigInt,
                  ty: &LlvmType| {
        let number = build_iconst(cx.context, cx.function, ty, number);
        cx.build_value(
            cx.block_of(anchor),
            name,
            ty,
            &[value, number],
            crate::mir::generic::BinOp::new(),
        )
    };
    let power_of_two = bits.is_power_of_two();
    let wide = LlvmType::Integer(bits);
    if bits <= 64 {
        if power_of_two {
            return binary(cx, GenericOp::And, count, BigInt::from(bits - 1), &wide);
        }
        return unsigned_remainder(cx, anchor, count, bits);
    }
    let word = LlvmType::Integer(64);
    let mut total: Option<ValueId> = None;
    for low in (0..bits).step_by(64) {
        let mut part = count;
        if low > 0 {
            part = binary(cx, GenericOp::Lshr, part, BigInt::from(low), &wide);
        }
        part = cx.build_value(
            cx.block_of(anchor),
            GenericOp::Trunc,
            &word,
            &[part],
            crate::mir::generic::Cast::new(),
        );
        if power_of_two {
            return binary(cx, GenericOp::And, part, BigInt::from(bits - 1), &word);
        }
        part = unsigned_remainder(cx, anchor, part, bits);
        let scale = (BigInt::from(1) << low) % BigInt::from(bits);
        part = binary(cx, GenericOp::Mul, part, scale, &word);
        total = Some(match total {
            None => part,
            Some(total) => cx.build_value(
                cx.block_of(anchor),
                GenericOp::Add,
                &word,
                &[total, part],
                crate::mir::generic::BinOp::new(),
            ),
        });
    }
    unsigned_remainder(cx, anchor, total.expect("a word"), bits)
}

/// Use two ordinary shifts to funnel an integer without an x86 form: of up to 64 bits, or wider
/// by a constant. Others shift limbs (`expand_wide_funnel_shift()` in isel/wide_integers.rs). The
/// count is taken modulo the width; a count of zero selects one input, as the other's shift by the
/// whole width is poison.
pub fn expand_non_native_funnel_shift<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    let ty = info.result.clone();
    let Some(bits) = int_bits(&ty).filter(|bits| ![8, 16, 32, 64].contains(bits)) else {
        return Ok(None);
    };
    let [first, second, count] = info.arguments[..] else {
        return Err(format!("Invalid funnel shift intrinsic {}", info.name));
    };
    let left = info.name.starts_with("llvm.fshl.");
    let constant = matchers::int_constant(cx.context, count).cloned();
    let (amount, opposite) = if let Some(constant) = &constant {
        let width = BigInt::from(bits);
        let steps: BigInt = (constant & ((BigInt::from(1) << bits) - 1)) % &width;
        if steps == BigInt::from(0) {
            return Ok(Some(if left { first } else { second }));
        }
        let amount = build_iconst(cx.context, cx.function, &ty, steps.clone());
        let opposite = build_iconst(cx.context, cx.function, &ty, width - steps);
        (amount, opposite)
    } else if bits > 64 {
        return Ok(None);
    } else {
        // Read by both shifts and the test for zero.
        let count = cx.build_value(
            cx.block_of(value),
            GenericOp::Freeze,
            &ty,
            &[count],
            crate::mir::generic::Plain,
        );
        let amount = count_in_width(cx, value, count, bits);
        let width = build_iconst(cx.context, cx.function, &ty, bits);
        let opposite = cx.build_value(
            cx.block_of(value),
            GenericOp::Sub,
            &ty,
            &[width, amount],
            crate::mir::generic::BinOp::new(),
        );
        (amount, opposite)
    };
    let shifted_left = cx.build_value(
        cx.block_of(value),
        GenericOp::Shl,
        &ty,
        &[first, if left { amount } else { opposite }],
        crate::mir::generic::BinOp::new(),
    );
    let shifted_right = cx.build_value(
        cx.block_of(value),
        GenericOp::Lshr,
        &ty,
        &[second, if left { opposite } else { amount }],
        crate::mir::generic::BinOp::new(),
    );
    let joined = cx.build_value(
        cx.block_of(value),
        GenericOp::Or,
        &ty,
        &[shifted_left, shifted_right],
        crate::mir::generic::BinOp::new(),
    );
    if constant.is_some() {
        return Ok(Some(joined));
    }
    let zero = build_iconst(cx.context, cx.function, &ty, 0);
    let nonzero = cx.build_value(
        cx.block_of(value),
        GenericOp::Icmp,
        i1(),
        &[amount, zero],
        crate::mir::generic::Compare::new(Predicate::Ne),
    );
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Select,
        &ty,
        &[nonzero, joined, if left { first } else { second }],
        crate::mir::generic::Select::new(),
    )))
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
    let high = cx.build_value(
        cx.block_of(value),
        GenericOp::Zext,
        &wide,
        &[first],
        crate::mir::generic::Cast::new(),
    );
    let constant = build_iconst(cx.context, cx.function, &wide, 8);
    let high = cx.build_value(
        cx.block_of(value),
        GenericOp::Shl,
        &wide,
        &[high, constant],
        crate::mir::generic::BinOp::new(),
    );
    let low = cx.build_value(
        cx.block_of(value),
        GenericOp::Zext,
        &wide,
        &[second],
        crate::mir::generic::Cast::new(),
    );
    let both = cx.build_value(
        cx.block_of(value),
        GenericOp::Or,
        &wide,
        &[high, low],
        crate::mir::generic::BinOp::new(),
    );
    let amount: ValueId = match matchers::int_constant(cx.context, count).cloned() {
        Some(constant) => build_iconst(cx.context, cx.function, &wide, constant & BigInt::from(7)),
        None => {
            let widened = cx.build_value(
                cx.block_of(value),
                GenericOp::Zext,
                &wide,
                &[count],
                crate::mir::generic::Cast::new(),
            );
            let constant = build_iconst(cx.context, cx.function, &wide, 7);
            cx.build_value(
                cx.block_of(value),
                GenericOp::And,
                &wide,
                &[widened, constant],
                crate::mir::generic::BinOp::new(),
            )
        }
    };
    let shifted = if info.name == "llvm.fshl.i8" {
        let shifted = cx.build_value(
            cx.block_of(value),
            GenericOp::Shl,
            &wide,
            &[both, amount],
            crate::mir::generic::BinOp::new(),
        );
        let constant = build_iconst(cx.context, cx.function, &wide, 8);
        cx.build_value(
            cx.block_of(value),
            GenericOp::Lshr,
            &wide,
            &[shifted, constant],
            crate::mir::generic::BinOp::new(),
        )
    } else {
        cx.build_value(
            cx.block_of(value),
            GenericOp::Lshr,
            &wide,
            &[both, amount],
            crate::mir::generic::BinOp::new(),
        )
    };
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Trunc,
        &i8,
        &[shifted],
        crate::mir::generic::Cast::new(),
    )))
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
    let lhs = cx.build_value(
        cx.block_of(value),
        GenericOp::Freeze,
        &ty,
        &[parts[0]],
        crate::mir::generic::Plain,
    );
    let rhs = cx.build_value(
        cx.block_of(value),
        GenericOp::Freeze,
        &ty,
        &[parts[1]],
        crate::mir::generic::Plain,
    );
    let forward = cx.build_value(
        cx.block_of(value),
        GenericOp::Sub,
        &ty,
        &[lhs, rhs],
        crate::mir::generic::BinOp::new(),
    );
    // The reverse subtraction must wrap: even a non-overflowing a-b may be INT_MIN, whose negation
    // is INT_MIN when abs's poison flag is false.
    let reverse = cx.build_value(
        cx.block_of(value),
        GenericOp::Sub,
        &ty,
        &[rhs, lhs],
        crate::mir::generic::BinOp::new(),
    );
    let constant = build_iconst(cx.context, cx.function, &ty, 0);
    // Test the result's sign so selection can reuse the subtraction's flags. For INT_MIN both
    // differences are equal, so either arm is correct.
    let condition = cx.build_value(
        cx.block_of(value),
        GenericOp::Icmp,
        i1(),
        &[reverse, constant],
        crate::mir::generic::Compare::new(Predicate::Slt),
    );
    Ok(Some(cx.build_value(
        cx.block_of(value),
        GenericOp::Select,
        &ty,
        &[condition, forward, reverse],
        crate::mir::generic::Select::new(),
    )))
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
    let product = cx.build_value(
        cx.block_of(value),
        GenericOp::Fmul,
        &ty,
        &[a, b],
        crate::mir::generic::generic_properties(GenericOp::Fmul, fields())
            .expect("a well-formed record"),
    );
    Ok(cx.build_value(
        cx.block_of(value),
        GenericOp::Fadd,
        &ty,
        &[product, c],
        crate::mir::generic::generic_properties(GenericOp::Fadd, fields())
            .expect("a well-formed record"),
    ))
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
        frozen.push(cx.build_value(
            cx.block_of(value),
            GenericOp::Freeze,
            &ty,
            &[argument],
            crate::mir::generic::Plain,
        ));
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
    let constant = build_iconst(cx.context, cx.function, ty, -1);
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::Xor,
        ty,
        &[operand, constant],
        crate::mir::generic::BinOp::new(),
    ))
}

fn binary<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    lhs: ValueId,
    rhs: ValueId,
    ty: &LlvmType,
) -> R<ValueId> {
    Ok(cx.build_value(
        cx.block_of(anchor),
        op,
        ty,
        &[lhs, rhs],
        crate::mir::generic::generic_properties(op, Fields::new()).expect("a well-formed record"),
    ))
}

fn shifted_by<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    op: GenericOp,
    lhs: ValueId,
    amount: u32,
    ty: &LlvmType,
) -> R<ValueId> {
    let constant = build_iconst(cx.context, cx.function, ty, amount);
    Ok(cx.build_value(
        cx.block_of(anchor),
        op,
        ty,
        &[lhs, constant],
        crate::mir::generic::generic_properties(op, Fields::new()).expect("a well-formed record"),
    ))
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
    bound: impl Into<BigInt>,
) -> R<ValueId> {
    let ty = cx.value_type(lhs);
    let constant = build_iconst(cx.context, cx.function, &ty, bound);
    Ok(cx.build_value(
        cx.block_of(anchor),
        GenericOp::Icmp,
        i1(),
        &[lhs, constant],
        crate::mir::generic::Compare::new(predicate),
    ))
}

/// What a comparison of a magnitude with +infinity becomes on its bits.
fn infinity_test(predicate: Predicate) -> Option<Predicate> {
    match predicate {
        Predicate::Oeq => Some(Predicate::Eq),
        Predicate::Une => Some(Predicate::Ne),
        Predicate::Ueq => Some(Predicate::Uge),
        Predicate::One => Some(Predicate::Ult),
        _ => None,
    }
}

/// x where `value` is `llvm.fabs(x)` of a `float` or `double`.
pub fn fabs_source<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> Option<ValueId> {
    if !matchers::matches(cx.context, value, &[GenericOp::BuiltinCall]) {
        return None;
    }
    let call = matchers::defining_op(cx.context, value)?;
    let name = cx.callee_name(call)?;
    if !matches!(name.as_str(), "llvm.fabs.f32" | "llvm.fabs.f64") {
        return None;
    }
    Some(matchers::call_arguments(cx.context, call)[0])
}

/// `fcmp oeq/une/ueq/one (fabs x), +inf` of a `float` or `double` as an integer comparison of
/// x's bits without the sign with those of infinity, as LLVM's SimplifySetCC() makes it an
/// IS_FPCLASS test: `isinf(x)` is `(bits & 0x7fff...) == 0x7ff0...`, a NaN magnitude lies above
/// infinity's. That spares the floating-point comparison its parity test and the `fabs` its
/// constant. `absolute_source` gives the x of a magnitude, a target's form of `fabs` too.
pub fn expand_infinity_compare<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
    absolute_source: impl Fn(&RewriteContext<'_, X>, ValueId) -> Option<ValueId>,
) -> R<Option<ValueId>> {
    let predicate = match matchers::generic(cx.context, value) {
        GenericProps::Compare(record) => infinity_test(record.pred),
        _ => None,
    };
    let inputs = matchers::data_inputs(cx.context, value);
    let (magnitude, bound) = (inputs[0], inputs[1]);
    let ty = cx.value_type(magnitude);
    let Some(predicate) = predicate else {
        return Ok(None);
    };
    let (bits, mantissa) = match ty {
        LlvmType::Float => (32u32, 23u32),
        LlvmType::Double => (64, 52),
        _ => return Ok(None),
    };
    let infinity: i64 = ((1i64 << (bits - mantissa - 1)) - 1) << mantissa;
    if crate::isel::float_bits::float_constant_bits(cx, bound) != Some(infinity as u128) {
        return Ok(None);
    }
    let Some(source) = absolute_source(cx, magnitude) else {
        return Ok(None);
    };
    let integer = LlvmType::Integer(bits);
    let pattern = cx.build_value(
        cx.block_of(value),
        GenericOp::Bitcast,
        &integer,
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let constant = build_iconst(cx.context, cx.function, &integer, (1u128 << (bits - 1)) - 1);
    let masked = cx.build_value(
        cx.block_of(value),
        GenericOp::And,
        &integer,
        &[pattern, constant],
        crate::mir::generic::BinOp::new(),
    );
    compare_bound(cx, value, predicate, masked, infinity).map(Some)
}

/// `low <= value < high`, unsigned, as one comparison.
fn in_range<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    value: ValueId,
    low: i128,
    high: i128,
) -> R<ValueId> {
    let ty = cx.value_type(value);
    let constant = build_iconst(cx.context, cx.function, &ty, low);
    let shifted = cx.build_value(
        cx.block_of(anchor),
        GenericOp::Sub,
        &ty,
        &[value, constant],
        crate::mir::generic::BinOp::new(),
    );
    compare_bound(cx, anchor, Predicate::Ult, shifted, high - low)
}

/// Expand scalar `llvm.is.fpclass` for IEEE formats into integer tests of its bits, as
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
    let ty = match info.name.as_str() {
        "llvm.is.fpclass.f16" => LlvmType::Half,
        "llvm.is.fpclass.bf16" => LlvmType::BFloat,
        "llvm.is.fpclass.f32" => LlvmType::Float,
        "llvm.is.fpclass.f64" => LlvmType::Double,
        "llvm.is.fpclass.f128" => LlvmType::Fp128,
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
    float_class_test(cx, value, &ty, info.arguments[0], mask).map(Some)
}

/// Test an IEEE value by magnitude, quiet bit and sign.
pub fn float_class_test<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
    ty: &LlvmType,
    source: ValueId,
    mask: u64,
) -> R<ValueId> {
    let (bits, mantissa) = match ty {
        LlvmType::Half => (16, 10),
        LlvmType::BFloat => (16, 7),
        LlvmType::Float => (32, 23),
        LlvmType::Double => (64, 52),
        LlvmType::Fp128 => (128, 112),
        _ => unreachable!("an IEEE format"),
    };
    let integer = LlvmType::Integer(bits);
    let boolean = i1();
    let infinity: i128 = ((1i128 << (bits - mantissa - 1)) - 1) << mantissa;
    let quiet: i128 = 1 << (mantissa - 1);
    let smallest_normal: i128 = 1 << mantissa;
    let pattern = cx.build_value(
        cx.block_of(value),
        GenericOp::Bitcast,
        &integer,
        &[source],
        crate::mir::generic::Cast::new(),
    );
    let constant = build_iconst(cx.context, cx.function, &integer, (1u128 << (bits - 1)) - 1);
    let magnitude = cx.build_value(
        cx.block_of(value),
        GenericOp::And,
        &integer,
        &[pattern, constant],
        crate::mir::generic::BinOp::new(),
    );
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
            test = cx.build_value(
                cx.block_of(value),
                GenericOp::And,
                &boolean,
                &[test, sign],
                crate::mir::generic::BinOp::new(),
            );
        }
        tests.push(test);
    }
    if tests.is_empty() {
        let constant = build_iconst(cx.context, cx.function, &boolean, 0);
        return Ok(cx.build_value(
            cx.block_of(value),
            GenericOp::Freeze,
            &boolean,
            &[constant],
            crate::mir::generic::Plain,
        ));
    }
    let mut result = tests[0];
    for &test in &tests[1..] {
        result = cx.build_value(
            cx.block_of(value),
            GenericOp::Or,
            &boolean,
            &[result, test],
            crate::mir::generic::BinOp::new(),
        );
    }
    Ok(result)
}

/// The tests of `first` and `second` in `anchor`'s block, both of which hold.
fn both<X>(
    cx: &mut RewriteContext<'_, X>,
    anchor: OperationId,
    first: ValueId,
    second: ValueId,
) -> ValueId {
    cx.build_value(
        cx.block_of(anchor),
        GenericOp::And,
        i1(),
        &[first, second],
        crate::mir::generic::BinOp::new(),
    )
}

/// Expand `llvm.is.fpclass.f80` into integer tests of the value's sign and exponent, the upper 16
/// of its 80 bits, and its significand, the lower 64, whose highest bit is the integer part: set for
/// normal values, infinities and NaNs, clear for zeros and subnormals. It may disagree with the
/// exponent in encodings the x87 reads but does not make. Set under an exponent of zero, the value is
/// a subnormal, as the x87's FXAM has it (LLVM's answer depends on the classes asked for together).
/// Clear under another exponent, the x87 refuses the operand: such a value is a NaN if both kinds are
/// asked for, as for LLVM and glibc, and else in no class.
pub fn expand_is_fpclass_f80<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    if info.name != "llvm.is.fpclass.f80" {
        return Ok(None);
    }
    let mask = if info.arguments.len() == 2 {
        matchers::int_constant(cx.context, info.arguments[1]).cloned()
    } else {
        None
    };
    let mask = mask
        .filter(|_| cx.value_type(info.arguments[0]) == LlvmType::X86Fp80)
        .and_then(|mask| u64::try_from(&mask).ok())
        .ok_or_else(|| format!("Invalid {}", info.name))?;
    let block = cx.block_of(value);
    let (i32, i64, i80) = (
        LlvmType::Integer(32),
        LlvmType::Integer(64),
        LlvmType::Integer(80),
    );
    let cast = crate::mir::generic::Cast::new;
    let binary = crate::mir::generic::BinOp::new;
    let pattern = cx.build_value(
        block,
        GenericOp::Bitcast,
        &i80,
        &[info.arguments[0]],
        cast(),
    );
    let significand = cx.build_value(block, GenericOp::Trunc, &i64, &[pattern], cast());
    let count = build_iconst(cx.context, cx.function, &i80, 64);
    let shifted = cx.build_value(block, GenericOp::Lshr, &i80, &[pattern, count], binary());
    let upper = cx.build_value(block, GenericOp::Trunc, &i32, &[shifted], cast());
    let largest = 0x7fff;
    let constant = build_iconst(cx.context, cx.function, &i32, largest);
    let exponent = cx.build_value(block, GenericOp::And, &i32, &[upper, constant], binary());
    let (integer_bit, quiet) = (-1i64 << 63, -1i64 << 62);

    let (signaling_nan, quiet_nan) = (1u64, 2u64);
    let mut tests: Vec<ValueId> = Vec::new();
    let nans = mask & (signaling_nan | quiet_nan);
    if nans == signaling_nan | quiet_nan {
        let special = compare_bound(cx, value, Predicate::Eq, exponent, largest)?;
        let other = compare_bound(cx, value, Predicate::Ne, significand, integer_bit)?;
        tests.push(both(cx, value, special, other));
        let nonzero = compare_bound(cx, value, Predicate::Ne, exponent, 0)?;
        let clear = compare_bound(cx, value, Predicate::Sge, significand, 0)?;
        tests.push(both(cx, value, nonzero, clear));
    } else if nans != 0 {
        let test = if nans == quiet_nan {
            compare_bound(cx, value, Predicate::Uge, significand, quiet)?
        } else {
            in_range(
                cx,
                value,
                significand,
                (integer_bit + 1).into(),
                quiet.into(),
            )?
        };
        let special = compare_bound(cx, value, Predicate::Eq, exponent, largest)?;
        tests.push(both(cx, value, special, test));
    }
    // inf, normal, subnormal, zero: each a pair of its negative and its positive test bit.
    for (kind, (negative, positive)) in [(2, 9), (3, 8), (4, 7), (5, 6)].into_iter().enumerate() {
        let wanted = (mask >> negative & 1, mask >> positive & 1);
        if wanted == (0, 0) {
            continue;
        }
        let (first, second) = match kind {
            0 => (
                compare_bound(cx, value, Predicate::Eq, exponent, largest)?,
                compare_bound(cx, value, Predicate::Eq, significand, integer_bit)?,
            ),
            1 => (
                in_range(cx, value, exponent, 1, largest)?,
                compare_bound(cx, value, Predicate::Slt, significand, 0)?,
            ),
            2 => (
                compare_bound(cx, value, Predicate::Eq, exponent, 0)?,
                compare_bound(cx, value, Predicate::Ne, significand, 0)?,
            ),
            _ => (
                compare_bound(cx, value, Predicate::Eq, exponent, 0)?,
                compare_bound(cx, value, Predicate::Eq, significand, 0)?,
            ),
        };
        let mut test = both(cx, value, first, second);
        if wanted != (1, 1) {
            let predicate = if wanted.0 == 1 {
                Predicate::Ugt
            } else {
                Predicate::Ule
            };
            let sign = compare_bound(cx, value, predicate, upper, largest)?;
            test = both(cx, value, test, sign);
        }
        tests.push(test);
    }
    if tests.is_empty() {
        let constant = build_iconst(cx.context, cx.function, i1(), 0);
        return Ok(Some(cx.build_value(
            block,
            GenericOp::Freeze,
            i1(),
            &[constant],
            crate::mir::generic::Plain,
        )));
    }
    let mut result = tests[0];
    for &test in &tests[1..] {
        result = cx.build_value(block, GenericOp::Or, i1(), &[result, test], binary());
    }
    Ok(Some(result))
}

/// The floating-point minimum and maximum of each `atomicrmw` operation, by the stem of its
/// intrinsic.
pub const FLOAT_MINMAX_OPERATIONS: [(&str, &str); 6] = [
    ("fmax", "maxnum"),
    ("fmin", "minnum"),
    ("fmaximum", "maximum"),
    ("fminimum", "minimum"),
    ("fmaximumnum", "maximumnum"),
    ("fminimumnum", "minimumnum"),
];
/// Scalar intrinsics expanded by [`expand_float_minmax`].
pub const FLOAT_MINMAX_INTRINSICS: [&str; 16] = [
    "llvm.maxnum.f32",
    "llvm.maxnum.f64",
    "llvm.minnum.f32",
    "llvm.minnum.f64",
    "llvm.maximum.f32",
    "llvm.maximum.f64",
    "llvm.minimum.f32",
    "llvm.minimum.f64",
    "llvm.maximumnum.f32",
    "llvm.maximumnum.f64",
    "llvm.minimumnum.f32",
    "llvm.minimumnum.f64",
    // Vector legalization creates these lanes after math_intrinsics expands
    // scalar x86_fp80 calls. The maxnum and minnum lanes call the C library.
    "llvm.maximum.f80",
    "llvm.minimum.f80",
    "llvm.maximumnum.f80",
    "llvm.minimumnum.f80",
];

/// `fcmp predicate lhs, rhs ? chosen : other`.
fn float_select<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    predicate: Predicate,
    (lhs, rhs): (ValueId, ValueId),
    chosen: ValueId,
    other: ValueId,
) -> ValueId {
    let condition = cx.build_value(
        block,
        GenericOp::Fcmp,
        super::simplify::icmp::boolean_type(&cx.value_type(lhs)),
        &[lhs, rhs],
        crate::mir::generic::Compare::new(predicate),
    );
    let ty = cx.value_type(chosen);
    cx.build_value(
        block,
        GenericOp::Select,
        &ty,
        &[condition, chosen, other],
        crate::mir::generic::Select::new(),
    )
}

/// Scalar or vector floating-point min/max in compares and selects, as LLVM's
/// expandFMINNUM_FMAXNUM() and expandFMINIMUM_FMAXIMUM() compute it where nothing is known about
/// NaNs and zeros:
///
/// - `maxnum`/`minnum`: the greater or smaller operand, the other one where one is NaN; of equal
///   ones, including mixed zeros, the second. This follows Python even without
///   nsz (LLVM issue 174730).
/// - `maximum`/`minimum`: NaN where either operand is, their sum quieting it; +0 is above -0, so
///   equal operands give the AND (maximum) or the OR (minimum) of their bits, which is either one
///   where they are equal bits.
/// - `maximumnum`/`minimumnum`: a NaN operand first replaced by the other one, then
///   `maximum`/`minimum`: NaN only where both are.
pub fn float_minmax<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    stem: &str,
    ty: &LlvmType,
    lhs: ValueId,
    rhs: ValueId,
    flags: u32,
) -> ValueId {
    use super::simplify::context::{FLAG_NSZ, SimplifyState, Term};
    use super::simplify::floating::{FC_NAN, FC_NEG_ZERO, FC_POS_ZERO, fp_class};
    let maximum = stem.starts_with("max");
    let numbers = matches!(stem, "maxnum" | "minnum");
    let prefers_number = numbers || matches!(stem, "maximumnum" | "minimumnum");
    let env = super::generic_simplify::SimplifyEnv::new(cx.function, cx.data.as_ref(), false);
    let state = SimplifyState::sharing(cx.initializers.as_ref());
    let sx = env.context(cx, &state);
    let mut operands = [lhs, rhs];
    let mut classes = operands.map(|v| fp_class(&sx, &Term::Value(v), flags, 0, false).classes);
    if prefers_number && classes[1] & FC_NAN != 0 && classes[0] & FC_NAN == 0 {
        operands.swap(0, 1);
        classes.swap(0, 1);
    }
    let [first, second] = classes;
    // A simple ordered comparison chooses the right operand on a tie.
    let (right, wrong) = if maximum {
        (FC_POS_ZERO, FC_NEG_ZERO)
    } else {
        (FC_NEG_ZERO, FC_POS_ZERO)
    };
    let orders_zeros =
        !numbers && flags & FLAG_NSZ == 0 && first & right != 0 && second & wrong != 0;
    for operand in &mut operands {
        if matchers::float_constant(cx.context, *operand).is_none() {
            *operand = cx.build_value(
                block,
                GenericOp::Freeze,
                ty,
                &[*operand],
                crate::mir::generic::Plain,
            );
        }
    }
    let [mut lhs, mut rhs] = operands;
    let order = if maximum {
        Predicate::Ogt
    } else {
        Predicate::Olt
    };
    if numbers || (prefers_number && !orders_zeros && second & FC_NAN == 0) {
        let chosen = float_select(cx, block, order, (lhs, rhs), lhs, rhs);
        if second & FC_NAN == 0 {
            return chosen;
        }
        return float_select(cx, block, Predicate::Uno, (rhs, rhs), lhs, chosen);
    }
    if prefers_number {
        if first & FC_NAN != 0 {
            lhs = float_select(cx, block, Predicate::Uno, (lhs, lhs), rhs, lhs);
        }
        if second & FC_NAN != 0 {
            rhs = float_select(cx, block, Predicate::Uno, (rhs, rhs), lhs, rhs);
        }
    }
    let mut chosen = float_select(cx, block, order, (lhs, rhs), lhs, rhs);
    if orders_zeros {
        let integer = integer_lanes(ty);
        let patterns: Vec<ValueId> = [lhs, rhs]
            .into_iter()
            .map(|value| {
                cx.build_value(
                    block,
                    GenericOp::Bitcast,
                    &integer,
                    &[value],
                    crate::mir::generic::Cast::new(),
                )
            })
            .collect();
        let merged = cx.build_value(
            block,
            if maximum {
                GenericOp::And
            } else {
                GenericOp::Or
            },
            &integer,
            &patterns,
            crate::mir::generic::BinOp::new(),
        );
        let signed_zero = cx.build_value(
            block,
            GenericOp::Bitcast,
            ty,
            &[merged],
            crate::mir::generic::Cast::new(),
        );
        chosen = float_select(cx, block, Predicate::Oeq, (lhs, rhs), signed_zero, chosen);
    }
    let nans = if prefers_number {
        first & second
    } else {
        first | second
    };
    if nans & FC_NAN == 0 {
        return chosen;
    }
    let nan = cx.build_value(
        block,
        GenericOp::Fadd,
        ty,
        &[lhs, rhs],
        crate::mir::generic::BinOp::new(),
    );
    float_select(cx, block, Predicate::Uno, (lhs, rhs), nan, chosen)
}

fn integer_lanes(ty: &LlvmType) -> LlvmType {
    match ty {
        LlvmType::Vector { count, element, .. } => LlvmType::Vector {
            count: *count,
            element: Box::new(integer_lanes(element)),
            scalable: false,
        },
        _ => LlvmType::Integer(
            super::simplify::floating::float_format(ty)
                .expect("a floating-point lane")
                .bits(),
        ),
    }
}

/// Expand the scalar calls in [`FLOAT_MINMAX_INTRINSICS`] with [`float_minmax`].
pub fn expand_float_minmax<X>(
    cx: &mut RewriteContext<'_, X>,
    value: OperationId,
) -> R<Option<ValueId>> {
    let Some(info) = call_info(cx, value) else {
        return Ok(None);
    };
    if !FLOAT_MINMAX_INTRINSICS.contains(&info.name.as_str()) {
        return Ok(None);
    }
    let (stem, suffix) = info
        .name
        .trim_start_matches("llvm.")
        .rsplit_once('.')
        .expect("a suffix");
    let ty = match suffix {
        "f32" => LlvmType::Float,
        "f64" => LlvmType::Double,
        "f80" => LlvmType::X86Fp80,
        _ => unreachable!("suffix of FLOAT_MINMAX_INTRINSICS"),
    };
    if info.arguments.len() != 2
        || info.arguments.iter().any(|&a| cx.value_type(a) != ty)
        || info.result != ty
    {
        return Err(format!("Invalid {}", info.name));
    }
    let block = cx.block_of(value);
    Ok(Some(float_minmax(
        cx,
        block,
        stem,
        &ty,
        info.arguments[0],
        info.arguments[1],
        matchers::call_view(cx.context, value).unwrap().flags.0,
    )))
}

/// The operation of a constant expression, with its operands expanded.
pub fn build_constant_operation<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    e: &super::simplify::constant::ConstExpr,
    operands: &[ValueId],
) -> ValueId {
    use super::simplify::constant::ExprOpcode as O;
    use crate::mir::generic::{BinOp, Cast, Gep, Plain};
    use GenericOp as G;
    let flags = Flags(u32::from(e.nsw) | u32::from(e.nuw) << 1);
    let op = match e.opcode {
        O::GetElementPtr => G::Gep,
        O::IntToPtr => G::Inttoptr,
        O::PtrToInt | O::PtrToAddr => G::Ptrtoint,
        O::Trunc => G::Trunc,
        O::AddrSpaceCast => G::AddrSpaceCast,
        O::BitCast => G::Bitcast,
        O::Add => G::Add,
        O::Sub => G::Sub,
        O::Xor => G::Xor,
        O::InsertElement => G::InsertElement,
        O::ExtractElement => G::ExtractElement,
        O::ShuffleVector => G::ShuffleVector,
    };
    let properties: GenericProps = match e.opcode {
        O::GetElementPtr => Gep {
            source_element_type: e.source_element_type.as_ref().unwrap().result_type(),
            inbounds: e.inbounds,
            nusw: e.nusw,
            nuw: e.nuw,
        }
        .into(),
        O::Add | O::Sub | O::Xor => BinOp {
            flags,
            ..BinOp::new()
        }
        .into(),
        O::InsertElement | O::ExtractElement | O::ShuffleVector => Plain.into(),
        _ => Cast {
            flags,
            ..Cast::new()
        }
        .into(),
    };
    cx.build_value(block, op, &e.ty, operands, properties)
}

/// Use a truncating conversion for in-range values and select endpoints.
///
/// The exclusive upper bound is a power of two, so rounding an integer maximum to the source format
/// cannot move the saturation boundary. An ordered lower-bound test also selects zero for NaN.
pub fn expand_saturating_conversion<X>(
    cx: &mut RewriteContext<'_, X>,
    operation: OperationId,
) -> Result<Option<ValueId>, String> {
    use crate::mir::generic::{Cast, Compare, Select};
    let name = cx.callee_name(operation).unwrap_or_default();
    let signed = name.starts_with("llvm.fptosi.sat.");
    let ty = cx.value_type(cx.result(operation));
    let source = cx.call_arguments(operation)[0];
    let source_type = cx.value_type(source);
    let LlvmType::Integer(bits @ 1..=128) = ty else {
        return Ok(None);
    };
    if !matches!(
        source_type,
        LlvmType::Float | LlvmType::Double | LlvmType::X86Fp80 | LlvmType::Fp128
    ) {
        return Ok(None);
    }
    let block = cx.block_of(operation);
    let limit = BigInt::from(1) << (bits - u32::from(signed));
    let bound = |cx: &mut RewriteContext<'_, X>, value: BigInt| {
        let llvm = source_type.to_llvm().expect("a float type");
        let bits =
            crate::llvm_ir::floating::exact_integer_bits(llvm.get(), &value).unwrap_or_else(|| {
                // The only bound beyond its format is 2^128 in float.
                assert_eq!(source_type, LlvmType::Float);
                u128::from(f32::INFINITY.to_bits())
            });
        build_constant(
            cx.context,
            cx.function,
            &Const::Float(
                source_type.clone(),
                crate::llvm_print::format_value_literal(llvm.get(), bits).expect("a float literal"),
            ),
        )
    };
    let lower = bound(cx, if signed { -&limit } else { 0.into() });
    let upper = bound(cx, limit.clone());
    let zero = build_iconst(cx.context, cx.function, &ty, 0);
    let maximum = build_iconst(cx.context, cx.function, &ty, &limit - 1);
    let conversion = if signed {
        GenericOp::Fptosi
    } else {
        GenericOp::Fptoui
    };
    let converted = cx.build_value(block, conversion, &ty, &[source], Cast::new());
    let flag = LlvmType::Integer(1);
    let test = |cx: &mut RewriteContext<'_, X>, other, predicate| {
        cx.build_value(
            block,
            GenericOp::Fcmp,
            &flag,
            &[source, other],
            Compare::new(predicate),
        )
    };
    let high = test(cx, upper, Predicate::Oge);
    let enough = test(cx, lower, Predicate::Oge);
    let below = if signed {
        let ordered = test(cx, source, Predicate::Ord);
        let minimum = build_iconst(cx.context, cx.function, &ty, -&limit);
        cx.build_value(
            block,
            GenericOp::Select,
            &ty,
            &[ordered, minimum, zero],
            Select::new(),
        )
    } else {
        zero
    };
    let clamped = cx.build_value(
        block,
        GenericOp::Select,
        &ty,
        &[high, maximum, converted],
        Select::new(),
    );
    Ok(Some(cx.build_value(
        block,
        GenericOp::Select,
        &ty,
        &[enough, clamped, below],
        Select::new(),
    )))
}
