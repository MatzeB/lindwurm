//! Immutable lookahead for allocation of a scheduled function (Python `regalloc/flow.py`).
//!
//! Build after critical-edge splitting and before allocation mutates operands.
//!
//! Public API:
//! - `compute_flow(cx, function, &liveness, loops: Rc<LoopInfo<BlockId>>,
//!   frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
//!   copy_register_class: Option<&dyn Fn(&Context, ValueId) -> Option<RegisterClass>>) -> FlowInfo`
//!   (`liveness`: `&crate::scheduler::pressure::Liveness` from `compute_liveness`).
//! - `FlowInfo { blocks, loops (pub, Rc<LoopInfo>), frequencies }`, `FlowInfo::weight(block)`,
//!   `FlowInfo::cursor(self: &Rc<FlowInfo>, block) -> FlowCursor` (the cursor owns an `Rc<FlowInfo>`).
//! - `FlowCursor::move_to(operation)` (Python `move`), `FlowCursor::lookahead(value) -> Summary`.
//! - `Summary { next_use, transfer, use_weight, may_clobber, affinity_clobbers, local_before_use,
//!   hints }` (distances in quarter positions), `Summary::distance()`, `Summary::desired_register()`,
//!   built by `lookahead` from the analysis's `Packed` summaries, which share their `Shape`,
//!   `Hint { register, distance, weight }`, `EMPTY` via `Summary::empty()`.

use super::ordered::OrderedMap;
use super::support::bounded_weight;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::dfs::postorder;
use crate::graph::loops::LoopInfo;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, IdMap, IdSet, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::scheduler::normal::clobbered_register_units;
use crate::scheduler::pressure::operand_tied_result;
use crate::x86::access::value_of_operand;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use std::collections::VecDeque;
use std::rc::Rc;

/// Distance for a value with no further use. Saturation bounds distances around cycles.
pub const NO_NEXT_USE: i64 = 1 << 30;

/// Charge once per exit edge, even when it leaves several nested loops.
pub const LOOP_EXIT_PENALTY: i64 = 1 << 20;

/// Four positions per instruction: fixed-input conflicts, reads, writes, defs.
const NEVER: i64 = 4 * NO_NEXT_USE;
const DEFINE_PHASE: i64 = 3;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Hint {
    pub register: Register,
    pub distance: i64,
    pub weight: f64,
}

fn hints(groups: &[&[Hint]]) -> Vec<Hint> {
    let mut choices: Vec<Hint> = Vec::new();
    for group in groups {
        for &hint in group.iter() {
            match choices.iter_mut().find(|h| h.register == hint.register) {
                None => choices.push(hint),
                Some(old) => {
                    // (-hint.weight, hint.distance) < (-old.weight, old.distance)
                    let (a, b) = (-hint.weight, -old.weight);
                    if a < b || (a == b && hint.distance < old.distance) {
                        *old = hint;
                    }
                }
            }
        }
    }
    choices.sort_by(|a, b| a.register.name().cmp(b.register.name()));
    choices
}

#[derive(Clone, Debug, PartialEq)]
pub struct Summary {
    /// Distances are in quarter-instruction positions internally.
    pub next_use: i64,
    pub transfer: i64,
    pub use_weight: f64,
    pub may_clobber: RegisterUnits,
    /// Soft coalescing preference across phi edges, not this lifetime's hazards.
    pub affinity_clobbers: RegisterUnits,
    pub local_before_use: RegisterUnits,
    pub hints: Vec<Hint>,
}

impl Summary {
    /// Python's `EMPTY`.
    pub fn empty() -> Self {
        Summary {
            next_use: NEVER,
            transfer: NEVER,
            use_weight: 0.0,
            may_clobber: RegisterUnits::EMPTY,
            affinity_clobbers: RegisterUnits::EMPTY,
            local_before_use: RegisterUnits::EMPTY,
            hints: Vec::new(),
        }
    }
    pub fn distance(&self) -> i64 {
        self.next_use.div_euclid(4)
    }
    /// Whether the value is read again, here or after the block.
    pub fn used(&self) -> bool {
        self.next_use != NEVER
    }

    /// The hint with the greatest weight, then the smallest distance, then the smallest name.
    pub fn desired_register(&self) -> Option<Register> {
        let mut best: Option<&Hint> = None;
        for h in &self.hints {
            let better = match best {
                None => true,
                Some(b) => {
                    let (x, y) = (-h.weight, -b.weight);
                    x < y
                        || (x == y
                            && (h.distance < b.distance
                                || (h.distance == b.distance
                                    && h.register.name() < b.register.name())))
                }
            };
            if better {
                best = Some(h);
            }
        }
        best.map(|h| h.register)
    }
}

/// The large fields of a summary, shared across edges and suffixes.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Shape {
    may_clobber: RegisterUnits,
    affinity_clobbers: RegisterUnits,
    local_before_use: RegisterUnits,
}

/// Positions are relative to the block start until a cursor reads them.
#[derive(Clone, Debug, PartialEq)]
struct Packed {
    next_use: i64,
    transfer: i64,
    use_weight: f64,
    // Moving hints across an edge must not copy the three register masks.
    hints: Rc<Vec<Hint>>,
    shape: Rc<Shape>,
}

fn moved(position: i64, distance: i64) -> i64 {
    if position == NEVER {
        NEVER
    } else {
        position.saturating_add(distance).min(NEVER)
    }
}

impl Packed {
    fn empty() -> Self {
        Self {
            next_use: NEVER,
            transfer: NEVER,
            use_weight: 0.0,
            hints: Rc::default(),
            shape: Rc::new(Shape {
                may_clobber: RegisterUnits::EMPTY,
                affinity_clobbers: RegisterUnits::EMPTY,
                local_before_use: RegisterUnits::EMPTY,
            }),
        }
    }

    fn add_hints(&mut self, other: &Rc<Vec<Hint>>) {
        if other.is_empty() || self.hints == *other {
            return;
        }
        self.hints = if self.hints.is_empty() {
            other.clone()
        } else {
            Rc::new(hints(&[&self.hints, other]))
        };
    }

