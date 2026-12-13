//! Sharing frame storage between stack objects (Python `regalloc/stack_coloring.py`,
//! `regalloc/stack_lifetimes.py` and `regalloc/liveness_query.py`).
//!
//! Contents-SSA objects whose versions do not interfere share a color
//! ([`color_stack_objects`]); opaque objects with proven lifetime regions share one too, if none of
//! them starts where another may be live ([`color_lifetime_regions`]). Slots are indices into
//! `MIFunction::stack_objects`; a color reserves the maximum size and alignment of its members.
use crate::hash::{HashMap, HashSet};
use std::cmp::Reverse;

use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, FunctionProperty, MIFunction, StackModel, Type};
use crate::x86::access::value_block;

// ---- liveness_query

/// A fixed-size bit set (Python's unbounded integers used as bit sets).
#[derive(Clone)]
struct Bits(Vec<u64>);

impl Bits {
    fn new(count: usize) -> Self {
        Bits(vec![0; count.div_ceil(64).max(1)])
    }
    fn set(&mut self, index: usize) {
        self.0[index / 64] |= 1 << (index % 64);
    }
    fn clear(&mut self, index: usize) {
        self.0[index / 64] &= !(1 << (index % 64));
    }
    fn contains(&self, index: usize) -> bool {
        (self.0[index / 64] >> (index % 64)) & 1 != 0
    }
    fn is_empty(&self) -> bool {
        self.0.iter().all(|&w| w == 0)
    }
    fn is_subset(&self, other: &Bits) -> bool {
        self.0.iter().zip(&other.0).all(|(a, b)| a & !b == 0)
    }
    fn intersects(&self, other: &Bits) -> bool {
        self.0.iter().zip(&other.0).any(|(a, b)| a & b != 0)
    }
    fn or(&mut self, other: &Bits) {
        for (a, b) in self.0.iter_mut().zip(&other.0) {
            *a |= b;
        }
    }
    fn and(&mut self, other: &Bits) {
        for (a, b) in self.0.iter_mut().zip(&other.0) {
            *a &= b;
        }
    }
    fn and_not(&mut self, other: &Bits) {
        for (a, b) in self.0.iter_mut().zip(&other.0) {
            *a &= !b;
        }
    }
    /// The highest set bit plus one (Python's `bit_length`).
    fn bit_length(&self) -> usize {
        for (i, &w) in self.0.iter().enumerate().rev() {
            if w != 0 {
                return i * 64 + 64 - w.leading_zeros() as usize;
            }
        }
        0
    }
    /// Remove and return the lowest set bit.
    fn pop_lowest(&mut self) -> Option<usize> {
        for (i, w) in self.0.iter_mut().enumerate() {
            if *w != 0 {
                let bit = w.trailing_zeros() as usize;
                *w &= *w - 1;
                return Some(i * 64 + bit);
            }
        }
        None
    }
    /// The bits `low..=high`.
    /// Bits `low..=high`, set a word at a time.
    fn range(count: usize, low: usize, high: usize) -> Bits {
        let mut bits = Bits::new(count);
        let mut index = low;
        while index <= high {
            let (word, bit) = (index / 64, index % 64);
            let last = (high - index).min(63 - bit);
            // Bits `bit..=bit + last` of the word.
            bits.0[word] |= (u64::MAX >> (63 - last)) << bit;
            index += last + 1;
        }
        bits
    }
}

/// A use of a value: the block, and the operation, or None for an edge use after every
/// instruction of its source.
type Use = (BlockId, Option<OperationId>);

/// On-demand SSA liveness and interference, without enumerating live sets.
///
/// Caches only CFG structure: dominance, reachability without DFS backedges, and the backedge
/// targets reachable in that reduced graph. Queries inspect current uses and instruction order.
/// live_in is before block arguments; live_out includes edge operands after terminator results.
/// Interference includes definition writes, even unused ones, but not physical-register
/// clobbers, ties or early-clobber constraints.
pub struct SSALivenessQuery<'a> {
    cx: &'a Context,
    number: HashMap<BlockId, usize>,
    successors: Vec<Vec<usize>>,
    reduced: Vec<Bits>,
    back_targets: Vec<Bits>,
    dom: Option<DominatorTree<BlockId>>,
    count: usize,
}

