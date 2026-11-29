//! Reductions of shuffles that together take every lane of one vector once (Python's
//! `isel/permuted_reductions.py`): an integer `llvm.vector.reduce.{add,mul,and,or,xor}` whose
//! operand is a tree of the reduction's own lane-wise operation over shuffles of one vector,
//! which between them take each of its lanes exactly once, becomes the reduction of that vector.
use super::rewrite::builder::replace_pure;
use super::rewrite::{RewriteContext, RewriteRule, matchers};
use super::vector_intrinsics::builtin;
use super::vector_legalize::lane_intrinsic;
use crate::hash::HashMap;
use crate::ir::{OperationId, ValueId};
use crate::mir::{GenericOp, LlvmType};

type Cx<'a, 'b> = &'a mut RewriteContext<'b, ()>;

fn combine_of(kind: &str) -> Option<GenericOp> {
    Some(match kind {
        "add" => GenericOp::Add,
        "mul" => GenericOp::Mul,
        "and" => GenericOp::And,
        "or" => GenericOp::Or,
        "xor" => GenericOp::Xor,
        _ => return None,
    })
}

/// The operands of the tree of `combine` operations that `value` is; an inner one that something
/// else reads too is a leaf.
fn leaves(cx: &RewriteContext<'_, ()>, value: ValueId, combine: GenericOp, out: &mut Vec<ValueId>) {
    let Some(operation) =
        matchers::defining_op(cx.context, value).filter(|&o| cx.context.opcode(o) == combine.id())
    else {
        out.push(value);
        return;
    };
    for operand in matchers::data_inputs(cx.context, operation) {
        let inner = matchers::defining_op(cx.context, operand)
            .filter(|&o| cx.context.opcode(o) == combine.id());
        if inner.is_some() && cx.context.value(operand).uses().len() > 1 {
            out.push(operand);
        } else {
            leaves(cx, operand, combine, out);
        }
    }
}

/// The same value, or integer constants of one type and value, such as `abs`'s poison flag.
fn same_argument(cx: &RewriteContext<'_, ()>, a: ValueId, b: ValueId) -> bool {
    if a == b {
        return true;
    }
    let value = matchers::int_constant(cx.context, a);
    value.is_some()
        && value == matchers::int_constant(cx.context, b)
        && cx.value_type(a) == cx.value_type(b)
}

/// Whether `a` and `b` are one vector: the same value, or results of calls of one element-wise
/// intrinsic on the same arguments.
fn same_vector(cx: &RewriteContext<'_, ()>, a: ValueId, b: ValueId) -> bool {
    if a == b {
        return true;
    }
    let (Some(first), Some(second)) = (
        matchers::defining_op(cx.context, a),
        matchers::defining_op(cx.context, b),
    ) else {
        return false;
    };
    if cx.context.opcode(first) != GenericOp::BuiltinCall.id()
        || cx.context.opcode(second) != GenericOp::BuiltinCall.id()
    {
        return false;
    }
    let (n1, n2) = (
        cx.callee_name(first).unwrap_or_default(),
        cx.callee_name(second).unwrap_or_default(),
    );
    if n1 != n2 || lane_intrinsic(&n1).is_none() {
        return false;
    }
    let (ours, theirs) = (cx.call_arguments(first), cx.call_arguments(second));
    ours.len() == theirs.len()
        && ours
            .iter()
            .zip(&theirs)
            .all(|(&x, &y)| same_argument(cx, x, y))
}

