//! `fp128` as two i64 lanes, for a target without instructions of it (Python's `isel/quad.py`).
//!
//! Such a target passes the values in vector registers and computes with them in the runtime
//! library. `lower_fp128()` gives every `fp128` value of a function the type `<2 x i64>` of its bits,
//! the low word first, and what computes with them becomes calls of the functions that LLVM calls
//! (compiler-rt, libgcc and glibc):
//!
//! ```text
//!     %s = fadd fp128 %x, %y            %s = call fp128 @__addtf3(%x, %y)
//!     %c = fcmp olt fp128 %s, %y   ->   %r = call i32 @__lttf2(%s, %y)
//!                                       %c = icmp slt i32 %r, 0
//!     %d = fptrunc fp128 %s to double   %d = call double @__trunctfdf2(%s)
//! ```
//!
//! `fneg`, `llvm.fabs` and `llvm.copysign` change the sign bit. Loads, stores, selects, calls, block
//! arguments and casts of the bits only change the type of the value; the function types of calls
//! keep `fp128`, which the calling convention passes as it does a vector of 16 bytes. Runs before
//! vector legalization, which takes the lanes like any others.
//!
//! Vectors of `fp128` are not supported, nor is an intrinsic without a runtime function in
//! `math_function()`.
use super::call_state::unordered_attributes;
use super::constant_expr::split_top_level;
use super::generic_build::{Const, build_constant, build_iconst};
use super::rewrite::builder::replace_pure;
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::llvm_text::floating::{parse_floating_bits, parse_value_literal};
use crate::mir::generic::{BinOp, Cast, Compare, GenericProps, Predicate};
use crate::mir::state::arbitrary_state;
use crate::mir::{DataValue, GenericOp, LlvmType, Type};

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;
type R<T> = Result<T, String>;

const QUAD: LlvmType = LlvmType::Fp128;
const I32: LlvmType = LlvmType::Integer(32);
const I64: LlvmType = LlvmType::Integer(64);
const SIGN: i64 = i64::MIN;

fn lanes() -> LlvmType {
    LlvmType::Vector {
        count: 2,
        scalable: false,
        element: Box::new(I64),
    }
}

fn arithmetic(op: GenericOp) -> Option<&'static str> {
    Some(match op {
        GenericOp::Fadd => "__addtf3",
        GenericOp::Fsub => "__subtf3",
        GenericOp::Fmul => "__multf3",
        GenericOp::Fdiv => "__divtf3",
        _ => return None,
    })
}

/// The letters of the other formats in the names of conversions.
fn format_letters(ty: &LlvmType) -> R<&'static str> {
    Ok(match ty {
        LlvmType::Half => "hf",
        LlvmType::BFloat => "bf",
        LlvmType::Float => "sf",
        LlvmType::Double => "df",
        LlvmType::X86Fp80 => "xf",
        other => return Err(format!("Unsupported fp128 conversion of {other}")),
    })
}

const INTEGERS: [(u32, &str); 3] = [(32, "si"), (64, "di"), (128, "ti")];

/// The functions return a number to compare with zero, on NaNs one that makes the ordered comparison
/// of their name false. An unordered one is the opposite comparison, negated.
fn comparison(predicate: Predicate) -> Option<(&'static str, Predicate)> {
    Some(match predicate {
        Predicate::Oeq => ("__eqtf2", Predicate::Eq),
        Predicate::Ogt => ("__gttf2", Predicate::Sgt),
        Predicate::Oge => ("__getf2", Predicate::Sge),
        Predicate::Olt => ("__lttf2", Predicate::Slt),
        Predicate::Ole => ("__letf2", Predicate::Sle),
        Predicate::Ord => ("__unordtf2", Predicate::Eq),
        Predicate::Uno => ("__unordtf2", Predicate::Ne),
        Predicate::Une => ("__netf2", Predicate::Ne),
        Predicate::Ugt => ("__letf2", Predicate::Sgt),
        Predicate::Uge => ("__lttf2", Predicate::Sge),
        Predicate::Ult => ("__getf2", Predicate::Slt),
        Predicate::Ule => ("__gttf2", Predicate::Sle),
        _ => return None,
    })
}