impl<'a> SSALivenessQuery<'a> {
    pub fn new(cx: &'a Context, function: &MIFunction) -> Self {
        let blocks = function.blocks(cx);
        let dom = blocks.first().map(|&entry| {
            compute_dominator_tree(
                entry,
                |b| cx.predecessors_iter(b),
                |b| cx.successors_iter(b),
            )
        });
        let mut ordered: Vec<BlockId> =
            dom.as_ref().map(|d| d.preorder.clone()).unwrap_or_default();
        let seen: HashSet<BlockId> = ordered.iter().copied().collect();
        ordered.extend(blocks.iter().copied().filter(|b| !seen.contains(b)));
        let number: HashMap<BlockId, usize> =
            ordered.iter().enumerate().map(|(i, &b)| (b, i)).collect();
        let successors: Vec<Vec<usize>> = ordered
            .iter()
            .map(|&b| {
                cx.block(b)
                    .outgoing()
                    .iter()
                    .map(|&e| number[&cx.edge(e).dest])
                    .collect()
            })
            .collect();
        let count = ordered.len();
        let mut reduced = vec![Bits::new(count); count];
        let mut back_targets = vec![Bits::new(count); count];
        let mut colors = vec![0u8; count];
        let mut reduced_edges: Vec<Vec<usize>> = vec![Vec::new(); count];
        // Iterative DFS forest, including disconnected and irreducible cycles.
        for root in 0..count {
            if colors[root] != 0 {
                continue;
            }
            colors[root] = 1;
            let mut stack: Vec<(usize, usize)> = vec![(root, 0)];
            while let Some(&mut (node, ref mut next)) = stack.last_mut() {
                let successor = successors[node].get(*next).copied();
                if successor.is_some() {
                    *next += 1;
                }
                match successor {
                    None => {
                        let mut reach = Bits::new(count);
                        reach.set(node);
                        let mut targets = back_targets[node].clone();
                        for &child in &reduced_edges[node] {
                            reach.or(&reduced[child]);
                            targets.or(&back_targets[child]);
                        }
                        reduced[node] = reach;
                        back_targets[node] = targets;
                        colors[node] = 2;
                        stack.pop();
                    }
                    Some(successor) if colors[successor] == 1 => back_targets[node].set(successor),
                    Some(successor) => {
                        reduced_edges[node].push(successor);
                        if colors[successor] == 0 {
                            colors[successor] = 1;
                            stack.push((successor, 0));
                        }
                    }
                }
            }
        }
        Self {
            cx,
            number,
            successors,
            reduced,
            back_targets,
            dom,
            count,
        }
    }

    /// None marks an edge use, after every instruction in its source.
    fn uses(&self, value: ValueId) -> Vec<Use> {
        if is_arbitrary(self.cx, value) {
            return Vec::new();
        }
        let mut result = Vec::new();
        for &use_ in self.cx.value(value).uses() {
            match self.cx.operand(use_).owner {
                OperandOwner::Edge(edge) => result.push((self.cx.edge(edge).source, None)),
                OperandOwner::Operation(operation) => result.push((
                    crate::x86::access::block_of(self.cx, operation),
                    Some(operation),
                )),
            }
        }
        result
    }

    fn reaches(&self, value: ValueId, mut starts: Bits, uses: &[Use]) -> bool {
        let mut used = Bits::new(self.count);
        for (block, _) in uses {
            used.set(self.number[block]);
        }
        if used.is_empty() || starts.is_empty() {
            return false;
        }
        let definition = value_block(self.cx, value);
        let allowed = match &self.dom {
            Some(dom) if dom.is_reachable(definition) && starts.bit_length() <= dom.len() => {
                let info = dom.node(definition);
                // An old SSA instance cannot survive passing its definition again. Search only
                // its strict dominance subtree.
                if info.last > info.pre {
                    Bits::range(self.count, info.pre + 1, info.last)
                } else {
                    Bits::new(self.count)
                }
            }
            // Dominance is undefined for entry-unreachable components. Exact graph search still
            // works: stop at the definition.
            _ => return self.reaches_without(starts, &used, self.number[&definition]),
        };
        starts.and(&allowed);
        let mut visited = Bits::new(self.count);
        while let Some(index) = starts.pop_lowest() {
            let mut reach = self.reduced[index].clone();
            reach.and(&allowed);
            if reach.intersects(&used) {
                return true;
            }
            visited.or(&reach);
            starts.or(&self.back_targets[index]);
            starts.and(&allowed);
            starts.and_not(&visited);
        }
        false
    }

