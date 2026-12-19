//! Small structural passes on x86 machine MIR (Python `x86/passes.py`).

use crate::bytes::{ByteStrExt, ByteString};
use crate::ir::{BlockId, EdgeId};
use crate::mir::{BlockProperties, Context, MIFunction};
use crate::x86::instructions::{ControlFlow, JMP_1};

/// Whether the block ends in a jump to a `blockaddress`: an indirect jump no jump table
/// dispatches (Python `is_block_address_branch`).
pub(crate) fn is_block_address_branch(context: &Context, block: BlockId) -> bool {
    let Some(&terminator) = context.block(block).operations().last() else {
        return false;
    };
    let Some(opcode) =
        crate::mir::x86_instructions::instruction_of(context, context.operation(terminator).name)
    else {
        return false;
    };
    opcode.info().control_flow == ControlFlow::Indirect
        && context.block(block).properties.jump_table.is_none()
}

/// Put a block on the edge `edge`, named for its ends; the label of a `blockaddress` goes along
/// where the source jumps to one.
pub(crate) fn split_edge(
    context: &mut Context,
    function: &MIFunction,
    edge: crate::ir::EdgeId,
) -> BlockId {
    let mut taken = block_labels(context, function);
    split_edge_labelled(context, edge, &mut taken)
}

/// The labels of the blocks of `function`, for [`split_edge_labelled`].
fn block_labels(context: &Context, function: &MIFunction) -> crate::hash::HashSet<ByteString> {
    function
        .blocks(context)
        .iter()
        .map(|&b| context.block(b).label.clone())
        .collect()
}

/// [`split_edge`] where `taken` holds the labels of the function's blocks, the new one added:
/// for a pass that splits many edges.
fn split_edge_labelled(
    context: &mut Context,
    edge: crate::ir::EdgeId,
    taken: &mut crate::hash::HashSet<ByteString>,
) -> BlockId {
    let source = context.edge(edge).source;
    let region = context.block(source).parent;
    let block = split_edge_unplaced(context, edge, taken);
    context.place_split_blocks(region, &[(source, block)]);
    block
}

/// [`split_edge_labelled`], the new block left last ([`Context::place_split_blocks`]).
fn split_edge_unplaced(
    context: &mut Context,
    edge: crate::ir::EdgeId,
    taken: &mut crate::hash::HashSet<ByteString>,
) -> BlockId {
    let (source, target) = (context.edge(edge).source, context.edge(edge).dest);
    let stem = ByteString::from(
        [
            &context.block(source).label[..],
            b"_",
            &context.block(target).label,
        ]
        .concat(),
    );
    let mut label = stem.clone();
    let mut counter = 0;
    while taken.contains(&label) {
        label = stem.with_suffix(format_args!(".{counter}"));

        counter += 1;
    }
    taken.insert(label.clone());
    let moves_address = context.block(target).properties.block_address.is_some()
        && is_block_address_branch(context, source);
    let block = context.split_edge_unplaced(edge, label, BlockProperties::default());
    crate::x86::regalloc::support::carry_edge_arbitrary(context, source, block);
    if moves_address {
        let address = context.block_properties_mut(target).block_address.take();
        context.block_properties_mut(block).block_address = address;
    }
    block
}

