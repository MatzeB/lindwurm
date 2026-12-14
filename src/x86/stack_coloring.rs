//! Sharing frame storage between stack objects (Python `regalloc/stack_coloring.py` and
//! `regalloc/stack_lifetimes.py`).
//!
//! Contents-SSA objects whose versions do not interfere share a color
//! ([`color_stack_objects`]); opaque objects with proven lifetime regions share one too, if none of
//! them starts where another may be live ([`color_lifetime_regions`]). Slots are indices into
//! `MIFunction::stack_objects`; a color reserves the maximum size and alignment of its members.
use crate::hash::{HashMap, HashSet};
use std::cmp::Reverse;

use crate::ir::{BlockId, OperandOwner, OperationId, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, FunctionProperty, MIFunction, StackModel, Type};
use crate::x86::access::value_block;

// ---- bit sets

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
    fn and_not(&mut self, other: &Bits) {
        for (a, b) in self.0.iter_mut().zip(&other.0) {
            *a &= !b;
        }
    }
    /// The set bits, lowest first.
    fn iter(&self) -> impl Iterator<Item = usize> + '_ {
        self.0.iter().enumerate().flat_map(|(at, &word)| {
            let rest = std::iter::successors(Some(word), |&word| Some(word & word.wrapping_sub(1)));
            rest.take_while(|&word| word != 0)
                .map(move |word| at * 64 + word.trailing_zeros() as usize)
        })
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

/// The bits of `rows`, a square, read by column: for each bit the rows that have it.
fn transposed(rows: &[Bits]) -> Vec<Bits> {
    let mut columns = vec![Bits::new(rows.len()); rows.len()];
    for (across, rows) in rows.chunks(64).enumerate() {
        for word in 0..rows[0].0.len() {
            // A square of 64 bits a side, transposed by swapping ever smaller parts of it.
            let mut square = [0u64; 64];
            for (to, row) in square.iter_mut().zip(rows) {
                *to = row.0[word];
            }
            let (mut width, mut mask) = (32, u64::MAX >> 32);
            while width > 0 {
                for at in (0..64).filter(|at| at & width == 0) {
                    let swapped = ((square[at] >> width) ^ square[at + width]) & mask;
                    square[at] ^= swapped << width;
                    square[at + width] ^= swapped;
                }
                width /= 2;
                mask ^= mask << width;
            }
            for (column, bits) in columns.iter_mut().skip(word * 64).zip(square) {
                column.0[across] = bits;
            }
        }
    }
    columns
}

/// The contents versions of the objects to color, numbered, with the object of each.
struct Versions {
    values: Vec<ValueId>,
    object: Vec<usize>,
    number: HashMap<ValueId, usize>,
}

/// Which of the versions are needed after each block's terminator, by its edges included.
fn live_out(cx: &Context, versions: &Versions) -> HashMap<BlockId, Vec<usize>> {
    let mut live_out: HashMap<BlockId, Vec<usize>> = HashMap::default();
    // Blocks at whose end the value is live, and those it is live into.
    let mut leaving: Vec<BlockId> = Vec::new();
    let mut entered: HashSet<BlockId> = HashSet::default();
    let mut left: HashSet<BlockId> = HashSet::default();
    let predecessors = |block: BlockId, leaving: &mut Vec<BlockId>| {
        let incoming = cx.block(block).incoming();
        leaving.extend(incoming.iter().map(|&edge| cx.edge(edge).source));
    };
    for (number, &value) in versions.values.iter().enumerate() {
        entered.clear();
        left.clear();
        entered.insert(value_block(cx, value));
        for &use_ in cx.value(value).uses() {
            match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => leaving.push(cx.edge(edge).source),
                OperandOwner::Operation(operation) => {
                    let block = crate::x86::access::block_of(cx, operation);
                    if entered.insert(block) {
                        predecessors(block, &mut leaving);
                    }
                }
            }
        }
        while let Some(block) = leaving.pop() {
            if !left.insert(block) {
                continue;
            }
            live_out.entry(block).or_default().push(number);
            if entered.insert(block) {
                predecessors(block, &mut leaving);
            }
        }
    }
    live_out
}

/// The versions live at a point, and the objects that have one of them.
struct Live {
    versions: Bits,
    /// How many live versions each object has.
    count: Vec<u32>,
    objects: Bits,
}

impl Live {
    fn insert(&mut self, version: usize, object: usize) {
        if !self.versions.contains(version) {
            self.versions.set(version);
            self.count[object] += 1;
            self.objects.set(object);
        }
    }
    fn remove(&mut self, version: usize, object: usize) {
        if self.versions.contains(version) {
            self.versions.clear(version);
            self.count[object] -= 1;
            if self.count[object] == 0 {
                self.objects.clear(object);
            }
        }
    }
}

