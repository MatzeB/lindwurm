//! Validate and fold the XMM and YMM unsigned-byte multiply-add intrinsics (Python
//! `x86/isel/pmaddubsw.py`).

use std::cell::RefCell;
use std::rc::Rc;

use super::features::{Feature, FeatureAVX2, FeatureSSSE3, Features};
use crate::ir::{OperationId, ValueId};
use crate::isel::generic_build::{Const, build_constant};
use crate::isel::rewrite::builder::replace_pure;
use crate::isel::rewrite::matchers::{self, IntLane};
use crate::isel::rewrite::{RewriteContext, RewriteRule};
use crate::mir::{Context, GenericOp, LlvmType, Type};

/// By intrinsic: the result's lanes, and the feature LLVM selects it with and its spelling.
pub const PMADDUBSW_INTRINSICS: [(&str, u64, Feature, &str); 2] = [
    ("llvm.x86.ssse3.pmadd.ub.sw.128", 8, FeatureSSSE3, "ssse3"),
    ("llvm.x86.avx2.pmadd.ub.sw", 16, FeatureAVX2, "avx2"),
];

/// The result lanes of the intrinsic `name`, none for another name.
pub fn pmaddubsw_lanes(name: &str) -> Option<u64> {
    PMADDUBSW_INTRINSICS
        .iter()
        .find(|(n, ..)| *n == name)
        .map(|&(_, lanes, ..)| lanes)
}

fn vector(bits: u32, count: u64) -> LlvmType {
    LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(bits)),
    }
}

/// The result type and the two sources of the call `call` of `name`, checking the feature and the
/// signature (Python `pmaddubsw_arguments`).
pub fn pmaddubsw_arguments(
    features: &Features,
    context: &Context,
    call: OperationId,
    name: &str,
) -> Result<(LlvmType, ValueId, ValueId), String> {
    let &(_, lanes, feature, spelling) = PMADDUBSW_INTRINSICS
        .iter()
        .find(|(n, ..)| *n == name)
        .expect("a pmaddubsw intrinsic");
    if !features.contains(feature) {
        return Err(format!("{name} requires the {spelling} target feature"));
    }
    let arguments = matchers::call_arguments(context, call);
    let function_type = match matchers::call_view(context, call).map(|view| view.function_type) {
        Some(Type::Llvm(text)) => LlvmType::from_mir_text(text),
        _ => return Err(format!("Invalid signature for {name}")),
    };
    let result = vector(16, lanes);
    let source = vector(8, lanes * 2);
    let LlvmType::Function {
        result: return_type,
        variadic,
        ..
    } = function_type
    else {
        return Err(format!("Invalid signature for {name}"));
    };
    if *return_type != result
        || variadic
        || arguments.len() != 2
        || arguments
            .iter()
            .any(|&argument| matchers::value_type(context, argument) != source)
    {
        return Err(format!("Invalid signature for {name}"));
    }
    Ok((result, arguments[0], arguments[1]))
}

/// A literal source, as Python `_literal_vector` takes it apart.
enum Literal {
    Zero,
    Undef,
    Poison,
    Lanes(Vec<IntLane>),
}

fn literal_vector(context: &Context, value: ValueId) -> Option<Literal> {
    if matchers::matches(context, value, &[GenericOp::Undef]) {
        return Some(Literal::Undef);
    }
    if matchers::matches(context, value, &[GenericOp::Poison]) {
        return Some(Literal::Poison);
    }
    if matchers::is_zeroinitializer(context, value) {
        return Some(Literal::Zero);
    }
    if !matchers::matches(context, value, &[GenericOp::Constant]) {
        return None;
    }
    matchers::int_lanes(context, value).map(Literal::Lanes)
}

/// A lane of a literal: poison, undef or an 8-bit value.
fn lane(literal: &Literal, number: usize) -> IntLane {
    match literal {
        Literal::Zero => IntLane::Value(0),
        Literal::Undef => IntLane::Undef,
        Literal::Poison => IntLane::Poison,
        Literal::Lanes(lanes) => lanes[number.min(lanes.len() - 1)],
    }
}

fn fold_pmaddubsw(
    features: &Features,
    refused: &RefCell<Option<String>>,
    cx: &mut RewriteContext<'_, ()>,
    call: OperationId,
) -> bool {
    let name = cx.callee_name(call).unwrap_or_default();
    let (result, lhs, rhs) = match pmaddubsw_arguments(features, cx.context, call, &name) {
        Ok(arguments) => arguments,
        Err(message) => {
            refused.borrow_mut().get_or_insert(message);
            return false;
        }
    };
    if matchers::call_view(cx.context, call).is_some_and(|view| !view.bundles.is_empty()) {
        return false;
    }
    let (left, right) = (
        literal_vector(cx.context, lhs),
        literal_vector(cx.context, rhs),
    );
    // Like LLVM's simplifyX86pmadd, choose zero for an undef input.
    let folded = if matches!(left, Some(Literal::Zero | Literal::Undef))
        || matches!(right, Some(Literal::Zero | Literal::Undef))
    {
        Const::Text(result, "zeroinitializer".into())
    } else {
        let (Some(left), Some(right)) = (left, right) else {
            return false;
        };
        let LlvmType::Vector { count, .. } = result else {
            unreachable!("a vector result")
        };
        let mut lanes: Vec<String> = Vec::new();
        for i in (0..count as usize * 2).step_by(2) {
            let pairs = [i, i + 1].map(|j| (lane(&left, j), lane(&right, j)));
            if pairs
                .iter()
                .any(|&(a, b)| a == IntLane::Poison || b == IntLane::Poison)
            {
                lanes.push("i16 poison".into());
                continue;
            }
            let total: i64 = pairs
                .iter()
                .map(|&(a, b)| match (a, b) {
                    (IntLane::Value(a), IntLane::Value(b)) => (a & 255) as i64 * i64::from(b as i8),
                    _ => 0,
                })
                .sum();
            lanes.push(format!("i16 {}", total.clamp(-32768, 32767)));
        }
        Const::Text(result, format!("<{}>", lanes.join(", ")))
    };
    let constant = build_constant(cx.context, cx.function, &folded);
    replace_pure(cx.context, call, constant);
    true
}

/// Fold literal lanes and diagnose missing features before legalizing types (Python
/// `pmaddubsw_rule`); a refusal leaves its message in `refused`.
pub fn pmaddubsw_rule(features: Features, refused: Rc<RefCell<Option<String>>>) -> RewriteRule<()> {
    let names: Vec<&str> = PMADDUBSW_INTRINSICS
        .iter()
        .map(|(name, ..)| *name)
        .collect();
    RewriteRule::new("pmaddubsw constants", move |cx, call| {
        fold_pmaddubsw(&features, &refused, cx, call)
    })
    .on_callees(&names)
}