/// The C function of an intrinsic, without its suffix (`f128`, `l` where `long double` is fp128).
fn math_function(name: &str) -> Option<&str> {
    Some(match name {
        "maxnum" => "fmax",
        "minnum" => "fmin",
        "acos" | "asin" | "atan" | "atan2" | "ceil" | "cos" | "cosh" | "exp" | "exp10" | "exp2"
        | "floor" | "fma" | "log" | "log10" | "log2" | "nearbyint" | "pow" | "rint" | "round"
        | "roundeven" | "sin" | "sinh" | "sqrt" | "tan" | "tanh" | "trunc" => name,
        _ => return None,
    })
}

/// Replace the `fp128` values of the function; the C library's functions of `fp128` end in
/// `suffix`, `sinf128` on x86 and `sinl` where `long double` is `fp128`, as on AArch64 Linux.
pub fn lower_fp128(cx: Cx<'_, '_>, suffix: &str) -> R<bool> {
    crate::mir::identified_types(cx.data.as_ref()).with(|| lower(cx, suffix))
}

fn lower(cx: Cx<'_, '_>, suffix: &str) -> R<bool> {
    let blocks = cx.blocks();
    let operations: Vec<OperationId> = blocks
        .iter()
        .flat_map(|&block| cx.context.block(block).operations().to_vec())
        .collect();
    if !any_quad(cx, &blocks, &operations)? {
        return Ok(false);
    }
    for operation in operations {
        lower_operation(cx, operation, suffix)?;
    }
    // What is left has the semantics of its bits.
    let mut bitcasts = Vec::new();
    for block in blocks {
        for argument in cx.context.block(block).arguments().to_vec() {
            retype(cx, argument)?;
        }
        for operation in cx.context.block(block).operations().to_vec() {
            if !cx.context.is_live(operation) {
                continue; // A constant that its first user retyped.
            }
            for operand in inputs(cx, operation) {
                retype(cx, operand)?;
            }
            for result in cx.context.operation(operation).results().to_vec() {
                retype(cx, result)?;
            }
            if cx.context.is_live(operation)
                && cx.context.opcode(operation) == GenericOp::Bitcast.id()
            {
                bitcasts.push(operation);
            }
        }
    }
    for operation in bitcasts {
        let source = inputs(cx, operation)[0];
        if cx.value_type(source) == cx.value_type(cx.result(operation)) {
            replace_pure(cx.context, operation, source);
        }
    }
    Ok(true)
}

fn any_quad(
    cx: &RewriteContext<'_, ()>,
    blocks: &[BlockId],
    operations: &[OperationId],
) -> R<bool> {
    // What operations read, others of the function define.
    for &operation in operations {
        for &value in cx.context.operation(operation).results() {
            if holds_quad(cx, value)?.is_some() {
                return Ok(true);
            }
        }
    }
    for &block in blocks {
        for &value in cx.context.block(block).arguments() {
            if holds_quad(cx, value)?.is_some() {
                return Ok(true);
            }
        }
    }
    Ok(false)
}

fn inputs(cx: &RewriteContext<'_, ()>, operation: OperationId) -> Vec<ValueId> {
    cx.context
        .operation(operation)
        .operands()
        .iter()
        .filter_map(|&operand| cx.context.operand(operand).value)
        .collect()
}

fn is_quad(cx: &RewriteContext<'_, ()>, value: ValueId) -> bool {
    matches!(&cx.context.value(value).ty, Type::Llvm(text) if *text == "fp128")
}

