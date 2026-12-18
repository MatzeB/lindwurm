//! An invoke defines data on its normal edge only. The state is also
//! available on the unwind edge.
use super::{Context, GenericOp, Type, x86_instructions::instruction_of};
use crate::graph::dominance::DominatorTree;
use crate::ir::{BlockId, ValueId, ValueProducer};
use crate::x86::instructions::ControlFlow;

pub fn is_invoke_result(c: &Context, value: ValueId) -> bool {
    let value = c.value(value);
    let ValueProducer::Operation(owner) = value.owner else {
        return false;
    };
    if value.ty == Type::State {
        return false;
    }
    let code = c.opcode(owner);
    code == GenericOp::Invoke.id()
        || instruction_of(c, code).is_some_and(|op| op.info().control_flow == ControlFlow::Invoke)
}

/// The normal edge dominates the use if its destination does and every
/// other reachable edge into that destination is a back edge.
pub fn invoke_result_reaches(
    c: &Context,
    tree: &DominatorTree<BlockId>,
    invoke: BlockId,
    block: BlockId,
) -> bool {
    let Some(&normal_edge) = c.block(invoke).outgoing().first() else {
        return false;
    };
    let normal = c.edge(normal_edge).dest;
    normal != invoke
        && tree.is_reachable(normal)
        && tree.dominates(normal, block)
        && c.block(normal).incoming().iter().all(|&edge| {
            let source = c.edge(edge).source;
            edge == normal_edge || !tree.is_reachable(source) || tree.dominates(normal, source)
        })
}
