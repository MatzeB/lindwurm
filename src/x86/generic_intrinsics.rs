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
use super::features::{FeatureSSE1, FeatureSSE2};
use super::policy::X86Policy;
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::generic_build::build_iconst;
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{Cast, Compare, Plain, Predicate};
use crate::mir::{GenericOp, LlvmType, Type};

/// The rule (Python's `generic_intrinsic_rule`).
pub fn generic_intrinsic_rule<X: 'static>(policy: X86Policy) -> RewriteRule<X> {
    RewriteRule::new("generic intrinsics", move |cx, call| {
        rewrite(&policy, cx, call)
    })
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
