//! The connected vector graphs vector legalization decides on (Python's `_components()` in
//! `isel/vector_legalize.py`): operations joined by the vector values they define or read, block
//! arguments by the values their edges pass. Constants join nothing, each user takes its own
//! pieces of them.
use super::rewrite::{RewriteContext, matchers};
use crate::graph::disjoint_sets::DisjointSets;
use crate::hash::{HashMap, HashSet};
use crate::ir::{OperationId, ValueId};
use crate::mir::{GenericOp, LlvmType, Type};

/// A member of a graph.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Node {
    Operation(OperationId),
    Value(ValueId),
}

/// Constant definitions, which take the form their users need.
pub fn is_constant_operation(opcode: crate::ir::OpId) -> bool {
    [
        GenericOp::Constant,
        GenericOp::Iconst,
        GenericOp::Fconst,
        GenericOp::Undef,
        GenericOp::Poison,
    ]
    .iter()
    .any(|o| o.id() == opcode)
}

fn is_vector_value<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    cx.context.value(value).ty != Type::State
        && matches!(cx.value_type(value), LlvmType::Vector { .. })
}

/// Whether `value` is a vector that joins the operations of a graph: constants are not, each user
/// takes its own pieces of them.
pub fn shared_vector<X>(cx: &RewriteContext<'_, X>, value: ValueId) -> bool {
    is_vector_value(cx, value)
        && !matchers::defining_op(cx.context, value)
            .is_some_and(|o| is_constant_operation(cx.context.opcode(o)))
}

/// The operations and block arguments of each graph, the graphs in order of their first member,
/// without the `bridges` between them (`isel/vector_cuts.rs`).
pub fn vector_components<X>(
    cx: &RewriteContext<'_, X>,
    bridges: &HashSet<OperationId>,
) -> Vec<(Vec<OperationId>, Vec<ValueId>)> {
    let context = &*cx.context;
    let mut sets = DisjointSets::default();
    let vector = |value: ValueId| shared_vector(cx, value);
    let mut operations: Vec<OperationId> = Vec::new();
    let mut arguments: Vec<ValueId> = Vec::new();
    for block in cx.blocks() {
        for &argument in context.block(block).arguments() {
            if !vector(argument) {
                continue;
            }
            arguments.push(argument);
            let number = context.value(argument).number();
            for &edge in context.block(block).incoming() {
                let passed =
                    matchers::operand_value(context, context.edge(edge).operands()[number]);
                if vector(passed) {
                    sets.union(Node::Value(argument), Node::Value(passed));
                }
            }
        }
        for &op in context.block(block).operations() {
            if is_constant_operation(context.opcode(op)) || bridges.contains(&op) {
                continue;
            }
            let limit = if context.opcode(op) == GenericOp::ShuffleVector.id() {
                2
            } else {
                usize::MAX
            };
            let operation = context.operation(op);
            let inputs = operation
                .operands()
                .iter()
                .filter_map(|&operand| context.operand(operand).value)
                .filter(|&v| !matches!(context.value(v).ty, Type::State))
                .take(limit);
            // Compare the entire ordered stream, including members that do not join
            // a graph. Bridges and constant definitions were skipped above.
            #[cfg(debug_assertions)]
            let mut expected = {
                let mut inputs = matchers::data_inputs(context, op);
                if context.opcode(op) == GenericOp::ShuffleVector.id() {
                    inputs.truncate(2);
                }
                operation
                    .results()
                    .iter()
                    .copied()
                    .chain(inputs)
                    .filter(|&v| is_vector_value(cx, v))
                    .map(|v| (v, vector(v)))
            };
            let mut member = false;
            for v in operation.results().iter().copied().chain(inputs) {
                if !is_vector_value(cx, v) {
                    continue;
                }
                if !member {
                    operations.push(op);
                    member = true;
                }
                let shared = !matchers::defining_op(context, v)
                    .is_some_and(|o| is_constant_operation(context.opcode(o)));
                #[cfg(debug_assertions)]
                assert_eq!(expected.next(), Some((v, shared)));
                if shared {
                    sets.union(Node::Operation(op), Node::Value(v));
                }
            }
            #[cfg(debug_assertions)]
            assert!(expected.next().is_none());
        }
    }
    let mut order: Vec<Node> = Vec::new();
    let mut groups: HashMap<Node, (Vec<OperationId>, Vec<ValueId>)> = HashMap::default();
    for &op in &operations {
        let root = sets.find(Node::Operation(op));
        groups
            .entry(root)
            .or_insert_with(|| {
                order.push(root);
                Default::default()
            })
            .0
            .push(op);
    }
    for &argument in &arguments {
        let root = sets.find(Node::Value(argument));
        groups
            .entry(root)
            .or_insert_with(|| {
                order.push(root);
                Default::default()
            })
            .1
            .push(argument);
    }
    order
        .into_iter()
        .map(|root| groups.remove(&root).unwrap())
        .collect()
}