    fn reaches_without(&self, mut starts: Bits, used: &Bits, stop: usize) -> bool {
        let mut visited = Bits::new(self.count);
        visited.set(stop);
        starts.and_not(&visited);
        while let Some(index) = starts.pop_lowest() {
            let mut bit = Bits::new(self.count);
            bit.set(index);
            if bit.intersects(used) {
                return true;
            }
            visited.or(&bit);
            for &successor in &self.successors[index] {
                if (visited.0[successor / 64] >> (successor % 64)) & 1 == 0 {
                    starts.set(successor);
                }
            }
        }
        false
    }

    /// Is value needed before block's arguments are defined?
    pub fn live_in(&self, value: ValueId, block: BlockId) -> bool {
        let mut starts = Bits::new(self.count);
        starts.set(self.number[&block]);
        self.reaches(value, starts, &self.uses(value))
    }

    fn live_out_with(&self, value: ValueId, block: BlockId, uses: &[Use]) -> bool {
        if uses
            .iter()
            .any(|&(user, operation)| user == block && operation.is_none())
        {
            return true;
        }
        let mut starts = Bits::new(self.count);
        for &successor in &self.successors[self.number[&block]] {
            starts.set(successor);
        }
        self.reaches(value, starts, uses)
    }

    fn live_at(&self, value: ValueId, operation: OperationId, after: bool) -> bool {
        let block = crate::x86::access::block_of(self.cx, operation);
        let operations = self.cx.block(block).operations();
        let position = operations
            .iter()
            .position(|&o| o == operation)
            .expect("an operation of its block");
        if let ValueProducer::Operation(owner) = self.cx.value(value).owner
            && crate::x86::access::block_of(self.cx, owner) == block
        {
            let defined = operations
                .iter()
                .position(|&o| o == owner)
                .expect("an operation of its block");
            if defined > position || (defined == position && !after) {
                return false;
            }
        }
        let uses = self.uses(value);
        for &(user, instruction) in &uses {
            if user == block
                && let Some(instruction) = instruction
            {
                let used = operations
                    .iter()
                    .position(|&o| o == instruction)
                    .expect("an operation of its block");
                if used > position || (used == position && !after) {
                    return true;
                }
            }
        }
        self.live_out_with(value, block, &uses)
    }

    pub fn live_after(&self, value: ValueId, operation: OperationId) -> bool {
        self.live_at(value, operation, true)
    }

    /// Would sharing storage let a definition overwrite the other value?
    ///
    /// Equal values and ARBITRARY values do not interfere. Two definitions at the same point
    /// conflict, including otherwise unused results/arguments.
    pub fn interferes(&self, first: ValueId, second: ValueId) -> bool {
        if first == second || is_arbitrary(self.cx, first) || is_arbitrary(self.cx, second) {
            return false;
        }
        if self.cx.value(first).owner == self.cx.value(second).owner {
            return true;
        }
        self.live_at_definition(first, second) || self.live_at_definition(second, first)
    }

    fn live_at_definition(&self, value: ValueId, definition: ValueId) -> bool {
        match self.cx.value(definition).owner {
            ValueProducer::Block(block) => self.live_in(value, block),
            ValueProducer::Operation(operation) => self.live_after(value, operation),
        }
    }
}

// ---- stack_coloring

/// Slots sharing one offset; the color reserves the maximum size and alignment of its members.
#[derive(Clone, Debug)]
pub struct StackColor {
    pub objects: Vec<usize>,
    pub size_bytes: u64,
    pub alignment: u64,
    /// The blocks in which the contents of one of the objects are live ([`color_stack_objects`]).
    blocks: HashSet<BlockId>,
}

