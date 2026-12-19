//! Duplicate returns into the blocks whose tail call they return, as LLVM's CodeGenPrepare does
//! (`dupRetToEnableTailCallOpts`; Python's `isel/tail_returns.py`).
//!
//! Instruction selection makes a tail jump only of a call in the returning block itself. A
//! block that does nothing but return its arguments, reached from blocks that end in a `tail`
//! or `musttail` call and jump to it with the call's state and result, returns from those blocks
//! directly instead: the jump becomes a copy of the return, its edge one to the exit with the
//! call's values. Without predecessors left, the return block goes; with one, it returns that
//! edge's values directly, so that their computation can sink into it. Whether a call then
//! becomes a tail jump is still for selection to decide.
//!
//! In a function with `"disable-tail-calls"="true"` only `musttail` calls count.
use super::rewrite::matchers;
use crate::ir::{BlockId, EdgeId, OperationId, ValueId, ValueProducer};
use crate::mir::generic::TailCallKind;
use crate::mir::{Context, GenericOp, MIFunction, OperationProperties, Type};

fn returns_arguments(context: &Context, block: BlockId) -> bool {
    let data = context.block(block);
    let [op] = data.operations() else {
        return false;
    };
    let [out] = data.outgoing() else {
        return false;
    };
    context.opcode(*op) == GenericOp::Return.id()
        && context.edge(*out).operands().iter().all(|&operand| {
            context
                .operand(operand)
                .value
                .is_some_and(|v| context.value(v).owner == ValueProducer::Block(block))
        })
}

fn edge_value(context: &Context, edge: EdgeId, index: usize) -> ValueId {
    context
        .operand(context.edge(edge).operands()[index])
        .value
        .expect("an edge value")
}

/// The call of one of `kinds` whose state and result `edge` passes on, as the last effect of its
/// source, which ends in an unconditional jump.
fn tail_call(context: &Context, edge: EdgeId, kinds: &[TailCallKind]) -> Option<OperationId> {
    let source = context.edge(edge).source;
    let [_] = context.block(source).outgoing() else {
        return None;
    };
    let terminator = context.block(source).terminator()?;
    if context.opcode(terminator) != GenericOp::Br.id() {
        return None;
    }
    let exit_edge = context.block(context.edge(edge).dest).outgoing()[0];
    let state_argument = context
        .operand(context.edge(exit_edge).operands()[0])
        .value?;
    let state = edge_value(context, edge, context.value(state_argument).number());
    let ValueProducer::Operation(call) = context.value(state).owner else {
        return None;
    };
    if context.value(state).ty != Type::State
        || ![
            GenericOp::Call,
            GenericOp::BuiltinCall,
            GenericOp::InlineAsmCall,
        ]
        .iter()
        .any(|o| o.id() == context.opcode(call))
        || context.operation(call).block != Some(source)
        || !kinds.contains(&matchers::call_view(context, call)?.tail_kind)
    {
        return None;
    }
    let results: Vec<ValueId> = context
        .operation(call)
        .results()
        .iter()
        .copied()
        .filter(|&r| context.value(r).ty != Type::State)
        .collect();
    let returned = &context.edge(exit_edge).operands()[1..];
    for &operand in returned {
        let argument = context.operand(operand).value?;
        let incoming = edge_value(context, edge, context.value(argument).number());
        if !results.contains(&incoming) {
            return None;
        }
    }
    (returned.len() == results.len()).then_some(call)
}

fn duplicate(context: &mut Context, edge: EdgeId, exit_block: BlockId) {
    let source = context.edge(edge).source;
    let block = context.edge(edge).dest;
    crate::mir::pseudo_probe::append_block_probes(context, source, block);
    let ret = context.block(block).operations()[0];
    let out = context.block(block).outgoing()[0];
    let values: Vec<ValueId> = (0..context.edge(out).operands().len())
        .map(|i| {
            let argument = context
                .operand(context.edge(out).operands()[i])
                .value
                .unwrap();
            edge_value(context, edge, context.value(argument).number())
        })
        .collect();
    let properties = context
        .properties_mut::<OperationProperties>(ret)
        .expect("MIR properties")
        .clone();
    let terminator = context.block(source).terminator().expect("a terminator");
    context.invalidate_operation(terminator);
    context.add_operation(source, GenericOp::Return.id(), properties);
    context.set_edge_destination(edge, exit_block, Some(&values));
}

/// Return the values of the block's only in-edge directly, so that what computes them can sink
/// into it rather than staying in front of the branch that leads there.
fn forward_arguments(context: &mut Context, block: BlockId) {
    let [edge] = context.block(block).incoming() else {
        unreachable!("one in-edge")
    };
    let edge = *edge;
    for argument in context.block(block).arguments().to_vec().into_iter().rev() {
        if context.value(argument).ty == Type::State {
            continue;
        }
        let incoming = edge_value(context, edge, context.value(argument).number());
        context.replace_uses_with(argument, Some(incoming));
        context.remove_block_argument(argument);
    }
}

/// Return from the blocks that end in a `tail` call directly where they jump to a block that
/// only returns the call's values.
pub fn duplicate_returns_for_tail_calls(
    context: &mut Context,
    function: &MIFunction,
    tail_calls: bool,
) -> bool {
    let kinds: &[TailCallKind] = if tail_calls {
        &[TailCallKind::Tail, TailCallKind::Musttail]
    } else {
        &[TailCallKind::Musttail]
    };
    let mut changed = false;
    let entry = function.entry(context);
    for block in function.blocks(context).to_vec() {
        if Some(block) == entry || !returns_arguments(context, block) {
            continue;
        }
        let out = context.block(block).outgoing()[0];
        let exit_block = context.edge(out).dest;
        let mut duplicated = false;
        for edge in context.block(block).incoming().to_vec() {
            if tail_call(context, edge, kinds).is_some() {
                duplicate(context, edge, exit_block);
                duplicated = true;
            }
        }
        changed |= duplicated;
        let remaining = context.block(block).incoming().len();
        if duplicated && remaining == 0 {
            let ret = context.block(block).operations()[0];
            context.remove_edge(out);
            context.invalidate_operation(ret);
            context.remove_block(block);
        } else if duplicated && remaining == 1 {
            forward_arguments(context, block);
        }
    }
    changed
}
