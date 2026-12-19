//! Fit every vector graph to the pieces it needs (Python's `cut_misfits()` and its helpers in
//! `x86/isel/vector_legalize.py`); `isel/vector_cuts.rs` makes the cuts.
use super::features::FeatureAVX2;
use super::vector_actions::X86VectorLegalization;
use super::vector_policy::{TypeAction, X86VectorPolicy};
use super::vector_ymm::touches_wide_abi_vector;
use super::vector_zmm::{misfit, needed_bits, operation_needs, operation_values};
use crate::graph::disjoint_sets::DisjointSets;
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::isel::vector_components::{Node, shared_vector, vector_components};
use crate::isel::vector_cuts::cut_graph;
use crate::isel::vector_legalize::rejects;
use crate::mir::LlvmType;

/// Make every graph fit for the pieces it needs (`needed_bits()`): the operations that have no form
/// in such a graph (`misfit()`) move into narrower graphs of their own (`isel/vector_cuts.rs`), and
/// with them what only they join to it. So what a target intrinsic needs decides the pieces of its
/// graph, and none is ever asked for vectors it does not have. For example the bytes' shift of
///
/// ```text
///     %s = g.shl <64 x i8> %v, %n
///     %r = g.builtin_call @llvm.x86.avx512.permvar.qi.512(%s, %i)
/// ```
///
/// works on halves in YMM registers, which are joined for `vpermb`.
pub fn cut_misfits(cx: &mut RewriteContext<'_, ()>, policy: &mut X86VectorLegalization) -> bool {
    let mut position: HashMap<OperationId, usize> = HashMap::default();
    let mut changed = false;
    for (component, arguments) in vector_components(cx, &HashSet::default()) {
        let needed = needed_bits(policy, cx, &component, &arguments);
        if needed == 128
            || (needed == 256
                && policy
                    .component_policy(cx, &component, &arguments)
                    .policy
                    .zmm)
        {
            continue;
        }
        let pieces = if needed == 512 {
            X86VectorPolicy::ZMM
        } else {
            X86VectorPolicy::YMM
        };
        let mut wide = X86VectorLegalization::new(&policy.features, pieces);
        wide.narrow_zmm = true;
        let does_not_fit = |cx: &RewriteContext<'_, ()>, op, pieces: &X86VectorLegalization| {
            misfit(cx, op, pieces)
                // Lane by lane at this width, packed on narrower pieces.
                || (rejects(pieces, cx, op) && !rejects(policy, cx, op))
        };
        let misfits: HashSet<OperationId> = component
            .iter()
            .copied()
            .filter(|&op| operation_needs(policy, cx, op) < needed && does_not_fit(cx, op, &wide))
            .collect();
        if misfits.is_empty() {
            continue;
        }
        if position.is_empty() {
            position = cx
                .blocks()
                .into_iter()
                .flat_map(|block| cx.context.block(block).operations().to_vec())
                .enumerate()
                .map(|(i, op)| (op, i))
                .collect();
        }
        for mut group in cut_groups(cx, policy, &component, &arguments, misfits, needed) {
            group.sort_by_key(|op| position[op]);
            let ymm = X86VectorLegalization::new(&policy.features, X86VectorPolicy::YMM);
            let does_not_fit =
                |op| misfit(cx, op, &ymm) || (rejects(&ymm, cx, op) && !rejects(policy, cx, op));
            let narrow = if needed == 512
                && policy.features.contains(FeatureAVX2)
                && !group.iter().any(|&op| does_not_fit(op))
            {
                ymm.policy
            } else {
                policy.policy
            };
            cut_graph(
                cx,
                &group,
                &|ty| pieces.pieces(ty),
                &|ty| narrow.pieces(ty),
                &mut policy.cuts,
            );
            changed = true;
        }
    }
    changed
}

/// Whether `value` is a vector that cannot pass from one graph to another: masks of `i1` lanes and
/// lanes no register holds.
fn uncut(cx: &RewriteContext<'_, ()>, policy: &X86VectorLegalization, value: ValueId) -> bool {
    shared_vector(cx, value) && {
        let ty = cx.value_type(value);
        matches!(&ty, LlvmType::Vector { element, .. } if **element == LlvmType::Integer(1))
            || policy.policy.type_action(&ty) == TypeAction::Scalarize
    }
}

