//! `hoist_edge_moves` (Python `scheduler/edge_moves.py`): hoist the moves out of split edge
//! blocks into the conditional branch's block, after register allocation. An indirect branch's
//! edge blocks qualify together where several hold the same moves (`hoist_indirect`).
use crate::hash::{HashMap, HashSet};
use std::cmp::Reverse;
use std::collections::{BinaryHeap, VecDeque};

use crate::ir::{BlockId, EdgeId, OpId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::regalloc::support::DEFAULT_MAX_FREQUENCY;
use crate::regalloc::support::assigned_register;
use crate::scheduler::adjacency::{adjacent, requested_pairs};
use crate::scheduler::normal::clobbered_register_units;
use crate::x86::access::{owner_of, value_of_operand};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::ControlFlow;
use crate::x86::operands::PropValue;
use crate::x86::registers::RegisterUnits;

pub type Adjacency<'a> = Option<&'a dyn Fn(&Context, OperationId, OperationId) -> bool>;

/// B has to run at least this share of what P's other successors run together.
const MIN_SHARE: f64 = 1.0 / 3.0;

fn all_units() -> RegisterUnits {
    let mut units = RegisterUnits::EMPTY;
    for limb in units.0.iter_mut() {
        *limb = u64::MAX;
    }
    units
}

fn and(a: RegisterUnits, b: RegisterUnits) -> RegisterUnits {
    let mut result = a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x &= y;
    }
    result
}

fn xor(a: RegisterUnits, b: RegisterUnits) -> RegisterUnits {
    let mut result = a;
    for (x, y) in result.0.iter_mut().zip(&b.0) {
        *x ^= y;
    }
    result
}

fn units(cx: &Context, value: ValueId) -> RegisterUnits {
    assigned_register(cx, value).map_or(RegisterUnits::EMPTY, |r| r.units())
}

/// The units live before `operation` given those live after it (`mir/registers.py:step_backward`).
pub fn step_backward(
    cx: &Context,
    operation: OperationId,
    mut live: RegisterUnits,
) -> RegisterUnits {
    for &result in cx.operation(operation).results() {
        if let Some(register) = assigned_register(cx, result) {
            live = live.without(&register.units());
        }
    }
    if cx.has_trait(operation, &Trait::Clobbers)
        && let Some(PropValue::Clobbers(clobbers)) = property(cx, operation, "clobbers")
    {
        live = live.without(clobbers);
    }
    for &operand in cx.operation(operation).operands() {
        if let Some(register) = assigned_register(cx, value_of_operand(cx, operand)) {
            live.insert(&register.units());
        }
    }
    live
}

#[derive(Clone, Copy)]
struct Transfer {
    generated: RegisterUnits,
    preserved: RegisterUnits,
}

fn register_transfer(cx: &Context, block: BlockId) -> Transfer {
    let mut generated = RegisterUnits::EMPTY;
    for &edge in cx.block(block).outgoing() {
        for &operand in cx.edge(edge).operands() {
            let value = value_of_operand(cx, operand);
            if !is_arbitrary(cx, value) {
                generated.insert(&units(cx, value));
            }
        }
    }
    let mut preserved = all_units();
    for &operation in cx.block(block).operations().iter().rev() {
        generated = step_backward(cx, operation, generated);
        preserved = step_backward(cx, operation, preserved);
    }
    for &argument in cx.block(block).arguments() {
        let u = units(cx, argument);
        generated = generated.without(&u);
        preserved = preserved.without(&u);
    }
    Transfer {
        generated,
        preserved,
    }
}

/// Compute initial register liveness, including closed loops.
fn live_in_units(
    cx: &Context,
    blocks: &[BlockId],
    transfers: &HashMap<BlockId, Transfer>,
) -> HashMap<BlockId, RegisterUnits> {
    let mut live_in: HashMap<BlockId, RegisterUnits> =
        blocks.iter().map(|&b| (b, RegisterUnits::EMPTY)).collect();
    solve_live_in(
        cx,
        transfers,
        &mut live_in,
        blocks.iter().rev().copied().collect(),
    );
    live_in
}

fn solve_live_in(
    cx: &Context,
    transfers: &HashMap<BlockId, Transfer>,
    live_in: &mut HashMap<BlockId, RegisterUnits>,
    mut pending: VecDeque<BlockId>,
) {
    let mut queued: HashSet<BlockId> = pending.iter().copied().collect();
    while let Some(block) = pending.pop_front() {
        queued.remove(&block);
        let mut live = RegisterUnits::EMPTY;
        for &edge in cx.block(block).outgoing() {
            live.insert(&live_in[&cx.edge(edge).dest]);
        }
        let transfer = transfers[&block];
        let mut result = and(live, transfer.preserved);
        result.insert(&transfer.generated);
        if result == live_in[&block] {
            continue;
        }
        live_in.insert(block, result);
        for &edge in cx.block(block).incoming() {
            let predecessor = cx.edge(edge).source;
            if queued.insert(predecessor) {
                pending.push_back(predecessor);
            }
        }
    }
}