/// The colors and the color of each colored slot (an index into `colors`).
#[derive(Clone, Debug, Default)]
pub struct Coloring {
    pub colors: Vec<StackColor>,
    pub of: HashMap<usize, usize>,
}

fn eligible(function: &MIFunction, slot: usize, excluded: &HashSet<usize>) -> bool {
    let object = &function.stack_objects[slot];
    !excluded.contains(&slot)
        && object.does_not_escape
        && object.model == StackModel::ContentsSSA
        && object.incoming_offset.is_none()
        && object.outgoing_offset.is_none()
        && object.pushed.is_none()
        && object.size_bytes > 0
}

fn size_order(function: &MIFunction, slot: usize) -> (Reverse<u64>, Reverse<u64>) {
    let object = &function.stack_objects[slot];
    (Reverse(object.size_bytes), Reverse(object.alignment))
}

/// The blocks in which one of `values` is defined or live: values interfere only in a block that
/// both have.
fn live_blocks(cx: &Context, values: &[ValueId]) -> HashSet<BlockId> {
    let mut blocks: HashSet<BlockId> = HashSet::default();
    for &value in values {
        let mut seen: HashSet<BlockId> = HashSet::from_iter([value_block(cx, value)]);
        let mut pending: Vec<BlockId> = cx
            .value(value)
            .uses()
            .iter()
            .map(|&use_| match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => cx.edge(edge).source,
                OperandOwner::Operation(operation) => crate::x86::access::block_of(cx, operation),
            })
            .collect();
        while let Some(block) = pending.pop() {
            if seen.insert(block) {
                for &edge in cx.block(block).incoming() {
                    pending.push(cx.edge(edge).source);
                }
            }
        }
        blocks.extend(seen);
    }
    blocks
}

/// Greedily share storage, largest objects first; ties retain input order.
///
/// An object must fit with every member of a color, across all their contents versions. A color
/// reserves the maximum size/alignment of its members. Objects absent from the result must
/// receive their own storage. Requires scheduled contents SSA.
pub fn color_stack_objects(
    cx: &Context,
    function: &MIFunction,
    objects: &[usize],
    excluded: &HashSet<usize>,
) -> Result<Coloring, String> {
    let mut versions: Vec<(usize, Vec<ValueId>)> = objects
        .iter()
        .filter(|&&slot| eligible(function, slot, excluded))
        .map(|&slot| (slot, Vec::new()))
        .collect();
    if versions.len() < 2 {
        return Ok(Coloring::default());
    }
    if !function.properties.contains(&FunctionProperty::Scheduled) {
        return Err("Stack coloring requires scheduled contents SSA".into());
    }
    let index: HashMap<&[u8], usize> = versions
        .iter()
        .enumerate()
        .map(|(i, (slot, _))| (function.stack_objects[*slot].name.as_bytes(), i))
        .collect();
    let mut found: Vec<(usize, ValueId)> = Vec::new();
    for &block in function.blocks(cx) {
        let values = cx.block(block).arguments().iter().copied().chain(
            cx.block(block)
                .operations()
                .iter()
                .flat_map(|&o| cx.operation(o).results().iter().copied()),
        );
        for value in values {
            if let Type::StackContents(name) = &cx.value(value).ty
                && let Some(&i) = index.get(name.as_bytes())
            {
                found.push((i, value));
            }
        }
    }
    for (i, value) in found {
        versions[i].1.push(value);
    }
    // Do not share an object whose storage references have no modeled contents.
    let mut candidates: Vec<(usize, Vec<ValueId>)> = versions
        .into_iter()
        .filter(|(_, values)| !values.is_empty())
        .collect();
    if candidates.len() < 2 {
        return Ok(Coloring::default());
    }
    let query = SSALivenessQuery::new(cx, function);
    let mut coloring = Coloring::default();
    candidates.sort_by_key(|(slot, _)| size_order(function, *slot));
    // Per object with a color: its versions and the blocks they are live in.
    let mut placed: HashMap<usize, (Vec<ValueId>, HashSet<BlockId>)> = HashMap::default();
    for (slot, values) in candidates {
        let live = live_blocks(cx, &values);
        let object = &function.stack_objects[slot];
        let mut chosen = None;
        for (color_index, color) in coloring.colors.iter().enumerate() {
            let clash = !color.blocks.is_disjoint(&live)
                && color.objects.iter().any(|other| {
                    let (other_values, other_live) = &placed[other];
                    !other_live.is_disjoint(&live)
                        && values
                            .iter()
                            .any(|&a| other_values.iter().any(|&b| query.interferes(a, b)))
                });
            if !clash {
                chosen = Some(color_index);
                break;
            }
        }
        let color_index = match chosen {
            Some(i) => {
                let color = &mut coloring.colors[i];
                color.objects.push(slot);
                color.size_bytes = color.size_bytes.max(object.size_bytes);
                color.alignment = color.alignment.max(object.alignment);
                color.blocks.extend(live.iter().copied());
                i
            }
            None => {
                coloring.colors.push(StackColor {
                    objects: vec![slot],
                    size_bytes: object.size_bytes,
                    alignment: object.alignment,
                    blocks: live.clone(),
                });
                coloring.colors.len() - 1
            }
        };
        coloring.of.insert(slot, color_index);
        placed.insert(slot, (values, live));
    }
    Ok(coloring)
}

