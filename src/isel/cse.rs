//! Dominance-aware CSE for generic MIR constant definitions (Python's `isel/cse.py` on
//! `ir_transform/cse.py`).
//!
//! Scalar constants compare by type and exact representation, globals and thread-local addresses
//! by symbol identity. Other operations are deliberately excluded. Blocks are visited dominators
//! first, and an operation only merges with an earlier one whose block dominates its own (or is
//! its own); the one seen first survives. No definitions are moved.
use super::rewrite::matchers;
use crate::graph::dfs::postorder;
use crate::graph::dominance::compute_dominator_tree;
use crate::ir::{OperandOwner, OperationId};
use crate::mir::generic::GenericProps;
use crate::mir::{Context, GenericOp, MIFunction};
use std::collections::HashMap;

/// The operations of one block in reverse postorder of the users in the same block.
pub fn block_rpo(context: &Context, roots: &[OperationId]) -> Vec<OperationId> {
    let users = |operation: OperationId| -> Vec<OperationId> {
        let block = context.operation(operation).block;
        let mut result = Vec::new();
        for &value in context.operation(operation).results() {
            for &use_ in context.value(value).uses() {
                let owner = match context.operand(use_).owner {
                    OperandOwner::Operation(op) => op,
                    OperandOwner::Edge(edge) => context
                        .block(context.edge(edge).source)
                        .terminator()
                        .expect("a terminator"),
                };
                if owner == operation || context.operation(owner).block != block {
                    continue;
                }
                result.push(owner);
            }
        }
        result
    };
    let mut order = postorder(roots.iter().copied(), users);
    order.reverse();
    order
}

/// The class of a constant definition, none for other operations and constants not shared.
fn key(context: &Context, operation: OperationId) -> Option<String> {
    let opcode = GenericOp::from_id(context.opcode(operation))?;
    if !matches!(
        opcode,
        GenericOp::Constant
            | GenericOp::Iconst
            | GenericOp::Fconst
            | GenericOp::Global
            | GenericOp::ThreadLocal
    ) {
        return None;
    }
    let [value] = context.operation(operation).results() else {
        return None;
    };
    let ty = format!("{:?}", context.value(*value).ty);
    // Keep the complete MIR type, including any legalized carrier width.
    if let Some(integer) = matchers::int_constant(context, *value) {
        return Some(format!("{opcode:?}|{ty}|{integer}"));
    }
    if let Some(floating) = matchers::float_constant(context, *value) {
        return Some(format!("{opcode:?}|{ty}|{floating}"));
    }
    match (opcode, matchers::generic(context, operation)) {
        (GenericOp::Constant, GenericProps::LlvmSource(source)) => {
            let text = source.attributes.get("constant")?;
            let crate::mir::DataValue::String(text) = text else {
                return None;
            };
            let null = text
                .strip_suffix(" null")
                .is_some_and(|ty| ty == "ptr" || ty.starts_with("ptr addrspace("));
            null.then(|| format!("{opcode:?}|{ty}|null"))
        }
        (GenericOp::Global, GenericProps::LlvmSource(source)) => {
            Some(format!("{opcode:?}|{ty}|{:?}", source.payload))
        }
        (GenericOp::ThreadLocal, _) => {
            let name = matchers::thread_local_variable(context, *value)?;
            Some(format!("{opcode:?}|{ty}|{name}"))
        }
        _ => None,
    }
}

/// Share dominating scalar constants and globals before generic lowering.
pub fn cse_constants(context: &mut Context, function: &MIFunction) {
    let Some(entry) = function.entry(context) else {
        return;
    };
    let tree = {
        let context = &*context;
        compute_dominator_tree(
            entry,
            |b| context.predecessors(b),
            |b| context.successors(b),
        )
    };
    let mut table: HashMap<String, Vec<OperationId>> = HashMap::new();
    for &block in &tree.preorder {
        let operations = context.block(block).operations().to_vec();
        for operation in block_rpo(context, &operations) {
            // A merge may have removed it after the order was taken.
            if !context.is_live(operation) {
                continue;
            }
            let Some(key) = key(context, operation) else {
                continue;
            };
            let candidates = table.entry(key).or_default();
            let mut merged = false;
            for index in 0..candidates.len() {
                let existing = candidates[index];
                let existing_block = context.operation(existing).block.expect("placed");
                if existing_block != block && !tree.dominates(existing_block, block) {
                    continue;
                }
                for (old, new) in context
                    .operation(operation)
                    .results()
                    .to_vec()
                    .into_iter()
                    .zip(context.operation(existing).results().to_vec())
                {
                    context.replace_uses_with(old, Some(new));
                }
                context.invalidate_operation(operation);
                merged = true;
                break;
            }
            if !merged {
                candidates.push(operation);
            }
        }
    }
}