/// Clear and recompute the bits that can depend on a changed transfer; return the blocks whose
/// live-in units may have changed.
fn refresh_live_in(
    cx: &Context,
    changed: &[BlockId],
    transfers: &mut HashMap<BlockId, Transfer>,
    live_in: &mut HashMap<BlockId, RegisterUnits>,
) -> Vec<BlockId> {
    let mut dirty: HashMap<BlockId, RegisterUnits> = HashMap::default();
    // The blocks of `dirty` in the order they were first made dirty.
    let mut dirty_order: Vec<BlockId> = Vec::new();
    let mut pending: VecDeque<(BlockId, RegisterUnits)> = VecDeque::new();
    for &block in changed {
        let old = transfers[&block];
        let new = register_transfer(cx, block);
        transfers.insert(block, new);
        let mut units = xor(old.generated, new.generated);
        units.insert(&xor(old.preserved, new.preserved));
        if !units.is_empty() {
            pending.push_back((block, units));
        }
    }
    while let Some((block, units)) = pending.pop_front() {
        let previous = dirty.get(&block).copied().unwrap_or(RegisterUnits::EMPTY);
        let units = units.without(&previous);
        if units.is_empty() {
            continue;
        }
        if !dirty.contains_key(&block) {
            dirty_order.push(block);
        }
        let mut now = previous;
        now.insert(&units);
        dirty.insert(block, now);
        let live = live_in[&block].without(&units);
        live_in.insert(block, live);
        for &edge in cx.block(block).incoming() {
            let predecessor = cx.edge(edge).source;
            let transfer = transfers[&predecessor];
            let affected = and(units, transfer.preserved).without(&transfer.generated);
            if !affected.is_empty() {
                pending.push_back((predecessor, affected));
            }
        }
    }
    // A cycle can otherwise keep a bit live after its final use is removed. Unaffected bits still
    // have their original least fixed point.
    solve_live_in(
        cx,
        transfers,
        live_in,
        dirty_order.iter().copied().collect(),
    );
    dirty_order
}

/// Whether everything in `block` but its jump reads and writes registers only.
fn movable(cx: &Context, block: BlockId) -> bool {
    let operations = cx.block(block).operations();
    if operations.is_empty() || cx.block(block).properties.no_edge_hoist {
        return false;
    }
    let terminator = *operations.last().unwrap();
    match opcode_of(cx, terminator) {
        Some(opcode) if opcode.info().control_flow == ControlFlow::Jump => {}
        _ => return false,
    }
    let moved = &operations[..operations.len() - 1];
    if moved.is_empty() {
        return false;
    }
    for &operation in moved {
        if cx.has_trait(operation, &Trait::Unscheduled) || cx.has_trait(operation, &Trait::Clobbers)
        {
            return false;
        }
        for &operand in cx.operation(operation).operands() {
            if matches!(cx.value(value_of_operand(cx, operand)).ty, Type::State) {
                return false;
            }
        }
        for &result in cx.operation(operation).results() {
            if matches!(cx.value(result).ty, Type::State) {
                return false;
            }
            // An uncommitted `arbitrary` has no register; it moves with its reader, which is in
            // this block.
            if assigned_register(cx, result).is_none()
                && !crate::mir::state::is_arbitrary(cx, result)
            {
                return false;
            }
        }
    }
    true
}

/// In front of what sets the branch's flags, where the moves allow it; else the branch.
fn insertion_point(
    cx: &Context,
    block: BlockId,
    branch: OperationId,
    read: &[ValueId],
    written: RegisterUnits,
) -> OperationId {
    let Some(&first) = cx.operation(branch).operands().first() else {
        return branch;
    };
    let Some(producer) = owner_of(cx, value_of_operand(cx, first)) else {
        return branch;
    };
    if cx.operation(producer).block != Some(block) {
        return branch;
    }
    let operations = cx.block(block).operations();
    let start = operations.iter().position(|&o| o == producer).unwrap();
    let end = operations.iter().position(|&o| o == branch).unwrap();
    let between = &operations[start + 1..end];
    if between.iter().any(|&op| !cx.has_trait(op, &Trait::NoCode)) {
        return branch;
    }
    if read
        .iter()
        .any(|&v| matches!(cx.value(v).owner, ValueProducer::Operation(o) if between.contains(&o)))
    {
        return branch;
    }
    if read
        .iter()
        .any(|v| cx.operation(producer).results().contains(v))
    {
        return branch;
    }
    if clobbered_register_units(cx, producer).intersects(&written) {
        return branch;
    }
    for &operand in cx.operation(producer).operands() {
        if units(cx, value_of_operand(cx, operand)).intersects(&written) {
            return branch;
        }
    }
    for &result in cx.operation(producer).results() {
        if units(cx, result).intersects(&written) {
            return branch;
        }
    }
    producer
}