/// The type of `value` and that of its bits, if it is an `fp128` or an aggregate with one.
fn holds_quad(cx: &RewriteContext<'_, ()>, value: ValueId) -> R<Option<(LlvmType, LlvmType)>> {
    let Type::Llvm(text) = &cx.context.value(value).ty else {
        return Ok(None);
    };
    // Most types are neither the one nor an aggregate.
    let possible = match text.as_bytes().first() {
        Some(b'f') => *text == "fp128",
        Some(b'{' | b'[' | b'<') => text.contains("fp128") || text.contains('%'),
        Some(b'%') => true,
        _ => false,
    };
    if !possible {
        return Ok(None);
    }
    let ty = LlvmType::from_mir_text(text);
    Ok(lane_type(&ty)?.map(|lanes| (ty, lanes)))
}

/// `ty` with `<2 x i64>` for `fp128`, in members of aggregates too, or none if it has no `fp128`.
fn lane_type(ty: &LlvmType) -> R<Option<LlvmType>> {
    Ok(Some(match &*ty.resolved() {
        LlvmType::Fp128 => lanes(),
        LlvmType::Vector { element, .. } if **element == QUAD => {
            return Err("Vectors of fp128 are unsupported".into());
        }
        LlvmType::Array { count, element } => match lane_type(element)? {
            Some(element) => LlvmType::Array {
                count: *count,
                element: Box::new(element),
            },
            None => return Ok(None),
        },
        LlvmType::Struct { packed, fields } => {
            let lowered = fields.iter().map(lane_type).collect::<R<Vec<_>>>()?;
            if lowered.iter().all(Option::is_none) {
                return Ok(None);
            }
            LlvmType::Struct {
                packed: *packed,
                fields: lowered
                    .into_iter()
                    .zip(fields)
                    .map(|(lanes, field)| lanes.unwrap_or_else(|| field.clone()))
                    .collect(),
            }
        }
        _ => return Ok(None),
    }))
}

/// The constant of type `ty` that `text` spells, in the type of `lane_type()`.
fn lane_constant(ty: &LlvmType, text: &str) -> R<String> {
    let text = text.trim();
    if lane_type(ty)?.is_none() || matches!(text, "zeroinitializer" | "undef" | "poison") {
        return Ok(text.into());
    }
    let unsupported = || format!("Unsupported constant with fp128 members: {ty} {text}");
    let resolved = ty.resolved();
    let members: Vec<&LlvmType> = match &*resolved {
        LlvmType::Fp128 => return quad_constant(text).ok_or_else(unsupported),
        LlvmType::Array { count, element } => vec![&**element; *count as usize],
        LlvmType::Struct { fields, .. } => fields.iter().collect(),
        _ => return Err(unsupported()),
    };
    let (open, close) = match &*resolved {
        LlvmType::Struct { packed: true, .. } => ("<{", "}>"),
        LlvmType::Struct { .. } => ("{", "}"),
        _ => ("[", "]"),
    };
    let inner = text
        .strip_prefix(open)
        .and_then(|rest| rest.strip_suffix(close))
        .ok_or_else(unsupported)?;
    let parts = split_top_level(inner);
    if parts.len() != members.len() {
        return Err(unsupported());
    }
    let mut lowered = Vec::new();
    for (member, part) in members.into_iter().zip(parts) {
        let value = part
            .trim()
            .strip_prefix(&member.mir_text()[..])
            .ok_or_else(unsupported)?;
        lowered.push(format!(
            "{} {}",
            lane_type(member)?.as_ref().unwrap_or(member),
            lane_constant(member, value)?
        ));
    }
    let space = if open == "[" { "" } else { " " };
    Ok(format!("{open}{space}{}{space}{close}", lowered.join(", ")))
}

/// The two words of the `fp128` that `text` spells: the value of a `g.fconst`, or the bits of a
/// member of an aggregate.
fn quad_constant(text: &str) -> Option<String> {
    let ty = crate::llvm_ir::Type::Fp128;
    let bits = parse_value_literal(&ty, text).or_else(|| parse_floating_bits(&ty, text))?;
    Some(words_text(bits as i64, (bits >> 64) as i64))
}

fn words_text(low: i64, high: i64) -> String {
    format!("<i64 {low}, i64 {high}>")
}