/// Give every critical edge its own block, and every normal invoke edge and every edge of an asm
/// goto that carries values:
/// edge copies run before their source terminator, so a copy into a caller-saved register has to
/// run after the call's clobbers. The new blocks jump on.
pub fn split_critical_edges(context: &mut Context, function: &MIFunction) {
    let mut blocks: Vec<BlockId> = Vec::new();
    // (source, new block), placed at the end: one insertion into the block order per split is
    // quadratic in a function with many.
    let mut splits: Vec<(BlockId, BlockId)> = Vec::new();
    let mut taken = block_labels(context, function);
    // Abnormal edges stay whole: no instruction takes them, and they carry nothing but state
    // (doc/returns_twice.md).
    let critical: Vec<EdgeId> = context
        .critical_edges(function.body)
        .into_iter()
        .filter(|&edge| {
            let (source, dest) = (context.edge(edge).source, context.edge(edge).dest);
            !crate::mir::returns_twice::is_abnormal_edge(context, source, dest)
        })
        .collect();
    for edge in critical {
        let source = context.edge(edge).source;
        let block = split_edge_unplaced(context, edge, &mut taken);
        splits.push((source, block));
        blocks.push(block);
    }
    // The new blocks have no terminator yet: none is an invoke.
    let original = function.blocks(context).len() - splits.len();
    let order = function.blocks(context).to_vec();
    for &block in &order[..original] {
        let Some(&terminator) = context.block(block).operations().last() else {
            continue;
        };
        let Some(opcode) = crate::mir::x86_instructions::instruction_of(
            context,
            context.operation(terminator).name,
        ) else {
            continue;
        };
        let flow = opcode.info().control_flow;
        let edges: Vec<EdgeId> = if flow == ControlFlow::Invoke {
            context.block(block).outgoing()[..1].to_vec()
        } else if flow == ControlFlow::AsmGoto {
            // The same for every edge of inline assembly that may jump: its results and
            // clobbers are behind the template.
            context.block(block).outgoing().to_vec()
        } else {
            Vec::new()
        };
        for edge in edges {
            if !context.edge(edge).operands().is_empty() {
                let split = split_edge_unplaced(context, edge, &mut taken);
                splits.push((block, split));
                blocks.push(split);
            }
        }
    }
    context.place_split_blocks(function.body, &splits);
    for block in blocks {
        crate::x86::builder::MachineBuilder::new(JMP_1, block)
            .build(context)
            .expect("a jump");
    }
}

// Tail duplication of returns (Python `scheduler/tail_duplication.py`, `x86_duplicate_return_blocks`).

use crate::hash::HashMap;
use crate::ir::{OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::{OperationProperties, add_mi_operand};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::traits;
use crate::x86::operands::PropValue;

/// The instructions `block` emits, its terminator included: all but those that emit nothing.
pub(crate) fn instruction_count(context: &Context, block: BlockId) -> usize {
    context
        .block(block)
        .operations()
        .iter()
        .filter(|&&o| {
            context
                .operation(o)
                .properties::<OperationProperties>()
                .is_some()
                && !context.has_trait(o, &Trait::Unscheduled)
                && !context.has_trait(o, &Trait::NoCode)
        })
        .count()
}

pub(crate) fn shape(context: &Context, block: BlockId) -> Option<ControlFlow> {
    let terminator = *context.block(block).operations().last()?;
    Some(opcode_of(context, terminator)?.info().control_flow)
}

/// Whether the values `block` defines, its arguments included, are used only in it and on its
/// outgoing edges, so that copies need no SSA repair.
pub(crate) fn self_contained(context: &Context, block: BlockId) -> bool {
    let values = context.block(block).arguments().iter().copied().chain(
        context
            .block(block)
            .operations()
            .iter()
            .flat_map(|&o| context.operation(o).results().iter().copied()),
    );
    for value in values {
        for &use_ in context.value(value).uses() {
            match context.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    if context.edge(edge).source != block {
                        return false;
                    }
                }
                OperandOwner::Operation(owner) => {
                    if context.operation(owner).block != Some(block) {
                        return false;
                    }
                }
            }
        }
    }
    true
}

/// Predecessors ending in a jump that leads to `block`, directly or through the forwarded
/// jump-only blocks of `forward`, each with the values it passes for the arguments of `block`.
pub(crate) fn jump_predecessors(
    context: &Context,
    block: BlockId,
    forward: &HashMap<BlockId, BlockId>,
) -> Vec<(BlockId, Vec<Option<ValueId>>)> {
    let mut result = Vec::new();
    let mut pending: Vec<(BlockId, Vec<Option<ValueId>>)> = context
        .block(block)
        .incoming()
        .iter()
        .map(|&e| {
            let edge = context.edge(e);
            (
                edge.source,
                edge.operands()
                    .iter()
                    .map(|&o| context.operand(o).value)
                    .collect(),
            )
        })
        .collect();
    let mut seen = crate::hash::HashSet::default();
    while let Some((source, values)) = pending.pop() {
        if !seen.insert(source) || source == block {
            continue;
        }
        // The forwarding map predates the first copy. SSA repair may since have
        // given this block an argument used beyond it, which must still dominate
        // those uses after the next copy.
        if forward.get(&source) == Some(&block) && self_contained(context, source) {
            // A jump-only block: its predecessors pass its arguments.
            let values: Vec<Option<ValueId>> = values
                .iter()
                .map(|v| v.map(|v| crate::x86::block_layout::forwarded_value(context, v, source)))
                .collect();
            for &e in context.block(source).incoming() {
                let edge = context.edge(e);
                let passed: Vec<Option<ValueId>> = edge
                    .operands()
                    .iter()
                    .map(|&o| context.operand(o).value)
                    .collect();
                let composed = values
                    .iter()
                    .map(|v| match v {
                        Some(v) if context.value(*v).owner == ValueProducer::Block(source) => {
                            passed[context.value(*v).number()]
                        }
                        other => *other,
                    })
                    .collect();
                pending.push((edge.source, composed));
            }
            continue;
        }
        if context.block(source).outgoing().len() != 1
            || shape(context, source) != Some(ControlFlow::Jump)
        {
            continue;
        }
        let terminator = *context
            .block(source)
            .operations()
            .last()
            .expect("a terminator");
        if !context.operation(terminator).results().is_empty() {
            continue;
        }
        result.push((source, values));
    }
    result
}