/// Whether every use of `value` is an operand in `block` or on one of its outgoing edges.
fn reads_only_in(cx: &Context, value: ValueId, block: BlockId) -> bool {
    let uses = cx.value(value).uses();
    !uses.is_empty()
        && uses.iter().all(|&u| match cx.operand(u).owner {
            OperandOwner::Operation(o) => cx.operation(o).block == Some(block),
            OperandOwner::Edge(e) => cx.edge(e).source == block,
        })
}

/// Move the constants in front of a conditional branch that only one successor reads into that
/// successor, where it ends in a jump, has no other predecessor and runs too rarely for `hoist()`
/// to take its moves back: every other path then no longer computes them (Python
/// `_sink_constants`).
fn sink_constants(
    cx: &mut Context,
    blocks: &[BlockId],
    frequencies: &crate::graph::block_frequency::BlockFrequencyInfo<BlockId>,
) {
    for &block in blocks {
        if cx.block(block).incoming().len() != 1
            || cx.block(block).operations().is_empty()
            || cx.block(block).properties.no_edge_hoist
        {
            continue;
        }
        let terminator = *cx.block(block).operations().last().unwrap();
        match opcode_of(cx, terminator) {
            Some(opcode) if opcode.info().control_flow == ControlFlow::Jump => {}
            _ => continue,
        }
        let edge = cx.block(block).incoming()[0];
        let predecessor = cx.edge(edge).source;
        if predecessor == block {
            continue;
        }
        let branch = cx.block(predecessor).terminator().expect("a terminator");
        match opcode_of(cx, branch) {
            Some(opcode) if opcode.info().control_flow == ControlFlow::Conditional => {}
            _ => continue,
        }
        let others: Vec<EdgeId> = cx
            .block(predecessor)
            .outgoing()
            .iter()
            .copied()
            .filter(|&o| o != edge)
            .collect();
        if others.is_empty() || others.iter().any(|&o| cx.edge(o).dest == block) {
            continue;
        }
        let other_weight =
            crate::graph::block_frequency::py_sum(others.iter().map(|&other| {
                frequencies.scaled_weight(cx.edge(other).dest, DEFAULT_MAX_FREQUENCY)
            }));
        if frequencies.scaled_weight(block, DEFAULT_MAX_FREQUENCY) >= MIN_SHARE * other_weight {
            continue;
        }
        let mut position = 0;
        let operations = cx.block(predecessor).operations().to_vec();
        for &operation in &operations[..operations.len() - 1] {
            if !cx.operation(operation).operands().is_empty()
                || cx.operation(operation).results().len() != 1
                || [
                    Trait::Unscheduled,
                    Trait::NoCode,
                    Trait::Distinct,
                    Trait::Keep,
                    Trait::Clobbers,
                ]
                .iter()
                .any(|t| cx.has_trait(operation, t))
            {
                continue;
            }
            let result = cx.operation(operation).results()[0];
            if matches!(cx.value(result).ty, Type::State)
                || assigned_register(cx, result).is_none()
                || !reads_only_in(cx, result, block)
            {
                continue;
            }
            cx.move_operation(operation, block, position);
            position += 1;
        }
    }
}

/// What hoisting a block changed: the blocks whose transfers did, and the values its moves and
/// edge read, whose uses did (Python's `_Hoisted`).
struct Hoisted {
    changed: Vec<BlockId>,
    read: Vec<ValueId>,
}

/// The block that `block` is entered from only, where that ends in a conditional branch.
fn conditional_source(cx: &Context, block: BlockId) -> Option<BlockId> {
    let &[edge] = cx.block(block).incoming() else {
        return None;
    };
    let predecessor = cx.edge(edge).source;
    let branch = cx.block(predecessor).terminator().expect("a terminator");
    opcode_of(cx, branch)
        .is_some_and(|opcode| opcode.info().control_flow == ControlFlow::Conditional)
        .then_some(predecessor)
}

