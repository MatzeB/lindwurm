//! Shuffle chains of constants and one scalar, before vector legalization (Python's
//! `isel/shuffle_chains.py`): each `shufflevector` whose defined lanes all come, through other
//! shuffles and `insertelement`s, from constant lanes or from one and the same scalar becomes one
//! blend of a splat of that scalar with a constant vector; a shuffle of constant lanes alone
//! becomes the constant, one of the scalar alone its splat. Only a chain is composed, a shuffle of
//! at least one other shuffle.
use super::rewrite::builder::{Arg, Const, replace_pure};
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use super::vector_legalize::{const_text, constant_lane};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::Fields;
use crate::mir::{GenericOp, LlvmType};
use num_bigint::BigInt;

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

/// How many shuffles and inserts a lane is followed through.
const DEPTH: u32 = 16;

enum Lane {
    Undefined,
    Constant(Const),
    Scalar(ValueId),
    Unknown,
}

fn vector(ty: &LlvmType) -> Option<(u64, &LlvmType)> {
    match ty {
        LlvmType::Vector {
            count,
            scalable: false,
            element,
        } => Some((*count, element)),
        _ => None,
    }
}

/// Lane `lane` of `value`: a constant, the scalar inserted there, undefined, or unknown.
fn trace(cx: &RewriteContext<'_, ()>, value: ValueId, lane: u64, depth: u32) -> Lane {
    if matchers::is_undef_or_poison(cx.context, value) {
        return Lane::Undefined;
    }
    if matchers::matches(cx.context, value, &[GenericOp::Constant]) {
        // Only a vector of constant lanes, or `zeroinitializer`.
        let literal = matchers::is_zeroinitializer(cx.context, value)
            || matchers::vector_constant_lane(cx.context, value, 0).is_some();
        if !literal {
            return Lane::Unknown;
        }
        return match constant_lane(cx, value, lane) {
            Const::Undef(_) => Lane::Undefined,
            other => Lane::Constant(other),
        };
    }
    if depth == 0 {
        return Lane::Unknown;
    }
    if matchers::matches(cx.context, value, &[GenericOp::InsertElement]) {
        let inputs = matchers::data_inputs(
            cx.context,
            matchers::defining_op(cx.context, value).unwrap(),
        );
        let Some(index) = matchers::int_constant(cx.context, inputs[2]) else {
            return Lane::Unknown;
        };
        if *index == BigInt::from(lane) {
            return Lane::Scalar(inputs[1]);
        }
        return trace(cx, inputs[0], lane, depth - 1);
    }
    if matchers::matches(cx.context, value, &[GenericOp::ShuffleVector]) {
        let operation = matchers::defining_op(cx.context, value).unwrap();
        let Some(mask) = matchers::vector_mask(cx.context, value) else {
            return Lane::Unknown;
        };
        let inputs = matchers::data_inputs(cx.context, operation);
        let Some((width, _)) = vector(&cx.value_type(inputs[0])).map(|(c, e)| (c, e.clone()))
        else {
            return Lane::Unknown;
        };
        let Some(selected) = mask[lane as usize] else {
            return Lane::Undefined;
        };
        let source = inputs[if (selected as u64) < width { 0 } else { 1 }];
        return trace(cx, source, selected as u64 % width, depth - 1);
    }
    Lane::Unknown
}

/// Whether `value` is lane 0 of an insert into an undefined vector of `ty`, shuffled into all
/// lanes of `ty`.
fn is_splat(cx: &RewriteContext<'_, ()>, value: ValueId, ty: &LlvmType) -> bool {
    if !matchers::matches(cx.context, value, &[GenericOp::ShuffleVector])
        || cx.value_type(value) != *ty
    {
        return false;
    }
    let Some(mask) = matchers::vector_mask(cx.context, value) else {
        return false;
    };
    let source = cx.input(value, 0);
    if !matchers::matches(cx.context, source, &[GenericOp::InsertElement]) {
        return false;
    }
    let inputs = matchers::data_inputs(
        cx.context,
        matchers::defining_op(cx.context, source).unwrap(),
    );
    cx.value_type(source) == *ty
        && matchers::is_undef_or_poison(cx.context, inputs[0])
        && matchers::int_constant(cx.context, inputs[2]) == Some(&BigInt::from(0))
        && mask.iter().all(|l| matches!(l, None | Some(0)))
}

/// Whether `shuffle` is a splat of type `ty` as this pass makes one, or the blend of such a splat
/// with a constant, every lane in place.
fn composed(cx: &RewriteContext<'_, ()>, shuffle: OperationId, ty: &LlvmType) -> bool {
    let inputs = matchers::data_inputs(cx.context, shuffle);
    let (first, second) = (inputs[0], inputs[1]);
    let mask = matchers::vector_mask(cx.context, cx.result(shuffle)).unwrap();
    if is_splat(cx, first, ty) {
        return matchers::is_undef_or_poison(cx.context, second)
            || (matchers::matches(cx.context, second, &[GenericOp::Constant])
                && mask
                    .iter()
                    .enumerate()
                    .all(|(n, l)| l.is_none_or(|l| l == n || l == n + mask.len())));
    }
    matchers::matches(cx.context, first, &[GenericOp::InsertElement])
        && matchers::is_undef_or_poison(cx.context, second)
        && is_splat(cx, cx.result(shuffle), ty)
}

