//! Give infinite loops a way out that is never taken (Python's `isel/infinite_loops.py`).
//!
//! Each part of the CFG from which no return or trap is reachable ends in loops that cannot
//! be left, and one jump in each such loop becomes `loop_infinite`, whose second edge, never
//! taken, leads to a block holding an `unreachable` and nothing else. A loop whose blocks all
//! end in conditional branches gets a block of its own on one of its edges for the way out.
use crate::bytes::{ByteStrExt, ByteString};
use crate::graph::dfs::postorder;
use crate::hash::HashSet;
use crate::ir::{BlockId, EdgeId};
use crate::mir::{
    BlockProperties, Context, GenericOp, GenericProps, MIFunction, OperationProperties, Type,
    add_mi_operand, generic::Plain,
};

/// What the never-taken edge gets, as a numerator over 2^31: 1 in 4096.
const NEVER_PROBABILITY: u32 = (1 << 31) / 4096;

fn unique_label(context: &Context, function: &MIFunction, wanted: ByteString) -> ByteString {
    let taken: HashSet<&[u8]> = function
        .blocks(context)
        .iter()
        .map(|&b| context.block(b).label.as_bytes())
        .collect();
    let mut candidate = wanted.clone();
    let mut index = 0;
    while taken.contains(candidate.as_bytes()) {
        candidate = wanted.with_suffix(format_args!(".{index}"));
        index += 1;
    }
    candidate
}

fn is_jump(context: &Context, block: BlockId) -> bool {
    context.block(block).terminator().is_some_and(|op| {
        context.opcode(op) == GenericOp::Br.id() && context.block(block).outgoing().len() == 1
    })
}

/// The blocks from which a return or a trap is reachable.
fn ending_blocks(context: &Context, function: &MIFunction) -> HashSet<BlockId> {
    let exit = function.exit(context);
    let mut worklist: Vec<BlockId> = function
        .blocks(context)
        .iter()
        .copied()
        .filter(|&b| {
            (Some(b) != exit
                && !context.block(b).operations().is_empty()
                && context.block(b).outgoing().is_empty())
                || context
                    .block(b)
                    .outgoing()
                    .iter()
                    .any(|&e| Some(context.edge(e).dest) == exit)
        })
        .collect();
    let mut ending: HashSet<_> = worklist.iter().copied().collect();
    while let Some(block) = worklist.pop() {
        for predecessor in context.predecessors(block) {
            if ending.insert(predecessor) {
                worklist.push(predecessor);
            }
        }
    }
    ending
}

/// The blocks `block` reaches, if each of them reaches `block` back: a loop with no way out,
/// which `block` is part of.
fn inescapable_loop(context: &Context, block: BlockId) -> Option<Vec<BlockId>> {
    let mut reached = vec![block];
    let mut seen: HashSet<_> = HashSet::from_iter([block]);
    let mut worklist = vec![block];
    while let Some(current) = worklist.pop() {
        for successor in context.successors(current) {
            if seen.insert(successor) {
                reached.push(successor);
                worklist.push(successor);
            }
        }
    }
    let mut back: HashSet<_> = HashSet::from_iter([block]);
    worklist.push(block);
    while let Some(current) = worklist.pop() {
        for predecessor in context.predecessors(current) {
            if seen.contains(&predecessor) && back.insert(predecessor) {
                worklist.push(predecessor);
            }
        }
    }
    (back == seen).then_some(reached)
}

/// Replace the jump ending `block` with a `loop_infinite` whose other, never-taken edge
/// leads to a new block holding an `unreachable`.
fn never_taken_exit(context: &mut Context, function: &MIFunction, block: BlockId) {
    let edge = context.block(block).outgoing()[0];
    let state = context
        .edge(edge)
        .operands()
        .iter()
        .filter_map(|&o| context.operand(o).value)
        .find(|&v| context.value(v).ty == Type::State)
        .expect("a jump carries the state");
    let jump = context.block(block).terminator().expect("a jump");
    context.invalidate_operation(jump);
    context.add_operation(
        block,
        GenericOp::LoopInfinite.id(),
        OperationProperties::new(GenericProps::Plain(Plain)),
    );
    let label = unique_label(
        context,
        function,
        context.block(block).label.with_suffix(".never"),
    );
    let never = context.add_block(function.body, label, BlockProperties::default());
    // Before the exit block.
    let mut order = function.blocks(context).to_vec();
    order.pop();
    let exit = order.pop().expect("the function has an exit block");
    order.push(never);
    order.push(exit);
    context.reorder_blocks(function.body, order);
    let never_state = context.add_argument(never, Type::State);
    context.add_successor(block, never, &[state]);
    let unreachable = context.add_operation(
        never,
        GenericOp::Unreachable.id(),
        OperationProperties::new(GenericProps::Plain(Plain)),
    );
    add_mi_operand(context, unreachable, Some(never_state), None);
    crate::mir::set_successor_probabilities(
        context,
        block,
        Some(vec![(1 << 31) - NEVER_PROBABILITY, NEVER_PROBABILITY]),
        false,
    );
}

/// Give each loop with no way out one that is never taken.
pub fn end_infinite_loops(context: &mut Context, function: &MIFunction) {
    let exit = function.exit(context);
    loop {
        let ending = ending_blocks(context, function);
        let entry = function.entry(context).expect("an entry block");
        let stuck: Vec<BlockId> = postorder([entry], |b| context.successors_iter(b))
            .into_iter()
            .filter(|b| !ending.contains(b) && Some(*b) != exit)
            .collect();
        if stuck.is_empty() {
            return;
        }
        let blocks = stuck
            .iter()
            .find_map(|&b| inescapable_loop(context, b))
            .expect("a stuck block lies in an inescapable loop");
        let block = match blocks.iter().copied().find(|&b| is_jump(context, b)) {
            Some(block) => block,
            None => {
                let edge: EdgeId = blocks
                    .iter()
                    .flat_map(|&source| context.block(source).outgoing().to_vec())
                    .find(|&e| blocks.contains(&context.edge(e).dest))
                    .expect("a loop has an edge inside it");
                let source = context.edge(edge).source;
                let dest = context.edge(edge).dest;
                let label = unique_label(
                    context,
                    function,
                    ByteString::from(
                        [
                            &context.block(source).label[..],
                            b"_",
                            &context.block(dest).label,
                        ]
                        .concat(),
                    ),
                );
                let block = context.split_edge(edge, label, BlockProperties::default());
                context.add_operation(
                    block,
                    GenericOp::Br.id(),
                    OperationProperties::new(
                        GenericProps::from_attributes(
                            crate::mir::generic::PropsKind::Branch,
                            Default::default(),
                        )
                        .expect("branch properties"),
                    ),
                );
                block
            }
        };
        never_taken_exit(context, function, block);
    }
}
