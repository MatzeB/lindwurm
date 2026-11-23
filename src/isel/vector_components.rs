//! The connected vector graphs vector legalization decides on (Python's `_components()` in
//! `isel/vector_legalize.py`): operations joined by the vector values they define or read, block
//! arguments by the values their edges pass. Constants join nothing, each user takes its own
//! pieces of them.
use super::rewrite::{RewriteContext, matchers};
use crate::ir::{OperationId, ValueId};
use crate::mir::{GenericOp, LlvmType, Type};
use std::collections::HashMap;

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Node {
    Operation(OperationId),
    Value(ValueId),
}

#[derive(Default)]
struct Sets {
    parent: HashMap<Node, Node>,
}

impl Sets {
    fn find(&mut self, node: Node) -> Node {
        let mut root = node;
        while let Some(&p) = self.parent.get(&root) {
            if p == root {
                break;
            }
            root = p;
        }
        let mut current = node;
        while let Some(&p) = self.parent.get(&current) {
            if p == root {
                break;
            }
            self.parent.insert(current, root);
            current = p;
        }
        root
    }
    fn union(&mut self, a: Node, b: Node) {
        let (ra, rb) = (self.find(a), self.find(b));
        if ra != rb {
            self.parent.insert(ra, rb);
        }
    }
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

/// The operations and block arguments of each graph, the graphs in order of their first member.
pub fn vector_components<X>(cx: &RewriteContext<'_, X>) -> Vec<(Vec<OperationId>, Vec<ValueId>)> {
    let context = &*cx.context;
    let mut sets = Sets::default();
    let vector = |value: ValueId| {
        is_vector_value(cx, value)
            && !matchers::defining_op(context, value)
                .is_some_and(|o| is_constant_operation(context.opcode(o)))
    };
    let mut operations: Vec<OperationId> = Vec::new();
    let mut arguments: Vec<ValueId> = Vec::new();
    for block in cx.blocks() {
        for &argument in context.block(block).arguments() {
            if !vector(argument) {
                continue;
            }
            arguments.push(argument);
            sets.parent
                .entry(Node::Value(argument))
                .or_insert(Node::Value(argument));
            let number = context.value(argument).number;
            for &edge in context.block(block).incoming() {
                let passed =
                    matchers::operand_value(context, context.edge(edge).operands()[number]);
                if vector(passed) {
                    sets.union(Node::Value(argument), Node::Value(passed));
                }
            }
        }
        for &op in context.block(block).operations() {
            if is_constant_operation(context.opcode(op)) {
                continue;
            }
            let mut inputs = matchers::data_inputs(context, op);
            if context.opcode(op) == GenericOp::ShuffleVector.id() {
                inputs.truncate(2);
            }
            let values: Vec<ValueId> = context
                .operation(op)
                .results()
                .iter()
                .copied()
                .chain(inputs)
                .filter(|&v| is_vector_value(cx, v))
                .collect();
            if values.is_empty() {
                continue;
            }
            operations.push(op);
            sets.parent
                .entry(Node::Operation(op))
                .or_insert(Node::Operation(op));
            for v in values {
                if vector(v) {
                    sets.union(Node::Operation(op), Node::Value(v));
                }
            }
        }
    }
    let mut order: Vec<Node> = Vec::new();
    let mut groups: HashMap<Node, (Vec<OperationId>, Vec<ValueId>)> = HashMap::new();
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