/// The blocks [`hoist`] may hoist, and which of them to look at next (Python's `_Candidates`).
///
/// The first block in function order that can be hoisted is, until there is none. Trying all again
/// after each would take time quadratic in the function; a block that failed can only succeed once
/// something it was judged by changed: itself, its predecessor, the registers live into the
/// predecessor's other successors, or the uses of its arguments. Hoisting makes no block a
/// candidate that was none: it only adds to blocks that end in a conditional branch, and what it
/// drops from others are moves as the candidates have them.
struct Candidates {
    blocks: Vec<BlockId>,
    dependents: HashMap<BlockId, Vec<usize>>,
    queue: BinaryHeap<Reverse<usize>>,
    queued: Vec<bool>,
}
impl Candidates {
    fn new(cx: &Context, blocks: &[BlockId]) -> Self {
        let mut candidates = Candidates {
            blocks: Vec::new(),
            dependents: HashMap::default(),
            queue: BinaryHeap::new(),
            queued: Vec::new(),
        };
        for &block in blocks {
            let Some(predecessor) = conditional_source(cx, block) else {
                continue;
            };
            if !movable(cx, block) {
                continue;
            }
            let index = candidates.blocks.len();
            candidates.blocks.push(block);
            let mut judged_by = vec![block, predecessor];
            for &edge in cx.block(predecessor).outgoing() {
                judged_by.push(cx.edge(edge).dest);
            }
            for other in judged_by {
                let dependents = candidates.dependents.entry(other).or_default();
                if dependents.last() != Some(&index) {
                    dependents.push(index);
                }
            }
        }
        candidates.queue_all();
        candidates
    }
    fn queue_all(&mut self) {
        self.queue = (0..self.blocks.len()).map(Reverse).collect();
        self.queued = vec![true; self.blocks.len()];
    }
    fn next(&mut self) -> Option<BlockId> {
        let Reverse(index) = self.queue.pop()?;
        self.queued[index] = false;
        Some(self.blocks[index])
    }
    fn touch(&mut self, blocks: impl IntoIterator<Item = BlockId>) {
        for block in blocks {
            for &index in self.dependents.get(&block).into_iter().flatten() {
                if !std::mem::replace(&mut self.queued[index], true) {
                    self.queue.push(Reverse(index));
                }
            }
        }
    }
}

/// Hoist the moves of `block` if it qualifies.
fn hoist(
    cx: &mut Context,
    block: BlockId,
    frequencies: &crate::graph::block_frequency::BlockFrequencyInfo<BlockId>,
    live_in: &HashMap<BlockId, RegisterUnits>,
    adjacency: Adjacency,
    no_speculation: &[OpId],
) -> Option<Hoisted> {
    let predecessor = conditional_source(cx, block)?;
    if !movable(cx, block) {
        return None;
    }
    let edge: EdgeId = cx.block(block).incoming()[0];
    let branch = cx.block(predecessor).terminator().expect("a terminator");
    let others: Vec<EdgeId> = cx
        .block(predecessor)
        .outgoing()
        .iter()
        .copied()
        .filter(|&o| o != edge)
        .collect();
    if others.is_empty() || others.iter().any(|&o| cx.edge(o).dest == block) {
        return None;
    }
    let other_weight = crate::graph::block_frequency::py_sum(
        others
            .iter()
            .map(|&other| frequencies.scaled_weight(cx.edge(other).dest, DEFAULT_MAX_FREQUENCY)),
    );
    if frequencies.scaled_weight(block, DEFAULT_MAX_FREQUENCY) < MIN_SHARE * other_weight {
        return None;
    }

    let mut blocked = RegisterUnits::EMPTY;
    for &operand in cx.operation(branch).operands() {
        blocked.insert(&units(cx, value_of_operand(cx, operand)));
    }
    for &other in &others {
        blocked.insert(&live_in[&cx.edge(other).dest]);
        for &operand in cx.edge(other).operands() {
            let value = value_of_operand(cx, operand);
            if !is_arbitrary(cx, value) {
                blocked.insert(&units(cx, value));
            }
        }
    }
    let all = cx.block(block).operations();
    let operations: Vec<OperationId> = all[..all.len() - 1].to_vec();
    let mut written = RegisterUnits::EMPTY;
    for &operation in &operations {
        for &result in cx.operation(operation).results() {
            written.insert(&units(cx, result));
        }
    }
    let arguments: Vec<ValueId> = cx.block(block).arguments().to_vec();
    let edge_values: Vec<ValueId> = cx
        .edge(edge)
        .operands()
        .iter()
        .map(|&o| value_of_operand(cx, o))
        .collect();
    assert_eq!(arguments.len(), edge_values.len());
    for (&argument, &value) in arguments.iter().zip(&edge_values) {
        let escapes = cx
            .value(argument)
            .uses()
            .iter()
            .any(|&u| match cx.operand(u).owner {
                OperandOwner::Operation(o) => !operations.contains(&o),
                OperandOwner::Edge(_) => true,
            });
        if escapes {
            blocked.insert(&units(cx, value));
        }
    }
    if written.intersects(&blocked) {
        return None;
    }

    let passed: HashMap<ValueId, ValueId> = arguments
        .iter()
        .copied()
        .zip(edge_values.iter().copied())
        .collect();
    if !no_speculation.is_empty() && speculates(cx, block, &others, no_speculation) {
        return None;
    }
    let mut read: Vec<ValueId> = Vec::new();
    for &operation in &operations {
        for &operand in cx.operation(operation).operands() {
            let value = value_of_operand(cx, operand);
            read.push(*passed.get(&value).unwrap_or(&value));
        }
    }
    let before = insertion_point(cx, predecessor, branch, &read, written);
    if before == branch
        && let Some(policy) = adjacency
    {
        let list = cx.block(predecessor).operations().to_vec();
        if requested_pairs(cx, &list, policy)
            .into_iter()
            .any(|(first, second)| second == branch && adjacent(cx, &list, first, second))
        {
            return None;
        }
    }
    for &operation in &operations {
        for operand in cx.operation(operation).operands().to_vec() {
            let value = value_of_operand(cx, operand);
            if let Some(&replacement) = passed.get(&value) {
                cx.set_operand(operand, Some(replacement));
            }
        }
        let index = cx
            .block(predecessor)
            .operations()
            .iter()
            .position(|&o| o == before)
            .unwrap();
        cx.move_operation(operation, predecessor, index);
    }
    for &argument in arguments.iter().rev() {
        if cx.value(argument).uses().is_empty() {
            cx.remove_block_argument(argument);
        }
    }
    let destinations: Vec<BlockId> = others.iter().map(|&o| cx.edge(o).dest).collect();
    let merged = merge_duplicates(cx, &operations, &destinations);
    let mut changed = vec![predecessor, block];
    changed.extend(merged);
    read.extend(edge_values);
    Some(Hoisted { changed, read })
}

