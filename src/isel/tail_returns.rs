//! Duplicate returns into the blocks whose tail call they return, as LLVM's CodeGenPrepare does
//! (`dupRetToEnableTailCallOpts`; Python's `isel/tail_returns.py`).
//!
//! Instruction selection makes a tail jump only of a call in the returning block itself. A
//! block that ends in a `tail` or `musttail` call and jumps with the call's state and results
//! towards a return of them returns directly instead: the jump becomes a copy of the return, its
//! edge one to the exit with the call's values. The way to the return may pass blocks that only
//! jump on with their arguments, as a join of joins does, and the returning block may end
//! lifetimes before it returns; those lifetime ends are copied behind the call, where selection
//! passes over them as llc does. A function that returns nothing returns so after a call whose
//! result nobody reads. Blocks of the way left without predecessors go; a returning block with
//! one left returns that edge's values directly, so that their computation can sink into it.
//!
//! An obstacle from the target says why a call before a return could not become a jump. The
//! copy is undone there: it would only duplicate the return.
//!
//! In a function with `"disable-tail-calls"="true"` only `musttail` calls count. A function
//! compiled for size copies the returns too, as llc does.
use super::rewrite::matchers;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OperationId, ValueId, ValueProducer};
use crate::mir::generic::TailCallKind;
use crate::mir::pseudo_probe::{PseudoProbe, append_block_probes};
use crate::mir::{Context, GenericOp, MIFunction, OperationProperties, Type, add_mi_operand};

/// Blocks the way from a call to its return may pass, the return included.
const WAY_LIMIT: usize = 4;

fn edge_value(context: &Context, edge: EdgeId, index: usize) -> ValueId {
    matchers::operand_value(context, context.edge(edge).operands()[index])
}

/// What an edge leads to.
struct Way {
    /// The blocks up to the return.
    blocks: Vec<BlockId>,
    /// The values of their arguments as the edge passes them.
    values: HashMap<ValueId, ValueId>,
    ret: OperationId,
    exit_block: BlockId,
    /// The returning block's lifetime ends in state order.
    ends: Vec<OperationId>,
    /// The state in front of them.
    state: ValueId,
    returned: Vec<ValueId>,
}

fn seen(values: &HashMap<ValueId, ValueId>, value: ValueId) -> ValueId {
    values.get(&value).copied().unwrap_or(value)
}

/// Follow `edge` through blocks that only jump on with their arguments to one that only ends
/// lifetimes and returns.
fn way(context: &Context, edge: EdgeId) -> Option<Way> {
    let mut block = context.edge(edge).dest;
    let mut passing = edge;
    let mut values = HashMap::default();
    let mut blocks = Vec::new();
    for _ in 0..WAY_LIMIT {
        let data = context.block(block);
        let &[out] = data.outgoing() else {
            return None;
        };
        if blocks.contains(&block) {
            return None;
        }
        let terminator = data.terminator()?;
        let (&last, ends) = data.operations().split_last()?;
        let jumps = context.opcode(terminator) == GenericOp::Br.id();
        if last != terminator
            || !(jumps && ends.is_empty() || context.opcode(terminator) == GenericOp::Return.id())
            || !ends
                .iter()
                .all(|&op| super::tail_calls::ends_lifetime(context, op))
        {
            return None;
        }
        blocks.push(block);
        for (index, &argument) in data.arguments().iter().enumerate() {
            let value = seen(&values, edge_value(context, passing, index));
            values.insert(argument, value);
        }
        if jumps {
            block = context.edge(out).dest;
            passing = out;
            continue;
        }
        let mut state = edge_value(context, out, 0);
        let mut chain = Vec::new();
        while let ValueProducer::Operation(owner) = context.value(state).owner
            && ends.contains(&owner)
        {
            chain.push(owner);
            state = crate::mir::state::input_state(context, owner);
        }
        if chain.len() != ends.len() || context.value(state).owner != ValueProducer::Block(block) {
            return None;
        }
        chain.reverse();
        let returned = (1..context.edge(out).operands().len())
            .map(|index| seen(&values, edge_value(context, out, index)))
            .collect();
        return Some(Way {
            state: seen(&values, state),
            blocks,
            values,
            ret: terminator,
            exit_block: context.edge(out).dest,
            ends: chain,
            returned,
        });
    }
    None
}

/// Whether the source of `edge` ends in an unconditional jump.
fn jumps(context: &Context, edge: EdgeId) -> bool {
    let source = context.block(context.edge(edge).source);
    source.outgoing().len() == 1
        && source
            .terminator()
            .is_some_and(|op| context.opcode(op) == GenericOp::Br.id())
}

/// The call of one of `kinds` whose state and results the jump `edge` passes on to the return,
/// as the last effect of its source. A return of nothing takes a call whose results nobody
/// reads; the target's obstacle says whether that holds.
fn tail_call(
    context: &Context,
    edge: EdgeId,
    way: &Way,
    kinds: &[TailCallKind],
) -> Option<OperationId> {
    let ValueProducer::Operation(call) = context.value(way.state).owner else {
        return None;
    };
    if context.value(way.state).ty != Type::State
        || ![
            GenericOp::Call,
            GenericOp::BuiltinCall,
            GenericOp::InlineAsmCall,
        ]
        .iter()
        .any(|o| o.id() == context.opcode(call))
        || context.operation(call).block != Some(context.edge(edge).source)
        || !kinds.contains(&matchers::call_view(context, call)?.tail_kind)
    {
        return None;
    }
    let results = context
        .operation(call)
        .results()
        .iter()
        .copied()
        .filter(|&r| context.value(r).ty != Type::State);
    (way.returned.is_empty() || results.eq(way.returned.iter().copied())).then_some(call)
}

