//! Rewrite x86 target intrinsics that generic MIR expresses exactly into it (Python's
//! `x86/isel/generic_intrinsics.py`).
//!
//! `llvm.x86.sse.comilt.ss(a, b)` and the other COMISS/UCOMISS and COMISD/UCOMISD intrinsics
//! compare lane 0 of their operands and give the result as an i32:
//!
//! ```text
//!     %r = call i32 @llvm.x86.sse.comilt.ss(<4 x float> %a, <4 x float> %b)
//!     ->
//!     %x = extractelement <4 x float> %a, i64 0
//!     %y = extractelement <4 x float> %b, i64 0
//!     %c = fcmp olt float %x, %y
//!     %r = zext i1 %c to i32
//! ```
//!
//! as LLVM's x86 lowering gives them: `eq` is ordered (ZF set, PF clear), `neq` unordered (ZF
//! clear or PF set), `lt`, `le`, `gt` and `ge` ordered. COMI and UCOMI differ only in the exception
//! a quiet NaN raises, which the default floating-point environment does not observe. Selection
//! then makes the `ucomiss` and SETcc of any scalar `fcmp`.
//!
//! `llvm.x86.avx.cmp.ps.256(a, b, i8 1)` and the other packed CMPPS and CMPPD intrinsics, which
//! Rust's `_mm256_cmp_ps()` calls and Clang's does not, are the mask of an `fcmp`, as Clang spells
//! them:
//!
//! ```text
//!     %c = fcmp olt <8 x float> %a, %b
//!     %m = sext <8 x i1> %c to <8 x i32>
//!     %r = bitcast <8 x i32> %m to <8 x float>
//! ```
//!
//! The upper 16 of the 32 predicates are the lower ones with the other choice of which NaNs raise
//! an exception.
use super::features::{Feature, FeatureAVX, FeatureSSE1, FeatureSSE2};
use super::policy::X86Policy;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::{build_iconst, build_splat};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{Cast, Compare, Plain, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};

const PACKED_COMPARES: [&str; 4] = [
    "llvm.x86.sse.cmp.ps",
    "llvm.x86.sse2.cmp.pd",
    "llvm.x86.avx.cmp.ps.256",
    "llvm.x86.avx.cmp.pd.256",
];

/// The lanes of the packed compare `name` and the feature it needs (Python's `_PACKED_COMPARE`).
fn packed_compare_shape(name: &str) -> Option<(LlvmType, u64, Feature, &'static str)> {
    Some(match name {
        "llvm.x86.sse.cmp.ps" => (LlvmType::Float, 4, FeatureSSE1, "sse"),
        "llvm.x86.sse2.cmp.pd" => (LlvmType::Double, 2, FeatureSSE2, "sse2"),
        "llvm.x86.avx.cmp.ps.256" => (LlvmType::Float, 8, FeatureAVX, "avx"),
        "llvm.x86.avx.cmp.pd.256" => (LlvmType::Double, 4, FeatureAVX, "avx"),
        _ => return None,
    })
}

/// By the low four bits of the immediate; none for what holds never or always.
const PACKED_PREDICATES: [Option<Predicate>; 16] = [
    Some(Predicate::Oeq),
    Some(Predicate::Olt),
    Some(Predicate::Ole),
    Some(Predicate::Uno),
    Some(Predicate::Une),
    Some(Predicate::Uge),
    Some(Predicate::Ugt),
    Some(Predicate::Ord),
    Some(Predicate::Ueq),
    Some(Predicate::Ult),
    Some(Predicate::Ule),
    None,
    Some(Predicate::One),
    Some(Predicate::Oge),
    Some(Predicate::Ogt),
    None,
];
const NEVER: usize = 11;

/// The rule (Python's `generic_intrinsic_rule`).
pub fn generic_intrinsic_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("generic intrinsics", move |cx, call| {
        rewrite(&policy, cx, call)
    })
    .on_callees(&PACKED_COMPARES)
    .on_callee_prefixes(&[
        "llvm.x86.sse.comi",
        "llvm.x86.sse.ucomi",
        "llvm.x86.sse2.comi",
        "llvm.x86.sse2.ucomi",
    ])
}

/// The predicate and the precision of `llvm\.x86\.sse2?\.u?comi(eq|lt|le|gt|ge|neq)\.(ss|sd)`.
fn parse(name: &str) -> Option<(Predicate, &str)> {
    let rest = name.strip_prefix("llvm.x86.sse")?;
    let rest = rest.strip_prefix('2').unwrap_or(rest);
    let rest = rest.strip_prefix('.')?;
    let rest = rest.strip_prefix('u').unwrap_or(rest);
    let rest = rest.strip_prefix("comi")?;
    let (kind, precision) = rest.split_once('.')?;
    let predicate = match kind {
        "eq" => Predicate::Oeq,
        "neq" => Predicate::Une,
        "lt" => Predicate::Olt,
        "le" => Predicate::Ole,
        "gt" => Predicate::Ogt,
        "ge" => Predicate::Oge,
        _ => return None,
    };
    matches!(precision, "ss" | "sd").then_some((predicate, precision))
}