/// For each of `count` objects, as bits, those whose contents are live where one of its own is
/// defined. Of two versions live at once one is defined while the other is live, so either object
/// has the other's bit.
fn contents_conflicts(
    cx: &Context,
    function: &MIFunction,
    versions: &Versions,
    count: usize,
) -> Vec<Bits> {
    let mut conflicts = vec![Bits::new(count); count];
    let live_out = live_out(cx, versions);
    // Note the conflicts of `values`, defined together while `live` are, and take them out of it.
    let mut define = |live: &mut Live, values: &[ValueId]| {
        let mut together: Option<Bits> = None;
        for number in values.iter().filter_map(|v| versions.number.get(v)) {
            together
                .get_or_insert_with(|| live.objects.clone())
                .set(versions.object[*number]);
        }
        let Some(together) = together else {
            return;
        };
        for &number in values.iter().filter_map(|v| versions.number.get(v)) {
            let object = versions.object[number];
            // With the object's own bit, which nothing asks for.
            conflicts[object].or(&together);
            live.remove(number, object);
        }
    };
    for &block in function.blocks(cx) {
        let mut live = Live {
            versions: Bits::new(versions.values.len()),
            count: vec![0; count],
            objects: Bits::new(count),
        };
        for &number in live_out.get(&block).map_or(&[][..], |numbers| numbers) {
            live.insert(number, versions.object[number]);
        }
        for &operation in cx.block(block).operations().iter().rev() {
            define(&mut live, cx.operation(operation).results());
            for &operand in cx.operation(operation).operands() {
                if let Some(value) = cx.operand(operand).value
                    && let Some(&number) = versions.number.get(&value)
                {
                    live.insert(number, versions.object[number]);
                }
            }
        }
        define(&mut live, cx.block(block).arguments());
    }
    conflicts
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
    candidates.sort_by_key(|(slot, _)| size_order(function, *slot));
    let count = candidates.len();
    let mut numbered = Versions {
        values: Vec::new(),
        object: Vec::new(),
        number: HashMap::default(),
    };
    for (object, (_, values)) in candidates.iter().enumerate() {
        for &value in values.iter().filter(|&&value| !is_arbitrary(cx, value)) {
            numbered.number.insert(value, numbered.values.len());
            numbered.values.push(value);
            numbered.object.push(object);
        }
    }
    let conflicts = contents_conflicts(cx, function, &numbered, count);
    let mut coloring = Coloring::default();
    // Testing each object against each color in turn would be quadratic. With the conflicts by
    // column too, all objects that one conflicts with are at hand, and only colors whose first
    // object is not among them are tested, in the order they were made in.
    let mut columns: Option<Vec<Bits>> = None;
    // The objects of each color, by number.
    let mut members: Vec<Bits> = Vec::new();
    // The first object of each color, as bits, and the color by the number of that object.
    let mut firsts = Bits::new(count);
    let mut started: Vec<usize> = vec![usize::MAX; count];
    for (number, &(slot, _)) in candidates.iter().enumerate() {
        let object = &function.stack_objects[slot];
        let conflicting = if firsts.is_subset(&conflicts[number]) {
            None
        } else {
            let columns = columns.get_or_insert_with(|| transposed(&conflicts));
            let mut conflicting = conflicts[number].clone();
            conflicting.or(&columns[number]);
            Some(conflicting)
        };
        let fitting = conflicting.and_then(|conflicting| {
            let mut fitting = firsts.clone();
            fitting.and_not(&conflicting);
            let colors = fitting.iter().map(|first| started[first]);
            let mut colors = colors.filter(|&color| !members[color].intersects(&conflicting));
            colors.next()
        });
        let index = fitting.unwrap_or_else(|| {
            coloring.colors.push(StackColor {
                objects: Vec::new(),
                size_bytes: 0,
                alignment: 0,
            });
            members.push(Bits::new(count));
            firsts.set(number);
            started[number] = members.len() - 1;
            members.len() - 1
        });
        let color = &mut coloring.colors[index];
        color.objects.push(slot);
        color.size_bytes = color.size_bytes.max(object.size_bytes);
        color.alignment = color.alignment.max(object.alignment);
        members[index].set(number);
        coloring.of.insert(slot, index);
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
    use super::*;

    #[test]
    fn columns_are_the_rows_that_have_the_bit() {
        for count in [1, 63, 64, 65, 200] {
            let mut rows = vec![Bits::new(count); count];
            for (at, row) in rows.iter_mut().enumerate() {
                for bit in (0..count).filter(|bit| (at * 31 + bit * bit * 7) % 5 < 2) {
                    row.set(bit);
                }
            }
            let columns = transposed(&rows);
            for (bit, column) in columns.iter().enumerate() {
                let having = (0..count).filter(|&row| rows[row].contains(bit));
                assert_eq!(
                    column.iter().collect::<Vec<_>>(),
                    having.collect::<Vec<_>>()
                );
            }
        }
    }
}