/// Whether every operation of the block can be copied: all are instructions with properties of
/// plain values.
pub(crate) fn clonable(context: &Context, block: BlockId) -> bool {
    context.block(block).operations().iter().all(|&o| {
        context
            .operation(o)
            .properties::<OperationProperties>()
            .is_some_and(|p| {
                // The operand lists of inline assembly and the programs of x87 expressions are
                // objects the copy of properties does not know.
                !p.fields().iter().any(|v| matches!(v, PropValue::Asm(_)))
                    && !opcode_of(context, o).is_some_and(|opcode| {
                        opcode
                            .info()
                            .properties()
                            .iter()
                            .any(|field| field.name == "program")
                    })
            })
    })
}

/// Replace the jump ending `predecessor` with a copy of `block`; the copy of each value of
/// `block`, its arguments those passed for them.
pub(crate) fn copy_into(
    context: &mut Context,
    block: BlockId,
    predecessor: BlockId,
    values: &[Option<ValueId>],
) -> HashMap<ValueId, ValueId> {
    crate::mir::pseudo_probe::append_block_probes(context, predecessor, block);
    let jump = *context
        .block(predecessor)
        .operations()
        .last()
        .expect("a jump");
    for edge in context.block(predecessor).outgoing().to_vec() {
        context.remove_edge(edge);
    }
    context.invalidate_operation(jump);
    let mut mapping: HashMap<ValueId, ValueId> = HashMap::default();
    for (&argument, value) in context.block(block).arguments().iter().zip(values) {
        if let Some(value) = value {
            mapping.insert(argument, *value);
        }
    }
    // Before scheduling an operation may read a result defined behind it, so every result exists
    // before the first operand refers to one. Unscheduled operations stay at the start of the
    // block.
    let mut leading = context
        .block(predecessor)
        .operations()
        .iter()
        .take_while(|&&o| context.has_trait(o, &Trait::Unscheduled))
        .count();
    let mut clones: Vec<OperationId> = Vec::new();
    let originals = context.block(block).operations().to_vec();
    for &operation in &originals {
        let mut properties = context
            .operation(operation)
            .properties::<OperationProperties>()
            .expect("properties")
            .clone();
        properties.operand_constraints = Default::default();
        let name = context.operation(operation).name;
        let clone = context.add_operation(predecessor, name, properties);
        for result in context.operation(operation).results().to_vec() {
            let ty = context.value(result).ty.clone();
            let new = context.add_result(clone, ty);
            mapping.insert(result, new);
        }
        if context.has_trait(operation, &Trait::Unscheduled) {
            context.move_operation(clone, predecessor, leading);
            leading += 1;
        }
        clones.push(clone);
    }
    for (&operation, &clone) in originals.iter().zip(&clones) {
        let operands = context.operation(operation).operands().to_vec();
        let constraints = context
            .operation(operation)
            .properties::<OperationProperties>()
            .expect("properties")
            .operand_constraints
            .clone();
        for (operand, constraint) in operands.into_iter().zip(constraints) {
            let value = context.operand(operand).value;
            let mapped = value.map(|v| mapping.get(&v).copied().unwrap_or(v));
            add_mi_operand(context, clone, mapped, constraint);
        }
    }
    crate::mir::copy_successor_probabilities(context, block, predecessor);
    for edge in context.block(block).outgoing().to_vec() {
        let dest = context.edge(edge).dest;
        let operands: Vec<ValueId> = context
            .edge(edge)
            .operands()
            .iter()
            .map(|&o| {
                let value = context.operand(o).value.expect("an edge value");
                mapping.get(&value).copied().unwrap_or(value)
            })
            .collect();
        context.add_successor(predecessor, dest, &operands);
    }
    mapping
}