/// One move of an edge block, as `move_key` compares it: the operation, its operands (block
/// arguments as what the edge passes) and its result registers.
type MoveKey = Vec<(
    OperationId,
    Vec<ValueId>,
    Vec<crate::x86::registers::Register>,
)>;

/// What makes the moves of an edge block the same as another's (Python's `_move_key`); None for
/// what cannot be compared.
fn move_key(
    cx: &Context,
    operations: &[OperationId],
    passed: &HashMap<ValueId, ValueId>,
) -> Option<MoveKey> {
    let mut key = Vec::new();
    for &operation in operations {
        if cx.has_trait(operation, &Trait::Distinct) {
            return None;
        }
        let operands = operand_list(cx, operation)
            .into_iter()
            .map(|value| *passed.get(&value).unwrap_or(&value))
            .collect();
        let registers = cx
            .operation(operation)
            .results()
            .iter()
            .map(|&result| assigned_register(cx, result))
            .collect::<Option<Vec<_>>>()?;
        key.push((operation, operands, registers));
    }
    Some(key)
}

fn same_moves(cx: &Context, a: &MoveKey, b: &MoveKey) -> bool {
    a.len() == b.len()
        && a.iter().zip(b).all(|((x, xo, xr), (y, yo, yr))| {
            cx.operation(*x).name == cx.operation(*y).name
                && cx.properties::<OperationProperties>(*x)
                    == cx.properties::<OperationProperties>(*y)
                && xo == yo
                && xr == yr
        })
}

/// The block arguments of `block` mapped to what its one incoming edge passes.
fn passed_values(cx: &Context, block: BlockId, edge: EdgeId) -> HashMap<ValueId, ValueId> {
    let arguments = cx.block(block).arguments();
    let operands = cx.edge(edge).operands();
    assert_eq!(arguments.len(), operands.len());
    arguments
        .iter()
        .zip(operands)
        .map(|(&argument, &operand)| (argument, value_of_operand(cx, operand)))
        .collect()
}

/// The prefix through the last expensive operation must already run on every
/// other path. Compare operands as they will appear to `merge_duplicates`.
fn speculates(cx: &Context, block: BlockId, others: &[EdgeId], no_speculation: &[OpId]) -> bool {
    let operations = cx.block(block).operations();
    let Some(i) = operations[..operations.len() - 1]
        .iter()
        .rposition(|&op| no_speculation.contains(&cx.opcode(op)))
    else {
        return false;
    };
    let passed = passed_values(cx, block, cx.block(block).incoming()[0]);
    let Some(key) = move_key(cx, &operations[..=i], &passed) else {
        return true;
    };
    others.iter().any(|&edge| {
        let dest = cx.block(cx.edge(edge).dest);
        dest.incoming().len() != 1
            || dest
                .operations()
                .get(..=i)
                .and_then(|prefix| move_key(cx, prefix, &HashMap::default()))
                .is_none_or(|other| !same_moves(cx, &key, &other))
    })
}