    fn add_fixed(&mut self, register: Register, distance: i64) {
        self.hints = Rc::new(hints(&[
            &self.hints,
            &[Hint {
                register,
                distance,
                weight: self.use_weight,
            }],
        ]));
    }

    fn seen_from(&self, position: i64) -> Summary {
        let mut hints = self.hints.as_ref().clone();
        for hint in &mut hints {
            hint.distance = moved(hint.distance, -position);
        }
        Summary {
            next_use: moved(self.next_use, -position),
            transfer: moved(self.transfer, -position),
            use_weight: self.use_weight,
            may_clobber: self.shape.may_clobber,
            affinity_clobbers: self.shape.affinity_clobbers,
            local_before_use: self.shape.local_before_use,
            hints,
        }
    }
}

/// Add one path to an exit. A union across successors is not an unavoidable
/// clobber, so local_before_use stays empty at every exit.
fn merged(old: &Packed, other: &Packed, distance: i64) -> Packed {
    debug_assert!(distance >= 0);
    // The old positions are bounded by NEVER, so the minima also saturate.
    let mut result = old.clone();
    result.next_use = old.next_use.min(other.next_use.saturating_add(distance));
    result.transfer = old.transfer.min(other.transfer.saturating_add(distance));
    result.use_weight = old.use_weight.max(other.use_weight);
    match (old.hints.as_slice(), other.hints.as_slice()) {
        (_, []) => {}
        ([prior], [incoming]) if prior.register == incoming.register => {
            // Keep the old hint on ties, including a tie at saturation.
            let shifted = moved(incoming.distance, distance);
            if incoming.weight > prior.weight
                || (incoming.weight == prior.weight && shifted < prior.distance)
            {
                result.hints = if distance == 0 {
                    other.hints.clone()
                } else {
                    Rc::new(vec![Hint {
                        distance: shifted,
                        ..*incoming
                    }])
                };
            }
        }
        _ if distance == 0 => result.add_hints(&other.hints),
        _ => {
            let mut shifted = other.hints.as_ref().clone();
            for hint in &mut shifted {
                hint.distance = moved(hint.distance, distance);
            }
            result.add_hints(&Rc::new(shifted));
        }
    }
    let a = &old.shape;
    let b = &other.shape;
    if !Rc::ptr_eq(a, b)
        && (!a.may_clobber.contains(&b.may_clobber)
            || !a.affinity_clobbers.contains(&b.affinity_clobbers))
    {
        result.shape = if b.local_before_use.is_empty()
            && b.may_clobber.contains(&a.may_clobber)
            && b.affinity_clobbers.contains(&a.affinity_clobbers)
        {
            b.clone()
        } else {
            Rc::new(Shape {
                may_clobber: a.may_clobber.union(&b.may_clobber),
                affinity_clobbers: a.affinity_clobbers.union(&b.affinity_clobbers),
                local_before_use: RegisterUnits::EMPTY,
            })
        };
    }
    result
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Kind {
    Define,
    Use,
    Clobber,
}

#[derive(Clone, Debug)]
struct Event {
    value: ValueId,
    position: i64,
    kind: Kind,
    units: RegisterUnits,
    fixed: Option<Register>,
    tied: Option<ValueId>,
}

fn units_of(
    cx: &Context,
    value: ValueId,
    copy_register_class: Option<RegisterClassOf>,
) -> RegisterUnits {
    match &cx.value(value).ty {
        Type::Class(c) => c.class.info().units,
        Type::Register(fixed) => {
            if let Some(f) = copy_register_class
                && let Some(class) = f(cx, value)
            {
                return class.info().units;
            }
            fixed.register.units()
        }
        _ => RegisterUnits::EMPTY,
    }
}

type Suffix = (i64, Packed);

/// The register class a preservation copy of a value may live in.
type RegisterClassOf<'a> = &'a dyn Fn(&Context, ValueId) -> Option<RegisterClass>;

pub struct BlockFlow {
    pub positions: HashMap<OperationId, i64>,
    pub end: i64,
    suffixes: Vec<Suffix>,
    ranges: HashMap<ValueId, std::ops::Range<usize>>,
    // A dense list of exits. Most blocks have too few for a separate index.
    at_exit: OrderedMap<ValueId, Packed>,
}

/// Only needed until the backward worklist converges.
struct BlockWork {
    // Only the eager reference test needs a separate copy of every entry.
    #[cfg(test)]
    entry: HashMap<ValueId, Packed>,
    events: Vec<Event>,
    ranges: HashMap<ValueId, std::ops::Range<usize>>,
    results: Vec<ValueId>,
    inheritors: HashMap<ValueId, Vec<ValueId>>,
    defined_hints: HashMap<ValueId, Rc<Vec<Hint>>>,
    /// Edges and constraints are captured before argument demotion renumbers them.
    /// Per edge: its destination and (source value, destination argument, the register a fixed
    /// destination argument demands).
    // Python's list of tuples.
    #[allow(clippy::type_complexity)]
    outgoing: Vec<(BlockId, Vec<(ValueId, ValueId, Option<Register>)>)>,
    // The first visit walks every event group once, definitions first.
    // Boundary values without events can only contribute via at_exit.
    first: Vec<ValueId>,
}

/// The live values during the reverse walk of a block, each with the units clobbered since its
/// next read, grouped by (possible units, those clobbered units) (Python's `_LiveClobbers`): a
/// clobber is an event of a value only where it widens what is clobbered before that read.
#[derive(Default)]
struct LiveClobbers {
    /// Per live value: its possible units and the units clobbered since its next read.
    covered: HashMap<ValueId, (RegisterUnits, RegisterUnits)>,
    /// The groups in the order they were made (Python's dict order).
    groups: Vec<((RegisterUnits, RegisterUnits), Vec<ValueId>)>,
}

impl LiveClobbers {
    /// A read of `value` with possible units `domain`: from here back, nothing is clobbered
    /// before its next read.
    fn add_read(&mut self, value: ValueId, domain: Option<RegisterUnits>) {
        let Some(domain) = domain else {
            return;
        };
        if self
            .covered
            .get(&value)
            .is_some_and(|(_, covered)| covered.is_empty())
        {
            return;
        }
        self.discard(value);
        self.covered.insert(value, (domain, RegisterUnits::EMPTY));
        self.join((domain, RegisterUnits::EMPTY), &[value]);
    }

    /// Add `values` to the group of `key`. They are in none: a value is in one group only, and the
    /// callers have taken them out of theirs.
    fn join(&mut self, key: (RegisterUnits, RegisterUnits), values: &[ValueId]) {
        match self.groups.iter_mut().find(|(k, _)| *k == key) {
            Some((_, group)) => group.extend_from_slice(values),
            None => self.groups.push((key, values.to_vec())),
        }
    }

    fn discard(&mut self, value: ValueId) {
        if let Some(key) = self.covered.remove(&value) {
            let at = self
                .groups
                .iter()
                .position(|(k, _)| *k == key)
                .expect("the value's group");
            let group = &mut self.groups[at].1;
            group.retain(|&v| v != value);
            if group.is_empty() {
                self.groups.remove(at);
            }
        }
    }

    fn clobber(
        &mut self,
        events: &mut Vec<Event>,
        position: i64,
        units: RegisterUnits,
        reader: Option<ValueId>,
    ) {
        if units.is_empty() {
            return;
        }
        let keys: Vec<(RegisterUnits, RegisterUnits)> =
            self.groups.iter().map(|(k, _)| *k).collect();
        for key in keys {
            let (domain, covered) = key;
            if !units.intersects(&domain) || units.without(&covered).is_empty() {
                continue;
            }
            let Some(at) = self.groups.iter().position(|(k, _)| *k == key) else {
                continue;
            };
            // A clobber clears register hints and contributes its union to the summary. Across a
            // read, hints and local hazards reset.
            let updated = units.union(&covered);
            let group = &mut self.groups[at].1;
            let targets: Vec<ValueId> = match reader {
                Some(reader) if group.contains(&reader) => {
                    let targets: Vec<ValueId> =
                        group.iter().copied().filter(|&v| v != reader).collect();
                    if targets.is_empty() {
                        continue;
                    }
                    group.retain(|&v| v == reader);
                    targets
                }
                _ => {
                    let targets = std::mem::take(group);
                    self.groups.remove(at);
                    targets
                }
            };
            self.join((domain, updated), &targets);
            for &value in &targets {
                self.covered.insert(value, (domain, updated));
                // Keep the entire write mask: a fixed value may be copied elsewhere to survive
                // this instruction.
                events.push(Event {
                    value,
                    position,
                    kind: Kind::Clobber,
                    units,
                    fixed: None,
                    tied: None,
                });
            }
        }
    }
}

fn block_events(
    cx: &Context,
    block: BlockId,
    liveness: &crate::scheduler::pressure::Liveness,
    possible_units: &IdMap<ValueId, RegisterUnits>,
) -> (BlockFlow, BlockWork) {
    let nonzero = |v: ValueId| possible_units.get(&v).copied().filter(|u| !u.is_empty());
    let mut events: Vec<Event> = Vec::new();
    let mut results = Vec::new();
    let mut inheritors: HashMap<ValueId, Vec<ValueId>> = HashMap::default();
    let mut live = LiveClobbers::default();
    for value in liveness[&block].live_out.iter() {
        live.add_read(value, nonzero(value));
    }
    let operations = cx.block(block).operations();
    let mut positions: HashMap<OperationId, i64> = HashMap::default();
    let mut end = 0i64;
    for &operation in operations {
        positions.insert(operation, end);
        if !cx.has_trait(operation, &Trait::NoCode) {
            end += 4;
        }
    }
    for &operation in operations.iter().rev() {
        let position = positions[&operation];
        for &result in cx.operation(operation).results() {
            if nonzero(result).is_some() {
                live.discard(result);
                results.push(result);
                events.push(Event {
                    value: result,
                    position: position + DEFINE_PHASE,
                    kind: Kind::Define,
                    units: RegisterUnits::EMPTY,
                    fixed: None,
                    tied: None,
                });
            }
        }
        live.clobber(
            &mut events,
            position + 2,
            clobbered_register_units(cx, operation),
            None,
        );
        let mut fixed_reads: Vec<(ValueId, Register)> = Vec::new();
        let operands = cx.operation(operation).operands();
        let constraints = cx
            .properties::<OperationProperties>(operation)
            .map_or(&crate::mir::OperandConstraints::Unconstrained(0), |p| {
                &p.operand_constraints
            });
        assert_eq!(operands.len(), constraints.len());
        for (number, (&operand, constraint)) in operands.iter().zip(constraints).enumerate() {
            let value = value_of_operand(cx, operand);
            let Some(units) = nonzero(value) else {
                continue;
            };
            if is_arbitrary(cx, value) {
                // A read of an ARBITRARY value is not a use: it is never live.
                continue;
            }
            live.add_read(value, Some(units));
            let mut fixed = None;
            let mut tied = None;
            match constraint {
                Some(Type::Register(f)) => {
                    fixed = Some(f.register);
                    fixed_reads.push((value, f.register));
                }
                Some(Type::Class(_)) => {
                    if let Some(index) = operand_tied_result(cx, operation, number) {
                        let result = cx.operation(operation).results()[index];
                        tied = Some(result);
                        inheritors.entry(result).or_default().push(value);
                    }
                }
                _ => {}
            }
            events.push(Event {
                value,
                position: position + 1,
                kind: Kind::Use,
                units: RegisterUnits::EMPTY,
                fixed,
                tied,
            });
        }
        for (reader, register) in fixed_reads {
            live.clobber(&mut events, position, register.units(), Some(reader));
        }
        for &result in cx.operation(operation).results() {
            // Written before the reads: no input of the operation can stay in it, so they learn
            // to avoid it before their use.
            if let Type::Register(fixed) = &cx.value(result).ty
                && fixed.early_clobber
            {
                live.clobber(&mut events, position, fixed.register.units(), None);
            }
        }
    }
    // Keep one contiguous range per value. A no-code operation can share
    // the following instruction's position. Preserve event order within a phase.
    events.sort_by_key(|e| (e.value, std::cmp::Reverse(e.position)));
    let mut first = results.clone();
    let mut ranges = HashMap::default();
    let mut start = 0;
    for group in events.chunk_by(|a, b| a.value == b.value) {
        if !group.iter().any(|e| e.kind == Kind::Define) {
            first.push(group[0].value);
        }
        ranges.insert(group[0].value, start..start + group.len());
        start += group.len();
    }
    let outgoing = cx
        .block(block)
        .outgoing()
        .iter()
        .map(|&edge| {
            let dest = cx.edge(edge).dest;
            let pairs = cx
                .edge(edge)
                .operands()
                .iter()
                .zip(cx.block(dest).arguments())
                .filter_map(|(&operand, &argument)| {
                    let source = value_of_operand(cx, operand);
                    let fixed = match &cx.value(argument).ty {
                        Type::Register(f) => Some(f.register),
                        _ => None,
                    };
                    (nonzero(argument).is_some() && !is_arbitrary(cx, source))
                        .then_some((source, argument, fixed))
                })
                .collect();
            (dest, pairs)
        })
        .collect();
    let info = BlockFlow {
        positions,
        end,
        suffixes: Vec::with_capacity(events.len()),
        ranges: HashMap::with_capacity_and_hasher(ranges.len(), Default::default()),
        at_exit: OrderedMap::new(),
    };
    (
        info,
        BlockWork {
            events,
            ranges,
            results,
            inheritors,
            defined_hints: HashMap::default(),
            #[cfg(test)]
            entry: HashMap::default(),
            outgoing,
            first,
        },
    )
}

/// Parallel edges share one incoming record, with every distinct source of each argument.
struct Incoming {
    source: BlockId,
    distance: i64,
    transfers: HashMap<ValueId, Vec<ValueId>>,
}

impl BlockWork {
    fn walk(
        &mut self,
        block: &mut BlockFlow,
        value: ValueId,
        weight: f64,
        empty: &Packed,
    ) -> (Packed, Packed) {
        let mut summary = block.at_exit.get(&value).unwrap_or(empty).clone();
        let events = &self.events[self.ranges[&value].clone()];
        // One contiguous suffix per value. Repeated operands in the same phase
        // share a slot, and every revisit overwrites exactly the same range.
        let range = block.ranges.entry(value).or_insert_with(|| {
            let start = block.suffixes.len();
            for phase in events.chunk_by(|a, b| a.position == b.position).rev() {
                block.suffixes.push((phase[0].position, empty.clone()));
            }
            start..block.suffixes.len()
        });
        // The first suffix is the entry summary. Keep the previous one to
        // detect changes without another table indexed by value.
        let previous = block.suffixes[range.start].1.clone();
        let mut slots = block.suffixes[range.clone()].iter_mut().rev();
        for phase in events.chunk_by(|a, b| a.position == b.position) {
            for event in phase {
                match event.kind {
                    Kind::Clobber => {
                        let units = &event.units;
                        if !summary.shape.local_before_use.contains(units) {
                            let shape = Rc::make_mut(&mut summary.shape);
                            shape.may_clobber.insert(units);
                            shape.affinity_clobbers.insert(units);
                            shape.local_before_use.insert(units);
                        }
                        if summary
                            .hints
                            .iter()
                            .any(|h| h.register.units().intersects(units))
                        {
                            Rc::make_mut(&mut summary.hints)
                                .retain(|h| !h.register.units().intersects(units));
                        }
                    }
                    Kind::Use => {
                        summary.next_use = event.position;
                        summary.use_weight = weight;
                        if !summary.shape.local_before_use.is_empty() {
                            Rc::make_mut(&mut summary.shape).local_before_use =
                                RegisterUnits::EMPTY;
                        }
                        if let Some(register) = event.fixed {
                            summary.add_fixed(register, event.position);
                        }
                        if let Some(tied) = event.tied {
                            summary.add_hints(&self.defined_hints[&tied]);
                        }
                    }
                    Kind::Define => {
                        if self.inheritors.contains_key(&value) {
                            self.defined_hints.insert(value, summary.hints.clone());
                        }
                    }
                }
            }
            slots.next().unwrap().1 = summary.clone();
        }
        (summary, previous)
    }

    fn results_first(&self, mut values: HashSet<ValueId>) -> Vec<ValueId> {
        let mut ordered = Vec::with_capacity(values.len());
        // The last definition is visited first. An operand inherits hints from
        // a result defined later than itself, or it is live at the block entry.
        if !self.inheritors.is_empty() {
            ordered.extend(self.results.iter().copied().filter(|v| values.remove(v)));
        }
        ordered.extend(values);
        ordered
    }

    fn walk_order(&self, mut changed: HashSet<ValueId>) -> Vec<ValueId> {
        let mut pending: Vec<_> = changed
            .iter()
            .copied()
            .filter(|v| self.inheritors.contains_key(v))
            .collect();
        if pending.is_empty() {
            return changed.into_iter().collect();
        }
        while let Some(result) = pending.pop() {
            for &value in &self.inheritors[&result] {
                if changed.insert(value) && self.inheritors.contains_key(&value) {
                    pending.push(value);
                }
            }
        }
        self.results_first(changed)
    }
}

pub struct FlowInfo {
    // IDs may have large holes after CFG edits. Only the index is sparse.
    pub blocks: IdMap<BlockId, usize>,
    data: Vec<BlockFlow>,
    pub loops: Rc<LoopInfo<BlockId>>,
    pub frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
}

impl FlowInfo {
    pub fn weight(&self, block: BlockId) -> f64 {
        match &self.frequencies {
            None => 1.0,
            Some(f) => bounded_weight(f, block),
        }
    }

    fn penalty(&self, source: BlockId, target: BlockId) -> i64 {
        let root = self.loops.root;
        let lp = self
            .loops
            .node_to_loop
            .get(&source)
            .copied()
            .unwrap_or(root);
        let mut other = self
            .loops
            .node_to_loop
            .get(&target)
            .copied()
            .unwrap_or(root);
        while self.loops.loops[other.0].depth > self.loops.loops[lp.0].depth {
            other = self.loops.loops[other.0].parent.expect("a parent");
        }
        if other == lp {
            0
        } else {
            4 * LOOP_EXIT_PENALTY
        }
    }

    /// Capture transfers once before the worklist starts. Incoming edges
    /// are indexed separately so a self-edge can update its own block.
    fn connect(
        &mut self,
        blocks: &[BlockId],
        work: &[BlockWork],
        empty: &Packed,
    ) -> Vec<Vec<Incoming>> {
        let mut incoming: Vec<Vec<Incoming>> = Vec::new();
        incoming.resize_with(blocks.len(), Vec::new);

        for &source in blocks {
            let weight = self.weight(source);
            let index = self.blocks[&source];
            let end = self.data[index].end;
            let mut by_target = HashMap::default();
            for (target, pairs) in &work[index].outgoing {
                let edges = &mut incoming[self.blocks[target]];
                let index = *by_target.entry(*target).or_insert_with(|| {
                    edges.push(Incoming {
                        source,
                        distance: end + self.penalty(source, *target),
                        transfers: HashMap::default(),
                    });
                    edges.len() - 1
                });
                for &(value, argument, _) in pairs {
                    let sources = edges[index].transfers.entry(argument).or_default();
                    if !sources.contains(&value) {
                        sources.push(value);
                    }
                }
            }
            let block = &mut self.data[index];
            for (_, pairs) in &work[index].outgoing {
                for &(value, _, fixed) in pairs {
                    let old = block.at_exit.get_or_insert_with(value, || empty.clone());
                    old.transfer = end;
                    if let Some(register) = fixed {
                        old.next_use = end;
                        old.use_weight = weight;
                        old.add_fixed(register, end);
                    }
                }
            }
        }
        incoming
    }

    fn walk(
        &mut self,
        id: BlockId,
        values: impl Iterator<Item = ValueId>,
        work: &mut BlockWork,
        empty: &Packed,
        live_in: &crate::scheduler::pressure::LiveValues,
        cx: &Context,
    ) -> Vec<(ValueId, Packed, bool)> {
        let weight = self.weight(id);
        let block = &mut self.data[self.blocks[&id]];

        let mut changed = Vec::new();
        for value in values {
            let summary = if work.ranges.contains_key(&value) {
                let (summary, previous) = work.walk(block, value, weight, empty);
                if summary == previous {
                    continue;
                }
                summary
            } else if let Some(exit) = block.at_exit.get(&value) {
                // Without events there is no tied read, so only a changed exit
                // could have requested this visit.
                exit.clone()
            } else {
                continue;
            };
            let live = live_in.contains(value);
            if live || cx.value(value).owner == crate::ir::ValueProducer::Block(id) {
                #[cfg(test)]
                work.entry.insert(value, summary.clone());
                changed.push((value, summary, live));
            }
        }
        changed
    }

    fn pass_back(
        &mut self,
        cx: &Context,
        incoming: &Incoming,
        empty: &Packed,
        entries: &[(ValueId, Packed, bool)],
    ) -> Vec<ValueId> {
        let at_exit = &mut self.data[self.blocks[&incoming.source]].at_exit;
        let mut changed = Vec::new();
        let distance = incoming.distance;
        for (value, summary, live) in entries {
            if *live {
                let new = if let Some(old) = at_exit.get(value) {
                    let new = merged(old, summary, distance);
                    if &new == old {
                        continue;
                    }
                    new
                } else if summary.next_use == NEVER
                    && summary.transfer == NEVER
                    && summary.hints.is_empty()
                    && summary.shape.local_before_use.is_empty()
                {
                    // First path, nothing to shift or clear. Share both payloads.
                    summary.clone()
                } else {
                    merged(empty, summary, distance)
                };
                at_exit.insert(*value, new);
                changed.push(*value);
                continue;
            }
            let Some(sources) = incoming.transfers.get(value) else {
                continue;
            };
            // Reconciliation may change registers at a phi. Only affinity
            // clobbers carry across the change of lifetime.
            let mut path = summary.clone();
            path.transfer = NEVER;
            if matches!(cx.value(*value).ty, Type::Register(_)) {
                path.next_use = NEVER;
                path.use_weight = 0.0;
            }
            if !path.shape.may_clobber.is_empty() {
                if path.shape.affinity_clobbers.is_empty() {
                    path.shape = empty.shape.clone();
                } else {
                    let shape = Rc::make_mut(&mut path.shape);
                    shape.may_clobber = RegisterUnits::EMPTY;
                    shape.local_before_use = RegisterUnits::EMPTY;
                }
            }
            for &source in sources {
                let old = at_exit.get(&source).unwrap_or(empty);
                let new = merged(old, &path, distance);
                if &new != old {
                    at_exit.insert(source, new);
                    changed.push(source);
                }
            }
        }
        changed
    }

    /// A cursor at the start of `block`. It shares the analysis.
    pub fn cursor(self: &Rc<Self>, block: BlockId) -> FlowCursor {
        FlowCursor {
            flow: Rc::clone(self),
            block,
            position: 0,
        }
    }
}

pub struct FlowCursor {
    flow: Rc<FlowInfo>,
    block: BlockId,
    pub position: i64,
}

impl FlowCursor {
    /// Python's `move`: advance to `operation` (ignored if not in the block).
    pub fn move_to(&mut self, operation: OperationId) {
        if let Some(&position) = self.flow.data[self.flow.blocks[&self.block]]
            .positions
            .get(&operation)
        {
            assert!(position >= self.position);
            self.position = position;
        }
    }

    /// Look ahead from the definitions of `operation`, past its own reads.
    pub fn move_past(&mut self, operation: OperationId) {
        if let Some(&position) = self.block_positions().get(&operation) {
            assert!(position >= self.position);
            self.position = position + DEFINE_PHASE;
        }
    }

    /// The positions of the operations of the cursor's block.
    pub fn block_positions(&self) -> &HashMap<OperationId, i64> {
        &self.flow.data[self.flow.blocks[&self.block]].positions
    }

    /// The positions left in the cursor's block.
    pub fn remaining(&self) -> i64 {
        self.flow.data[self.flow.blocks[&self.block]].end - self.position
    }

    pub fn lookahead(&self, value: ValueId) -> Summary {
        let block = &self.flow.data[self.flow.blocks[&self.block]];
        if let Some(range) = block.ranges.get(&value) {
            let suffix = &block.suffixes[range.clone()];
            let index = suffix.partition_point(|(p, _)| *p < self.position);
            if let Some((_, summary)) = suffix.get(index) {
                return summary.seen_from(self.position);
            }
        }
        match block.at_exit.get(&value) {
            Some(s) => s.seen_from(self.position),
            None => Summary::empty(),
        }
    }
}

/// Lookahead for every block. `copy_register_class` says where a preservation copy of a
/// fixed-register value may live, so that clobber summaries cover every legal representative.
pub fn compute_flow(
    cx: &Context,
    function: &MIFunction,
    liveness: &crate::scheduler::pressure::Liveness,
    loops: Rc<LoopInfo<BlockId>>,
    frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
    copy_register_class: Option<RegisterClassOf>,
) -> FlowInfo {
    compute_flow_with_entries(
        cx,
        function,
        liveness,
        loops,
        frequencies,
        copy_register_class,
    )
    .0
}

fn compute_flow_with_entries(
    cx: &Context,
    function: &MIFunction,
    liveness: &crate::scheduler::pressure::Liveness,
    loops: Rc<LoopInfo<BlockId>>,
    frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
    copy_register_class: Option<RegisterClassOf>,
) -> (FlowInfo, Vec<BlockWork>) {
    let blocks = function.blocks(cx);
    let mut possible_units: IdMap<ValueId, RegisterUnits> = IdMap::with_bound(cx.value_bound());
    // Keep the membership test after releasing the much larger unit table.
    // A transfer to a register argument alone does not give the source units.
    let mut has_units = IdSet::with_bound(cx.value_bound());
    let mut record = |value| {
        let units = units_of(cx, value, copy_register_class);
        if !units.is_empty() {
            has_units.insert(value);
        }
        possible_units.insert(value, units);
    };
    for &block in blocks {
        for &argument in cx.block(block).arguments() {
            record(argument);
        }
        for &operation in cx.block(block).operations() {
            for &result in cx.operation(operation).results() {
                record(result);
            }
        }
    }
    let (data, mut work): (Vec<_>, Vec<_>) = blocks
        .iter()
        .map(|&b| block_events(cx, b, liveness, &possible_units))
        .unzip();
    drop(possible_units);
    let mut flow = FlowInfo {
        blocks: blocks
            .iter()
            .copied()
            .enumerate()
            .map(|(i, b)| (b, i))
            .collect(),
        data,
        loops,
        frequencies,
    };
    let empty = Packed::empty();
    let incoming = flow.connect(blocks, &work, &empty);
    // A backward analysis: visit successors before predecessors on the first sweep.
    let mut worklist: VecDeque<BlockId> =
        postorder(blocks.iter().copied(), |b| cx.successors_iter(b)).into();
    let mut pending: IdSet<BlockId> = blocks.iter().copied().collect();
    // Absence means a first visit, which walks every value. Subsequent
    // visits need only changed exits and the transitive tied inheritors.
    let mut changed = vec![None::<HashSet<ValueId>>; blocks.len()];
    while let Some(block) = worklist.pop_front() {
        pending.remove(&block);
        let info = &mut work[flow.blocks[&block]];
        let values = if let Some(dirty) = &mut changed[flow.blocks[&block]] {
            info.walk_order(std::mem::take(dirty))
        } else {
            changed[flow.blocks[&block]] = Some(HashSet::default());
            let mut first = std::mem::take(&mut info.first);
            // Only values without events follow the definitions and reads.
            // They have no ties, so their order cannot affect inherited hints.
            let exit = &flow.data[flow.blocks[&block]].at_exit;
            first.extend(exit.keys().filter(|v| !info.ranges.contains_key(v)));
            first
        };
        let entries = flow.walk(
            block,
            values.into_iter().filter(|v| has_units.contains(v)),
            info,
            &empty,
            &liveness[&block].live_in,
            cx,
        );
        if entries.is_empty() {
            continue;
        }
        for edge in &incoming[flow.blocks[&block]] {
            let sources = flow.pass_back(cx, edge, &empty, &entries);
            if !sources.is_empty()
                && let Some(dirty) = &mut changed[flow.blocks[&edge.source]]
            {
                dirty.extend(sources);
                if pending.insert(edge.source) {
                    worklist.push_back(edge.source);
                }
            }
        }
    }
    (flow, work)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lookahead(body: &str, block: usize) -> Vec<Summary> {
        let module = crate::mir_parse::parse_file(format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64"
x = import x86
func @f scheduled {{
{body}
}}
"#
        ))
        .unwrap();
        let cx = &module.contexts[0];
        let f = &module.functions[0];
        let loops = crate::graph::loops::compute_loopinfo(
            f.entry(cx).unwrap(),
            |b| cx.predecessors_iter(b),
            |b| cx.successors_iter(b),
        );
        let live = crate::scheduler::pressure::compute_liveness(cx, f);
        let flow = Rc::new(compute_flow(cx, f, &live, Rc::new(loops), None, None));
        let b = f.blocks(cx)[block];
        let cursor = flow.cursor(b);
        cx.block(b)
            .arguments()
            .iter()
            .map(|&v| cursor.lookahead(v))
            .collect()
    }

    #[test]
    fn definitions_follow_their_own_reads() {
        let module = crate::mir_parse::parse_file(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64"
x = import x86
func @f scheduled {
  ^entry(%a:x.gr64, %b:x.gr64):
    %first:x.gr64, %f:x.eflags = x.ADD64rr %a:x.gr64, %b:x.gr64
    %second:x.gr64, %g:x.eflags = x.ADD64rr %first:x.gr64, %b:x.gr64
    x.RET64 %second:x.rax
}
"#,
        )
        .unwrap();
        let cx = &module.contexts[0];
        let f = &module.functions[0];
        let entry = f.entry(cx).unwrap();
        let loops = crate::graph::loops::compute_loopinfo(
            entry,
            |b| cx.predecessors_iter(b),
            |b| cx.successors_iter(b),
        );
        let live = crate::scheduler::pressure::compute_liveness(cx, f);
        let flow = Rc::new(compute_flow(cx, f, &live, Rc::new(loops), None, None));
        let [a, b] = *cx.block(entry).arguments() else {
            panic!()
        };
        let first = cx.block(entry).operations()[0];
        let mut cursor = flow.cursor(entry);
        cursor.move_to(first);
        assert!(cursor.lookahead(a).used());
        cursor.move_past(first);
        assert!(!cursor.lookahead(a).used());
        assert!(cursor.lookahead(b).used());
    }

    #[test]
    fn changed_exit_reaches_the_values_tied_to_it() {
        let answers = lookahead(
            r#"^entry(%a:x.gr64, %b:x.gr64):
  x.JMP_1
  > ^loop %a, %b
^loop(%wanted:x.gr64, %tied:x.gr64):
  %first:x.gr64, %f:x.eflags = x.ADD64rr %tied:x.gr64, %tied:x.gr64
  %last:x.gr64, %g:x.eflags = x.ADD64rr %first:x.gr64, %first:x.gr64
  x.JCC_1 [$x.equal] %g:x.eflags
  > ^loop %last, %tied
  > ^exit
^exit:
  x.RET64 %wanted:x.rdx"#,
            1,
        );
        let ahead = &answers[1];
        assert_eq!(ahead.desired_register(), Some(crate::x86::registers::R_RDX));
        assert_eq!(
            ahead.hints[0].distance,
            2 * 3 * 4 + 4 * LOOP_EXIT_PENALTY + 1
        );
        assert_eq!(ahead.distance(), 0);
    }

    #[test]
    fn parallel_edges_pass_their_own_values() {
        let answers = lookahead(
            r#"^entry(%a:x.gr64, %b:x.gr64, %through:x.gr64, %flags:x.eflags):
  x.JCC_1 [$x.equal] %flags:x.eflags
  > ^exit %a
  > ^exit %b
^exit(%target:x.gr64):
  %one:x.eflags = x.TEST64rr %through:x.gr64, %through:x.gr64
  %two:x.rax = x.MOV64ri [0]
  x.RET64 %target:x.rcx"#,
            0,
        );
        assert_eq!(answers[0], answers[1]);
        assert_eq!(
            answers[0].desired_register(),
            Some(crate::x86::registers::R_RCX)
        );
        assert_eq!(answers[0].transfer, 4);
        assert_eq!(answers[2].distance(), 1);
    }

    #[test]
    fn transfer_without_source_units_stops_at_the_block_entry() {
        let answers = lookahead(
            r#"^entry(%source:i64):
  x.JMP_1
  > ^middle
^middle:
  x.JMP_1
  > ^exit %source
^exit(%target:x.gr64):
  x.RET64 %target:x.rcx"#,
            0,
        );
        assert_eq!(answers[0], Summary::empty());
    }

    #[test]
    fn never_is_not_a_position() {
        assert_eq!(moved(NEVER, -8), NEVER);
        assert_eq!(moved(NEVER - 1, 8), NEVER);
    }
    fn eager_merge(old: &Packed, path: &Packed, distance: i64) -> Packed {
        let shift = |v: i64| (v + distance).min(NEVER);
        let mut choices = old.hints.as_ref().clone();
        choices.extend(path.hints.iter().map(|h| Hint {
            distance: shift(h.distance),
            ..*h
        }));
        choices.sort_by(|a, b| {
            a.register
                .name()
                .cmp(b.register.name())
                .then_with(|| b.weight.total_cmp(&a.weight))
                .then(a.distance.cmp(&b.distance))
        });
        choices.dedup_by_key(|h| h.register);
        Packed {
            next_use: old.next_use.min(shift(path.next_use)),
            transfer: old.transfer.min(shift(path.transfer)),
            use_weight: old.use_weight.max(path.use_weight),
            hints: Rc::new(choices),
            shape: Rc::new(Shape {
                may_clobber: old.shape.may_clobber.union(&path.shape.may_clobber),
                affinity_clobbers: old
                    .shape
                    .affinity_clobbers
                    .union(&path.shape.affinity_clobbers),
                local_before_use: RegisterUnits::EMPTY,
            }),
        }
    }

    // Keep the same local events, but sweep all values and edges to convergence.
    fn check_eager_flow(body: &str) {
        let module = crate::mir_parse::parse_file(format!(
            "target triple = \"x86_64-unknown-linux-gnu\"\ntarget datalayout = \"e-p:64:64\"\nx = import x86\nfunc @f scheduled {{\n{body}}}\n"
        )).unwrap();
        let cx = &module.contexts[0];
        let f = &module.functions[0];
        let blocks = f.blocks(cx);
        let live = crate::scheduler::pressure::compute_liveness(cx, f);
        let loops = crate::graph::loops::compute_loopinfo(
            f.entry(cx).unwrap(),
            |b| cx.predecessors_iter(b),
            |b| cx.successors_iter(b),
        );
        let (mut flow, mut work) =
            compute_flow_with_entries(cx, f, &live, Rc::new(loops), None, None);
        let expected: Vec<_> = work
            .iter_mut()
            .zip(&mut flow.data)
            .map(|(w, data)| {
                w.defined_hints.clear();
                (
                    std::mem::take(&mut w.entry),
                    std::mem::take(&mut data.at_exit),
                    std::mem::take(&mut data.ranges),
                    std::mem::take(&mut data.suffixes),
                )
            })
            .collect();
        let empty = Packed::empty();
        let incoming = flow.connect(blocks, &work, &empty);
        loop {
            let mut changed = false;
            for (i, &block) in blocks.iter().enumerate() {
                let w = &mut work[i];
                let values = w
                    .ranges
                    .keys()
                    .copied()
                    .chain(flow.data[i].at_exit.keys())
                    .collect();
                let weight = flow.weight(block);
                for value in w.results_first(values) {
                    let summary = if w.ranges.contains_key(&value) {
                        w.walk(&mut flow.data[i], value, weight, &empty).0
                    } else {
                        flow.data[i].at_exit[&value].clone()
                    };
                    let through = live[&block].live_in.contains(value);
                    if summary == empty
                        || (!through
                            && cx.value(value).owner != crate::ir::ValueProducer::Block(block))
                    {
                        continue;
                    }
                    w.entry.insert(value, summary.clone());
                    for edge in &incoming[i] {
                        let mut path = summary.clone();
                        let sources = if through {
                            std::slice::from_ref(&value)
                        } else {
                            path.transfer = NEVER;
                            Rc::make_mut(&mut path.shape).may_clobber = RegisterUnits::EMPTY;
                            if matches!(cx.value(value).ty, Type::Register(_)) {
                                path.next_use = NEVER;
                                path.use_weight = 0.0;
                            }
                            edge.transfers.get(&value).map_or(&[][..], Vec::as_slice)
                        };
                        let exits = &mut flow.data[flow.blocks[&edge.source]].at_exit;
                        for &source in sources {
                            let old = exits.get(&source).unwrap_or(&empty);
                            let new = eager_merge(old, &path, edge.distance);
                            if &new != old {
                                exits.insert(source, new);
                                changed = true;
                            }
                        }
                    }
                }
            }
            if !changed {
                break;
            }
        }
        for (i, (entry, exit, ranges, suffixes)) in expected.into_iter().enumerate() {
            assert_eq!(work[i].entry, entry);
            let data = &flow.data[i];
            assert_eq!(data.at_exit.len(), exit.len());
            for (v, summary) in exit.iter() {
                assert_eq!(data.at_exit.get(v), Some(summary));
            }
            assert_eq!(data.ranges.len(), ranges.len());
            for (value, range) in ranges {
                assert_eq!(data.suffixes[data.ranges[&value].clone()], suffixes[range]);
            }
        }
    }

    #[test]
    fn flow_matches_eager_sweeps_on_random_graphs() {
        use std::fmt::Write;
        let mut seed = 4711_u64;
        let mut pick = |n: usize| {
            seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
            (seed >> 32) as usize % n
        };
        for trial in 0..40 {
            let mut body = String::from(
                "^entry(%a:x.gr64, %b:x.gr64, %c:x.gr64, %flags:x.eflags):\n  x.JCC_1 [$x.equal] %flags:x.eflags\n  > ^b0 %a\n",
            );
            writeln!(body, "  > ^b{} %b", trial % 2).unwrap();
            for i in 0..6 {
                let class = ["gr64", "rdx"][pick(2)];
                writeln!(body, "^b{i}(%arg{i}:x.{class}):").unwrap();
                let mut values = vec![
                    "%a".to_string(),
                    "%b".to_string(),
                    "%c".to_string(),
                    format!("%arg{i}"),
                ];
                for j in 0..pick(4) {
                    let v = &values[pick(values.len())];
                    let reg = ["rax", "rcx", "rdx"][pick(3)];
                    match pick(4) {
                        0 => writeln!(body, "  %clobber{i}_{j}:x.{reg} = x.MOV64ri [0]").unwrap(),
                        1 => {
                            writeln!(body, "  %t{i}_{j}:x.gr64, %f{i}_{j}:x.eflags = x.ADD64rr {v}:x.gr64, {v}:x.gr64").unwrap();
                            values.push(format!("%t{i}_{j}"));
                        }
                        _ => writeln!(
                            body,
                            "  %read{i}_{j}:x.eflags = x.TEST64rr {v}:x.{reg}, {v}:x.gr64"
                        )
                        .unwrap(),
                    }
                }
                writeln!(body, "  x.JCC_1 [$x.equal] %flags:x.eflags").unwrap();
                // Every odd trial enters the 0-1 cycle twice. Include parallel transfers.
                let first = (i + 1) % 6;
                let second = if i == 1 {
                    0
                } else if i == 3 {
                    first
                } else {
                    pick(6)
                };
                for target in [first, second] {
                    writeln!(body, "  > ^b{target} {}", values[pick(values.len())]).unwrap();
                }
            }
            check_eager_flow(&body);
        }
    }

    #[test]
    fn flow_saturates_before_moving_to_a_cursor() {
        let mut old = Packed::empty();
        old.use_weight = 1.0;
        old.add_fixed(crate::x86::registers::R_RAX, NEVER);
        let mut path = Packed::empty();
        path.use_weight = 1.0;
        path.next_use = NEVER - 1;
        path.transfer = NEVER - 2;
        path.add_fixed(crate::x86::registers::R_RAX, NEVER - 1);
        let result = merged(&old, &path, 4);
        assert_eq!(result, eager_merge(&old, &path, 4));
        assert!(Rc::ptr_eq(&old.hints, &result.hints));
        assert_eq!(result.seen_from(4), old.seen_from(0));
        assert_eq!(result.seen_from(4).distance(), NO_NEXT_USE);
    }
}
