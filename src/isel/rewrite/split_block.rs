//! Split a block of unscheduled generic MIR behind an operation that is to become control flow
//! (Python's `isel/split_block.py`).
//!
//! [`split_after`] makes the join a branch around an operation leads to: what depends on the
//! operation moves there, with the block's terminator and edges, and the join takes the state as
//! its first argument. The caller puts its branches into the original block, which ends without
//! a terminator, and from the blocks between into the join. Effects the moved operations order
//! independently of the operation are joined into the state before it, so they stay in front of
//! the branch.
use crate::bytes::{ByteStrExt, ByteString};
use crate::hash::HashSet;
use crate::ir::{BlockId, OperandId, OperationId, ValueId, ValueProducer};
use crate::mir::state::{input_state, is_arbitrary, join_states, optional_state_result};
use crate::mir::{BlockProperties, Context, MIFunction, Type};

/// Makes new blocks of a function, each with a state argument and a name of its own.
pub struct BlockNames {
    taken: HashSet<ByteString>,
}

impl BlockNames {
    pub fn new(context: &Context, function: &MIFunction) -> Self {
        let mut taken = HashSet::default();
        for &block in function.blocks(context) {
            let data = context.block(block);
            taken.insert(data.label.clone());
            if !context.has_value_names() {
                continue;
            }
            let values = data.arguments().iter().copied().chain(
                data.operations()
                    .iter()
                    .flat_map(|&op| context.operation(op).results().iter().copied()),
            );
            for value in values {
                if let Some((name, _)) = context.value_name(value) {
                    taken.insert(name.clone());
                }
            }
        }
        Self { taken }
    }

    /// `stem`, or `stem.1`, `stem.2`, ... if that is taken, now taken.
    pub fn claim(&mut self, stem: impl AsRef<[u8]>) -> ByteString {
        let stem = stem.as_ref();
        let mut name = ByteString::from(stem);
        let mut index = 0;
        while self.taken.contains(&name) {
            index += 1;
            name = stem.with_suffix(format_args!(".{index}"));
        }
        self.taken.insert(name.clone());
        name
    }

    /// A block named `stem`, or `stem.1`, `stem.2`, ... if that is taken, at the end of the
    /// function.
    pub fn new_block(
        &mut self,
        context: &mut Context,
        function: &MIFunction,
        stem: impl AsRef<[u8]>,
    ) -> BlockId {
        let name = self.claim(stem);
        let block = context.add_block(function.body, name, BlockProperties::default());
        context.add_argument(block, Type::State);
        block
    }
}

/// The operations of the block that read the results of `operation`, transitively, and the
/// terminator: they move behind it.
fn dependents(context: &Context, operation: OperationId) -> HashSet<OperationId> {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let mut selected: HashSet<_> = context.block(block).terminator().into_iter().collect();
    let mut pending = vec![operation];
    while let Some(current) = pending.pop() {
        for &result in context.operation(current).results() {
            for &use_ in context.value(result).uses() {
                if let crate::ir::OperandOwner::Operation(owner) = context.operand(use_).owner
                    && context.operation(owner).block == Some(block)
                    && selected.insert(owner)
                {
                    pending.push(owner);
                }
            }
        }
    }
    selected
}

/// Move the dependents of `operation`, which takes and makes a state, into a new block named
/// after `stem`, placed after the old one.
///
/// Return the new block and the state the code replacing `operation` starts from in the old
/// one. The moved operations and edges read the new block's state argument where they read a
/// state from outside them; the state result of `operation` keeps its other uses.
pub fn split_after(
    context: &mut Context,
    function: &MIFunction,
    names: &mut BlockNames,
    operation: OperationId,
    stem: impl AsRef<[u8]>,
) -> (BlockId, ValueId) {
    let block = context
        .operation(operation)
        .block
        .expect("a placed operation");
    let moved = dependents(context, operation);
    let final_block = names.new_block(context, function, stem);
    context.move_operations_where(block, final_block, |op| moved.contains(&op));
    crate::mir::move_successor_probabilities(context, block, final_block);
    for edge in context.block(block).outgoing().to_vec() {
        context.set_edge_source(edge, final_block);
    }
    if let Some(table) = context.block_properties_mut(block).jump_table.take() {
        context.block_properties_mut(final_block).jump_table = Some(table);
    }
    // States the moved operations read that `operation` does not produce come from effects the
    // block orders independently of it: they go first. What is ordered after nothing stays so.
    let own_state = optional_state_result(context, operation);
    let produced_by_moved = |context: &Context, value: ValueId| matches!(context.value(value).owner, ValueProducer::Operation(op) if moved.contains(&op));
    let mut boundary: Vec<OperandId> = Vec::new();
    let operand_lists = context
        .block(final_block)
        .operations()
        .iter()
        .map(|&op| context.operation(op).operands().to_vec())
        .chain(
            context
                .block(final_block)
                .outgoing()
                .iter()
                .map(|&edge| context.edge(edge).operands().to_vec()),
        );
    for operands in operand_lists {
        for operand in operands {
            if let Some(value) = context.operand(operand).value
                && context.value(value).ty == Type::State
                && !is_arbitrary(context, value)
                && !produced_by_moved(context, value)
            {
                boundary.push(operand);
            }
        }
    }
    let own_input = input_state(context, operation);
    let mut inputs = vec![own_input];
    inputs.extend(
        boundary
            .iter()
            .filter_map(|&o| context.operand(o).value)
            .filter(|&v| Some(v) != own_state),
    );
    let state = join_states(context, block, &inputs, Some(own_input));
    let argument = context.block(final_block).arguments()[0];
    for operand in boundary {
        context.set_operand(operand, Some(argument));
    }
    context.move_block_after(final_block, block);
    (final_block, state)
}