// ---- stack_lifetimes
//
// Color proven lifetime regions after placement and register allocation.
//
// The caller supplies whole-object lifetime regions, checked against explicit pointer uses. Memory
// accesses through escaped pointers obey those boundaries. Events additionally include final
// direct memory references, extending liveness when an access moved before START or after END.
//
// Two objects conflict when one of them starts where the other may be live. Both may be live at
// one point without a conflict: where a path with one and a path with the other meet, as in the
// block that resumes unwinding, each execution has at most one of them. For example, with two
// temporaries whose constructors may throw:
//
//     START a; f(a) -> pad_a; END a; START b; f(b) -> pad_b; END b; return
//     pad_a: -> resume        pad_b: -> resume
//     resume: _Unwind_Resume()    # a or b may be live; they share storage
//
// A path need not end a region: what is live where control leaves the function stays the only
// owner of its storage until then. Markers that disagree with each other disable sharing for their
// object. python/doc/stack_coloring.md ("Why the conflict rule is sound") has the argument.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LifetimeEvent {
    Start,
    End,
    Access,
}

/// What one operation does to the object of a bit.
#[derive(Clone, Copy)]
struct Step {
    operation: OperationId,
    bit: usize,
    event: LifetimeEvent,
}

/// The events of a block (an index into the function's blocks), in schedule order.
struct BlockSteps {
    block: usize,
    steps: Vec<Step>,
}

impl BlockSteps {
    /// The events, an operation at a time.
    fn operations(&self) -> impl Iterator<Item = &[Step]> {
        self.steps.chunk_by(|a, b| a.operation == b.operation)
    }
}

/// Sets of objects, a bit for each: those that are dead and those that are live on some path to a
/// point. Neither holds an object in unreachable code.
#[derive(Clone)]
struct States {
    dead: Bits,
    live: Bits,
}

impl States {
    fn new(count: usize) -> Self {
        States {
            dead: Bits::new(count),
            live: Bits::new(count),
        }
    }

    /// Go past one event; return whether it makes an object live that may have been dead before.
    fn apply(&mut self, step: &Step, accesses: bool) -> bool {
        let bit = step.bit;
        if step.event == LifetimeEvent::End {
            self.dead.set(bit);
            self.live.clear(bit);
        } else if accesses || step.event == LifetimeEvent::Start {
            let started = self.dead.contains(bit);
            self.live.set(bit);
            self.dead.clear(bit);
            return started;
        }
        false
    }
}

/// The states at the start of every block, None for an unreachable one.
type EntryStates = Vec<Option<States>>;

