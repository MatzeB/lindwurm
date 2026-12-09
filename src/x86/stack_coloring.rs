//! Sharing frame storage between stack objects (Python `regalloc/stack_coloring.py`,
//! `regalloc/stack_lifetimes.py` and `regalloc/liveness_query.py`).
//!
//! Contents-SSA objects whose versions do not interfere share a color
//! ([`color_stack_objects`]); opaque objects with proven lifetime regions that are disjoint at every
//! scheduled program point share one too ([`color_lifetime_regions`]). Slots are indices into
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
    fn is_empty(&self) -> bool {
        self.0.iter().all(|&w| w == 0)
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
    let index: HashMap<&str, usize> = versions
        .iter()
        .enumerate()
        .map(|(i, (slot, _))| (function.stack_objects[*slot].name.as_str(), i))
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
                && let Some(&i) = index.get(name.as_str())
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
    let mut placed: Vec<(usize, Vec<ValueId>)> = Vec::new();
    for (slot, values) in candidates {
        let object = &function.stack_objects[slot];
        let mut chosen = None;
        for (color_index, color) in coloring.colors.iter().enumerate() {
            let clash = color.objects.iter().any(|other| {
                let other_values = &placed
                    .iter()
                    .find(|(s, _)| s == other)
                    .expect("a placed object")
                    .1;
                values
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
                i
            }
            None => {
                coloring.colors.push(StackColor {
                    objects: vec![slot],
                    size_bytes: object.size_bytes,
                    alignment: object.alignment,
                });
                coloring.colors.len() - 1
            }
        };
        coloring.of.insert(slot, color_index);
        placed.push((slot, values));
    }
    Ok(coloring)
}

// ---- stack_lifetimes

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LifetimeEvent {
    Start,
    End,
    Access,
}

fn transfer(mask: u8, event: Option<LifetimeEvent>, accesses: bool) -> u8 {
    if mask == 0 {
        return 0;
    }
    match event {
        Some(LifetimeEvent::End) => 1,
        Some(LifetimeEvent::Start) => 2,
        Some(LifetimeEvent::Access) if accesses => 2,
        _ => mask,
    }
}

fn entry_masks(
    cx: &Context,
    function: &MIFunction,
    events: &HashMap<OperationId, LifetimeEvent>,
    accesses: bool,
) -> HashMap<BlockId, u8> {
    let entry = function.entry(cx);
    // The last effective event fixes the outgoing state for any reachable entry. Compute it once
    // so loops do not rescan the instruction stream.
    let mut block_exit: HashMap<BlockId, u8> = HashMap::default();
    let event_blocks: HashSet<BlockId> = events
        .keys()
        .map(|&operation| crate::x86::access::block_of(cx, operation))
        .collect();
    for block in event_blocks {
        for &operation in cx.block(block).operations().iter().rev() {
            if let Some(&event) = events.get(&operation)
                && (event != LifetimeEvent::Access || accesses)
            {
                block_exit.insert(block, transfer(1, Some(event), accesses));
                break;
            }
        }
    }
    let blocks = function.blocks(cx);
    let mut incoming: HashMap<BlockId, u8> = blocks.iter().map(|&block| (block, 0)).collect();
    let mut outgoing: HashMap<BlockId, u8> = HashMap::default();
    // Python sweeps all blocks until nothing changes. The state moves about one block per sweep
    // against the block order, quadratic in large cleanup graphs. Revisit a block only when a
    // predecessor's outgoing mask changes instead: the masks only grow (an OR of the
    // predecessors', then a fixed exit), so this reaches the same least fixed point.
    let mut work: Vec<BlockId> = blocks.iter().rev().copied().collect();
    let mut queued: HashSet<BlockId> = blocks.iter().copied().collect();
    while let Some(block) = work.pop() {
        queued.remove(&block);
        let mut mask = u8::from(Some(block) == entry);
        for &edge in cx.block(block).incoming() {
            mask |= outgoing.get(&cx.edge(edge).source).copied().unwrap_or(0);
        }
        incoming.insert(block, mask);
        if mask != 0 {
            mask = block_exit.get(&block).copied().unwrap_or(mask);
        }
        if mask != outgoing.get(&block).copied().unwrap_or(0) {
            outgoing.insert(block, mask);
            for &edge in cx.block(block).outgoing() {
                let dest = cx.edge(edge).dest;
                if queued.insert(dest) {
                    work.push(dest);
                }
            }
        }
    }
    incoming
}

fn live_points(
    cx: &Context,
    function: &MIFunction,
    events: &HashMap<OperationId, LifetimeEvent>,
) -> Option<HashSet<OperationId>> {
    if !events.values().any(|&e| e == LifetimeEvent::Start)
        || !events.values().any(|&e| e == LifetimeEvent::End)
    {
        return None;
    }
    let incoming = entry_masks(cx, function, events, false);
    for &block in function.blocks(cx) {
        let mut mask = incoming[&block];
        for &operation in cx.block(block).operations() {
            let event = events.get(&operation).copied();
            if event == Some(LifetimeEvent::Start) && mask != 1 {
                return None;
            }
            if event == Some(LifetimeEvent::End) && mask != 2 {
                return None;
            }
            mask = transfer(mask, event, false);
        }
        if cx.block(block).outgoing().is_empty() && mask & 2 != 0 {
            return None;
        }
    }
    // A moved direct access extends liveness from that point to an END on every path. No END on a
    // path means live through its exit.
    let incoming = entry_masks(cx, function, events, true);
    let mut points = HashSet::default();
    for &block in function.blocks(cx) {
        let mut mask = incoming[&block];
        for &operation in cx.block(block).operations() {
            let after = transfer(mask, events.get(&operation).copied(), true);
            if (mask | after) & 2 != 0 {
                points.insert(operation);
            }
            mask = after;
        }
    }
    Some(points)
}

/// Share only proven regions disjoint at every scheduled program point. `events` has the
/// candidate slots, with the events of their operations.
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
    let mut points: Vec<(usize, HashSet<OperationId>)> = Vec::new();
    for &slot in objects {
        if let Some(slot_events) = events.get(&slot)
            && let Some(live) = live_points(cx, function, slot_events)
        {
            points.push((slot, live));
        }
    }
    points.sort_by_key(|(slot, _)| size_order(function, *slot));
    let mut coloring = Coloring::default();
    for (position, (slot, live)) in points.iter().enumerate() {
        let object = &function.stack_objects[*slot];
        let mut chosen = None;
        for (color_index, color) in coloring.colors.iter().enumerate() {
            let clash = color.objects.iter().any(|other| {
                let other_points = &points[..position]
                    .iter()
                    .find(|(s, _)| s == other)
                    .expect("a placed object")
                    .1;
                !live.is_disjoint(other_points)
            });
            if !clash {
                chosen = Some(color_index);
                break;
            }
        }
        let color_index = match chosen {
            Some(i) => {
                let color = &mut coloring.colors[i];
                color.objects.push(*slot);
                color.size_bytes = color.size_bytes.max(object.size_bytes);
                color.alignment = color.alignment.max(object.alignment);
                i
            }
            None => {
                coloring.colors.push(StackColor {
                    objects: vec![*slot],
                    size_bytes: object.size_bytes,
                    alignment: object.alignment,
                });
                coloring.colors.len() - 1
            }
        };
        coloring.of.insert(*slot, color_index);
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