/// Give `value` the type of its bits; a constant is one of them.
fn retype(cx: Cx<'_, '_>, value: ValueId) -> R<()> {
    let Some((ty, lanes)) = holds_quad(cx, value)? else {
        return Ok(());
    };
    cx.context
        .set_value_type(value, Type::Llvm(lanes.mir_text()));
    let Some(owner) = matchers::defining_op(cx.context, value) else {
        return Ok(());
    };
    let text = match matchers::generic(cx.context, owner) {
        GenericProps::FConst(constant) => constant.text.clone(),
        GenericProps::LlvmSource(source)
            if cx.context.opcode(owner) == GenericOp::Constant.id() =>
        {
            let Some(DataValue::String(text)) = source.attributes.get("constant") else {
                return Err("a constant without its text".into());
            };
            let text = text.to_str().ok_or("a constant's text")?;
            let text = text.strip_prefix(&ty.mir_text()[..]);
            text.ok_or("a constant of its type")?.to_string()
        }
        _ => return Ok(()),
    };
    let constant = Const::Text(lanes, lane_constant(&ty, &text)?);
    let constant = build_constant(cx.context, cx.function, &constant);
    replace_pure(cx.context, owner, constant);
    Ok(())
}

/// A call of the runtime function `name`, which has no side effects.
fn call(
    cx: Cx<'_, '_>,
    block: BlockId,
    name: &str,
    result: &LlvmType,
    arguments: &[ValueId],
) -> ValueId {
    let signature = LlvmType::Function {
        result: Box::new(result.clone()),
        parameters: arguments.iter().map(|&a| cx.value_type(a)).collect(),
        variadic: false,
    };
    let entry = cx.function.entry(cx.context).expect("an entry block");
    let state = arbitrary_state(cx.context, entry);
    let call = cx.build_external_call(
        block,
        name,
        &signature,
        arguments,
        Some(state),
        Some(unordered_attributes()),
    );
    cx.result(call)
}

fn lower_operation(cx: Cx<'_, '_>, operation: OperationId, suffix: &str) -> R<()> {
    let Some(name) = GenericOp::from_id(cx.context.opcode(operation)) else {
        return Ok(());
    };
    let block = cx.block_of(operation);
    let arguments = inputs(cx, operation);
    let reads = arguments.first().is_some_and(|&value| is_quad(cx, value));
    let results = cx.context.operation(operation).results();
    let makes = results.first().is_some_and(|&value| is_quad(cx, value));
    let replacement = match name {
        _ if arithmetic(name).is_some() && reads => {
            let function = arithmetic(name).expect("arithmetic");
            call(cx, block, function, &QUAD, &arguments[..2])
        }
        GenericOp::Frem if reads => {
            call(cx, block, &format!("fmod{suffix}"), &QUAD, &arguments[..2])
        }
        GenericOp::Fcmp if reads => compare(cx, operation)?,
        GenericOp::Fpext if makes => {
            let mut source = arguments[0];
            let mut letters = format_letters(&cx.value_type(source))?;
            if letters == "bf" {
                source = cx.build_value(
                    block,
                    GenericOp::Fpext,
                    &LlvmType::Float,
                    &[source],
                    Cast::new(),
                );
                letters = "sf";
            }
            call(
                cx,
                block,
                &format!("__extend{letters}tf2"),
                &QUAD,
                &[source],
            )
        }
        GenericOp::Fptrunc if reads => {
            let ty = cx.value_type(cx.result(operation));
            let name = format!("__trunctf{}2", format_letters(&ty)?);
            call(cx, block, &name, &ty, &arguments[..1])
        }
        GenericOp::Fptosi | GenericOp::Fptoui if reads => {
            to_integer(cx, operation, name == GenericOp::Fptosi)?
        }
        GenericOp::Sitofp | GenericOp::Uitofp if makes => {
            from_integer(cx, operation, name == GenericOp::Sitofp)?
        }
        GenericOp::Fneg if reads => {
            let sign = words(cx, 0, SIGN);
            bits(cx, block, GenericOp::Xor, arguments[0], sign)
        }
        GenericOp::BuiltinCall => return lower_intrinsic(cx, operation, suffix),
        _ => return Ok(()),
    };
    replace_pure(cx.context, operation, replacement);
    Ok(())
}