/// Remove the shuffle or insert that made `value` once nothing reads it, and so on up the chain.
fn remove_if_dead(cx: Cx<'_, '_>, value: ValueId) {
    let mut pending = vec![value];
    while let Some(value) = pending.pop() {
        if !matchers::matches(
            cx.context,
            value,
            &[GenericOp::ShuffleVector, GenericOp::InsertElement],
        ) {
            continue;
        }
        let operation = matchers::defining_op(cx.context, value).unwrap();
        if !cx.context.is_live(operation)
            || cx
                .context
                .operation(operation)
                .results()
                .iter()
                .any(|&r| !cx.context.value(r).uses().is_empty())
        {
            continue;
        }
        pending.extend(
            cx.context
                .operation(operation)
                .operands()
                .iter()
                .filter_map(|&o| cx.context.operand(o).value),
        );
        cx.context.invalidate_operation(operation);
    }
}

fn compose(cx: Cx<'_, '_>, shuffle: OperationId) -> bool {
    let ty = cx.value_type(cx.result(shuffle));
    let Some((count, element)) = vector(&ty).map(|(c, e)| (c, e.clone())) else {
        return false;
    };
    if matchers::vector_mask(cx.context, cx.result(shuffle)).is_none() {
        return false;
    }
    let sources: Vec<ValueId> = matchers::data_inputs(cx.context, shuffle)
        .into_iter()
        .take(2)
        .collect();
    if composed(cx, shuffle, &ty)
        || !sources
            .iter()
            .any(|&v| matchers::matches(cx.context, v, &[GenericOp::ShuffleVector]))
    {
        // One step already: a shuffle of an insert into a constant is the insert and one shuffle.
        return false;
    }
    let mut lanes: Vec<Lane> = Vec::new();
    let mut scalar: Option<ValueId> = None;
    for lane in 0..count {
        match trace(cx, cx.result(shuffle), lane, DEPTH) {
            Lane::Unknown => return false,
            Lane::Scalar(v) => {
                if scalar.is_some_and(|s| s != v) {
                    return false;
                }
                scalar = Some(v);
                lanes.push(Lane::Scalar(v));
            }
            other => lanes.push(other),
        }
    }
    let any_constant = lanes.iter().any(|l| matches!(l, Lane::Constant(_)));
    let text: Vec<String> = lanes
        .iter()
        .map(|l| match l {
            Lane::Constant(c) => const_text(c, &element),
            _ => format!("{} undef", element.mir_text()),
        })
        .collect();
    let constant_value = Const::Text(ty.clone(), format!("<{}>", text.join(", ")));
    let index_type = LlvmType::Vector {
        count,
        scalable: false,
        element: Box::new(LlvmType::Integer(32)),
    };
    let replacement: Arg;
    match scalar {
        None => {
            replacement = Arg::Value(crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &constant_value,
            ));
        }
        Some(s) => {
            let poison = crate::isel::generic_build::build_poison(cx.context, cx.function, &ty);
            let zero = crate::isel::generic_build::build_iconst(
                cx.context,
                cx.function,
                LlvmType::Integer(64),
                0,
            );
            let inserted = cx
                .build(GenericOp::InsertElement)
                .before(shuffle)
                .fresh()
                .ty(&ty)
                .operands([poison, s, zero])
                .fields(Fields::new())
                .value()
                .expect("insert_element");
            let constant1 = crate::isel::generic_build::build_poison(cx.context, cx.function, &ty);
            let constant2 = crate::isel::generic_build::build_constant(
                cx.context,
                cx.function,
                &Const::Text(index_type.clone(), "zeroinitializer".into()),
            );
            let splat = cx
                .build(GenericOp::ShuffleVector)
                .before(shuffle)
                .fresh()
                .ty(&ty)
                .operands([inserted, constant1, constant2])
                .value()
                .expect("shuffle_vector");
            let mut result = Arg::Value(splat);
            if any_constant {
                let mask: Vec<String> = lanes
                    .iter()
                    .enumerate()
                    .map(|(n, l)| match l {
                        Lane::Undefined => "i32 undef".to_string(),
                        Lane::Scalar(_) => format!("i32 {n}"),
                        _ => format!("i32 {}", n as u64 + count),
                    })
                    .collect();
                let constant1 = crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &constant_value,
                );
                let constant2 = crate::isel::generic_build::build_constant(
                    cx.context,
                    cx.function,
                    &Const::Text(index_type, format!("<{}>", mask.join(", "))),
                );
                let blend = cx
                    .build(GenericOp::ShuffleVector)
                    .before(shuffle)
                    .fresh()
                    .ty(&ty)
                    .operands([splat, constant1, constant2])
                    .value()
                    .expect("shuffle_vector");
                result = Arg::Value(blend);
            }
            replacement = result;
        }
    }
    let inputs: Vec<ValueId> = cx
        .context
        .operation(shuffle)
        .operands()
        .iter()
        .filter_map(|&o| cx.context.operand(o).value)
        .collect();
    replace_pure(cx.context, shuffle, &replacement);
    for value in inputs {
        remove_if_dead(cx, value);
    }
    true
}

pub fn rule_compose_shuffle_chains() -> RewriteRule<()> {
    RewriteRule::new(compose).on_operations(&[GenericOp::ShuffleVector])
}