/// The vector whose lanes the shuffles `leaves` take, each exactly once among them.
fn permuted_source(cx: &RewriteContext<'_, ()>, leaf_values: &[ValueId]) -> Option<ValueId> {
    let mut source: Option<ValueId> = None;
    let mut taken: HashMap<usize, usize> = HashMap::default();
    for &leaf in leaf_values {
        let shuffle = matchers::defining_op(cx.context, leaf)?;
        if cx.context.opcode(shuffle) != GenericOp::ShuffleVector.id() {
            return None;
        }
        let vector = matchers::data_inputs(cx.context, shuffle)[0];
        let LlvmType::Vector { count, .. } = cx.value_type(vector) else {
            return None;
        };
        let mask = matchers::vector_mask(cx.context, leaf)?;
        if mask.iter().any(|l| l.is_none_or(|l| l as u64 >= count)) {
            return None;
        }
        match source {
            None => source = Some(vector),
            Some(s) if !same_vector(cx, s, vector) => return None,
            _ => {}
        }
        for lane in mask.into_iter().flatten() {
            *taken.entry(lane).or_default() += 1;
        }
    }
    let source = source?;
    let LlvmType::Vector { count, .. } = cx.value_type(source) else {
        return None;
    };
    (taken.len() as u64 == count
        && taken.values().all(|&n| n == 1)
        && (0..count as usize).all(|l| taken.contains_key(&l)))
    .then_some(source)
}

/// Remove what `values` define where nothing reads it any more: lane-wise operations and
/// shuffles, and calls of element-wise intrinsics, whose state the later readers take instead.
fn remove_unread(cx: Cx<'_, '_>, values: Vec<ValueId>) {
    let mut pending = values;
    while let Some(value) = pending.pop() {
        let Some(operation) = matchers::defining_op(cx.context, value) else {
            continue;
        };
        if !cx.context.is_live(operation) {
            continue;
        }
        if cx.context.operation(operation).results().iter().any(|&r| {
            cx.context.value(r).ty != crate::mir::Type::State
                && !cx.context.value(r).uses().is_empty()
        }) {
            continue;
        }
        let opcode = cx.context.opcode(operation);
        if opcode == GenericOp::BuiltinCall.id() {
            if lane_intrinsic(&cx.callee_name(operation).unwrap_or_default()).is_none() {
                continue;
            }
            let arguments = cx.call_arguments(operation);
            replace_pure(cx.context, operation, arguments[0]);
            continue;
        }
        let combines = ["add", "mul", "and", "or", "xor"]
            .iter()
            .filter_map(|k| combine_of(k));
        if opcode != GenericOp::ShuffleVector.id()
            && !combines.into_iter().any(|c| c.id() == opcode)
        {
            continue;
        }
        let inputs = matchers::data_inputs(cx.context, operation);
        cx.context.invalidate_operation(operation);
        pending.extend(inputs);
    }
}

fn reduce_without_permutation(cx: Cx<'_, '_>, operation: OperationId) -> bool {
    let name = cx.callee_name(operation).unwrap_or_default();
    let kind = name.split('.').nth(3).unwrap_or("").to_string();
    let Some(combine) = combine_of(&kind) else {
        return false;
    };
    let arguments = cx.call_arguments(operation);
    if arguments.len() != 1 {
        return false;
    }
    let mut found = Vec::new();
    leaves(cx, arguments[0], combine, &mut found);
    let Some(source) = permuted_source(cx, &found) else {
        return false;
    };
    let ty = cx.value_type(source);
    let LlvmType::Vector { count, element, .. } = &ty else {
        return false;
    };
    let LlvmType::Integer(bits) = **element else {
        return false;
    };
    let reduced = builtin(
        cx,
        operation,
        &format!("llvm.vector.reduce.{kind}.v{count}i{bits}"),
        &LlvmType::Integer(bits),
        vec![source],
    );
    replace_pure(cx.context, operation, reduced);
    remove_unread(cx, vec![arguments[0]]);
    true
}

pub fn rule_reduce_without_permutations() -> RewriteRule<()> {
    RewriteRule::new("R_REDUCE_WITHOUT_PERMUTATIONS", reduce_without_permutation)
        .on_callee_prefixes(&[
            "llvm.vector.reduce.add.",
            "llvm.vector.reduce.mul.",
            "llvm.vector.reduce.and.",
            "llvm.vector.reduce.or.",
            "llvm.vector.reduce.xor.",
        ])
}