fn compare(cx: Cx<'_, '_>, operation: OperationId) -> R<ValueId> {
    let block = cx.block_of(operation);
    let GenericProps::Compare(record) = matchers::generic(cx.context, operation) else {
        panic!("a comparison")
    };
    let predicate = record.pred;
    let arguments = inputs(cx, operation);
    let arguments = &arguments[..2];
    let (op, kinds) = match predicate {
        Predicate::Ueq => (GenericOp::Or, [Predicate::Uno, Predicate::Oeq]),
        Predicate::One => (GenericOp::And, [Predicate::Ord, Predicate::Une]),
        _ => return test(cx, block, arguments, predicate),
    };
    let first = test(cx, block, arguments, kinds[0])?;
    let second = test(cx, block, arguments, kinds[1])?;
    Ok(cx.build_value(
        block,
        op,
        LlvmType::Integer(1),
        &[first, second],
        BinOp::new(),
    ))
}

fn test(cx: Cx<'_, '_>, block: BlockId, arguments: &[ValueId], predicate: Predicate) -> R<ValueId> {
    let (name, test) = comparison(predicate)
        .ok_or_else(|| format!("Unsupported fp128 comparison {predicate:?}"))?;
    let number = call(cx, block, name, &I32, arguments);
    let zero = build_iconst(cx.context, cx.function, &I32, 0);
    Ok(cx.build_value(
        block,
        GenericOp::Icmp,
        LlvmType::Integer(1),
        &[number, zero],
        Compare::new(test),
    ))
}

/// The width of the runtime's integer for one of `bits` and its letters; a narrower unsigned one
/// fits the positive values of i32.
fn runtime_integer(bits: u32) -> R<(u32, &'static str)> {
    INTEGERS
        .into_iter()
        .find(|&(width, _)| bits <= width)
        .ok_or_else(|| format!("Unsupported conversion between fp128 and i{bits}"))
}

fn integer_bits(ty: &LlvmType) -> R<u32> {
    match ty {
        LlvmType::Integer(bits) => Ok(*bits),
        _ => Err("Unsupported fp128 conversion".into()),
    }
}

fn to_integer(cx: Cx<'_, '_>, operation: OperationId, signed: bool) -> R<ValueId> {
    let block = cx.block_of(operation);
    let ty = cx.value_type(cx.result(operation));
    let bits = integer_bits(&ty)?;
    let (width, letters) = runtime_integer(bits)?;
    let unsigned = if !signed && bits == width { "uns" } else { "" };
    let source = inputs(cx, operation)[0];
    let result = call(
        cx,
        block,
        &format!("__fix{unsigned}tf{letters}"),
        &LlvmType::Integer(width),
        &[source],
    );
    if bits == width {
        return Ok(result);
    }
    Ok(cx.build_value(block, GenericOp::Trunc, &ty, &[result], Cast::new()))
}

fn from_integer(cx: Cx<'_, '_>, operation: OperationId, signed: bool) -> R<ValueId> {
    let block = cx.block_of(operation);
    let mut source = inputs(cx, operation)[0];
    let bits = integer_bits(&cx.value_type(source))?;
    let (width, letters) = runtime_integer(bits)?;
    let unsigned = if !signed && bits == width { "un" } else { "" };
    if bits != width {
        let extension = if signed {
            GenericOp::Sext
        } else {
            GenericOp::Zext
        };
        source = cx.build_value(
            block,
            extension,
            LlvmType::Integer(width),
            &[source],
            Cast::new(),
        );
    }
    let name = format!("__float{unsigned}{letters}tf");
    Ok(call(cx, block, &name, &QUAD, &[source]))
}

fn words(cx: Cx<'_, '_>, low: i64, high: i64) -> ValueId {
    let constant = Const::Text(lanes(), words_text(low, high));
    build_constant(cx.context, cx.function, &constant)
}