/// Hoist the moves that the edge blocks of an indirect branch repeat (Python's
/// `_hoist_indirect`): where several edge blocks of a jump table copy the same values into the
/// same registers, one copy goes in front of the branch and the blocks are left empty. The
/// blocks with the copy must run at least a third as often as the other successors, as for a
/// conditional branch. Returns the blocks whose transfers changed.
fn hoist_indirect(
    cx: &mut Context,
    blocks: &[BlockId],
    frequencies: &crate::graph::block_frequency::BlockFrequencyInfo<BlockId>,
    live_in: &HashMap<BlockId, RegisterUnits>,
    no_speculation: &[OpId],
) -> Option<Vec<BlockId>> {
    let weight_of = |block: BlockId| frequencies.scaled_weight(block, DEFAULT_MAX_FREQUENCY);
    for &predecessor in blocks {
        let Some(branch) = cx.block(predecessor).terminator() else {
            continue;
        };
        match opcode_of(cx, branch) {
            Some(opcode) if opcode.info().control_flow == ControlFlow::Indirect => {}
            _ => continue,
        }
        let mut groups: Vec<(MoveKey, Vec<BlockId>)> = Vec::new();
        for &edge in cx.block(predecessor).outgoing() {
            let block = cx.edge(edge).dest;
            if cx.block(block).incoming().len() != 1 || block == predecessor || !movable(cx, block)
            {
                continue;
            }
            let passed = passed_values(cx, block, edge);
            let all = cx.block(block).operations();
            let Some(key) = move_key(cx, &all[..all.len() - 1], &passed) else {
                continue;
            };
            match groups
                .iter_mut()
                .find(|(known, _)| same_moves(cx, known, &key))
            {
                Some((_, members)) => members.push(block),
                None => groups.push((key, vec![block])),
            }
        }
        // The most frequent group, the larger on a tie, the first on a full tie (Python's max).
        let mut best: Option<(f64, usize, &Vec<BlockId>)> = None;
        for (_, members) in &groups {
            let weight =
                crate::graph::block_frequency::py_sum(members.iter().map(|&b| weight_of(b)));
            let better = match best {
                None => true,
                Some((w, n, _)) => weight > w || (weight == w && members.len() > n),
            };
            if better {
                best = Some((weight, members.len(), members));
            }
        }
        let Some((weight, _, group)) = best else {
            continue;
        };
        if group.len() < 2 {
            continue;
        }
        let group = group.clone();
        let others: Vec<EdgeId> = cx
            .block(predecessor)
            .outgoing()
            .iter()
            .copied()
            .filter(|&o| !group.contains(&cx.edge(o).dest))
            .collect();
        let other_weight = crate::graph::block_frequency::py_sum(
            others.iter().map(|&other| weight_of(cx.edge(other).dest)),
        );
        if weight < MIN_SHARE * other_weight {
            continue;
        }
        let first = group[0];
        if !others.is_empty()
            && !no_speculation.is_empty()
            && speculates(cx, first, &others, no_speculation)
        {
            continue;
        }
        let all = cx.block(first).operations();
        let operations: Vec<OperationId> = all[..all.len() - 1].to_vec();
        let mut written = RegisterUnits::EMPTY;
        for &operation in &operations {
            for &result in cx.operation(operation).results() {
                written.insert(&units(cx, result));
            }
        }
        let mut blocked = RegisterUnits::EMPTY;
        for &operand in cx.operation(branch).operands() {
            blocked.insert(&units(cx, value_of_operand(cx, operand)));
        }
        for &other in &others {
            blocked.insert(&live_in[&cx.edge(other).dest]);
            for &operand in cx.edge(other).operands() {
                let value = value_of_operand(cx, operand);
                if !is_arbitrary(cx, value) {
                    blocked.insert(&units(cx, value));
                }
            }
        }
        for &block in &group {
            let edge = cx.block(block).incoming()[0];
            let all = cx.block(block).operations();
            let moved: Vec<OperationId> = all[..all.len() - 1].to_vec();
            let arguments = cx.block(block).arguments().to_vec();
            for (&argument, &operand) in arguments.iter().zip(cx.edge(edge).operands()) {
                let escapes =
                    cx.value(argument)
                        .uses()
                        .iter()
                        .any(|&u| match cx.operand(u).owner {
                            OperandOwner::Operation(o) => !moved.contains(&o),
                            OperandOwner::Edge(_) => true,
                        });
                if escapes {
                    blocked.insert(&units(cx, value_of_operand(cx, operand)));
                }
            }
            // What the edge passes on besides the moves' results has to survive them.
            let out = cx.block(block).outgoing()[0];
            for &operand in cx.edge(out).operands() {
                let value = value_of_operand(cx, operand);
                let from_moves = matches!(
                    cx.value(value).owner,
                    ValueProducer::Operation(o) if moved.contains(&o)
                );
                if !from_moves && !is_arbitrary(cx, value) {
                    blocked.insert(&units(cx, value));
                }
            }
        }
        if written.intersects(&blocked) {
            continue;
        }

        for &block in &group {
            let edge = cx.block(block).incoming()[0];
            let passed = passed_values(cx, block, edge);
            let all = cx.block(block).operations();
            for &operation in &all[..all.len() - 1].to_vec() {
                for operand in cx.operation(operation).operands().to_vec() {
                    let value = value_of_operand(cx, operand);
                    if matches!(cx.value(value).owner, ValueProducer::Block(b) if b == block) {
                        cx.set_operand(operand, Some(passed[&value]));
                    }
                }
            }
        }
        let start = cx
            .block(predecessor)
            .operations()
            .iter()
            .position(|&o| o == branch)
            .unwrap();
        for (index, &operation) in (start..).zip(&operations) {
            cx.move_operation(operation, predecessor, index);
        }
        for &block in &group[1..] {
            let all = cx.block(block).operations();
            let twins: Vec<OperationId> = all[..all.len() - 1].to_vec();
            assert_eq!(twins.len(), operations.len());
            for (&operation, &kept) in twins.iter().zip(&operations) {
                let results = cx.operation(operation).results().to_vec();
                let kept_results = cx.operation(kept).results().to_vec();
                assert_eq!(results.len(), kept_results.len());
                for (&result, &kept) in results.iter().zip(&kept_results) {
                    cx.replace_uses_with(result, Some(kept));
                }
                cx.invalidate_operation(operation);
            }
        }
        for &block in &group {
            for argument in cx.block(block).arguments().to_vec().into_iter().rev() {
                if cx.value(argument).uses().is_empty() {
                    cx.remove_block_argument(argument);
                }
            }
        }
        let destinations: Vec<BlockId> = others.iter().map(|&o| cx.edge(o).dest).collect();
        let merged = merge_duplicates(cx, &operations, &destinations);
        let mut changed = vec![predecessor];
        changed.extend(group);
        changed.extend(merged);
        return Some(changed);
    }
    None
}