/// What `cut_misfits()` takes out of a graph, each group a graph of its own: the operations the
/// misfits leave without a path to one that needs the pieces of `needed` bits, joined by the values
/// they share. What an uncuttable value joins (`uncut()`) goes together, unless it needs the pieces
/// itself.
fn cut_groups(
    cx: &RewriteContext<'_, ()>,
    policy: &X86VectorLegalization,
    component: &[OperationId],
    arguments: &[ValueId],
    misfits: HashSet<OperationId>,
    needed: u64,
) -> Vec<Vec<OperationId>> {
    let maker = |value: ValueId| matchers::defining_op(cx.context, value);
    // Operations and arguments joined by values that cannot cross.
    let mut groups: DisjointSets<Node> = DisjointSets::default();
    for &operation in component {
        for value in operation_values(cx, operation) {
            if uncut(cx, policy, value) {
                groups.union(Node::Operation(operation), Node::Value(value));
            }
        }
    }
    for &argument in arguments {
        if uncut(cx, policy, argument) {
            for passed in passed(cx, argument) {
                groups.union(Node::Value(argument), Node::Value(passed));
            }
        }
    }
    let bound: HashSet<Node> = misfits
        .iter()
        .map(|&op| groups.find(Node::Operation(op)))
        .collect();
    let misfits: HashSet<OperationId> = component
        .iter()
        .copied()
        .filter(|&op| bound.contains(&groups.find(Node::Operation(op))))
        .collect();

    // What stays joined to an operation in need once the misfits are out.
    let made_by_misfit = |value: ValueId| maker(value).is_some_and(|o| misfits.contains(&o));
    let mut kept: DisjointSets<Node> = DisjointSets::default();
    for &operation in component {
        if misfits.contains(&operation) {
            continue;
        }
        for value in operation_values(cx, operation) {
            if shared_vector(cx, value) && !made_by_misfit(value) {
                kept.union(Node::Operation(operation), Node::Value(value));
            }
        }
    }
    for &argument in arguments {
        for passed in passed(cx, argument) {
            if !made_by_misfit(passed) {
                kept.union(Node::Value(argument), Node::Value(passed));
            }
        }
    }
    let mut roots: HashSet<Node> = HashSet::default();
    for &op in component {
        if !misfits.contains(&op)
            && (operation_needs(policy, cx, op) >= needed
                || touches_wide_abi_vector(cx, &[op], &[], needed))
        {
            roots.insert(kept.find(Node::Operation(op)));
        }
    }
    for &argument in arguments {
        if touches_wide_abi_vector(cx, &[], &[argument], needed) {
            roots.insert(kept.find(Node::Value(argument)));
        }
    }
    let out: HashSet<OperationId> = component
        .iter()
        .copied()
        .filter(|&op| misfits.contains(&op) || !roots.contains(&kept.find(Node::Operation(op))))
        .collect();
    let mut narrow: DisjointSets<Node> = DisjointSets::default();
    for &operation in component {
        if !out.contains(&operation) {
            continue;
        }
        for value in operation_values(cx, operation) {
            if shared_vector(cx, value)
                && (match maker(value) {
                    Some(maker) => out.contains(&maker),
                    None => !roots.contains(&kept.find(Node::Value(value))),
                } || uncut(cx, policy, value))
            {
                narrow.union(Node::Operation(operation), Node::Value(value));
            }
        }
    }
    for &argument in arguments {
        if !roots.contains(&kept.find(Node::Value(argument))) {
            for passed in passed(cx, argument) {
                narrow.union(Node::Value(argument), Node::Value(passed));
            }
        }
    }
    let mut result: Vec<Vec<OperationId>> = Vec::new();
    let mut index: HashMap<Node, usize> = HashMap::default();
    for &operation in component {
        if out.contains(&operation) {
            let number = *index
                .entry(narrow.find(Node::Operation(operation)))
                .or_insert_with(|| {
                    result.push(Vec::new());
                    result.len() - 1
                });
            result[number].push(operation);
        }
    }
    result
}

/// The vectors the edges pass for block argument `argument`.
fn passed(cx: &RewriteContext<'_, ()>, argument: ValueId) -> Vec<ValueId> {
    let data = cx.context.value(argument);
    let ValueProducer::Block(block) = data.owner else {
        panic!("a block argument")
    };
    cx.context
        .block(block)
        .incoming()
        .iter()
        .map(|&edge| {
            let operand = cx.context.edge(edge).operands()[data.number()];
            matchers::operand_value(cx.context, operand)
        })
        .filter(|&value| shared_vector(cx, value))
        .collect()
}