/// `value` and `other`, of either type, combined bit by bit.
fn bits(cx: Cx<'_, '_>, block: BlockId, op: GenericOp, value: ValueId, other: ValueId) -> ValueId {
    let operands = [value, other].map(|v| {
        if is_quad(cx, v) {
            cx.build_value(block, GenericOp::Bitcast, lanes(), &[v], Cast::new())
        } else {
            v
        }
    });
    let combined = cx.build_value(block, op, lanes(), &operands, BinOp::new());
    cx.build_value(block, GenericOp::Bitcast, &QUAD, &[combined], Cast::new())
}

fn lower_intrinsic(cx: Cx<'_, '_>, operation: OperationId, suffix: &str) -> R<()> {
    let arguments = cx.call_arguments(operation);
    if !arguments.iter().any(|&value| is_quad(cx, value)) {
        return Ok(());
    }
    let full = cx.callee_name(operation).unwrap_or_default();
    let name = full
        .strip_prefix("llvm.")
        .and_then(|rest| rest.split('.').next())
        .unwrap_or("");
    let unsupported = || format!("Unsupported fp128 intrinsic {full}");
    let block = cx.block_of(operation);
    let result = match name {
        "fabs" => {
            let mask = words(cx, -1, !SIGN);
            bits(cx, block, GenericOp::And, arguments[0], mask)
        }
        "copysign" => {
            if !is_quad(cx, arguments[1]) {
                return Err(unsupported());
            }
            let mask = words(cx, -1, !SIGN);
            let magnitude = bits(cx, block, GenericOp::And, arguments[0], mask);
            let mask = words(cx, 0, SIGN);
            let sign = bits(cx, block, GenericOp::And, arguments[1], mask);
            bits(cx, block, GenericOp::Or, magnitude, sign)
        }
        "fmuladd" => {
            let product = call(cx, block, "__multf3", &QUAD, &arguments[..2]);
            call(cx, block, "__addtf3", &QUAD, &[product, arguments[2]])
        }
        "ldexp" | "powi" => {
            if cx.value_type(arguments[1]) != I32 {
                return Err(unsupported());
            }
            let function = if name == "ldexp" {
                format!("ldexp{suffix}")
            } else {
                "__powitf2".into()
            };
            call(cx, block, &function, &QUAD, &arguments)
        }
        "lrint" | "llrint" | "lround" | "llround" => {
            let ty = cx.value_type(cx.result(operation));
            if ty == I32 && matches!(name, "lrint" | "lround") {
                let wide = call(cx, block, &format!("{name}{suffix}"), &I64, &arguments);
                let result = cx.build_value(block, GenericOp::Trunc, &ty, &[wide], Cast::new());
                replace_pure(cx.context, operation, result);
                return Ok(());
            }
            if ty != I64 {
                return Err(unsupported());
            }
            call(cx, block, &format!("{name}{suffix}"), &ty, &arguments)
        }
        "frexp" | "modf" | "sincos" => {
            // What the call writes lands in slots of fp128 values, which the retyping gives their
            // bits. x86 expands these earlier.
            super::math_intrinsics::lower_float_pair(cx, operation, true, Some(suffix));
            return Ok(());
        }
        _ => {
            let function = math_function(name).ok_or_else(unsupported)?;
            call(cx, block, &format!("{function}{suffix}"), &QUAD, &arguments)
        }
    };
    replace_pure(cx.context, operation, result);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn constants_become_their_words() {
        let constant = |ty: &str, text: &str| lane_constant(&LlvmType::from_mir_text(ty), text);
        // 1.0: LLVM writes the low word first.
        let one = "0xL00000000000000003FFF000000000000";
        let words = "<i64 0, i64 4611404543450677248>";
        assert_eq!(constant("fp128", one).as_deref(), Ok(words));
        assert_eq!(
            constant("{ fp128, i32 }", &format!("{{ fp128 {one}, i32 7 }}")).unwrap(),
            format!("{{ <2 x i64> {words}, i32 7 }}")
        );
        assert_eq!(constant("[2 x fp128]", "undef").as_deref(), Ok("undef"));
    }
}