/// Drop what repeats a hoisted move at the top of another successor; returns changed blocks.
fn merge_duplicates(cx: &mut Context, moves: &[OperationId], blocks: &[BlockId]) -> Vec<BlockId> {
    let mut kept: Vec<OperationId> = Vec::new();
    let mut later = RegisterUnits::EMPTY;
    for &mv in moves.iter().rev() {
        let mut u = RegisterUnits::EMPTY;
        for &result in cx.operation(mv).results() {
            u.insert(&units(cx, result));
        }
        if !u.intersects(&later) {
            kept.push(mv);
        }
        later.insert(&u);
        later.insert(&clobbered_register_units(cx, mv));
    }
    let moves = kept;
    let mut changed: Vec<BlockId> = Vec::new();
    for &block in blocks {
        if cx.block(block).incoming().len() != 1 {
            continue;
        }
        let mut written = RegisterUnits::EMPTY;
        let all = cx.block(block).operations();
        let snapshot: Vec<OperationId> = all[..all.len().saturating_sub(1)].to_vec();
        for operation in snapshot {
            let twin = moves.iter().copied().find(|&mv| {
                cx.operation(mv).name == cx.operation(operation).name
                    && !cx.has_trait(mv, &Trait::Distinct)
                    && cx.properties::<OperationProperties>(mv)
                        == cx.properties::<OperationProperties>(operation)
                    && cx.operation(mv).results().len() == 1
                    && cx.operation(operation).results().len() == 1
                    && operand_list(cx, mv) == operand_list(cx, operation)
                    && assigned_register(cx, cx.operation(mv).results()[0])
                        == assigned_register(cx, cx.operation(operation).results()[0])
            });
            let u = if cx.operation(operation).results().len() == 1 {
                units(cx, cx.operation(operation).results()[0])
            } else {
                RegisterUnits::EMPTY
            };
            if let Some(twin) = twin
                && !written.intersects(&u)
            {
                let old = cx.operation(operation).results()[0];
                let new = cx.operation(twin).results()[0];
                cx.replace_uses_with(old, Some(new));
                cx.invalidate_operation(operation);
                if !changed.contains(&block) {
                    changed.push(block);
                }
                continue;
            }
            for &result in cx.operation(operation).results() {
                written.insert(&units(cx, result));
            }
            written.insert(&clobbered_register_units(cx, operation));
        }
    }
    changed
}