/// The states at the start of every reachable block, for all objects at once. Sets only grow, so
/// the worklist ends at the least fixed point.
fn entry_states(
    successors: &[Vec<usize>],
    entry: usize,
    steps: &[BlockSteps],
    all_objects: &Bits,
    count: usize,
    accesses: bool,
) -> EntryStates {
    // What a block leaves behind, whatever enters it: the objects whose last event makes them
    // dead, and live. The others pass through.
    let mut effects: Vec<Option<States>> = vec![None; successors.len()];
    for block in steps {
        let mut effect = States::new(count);
        for step in &block.steps {
            effect.apply(step, accesses);
        }
        effects[block.block] = Some(effect);
    }
    let mut incoming: EntryStates = vec![None; successors.len()];
    incoming[entry] = Some(States {
        dead: all_objects.clone(),
        live: Bits::new(count),
    });
    let mut work = vec![entry];
    let mut queued = vec![false; successors.len()];
    queued[entry] = true;
    // The states at the end of the current block.
    let mut outgoing = States::new(count);
    while let Some(block) = work.pop() {
        queued[block] = false;
        let states = incoming[block].as_ref().expect("a reached block");
        outgoing.dead.0.copy_from_slice(&states.dead.0);
        outgoing.live.0.copy_from_slice(&states.live.0);
        if let Some(effect) = &effects[block] {
            for set in [&mut outgoing.dead, &mut outgoing.live] {
                set.and_not(&effect.dead);
                set.and_not(&effect.live);
            }
            outgoing.dead.or(&effect.dead);
            outgoing.live.or(&effect.live);
        }
        for &dest in &successors[block] {
            match &mut incoming[dest] {
                Some(successor) => {
                    if outgoing.dead.is_subset(&successor.dead)
                        && outgoing.live.is_subset(&successor.live)
                    {
                        continue;
                    }
                    successor.dead.or(&outgoing.dead);
                    successor.live.or(&outgoing.live);
                }
                unreached => *unreached = Some(outgoing.clone()),
            }
            if !queued[dest] {
                queued[dest] = true;
                work.push(dest);
            }
        }
    }
    incoming
}

/// The objects with a START they may be live at or an END they may be dead at: their markers no
/// longer say what the proof checked.
fn inconsistent(mut incoming: EntryStates, steps: &[BlockSteps], count: usize) -> Bits {
    let mut rejected = Bits::new(count);
    for block in steps {
        let Some(states) = &mut incoming[block.block] else {
            continue;
        };
        for step in &block.steps {
            let contradicts = match step.event {
                LifetimeEvent::Start => states.live.contains(step.bit),
                LifetimeEvent::End => states.dead.contains(step.bit),
                LifetimeEvent::Access => false,
            };
            if contradicts {
                rejected.set(step.bit);
            }
            states.apply(step, false);
        }
    }
    rejected
}

/// For the bit of each object, the others that may be live where it starts. The relation is not
/// symmetric: a conflict needs one side.
fn conflicts(mut incoming: EntryStates, steps: &[BlockSteps], count: usize) -> Vec<Bits> {
    let mut conflicts = vec![Bits::new(count); count];
    let mut started: Vec<usize> = Vec::new();
    for block in steps {
        let Some(states) = &mut incoming[block.block] else {
            continue;
        };
        for operation in block.operations() {
            // An access outside the region its markers give starts the object as a marker does.
            started.clear();
            for step in operation {
                if states.apply(step, true) {
                    started.push(step.bit);
                }
            }
            for &bit in &started {
                conflicts[bit].or(&states.live);
                conflicts[bit].clear(bit);
            }
        }
    }
    conflicts
}

/// The events of the objects in `slots`, whose bits are their positions there, by block and in
/// schedule order.
fn lifetime_steps(
    cx: &Context,
    blocks: &[BlockId],
    events: &HashMap<usize, HashMap<OperationId, LifetimeEvent>>,
    slots: &[usize],
) -> Vec<BlockSteps> {
    let mut by_operation: HashMap<OperationId, Vec<(usize, LifetimeEvent)>> = HashMap::default();
    for (bit, slot) in slots.iter().enumerate() {
        for (&operation, &event) in &events[slot] {
            by_operation
                .entry(operation)
                .or_default()
                .push((bit, event));
        }
    }
    let with_events: HashSet<BlockId> = by_operation
        .keys()
        .map(|&operation| crate::x86::access::block_of(cx, operation))
        .collect();
    let mut result = Vec::with_capacity(with_events.len());
    for (index, &block) in blocks.iter().enumerate() {
        if !with_events.contains(&block) {
            continue;
        }
        let mut steps = Vec::new();
        for &operation in cx.block(block).operations() {
            if let Some(found) = by_operation.get(&operation) {
                steps.extend(found.iter().map(|&(bit, event)| Step {
                    operation,
                    bit,
                    event,
                }));
            }
        }
        result.push(BlockSteps {
            block: index,
            steps,
        });
    }
    result
}