fn rewrite<X>(policy: &X86Policy, cx: &mut RewriteContext<'_, X>, call: OperationId) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    let function_type = match matchers::call_view(cx.context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => Some(LlvmType::from_mir_text(text)),
        _ => None,
    };
    let arguments = cx.call_arguments(call);
    let types: Vec<LlvmType> = arguments.iter().map(|&a| cx.value_type(a)).collect();
    if let Some(shape) = packed_compare_shape(&name) {
        return packed_compare(policy, cx, call, &name, shape, function_type);
    }
    let Some((predicate, precision)) = parse(&name) else {
        crate::raise::value_error(format!("Unknown intrinsic {name}"));
    };
    let element = if precision == "ss" {
        LlvmType::Float
    } else {
        LlvmType::Double
    };
    let vector = LlvmType::Vector {
        count: if precision == "ss" { 4 } else { 2 },
        scalable: false,
        element: Box::new(element.clone()),
    };
    let returns_i32 = matches!(
        &function_type,
        Some(LlvmType::Function { result, .. }) if **result == LlvmType::Integer(32)
    );
    if !returns_i32 || types != [vector.clone(), vector] {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    let sse2 = precision == "sd";
    let feature = if sse2 { FeatureSSE2 } else { FeatureSSE1 };
    if !policy.features.contains(feature) {
        crate::raise::value_error(format!(
            "{name} requires the {} target feature",
            if sse2 { "sse2" } else { "sse" }
        ));
    }
    let block = cx.block_of(call);
    let result = compare(cx, block, &element, arguments[0], arguments[1], predicate);
    replace_pure(cx.context, call, result);
    true
}

fn packed_compare<X>(
    policy: &X86Policy,
    cx: &mut RewriteContext<'_, X>,
    call: OperationId,
    name: &str,
    (element, count, feature, spelling): (LlvmType, u64, Feature, &str),
    function_type: Option<LlvmType>,
) -> bool {
    let lanes_of = |element: LlvmType| LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(element),
    };
    let vector = lanes_of(element.clone());
    if !policy.features.contains(feature) {
        crate::raise::value_error(format!("{name} requires the {spelling} target feature"));
    }
    let expected = LlvmType::Function {
        result: Box::new(vector.clone()),
        parameters: vec![vector.clone(), vector.clone(), LlvmType::Integer(8)],
        variadic: false,
    };
    if function_type != Some(expected) {
        crate::raise::value_error(format!("Invalid signature for {name}"));
    }
    let arguments = cx.call_arguments(call);
    let number = matchers::int_constant(cx.context, arguments[2])
        .and_then(num_traits::ToPrimitive::to_usize)
        .filter(|&number| number < 32);
    let Some(number) = number else {
        crate::raise::value_error(format!("{name} needs a constant predicate below 32"));
    };
    if number > 7 && !policy.features.contains(FeatureAVX) {
        crate::raise::value_error(format!("{name} needs AVX for predicate {number}"));
    }
    let block = cx.block_of(call);
    let masks = lanes_of(LlvmType::Integer(if element == LlvmType::Float {
        32
    } else {
        64
    }));
    let mask = match PACKED_PREDICATES[number % 16] {
        None => {
            let bits = if number % 16 == NEVER { 0 } else { -1 };
            build_splat(cx.context, cx.function, &masks, bits)
        }
        Some(predicate) => {
            let compare = cx.build_value(
                block,
                GenericOp::Fcmp,
                lanes_of(LlvmType::Integer(1)),
                &arguments[..2],
                Compare::new(predicate),
            );
            cx.build_value(block, GenericOp::Sext, &masks, &[compare], Cast::new())
        }
    };
    let result = cx.build_value(block, GenericOp::Bitcast, &vector, &[mask], Cast::new());
    replace_pure(cx.context, call, result);
    true
}

fn compare<X>(
    cx: &mut RewriteContext<'_, X>,
    block: BlockId,
    element: &LlvmType,
    a: ValueId,
    b: ValueId,
    predicate: Predicate,
) -> ValueId {
    let zero = build_iconst(cx.context, cx.function, LlvmType::Integer(64), 0);
    let x = cx.build_value(block, GenericOp::ExtractElement, element, &[a, zero], Plain);
    let y = cx.build_value(block, GenericOp::ExtractElement, element, &[b, zero], Plain);
    let compare = cx.build_value(
        block,
        GenericOp::Fcmp,
        LlvmType::Integer(1),
        &[x, y],
        Compare::new(predicate),
    );
    cx.build_value(
        block,
        GenericOp::Zext,
        LlvmType::Integer(32),
        &[compare],
        Cast::new(),
    )
}