/// What [`duplicate`] changed, for [`undo`].
struct Copied {
    built: Vec<OperationId>,
    jump: OperationProperties,
    dest: BlockId,
    values: Vec<ValueId>,
    probes: Vec<PseudoProbe>,
}

fn properties(context: &mut Context, op: OperationId) -> OperationProperties {
    context
        .properties_mut::<OperationProperties>(op)
        .expect("MIR properties")
        .clone()
}

fn duplicate(context: &mut Context, edge: EdgeId, way: &Way) -> Copied {
    let source = context.edge(edge).source;
    let terminator = context.block(source).terminator().expect("a terminator");
    let mut copied = Copied {
        built: Vec::new(),
        jump: properties(context, terminator),
        dest: context.edge(edge).dest,
        values: (0..context.edge(edge).operands().len())
            .map(|index| edge_value(context, edge, index))
            .collect(),
        probes: context.block(source).properties.pseudo_probes.0.clone(),
    };
    for &block in &way.blocks {
        append_block_probes(context, source, block);
    }
    context.invalidate_operation(terminator);
    let mut state = way.state;
    for &end in &way.ends {
        let mut record = properties(context, end);
        record.operand_constraints = Default::default();
        let copy = context.add_operation(source, GenericOp::BuiltinCall.id(), record);
        for index in 0..context.operation(end).operands().len() {
            let value = matchers::operand_value(context, context.operation(end).operands()[index]);
            let value = if context.value(value).ty == Type::State {
                state
            } else {
                seen(&way.values, value)
            };
            add_mi_operand(context, copy, Some(value), None);
        }
        state = context.add_result(copy, Type::State);
        copied.built.push(copy);
    }
    let record = properties(context, way.ret);
    copied
        .built
        .push(context.add_operation(source, GenericOp::Return.id(), record));
    let mut values = vec![state];
    values.extend(&way.returned);
    context.set_edge_destination(edge, way.exit_block, Some(&values));
    copied
}

fn undo(context: &mut Context, edge: EdgeId, copied: Copied) {
    let source = context.edge(edge).source;
    // The edge reads the last copied lifetime end's state: restore it first.
    context.set_edge_destination(edge, copied.dest, Some(&copied.values));
    for &op in copied.built.iter().rev() {
        context.invalidate_operation(op);
    }
    context.add_operation(source, GenericOp::Br.id(), copied.jump);
    if context.block(source).properties.pseudo_probes.0 != copied.probes {
        context.block_properties_mut(source).pseudo_probes.0 = copied.probes;
    }
}

/// Remove `block` if nothing leads to it any more, and after it the blocks of a way that only
/// it led to.
fn remove_unreached(
    context: &mut Context,
    function: &MIFunction,
    mut block: BlockId,
    removed: &mut HashSet<BlockId>,
) {
    let entry = function.entry(context);
    let exit = function.exit(context);
    while !removed.contains(&block)
        && context.block(block).incoming().is_empty()
        && Some(block) != entry
    {
        let out = context.block(block).outgoing()[0];
        let following = context.edge(out).dest;
        context.remove_edge(out);
        for op in context.block(block).operations().to_vec().into_iter().rev() {
            context.invalidate_operation(op);
        }
        context.remove_block(block);
        removed.insert(block);
        if Some(following) == exit {
            return;
        }
        block = following;
    }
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

/// Return from the blocks that end in a `tail` call directly where they jump, perhaps through
/// blocks that only pass values on, to a block that only returns the call's values; where
/// `obstacle` says that the call before the return of a block could not jump, not.
pub fn duplicate_returns_for_tail_calls(
    context: &mut Context,
    function: &MIFunction,
    tail_calls: bool,
    obstacle: impl Fn(&Context, BlockId, OperationId) -> Option<&'static str>,
) -> bool {
    let kinds: &[TailCallKind] = if tail_calls {
        &[TailCallKind::Tail, TailCallKind::Musttail]
    } else {
        &[TailCallKind::Musttail]
    };
    let mut touched: Vec<BlockId> = Vec::new();
    let mut known: HashSet<BlockId> = HashSet::default();
    let entry = function.entry(context);
    for block in function.blocks(context).to_vec() {
        if Some(block) == entry {
            continue;
        }
        for edge in context.block(block).incoming().to_vec() {
            if context.edge(edge).dest != block || !jumps(context, edge) {
                continue;
            }
            let Some(way) = way(context, edge) else {
                continue;
            };
            let Some(call) = tail_call(context, edge, &way, kinds) else {
                continue;
            };
            let copied = duplicate(context, edge, &way);
            if !super::tail_calls::is_musttail(context, call)
                && obstacle(context, context.edge(edge).source, call).is_some()
            {
                undo(context, edge, copied);
                continue;
            }
            touched.extend(way.blocks.iter().filter(|&&b| known.insert(b)));
        }
    }
    let mut removed = HashSet::default();
    for &block in &touched {
        remove_unreached(context, function, block, &mut removed);
    }
    for &block in &touched {
        if !removed.contains(&block)
            && context
                .block(block)
                .terminator()
                .is_some_and(|op| context.opcode(op) == GenericOp::Return.id())
            && context.block(block).incoming().len() == 1
        {
            forward_arguments(context, block);
        }
    }
    !touched.is_empty()
}