/// The bits of a color's members and of what conflicts with one.
struct Region {
    members: Bits,
    conflicts: Bits,
}

/// Let objects share storage that no execution has live together. `events` has the candidate
/// slots, with the events of their operations.
pub fn color_lifetime_regions(
    cx: &Context,
    function: &MIFunction,
    objects: &[usize],
    events: &HashMap<usize, HashMap<OperationId, LifetimeEvent>>,
) -> Result<Coloring, String> {
    if events.len() < 2 {
        return Ok(Coloring::default());
    }
    if !function.properties.contains(&FunctionProperty::Scheduled) {
        return Err("Lifetime coloring requires scheduled operations".into());
    }
    // Without a START, nothing shows where indirect accesses begin. The bit of an object is its
    // position here.
    let slots: Vec<usize> = objects
        .iter()
        .copied()
        .filter(|slot| {
            events
                .get(slot)
                .is_some_and(|events| events.values().any(|&e| e == LifetimeEvent::Start))
        })
        .collect();
    let count = slots.len();
    let mut proven = Bits::new(count);
    for bit in 0..count {
        proven.set(bit);
    }
    let blocks = function.blocks(cx);
    let number: HashMap<BlockId, usize> = blocks.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    let successors: Vec<Vec<usize>> = blocks
        .iter()
        .map(|&block| cx.successors_iter(block).map(|b| number[&b]).collect())
        .collect();
    let entry = number[&function.entry(cx).expect("an entry block")];

    let mut steps = lifetime_steps(cx, blocks, events, &slots);
    let incoming = entry_states(&successors, entry, &steps, &proven, count, false);
    let rejected = inconsistent(incoming, &steps, count);
    if !rejected.is_empty() {
        proven.and_not(&rejected);
        for block in &mut steps {
            block.steps.retain(|step| proven.contains(step.bit));
        }
    }
    let incoming = entry_states(&successors, entry, &steps, &proven, count, true);
    let conflicts = conflicts(incoming, &steps, count);

    let mut order: Vec<usize> = (0..count).filter(|&bit| proven.contains(bit)).collect();
    order.sort_by_key(|&bit| size_order(function, slots[bit]));
    let mut coloring = Coloring::default();
    // In step with the colors.
    let mut regions: Vec<Region> = Vec::new();
    for bit in order {
        let slot = slots[bit];
        let object = &function.stack_objects[slot];
        let fitting = regions.iter().position(|region| {
            !conflicts[bit].intersects(&region.members) && !region.conflicts.contains(bit)
        });
        let index = match fitting {
            Some(index) => {
                let color = &mut coloring.colors[index];
                color.objects.push(slot);
                color.size_bytes = color.size_bytes.max(object.size_bytes);
                color.alignment = color.alignment.max(object.alignment);
                regions[index].members.set(bit);
                regions[index].conflicts.or(&conflicts[bit]);
                index
            }
            None => {
                coloring.colors.push(StackColor {
                    objects: vec![slot],
                    size_bytes: object.size_bytes,
                    alignment: object.alignment,
                    blocks: HashSet::default(),
                });
                let mut members = Bits::new(count);
                members.set(bit);
                regions.push(Region {
                    members,
                    conflicts: conflicts[bit].clone(),
                });
                coloring.colors.len() - 1
            }
        };
        coloring.of.insert(slot, index);
    }
    Ok(coloring)
}

#[cfg(test)]
mod tests {
    use super::Bits;

    #[test]
    fn range_sets_the_bits_one_at_a_time_would() {
        for count in [1, 63, 64, 65, 130, 200] {
            for low in 0..count {
                for high in low..count {
                    let mut expected = Bits::new(count);
                    for index in low..=high {
                        expected.set(index);
                    }
                    assert_eq!(
                        Bits::range(count, low, high).0,
                        expected.0,
                        "{low}..={high}"
                    );
                }
            }
        }
    }
}