fn operand_list(cx: &Context, operation: OperationId) -> Vec<ValueId> {
    cx.operation(operation)
        .operands()
        .iter()
        .map(|&o| value_of_operand(cx, o))
        .collect()
}

/// `adjacency`: the macro-fusion policy when the CPU fuses (Python's `should_schedule_adjacent`).
pub fn hoist_edge_moves(
    cx: &mut Context,
    function: &MIFunction,
    adjacency: Adjacency,
    no_speculation: &[OpId],
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    function.entry(cx).ok_or("a function without blocks")?;
    let frequencies = am.get_analysis((cx, function), crate::mir::analyses::frequencies);
    let blocks: Vec<BlockId> = function.blocks(cx).to_vec();
    sink_constants(cx, &blocks, &frequencies);
    let mut transfers: HashMap<BlockId, Transfer> = blocks
        .iter()
        .map(|&b| (b, register_transfer(cx, b)))
        .collect();
    let mut live_in = live_in_units(cx, &blocks, &transfers);
    let mut candidates = Candidates::new(cx, &blocks);
    loop {
        while let Some(block) = candidates.next() {
            let Some(hoisted) = hoist(cx, block, &frequencies, &live_in, adjacency, no_speculation)
            else {
                continue;
            };
            let refreshed = refresh_live_in(cx, &hoisted.changed, &mut transfers, &mut live_in);
            candidates.touch(hoisted.changed);
            candidates.touch(refreshed);
            candidates.touch(hoisted.read.into_iter().filter_map(
                |value| match cx.value(value).owner {
                    ValueProducer::Block(owner) => Some(owner),
                    ValueProducer::Operation(_) => None,
                },
            ));
        }
        let Some(changed) = hoist_indirect(cx, &blocks, &frequencies, &live_in, no_speculation)
        else {
            break;
        };
        refresh_live_in(cx, &changed, &mut transfers, &mut live_in);
        candidates.queue_all();
    }
    // A hoisted `arbitrary` that the edge it stays on reads needs one there.
    crate::regalloc::support::localize_unallocated_arbitrary(cx, function);
    Ok(())
}

#[test]
fn insertion_around_clobbers() {
    use crate::x86::registers::{R_RBX, R_RCX};
    // The insertion test needs only a producer followed by an operation
    // whose first operand reads its result.
    let source = "declare i64 @g()
    define i64 @f() {
      %x = notail call i64 @g()
      %y = add i64 %x, 3
      ret i64 %y
    }";
    let mut options = crate::driver::Options::default();
    options.selection.stop_after = Some("regalloc".into());
    let text = crate::driver::compile_llvm(source, &options).unwrap();
    let m = crate::mir_parse::parse_file(&text).unwrap();
    let cx = &m.contexts[0];
    let block = m.functions[0].entry(cx).unwrap();
    let [_, call, user, _] = *cx.block(block).operations() else {
        panic!("{text:?}")
    };
    assert_eq!(insertion_point(cx, block, user, &[], R_RCX.units()), user);
    assert_eq!(insertion_point(cx, block, user, &[], R_RBX.units()), call);
}

#[test]
fn expensive_prefix_needs_every_path() {
    // Treat MOV as expensive. Only the left source comes through an edge argument.
    for (source, expected) in [("%a", [1, 0, 0]), ("%b", [0, 1, 1])] {
        let text = r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"
x = import x86
func @moves scheduled registers_assigned {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %flags:x.eflags = x.TEST32rr %a:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
    x.JCC_1 [$x.equal] %flags:x.eflags
    > ^left %s, %a
    > ^right %s
  ^left(%sl:state, %x:x.rdi):
    %l:x.rax = x.MOV64rr %x:x.gr64
    x.JMP_1
    > ^join %sl, %l
  ^right(%sr:state):
    %r:x.rax = x.MOV64rr %source:x.gr64
    x.JMP_1
    > ^join %sr, %r
  ^join(%sj:state, %v:x.rax):
    x.RET64
    > ^exit %sj, %v
    ^exit(%end:state, %res:x.rax):
}
"#
        .replace("%source", source);
        let mut module = crate::mir_parse::parse_file(text).unwrap();
        let cx = &mut module.contexts[0];
        let function = &module.functions[0];
        let [entry, left, right, ..] = *function.blocks(cx) else {
            unreachable!()
        };
        let opcode = cx.opcode(cx.block(left).operations()[0]);
        hoist_edge_moves(
            cx,
            function,
            None,
            &[opcode],
            &mut crate::passes::run::PassRunContext::default().analyses(),
        )
        .unwrap();
        let counts = [entry, left, right].map(|b| {
            cx.block(b)
                .operations()
                .iter()
                .filter(|&&op| cx.opcode(op) == opcode)
                .count()
        });
        assert_eq!(counts, expected);
    }
}