pub(crate) fn remove_block(context: &mut Context, block: BlockId) {
    empty_block(context, block);
    context.remove_block(block);
}

/// What [`remove_block`] does before taking the block out of the order.
pub(super) fn empty_block(context: &mut Context, block: BlockId) {
    for edge in context.block(block).outgoing().to_vec() {
        context.remove_edge(edge);
    }
    let operations = context.block(block).operations().to_vec();
    for &operation in &operations {
        for operand in context.operation(operation).operands().to_vec() {
            context.set_operand(operand, None);
        }
    }
    for operation in operations {
        context.invalidate_operation(operation);
    }
}

/// What `duplicate_return_blocks` copies (the keyword arguments of Python's pass).
/// The load folds after placement that `--no-place-fold` can leave out.
pub const PLACE_FOLDS: [&str; 4] = ["vector", "scalar-local", "scalar-loop", "compare"];

pub struct DuplicateOptions {
    /// Copy only a block with at least that many predecessors that end in a jump to it.
    pub min_predecessors: usize,
    /// Whether a block with a call may be copied.
    pub calls: bool,
    /// The jump-only blocks of block layout, which a jump may lead through.
    pub forward: HashMap<BlockId, BlockId>,
    /// Copy only a block whose predecessors that jump to it all run at least this often per call
    /// of the function (0: any).
    pub min_frequency: f64,
}

/// Copy each small block that leaves the function into the predecessors that jump to it: before
/// register allocation those with several such predecessors, whose copies return what each path
/// brings in place. `limit` bounds the instructions of a copied block, terminator included.
pub fn duplicate_return_blocks(
    context: &mut Context,
    function: &MIFunction,
    limit: usize,
    frame_frequency: f64,
) {
    // A function with calls most likely saves registers, and each copy of a return gets its own
    // epilogue then.
    let calls = function.blocks(context).iter().any(|&block| {
        context.block(block).operations().iter().any(|&o| {
            opcode_of(context, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
        })
    });
    let options = DuplicateOptions {
        min_predecessors: 2,
        calls: false,
        forward: HashMap::default(),
        min_frequency: if calls { frame_frequency } else { 0.0 },
    };
    duplicate_return_blocks_with(context, function, limit, &options);
}

pub fn duplicate_return_blocks_with(
    context: &mut Context,
    function: &MIFunction,
    limit: usize,
    options: &DuplicateOptions,
) {
    if limit == 0 {
        return;
    }
    // The order of the copies.
    crate::mir::definition_order::sort_incoming_edges(context, function);
    let entry = function.entry(context).expect("an entry block");
    let frequencies = (options.min_frequency > 0.0).then(|| {
        let loops = crate::graph::loops::compute_loopinfo(
            entry,
            |b| context.predecessors_iter(b),
            |b| context.successors_iter(b),
        );
        let probabilities =
            crate::mir::branch_probability::mir_branch_probabilities(context, function, &loops);
        crate::graph::block_frequency::compute_block_frequencies(&loops, &probabilities)
    });
    // Only the block at hand goes, and goes from the order at the end: a block left in the
    // order may be empty and unconnected meanwhile.
    let mut removed: crate::hash::HashSet<BlockId> = Default::default();
    for block in function.blocks(context).to_vec() {
        if block == entry
            || removed.contains(&block)
            || context.block(block).properties.landing_pad
            || context.block(block).properties.abnormal_entry
            || shape(context, block) != Some(ControlFlow::Exit)
            || instruction_count(context, block) > limit
        {
            continue;
        }
        // A call constrains allocation and saving around it at each copy.
        if !options.calls
            && context.block(block).operations().iter().any(|&o| {
                opcode_of(context, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
            })
        {
            continue;
        }
        let predecessors = jump_predecessors(context, block, &options.forward);
        if predecessors.len() < options.min_predecessors {
            continue;
        }
        // All or none: a join left to cold predecessors can do worse than the original.
        if let Some(frequencies) = &frequencies
            && predecessors
                .iter()
                .any(|(predecessor, _)| frequencies.frequency(*predecessor) < options.min_frequency)
        {
            continue;
        }
        if !self_contained(context, block) || !clonable(context, block) {
            continue;
        }
        for (predecessor, values) in &predecessors {
            copy_into(context, block, *predecessor, values);
        }
        if context.block(block).incoming().is_empty() {
            empty_block(context, block);
            removed.insert(block);
        }
    }
    context.remove_blocks(function.body, &removed);
}
