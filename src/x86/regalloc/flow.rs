//! Immutable lookahead for allocation of a scheduled function (Python `regalloc/flow.py`).
//!
//! Build after critical-edge splitting and before allocation mutates operands.
//!
//! Public API:
//! - `compute_flow(cx, function, &liveness, loops: Rc<LoopInfo<BlockId>>,
//!   frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
//!   copy_register_class: Option<&dyn Fn(&Context, ValueId) -> Option<RegisterClass>>) -> FlowInfo`
//!   (`liveness`: `&crate::x86::schedule::pressure::Liveness` from `compute_liveness`).
//! - `FlowInfo { blocks, loops (pub, Rc<LoopInfo>), frequencies }`, `FlowInfo::weight(block)`,
//!   `FlowInfo::cursor(self: &Rc<FlowInfo>, block) -> FlowCursor` (the cursor owns an `Rc<FlowInfo>`).
//! - `FlowCursor::move_to(operation)` (Python `move`), `FlowCursor::lookahead(value) -> Summary`.
//! - `Summary { next_use, transfer, use_weight, may_clobber, affinity_clobbers, local_before_use,
//!   hints }` (distances in quarter positions), `Summary::distance()`, `Summary::desired_register()`,
//!   built by `lookahead` from the analysis's `Packed` summaries, which share their `Shape`,
//!   `Hint { register, distance, weight }`, `EMPTY` via `Summary::empty()`.

use super::nextuse::{LOOP_EXIT_PENALTY, NO_NEXT_USE};
use super::support::bounded_weight;
use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::dfs::postorder;
use crate::graph::loops::LoopInfo;
use crate::hash::HashMap;
use crate::ir::{BlockId, IdMap, IdSet, OperationId, Trait, ValueId};
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::value_of_operand;
use crate::x86::registers::{Register, RegisterClass, RegisterUnits};
use crate::x86::schedule::normal::clobbered_register_units;
use crate::x86::schedule::pressure::operand_tied_result;
use std::collections::VecDeque;
use std::rc::Rc;

/// Four positions per instruction: fixed-input conflicts, reads, writes, defs.
const NEVER: i64 = 4 * NO_NEXT_USE;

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

/// What a shift leaves alone: the weight, the register units and the hints, whose distances
/// a [`Packed`] summary shifts as it reads them. Summaries share it where it is the same, as
/// Python's share the objects that a shift by zero returns.
#[derive(Debug)]
struct Shape {
    use_weight: f64,
    may_clobber: RegisterUnits,
    affinity_clobbers: RegisterUnits,
    local_before_use: RegisterUnits,
    /// The distances before the summary's `offset`.
    hints: Vec<Hint>,
}

/// A [`Summary`] as the analysis keeps it: the distances that a shift moves, and a shared
/// [`Shape`] whose hint distances are `offset` further, up to `NEVER`. Shifts are never
/// negative, so shifting the offset once gives what shifting each hint each time gave.
#[derive(Clone, Debug)]
struct Packed {
    next_use: i64,
    transfer: i64,
    offset: i64,
    shape: Rc<Shape>,
}

impl Packed {
    fn empty(shape: &Rc<Shape>) -> Self {
        Packed {
            next_use: NEVER,
            transfer: NEVER,
            offset: 0,
            shape: Rc::clone(shape),
        }
    }

    fn hints(&self) -> impl Iterator<Item = Hint> + '_ {
        let offset = self.offset;
        self.shape.hints.iter().map(move |h| Hint {
            register: h.register,
            distance: (h.distance + offset).min(NEVER),
            weight: h.weight,
        })
    }

    /// The summary as the allocator reads it.
    fn summary(&self) -> Summary {
        Summary {
            next_use: self.next_use,
            transfer: self.transfer,
            use_weight: self.shape.use_weight,
            may_clobber: self.shape.may_clobber,
            affinity_clobbers: self.shape.affinity_clobbers,
            local_before_use: self.shape.local_before_use,
            hints: self.hints().collect(),
        }
    }

    /// `self` with `next_use`, `transfer` and the shape given, whose hint distances are final.
    /// The shape is `self`'s or `other`'s when it is the same to the bit.
    fn with(&self, other: Option<&Packed>, next_use: i64, transfer: i64, shape: Shape) -> Packed {
        for base in std::iter::once(self).chain(other) {
            if base.same_shape(&shape) {
                return Packed {
                    next_use,
                    transfer,
                    offset: base.offset,
                    shape: Rc::clone(&base.shape),
                };
            }
        }
        Packed {
            next_use,
            transfer,
            offset: 0,
            shape: Rc::new(shape),
        }
    }

    fn same_shape(&self, shape: &Shape) -> bool {
        let own = &self.shape;
        own.use_weight.to_bits() == shape.use_weight.to_bits()
            && own.may_clobber == shape.may_clobber
            && own.affinity_clobbers == shape.affinity_clobbers
            && own.local_before_use == shape.local_before_use
            && own.hints.len() == shape.hints.len()
            && self.hints().zip(&shape.hints).all(|(a, b)| {
                a.register == b.register
                    && a.distance == b.distance
                    && a.weight.to_bits() == b.weight.to_bits()
            })
    }

    fn shape_with(&self, hints: Vec<Hint>) -> Shape {
        Shape {
            use_weight: self.shape.use_weight,
            may_clobber: self.shape.may_clobber,
            affinity_clobbers: self.shape.affinity_clobbers,
            local_before_use: self.shape.local_before_use,
            hints,
        }
    }
}

/// Equal as the summaries are equal (`Summary`'s `PartialEq`).
impl PartialEq for Packed {
    fn eq(&self, other: &Packed) -> bool {
        if self.next_use != other.next_use || self.transfer != other.transfer {
            return false;
        }
        let (a, b) = (&self.shape, &other.shape);
        if Rc::ptr_eq(a, b) && self.offset == other.offset && !a.use_weight.is_nan() {
            return !a.hints.iter().any(|h| h.weight.is_nan());
        }
        a.use_weight == b.use_weight
            && a.may_clobber == b.may_clobber
            && a.affinity_clobbers == b.affinity_clobbers
            && a.local_before_use == b.local_before_use
            && a.hints.len() == b.hints.len()
            && self.hints().zip(other.hints()).all(|(x, y)| x == y)
    }
}

fn shift(summary: &Packed, distance: i64) -> Packed {
    debug_assert!(distance >= 0, "a shift backwards");
    if distance == 0 {
        return summary.clone();
    }
    Packed {
        next_use: (summary.next_use + distance).min(NEVER),
        transfer: (summary.transfer + distance).min(NEVER),
        offset: summary.offset + distance,
        shape: Rc::clone(&summary.shape),
    }
}

fn merge(first: &Packed, second: &Packed) -> Packed {
    // min((first, second), key=(next_use, -use_weight)): only its next_use is used.
    let (a, b) = (&first.shape, &second.shape);
    // Merged into nothing, a summary stays as it is where `hints` would not reorder its hints.
    if first.next_use == NEVER
        && first.transfer == NEVER
        && a.use_weight.to_bits() == 0.0f64.to_bits()
        && a.may_clobber.is_empty()
        && a.affinity_clobbers.is_empty()
        && a.hints.is_empty()
        && b.local_before_use.is_empty()
        && (b.use_weight > 0.0 || b.use_weight.to_bits() == 0.0f64.to_bits())
        && b.hints
            .windows(2)
            .all(|w| w[0].register != w[1].register && w[0].register.name() <= w[1].register.name())
    {
        return second.clone();
    }
    let second_nearer = second.next_use < first.next_use
        || (second.next_use == first.next_use && -b.use_weight < -a.use_weight);
    let nearest = if second_nearer { second } else { first };
    let first_hints: Vec<Hint> = first.hints().collect();
    let second_hints: Vec<Hint> = second.hints().collect();
    let shape = Shape {
        use_weight: if b.use_weight > a.use_weight {
            b.use_weight
        } else {
            a.use_weight
        },
        may_clobber: a.may_clobber.union(&b.may_clobber),
        affinity_clobbers: a.affinity_clobbers.union(&b.affinity_clobbers),
        local_before_use: RegisterUnits::EMPTY,
        hints: hints(&[&first_hints, &second_hints]),
    };
    second.with(
        Some(first),
        nearest.next_use,
        first.transfer.min(second.transfer),
        shape,
    )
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

type Suffix = (Vec<i64>, Vec<Packed>);

/// The register class a preservation copy of a value may live in.
type RegisterClassOf<'a> = &'a dyn Fn(&Context, ValueId) -> Option<RegisterClass>;

pub struct BlockFlow {
    pub block: BlockId,
    pub positions: HashMap<OperationId, i64>,
    events: Vec<Event>,
    pub end: i64,
    /// Edges and constraints are captured before argument demotion renumbers them.
    /// Per edge: its destination and (source value, destination argument, the register a fixed
    /// destination argument demands).
    // Python's list of tuples.
    #[allow(clippy::type_complexity)]
    pub outgoing: Vec<(BlockId, Vec<(ValueId, ValueId, Option<Register>)>)>,
    pub live_in: Vec<ValueId>,
    pub arguments: Vec<ValueId>,
    suffixes: HashMap<ValueId, Suffix>,
    at_exit: HashMap<ValueId, Packed>,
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
    liveness: &crate::x86::schedule::pressure::Liveness,
    possible_units: &IdMap<ValueId, RegisterUnits>,
) -> BlockFlow {
    let nonzero = |v: ValueId| possible_units.get(&v).copied().filter(|u| !u.is_empty());
    let mut events: Vec<Event> = Vec::new();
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
                events.push(Event {
                    value: result,
                    position: position + 3,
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
            .operation(operation)
            .properties::<OperationProperties>()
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
                        tied = Some(cx.operation(operation).results()[index]);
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
    // Stable order at equal positions (descending, ties in insertion order).
    events.sort_by_key(|e| std::cmp::Reverse(e.position));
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
    BlockFlow {
        block,
        positions,
        events,
        end,
        outgoing,
        live_in: liveness[&block]
            .live_in
            .iter()
            .filter(|&v| nonzero(v).is_some())
            .collect(),
        arguments: cx
            .block(block)
            .arguments()
            .iter()
            .copied()
            .filter(|&a| nonzero(a).is_some())
            .collect(),
        suffixes: HashMap::default(),
        at_exit: HashMap::default(),
    }
}

pub struct FlowInfo {
    pub blocks: IdMap<BlockId, BlockFlow>,
    entries: IdMap<BlockId, HashMap<ValueId, Packed>>,
    /// The shape of `Summary::empty()`, shared.
    empty: Rc<Shape>,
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

    fn exit(&self, block: &BlockFlow) -> HashMap<ValueId, Packed> {
        let mut result: HashMap<ValueId, Packed> = HashMap::default();
        let empty = Packed::empty(&self.empty);
        let weight = self.weight(block.block);
        for (target, transfers) in &block.outgoing {
            let penalty = self.penalty(block.block, *target);
            let incoming = &self.entries[target];
            let mut pairs: Vec<(ValueId, ValueId, bool, Option<Register>)> = self.blocks[target]
                .live_in
                .iter()
                .map(|&v| (v, v, false, None))
                .collect();
            pairs.extend(transfers.iter().map(|&(s, d, f)| (s, d, true, f)));
            for (source, destination, is_transfer, fixed) in pairs {
                let shifted = shift(incoming.get(&destination).unwrap_or(&empty), penalty);
                if !is_transfer && shifted.shape.local_before_use.is_empty() {
                    let merged = merge(result.get(&source).unwrap_or(&empty), &shifted);
                    result.insert(source, merged);
                    continue;
                }
                let mut next_use = shifted.next_use;
                let mut transfer = shifted.transfer;
                let mut use_weight = shifted.shape.use_weight;
                let mut may_clobber = shifted.shape.may_clobber;
                let mut hint_list: Vec<Hint> = shifted.hints().collect();
                if is_transfer {
                    // Reconciliation may change the register at a phi. A clobber of the
                    // destination's later lifetime therefore does not constrain the source's
                    // current register.
                    transfer = 0;
                    may_clobber = RegisterUnits::EMPTY;
                    if let Some(register) = fixed {
                        next_use = 0;
                        use_weight = weight;
                        hint_list = hints(&[
                            &hint_list,
                            &[Hint {
                                register,
                                distance: 0,
                                weight,
                            }],
                        ]);
                    }
                }
                let shape = Shape {
                    use_weight,
                    may_clobber,
                    affinity_clobbers: shifted.shape.affinity_clobbers,
                    local_before_use: RegisterUnits::EMPTY,
                    hints: hint_list,
                };
                let summary = shifted.with(None, next_use, transfer, shape);
                let merged = merge(result.get(&source).unwrap_or(&empty), &summary);
                result.insert(source, merged);
            }
        }
        result
    }

    fn summarize(&mut self, block_id: BlockId) -> HashMap<ValueId, Packed> {
        let (entry, suffixes, at_exit) = {
            let block = &self.blocks[&block_id];
            let empty = Packed::empty(&self.empty);
            let weight = self.weight(block.block);
            let at_exit = self.exit(block);
            let mut current: HashMap<ValueId, (Packed, i64)> = at_exit
                .iter()
                .map(|(&v, s)| (v, (s.clone(), block.end)))
                .collect();
            let mut definitions: HashMap<ValueId, Packed> = HashMap::default();
            let mut suffixes: HashMap<ValueId, Suffix> = HashMap::default();
            for event in &block.events {
                let (value, position) = (event.value, event.position);
                let summary = {
                    // Nothing follows a value's last event. That may lie behind the block's end, as
                    // an `UNREACHABLE_KEEP`, which takes no distance, reads registers.
                    let summary = match current.get(&value) {
                        Some((later, anchor)) => shift(later, anchor - position),
                        None => empty.clone(),
                    };
                    match event.kind {
                        Kind::Clobber
                            if summary.shape.may_clobber.contains(&event.units)
                                && summary.shape.affinity_clobbers.contains(&event.units)
                                && summary.shape.local_before_use.contains(&event.units)
                                && !summary
                                    .shape
                                    .hints
                                    .iter()
                                    .any(|h| h.register.units().intersects(&event.units)) =>
                        {
                            summary
                        }
                        Kind::Clobber => {
                            let units = &event.units;
                            let kept: Vec<Hint> = summary
                                .hints()
                                .filter(|h| !h.register.units().intersects(units))
                                .collect();
                            let shape = Shape {
                                use_weight: summary.shape.use_weight,
                                may_clobber: summary.shape.may_clobber.union(units),
                                affinity_clobbers: summary.shape.affinity_clobbers.union(units),
                                local_before_use: summary.shape.local_before_use.union(units),
                                hints: kept,
                            };
                            summary.with(None, summary.next_use, summary.transfer, shape)
                        }
                        Kind::Use
                            if event.fixed.is_none()
                                && event.tied.is_none()
                                && summary.shape.use_weight.to_bits() == weight.to_bits()
                                && summary.shape.local_before_use.is_empty() =>
                        {
                            Packed {
                                next_use: 0,
                                ..summary
                            }
                        }
                        Kind::Use => {
                            let mut new_hints: Vec<Hint> = summary.hints().collect();
                            if let Some(fixed) = event.fixed {
                                new_hints = hints(&[
                                    &new_hints,
                                    &[Hint {
                                        register: fixed,
                                        distance: 0,
                                        weight,
                                    }],
                                ]);
                            }
                            if let Some(tied) = event.tied {
                                // Its DEFINE was visited earlier in this reverse walk.
                                let inherited: Vec<Hint> =
                                    shift(&definitions[&tied], 2).hints().collect();
                                new_hints = hints(&[&new_hints, &inherited]);
                            }
                            let mut shape = summary.shape_with(new_hints);
                            shape.use_weight = weight;
                            shape.local_before_use = RegisterUnits::EMPTY;
                            summary.with(None, 0, summary.transfer, shape)
                        }
                        Kind::Define => {
                            definitions.insert(value, summary.clone());
                            summary
                        }
                    }
                };
                let (positions, summaries) = suffixes.entry(value).or_default();
                // Merge repeated operands at one phase into one cursor answer.
                if positions.last() == Some(&position) {
                    *summaries.last_mut().expect("a summary") = summary.clone();
                } else {
                    positions.push(position);
                    summaries.push(summary.clone());
                }
                current.insert(value, (summary, position));
            }
            for (positions, summaries) in suffixes.values_mut() {
                positions.reverse();
                summaries.reverse();
            }
            let mut entry = HashMap::default();
            for &value in block.live_in.iter().chain(&block.arguments) {
                let (summary, anchor) = match current.get(&value) {
                    Some((s, a)) => (s, *a),
                    None => (&empty, block.end),
                };
                entry.insert(value, shift(summary, anchor));
            }
            (entry, suffixes, at_exit)
        };
        let block = self.blocks.get_mut(&block_id).expect("a block");
        block.suffixes = suffixes;
        block.at_exit = at_exit;
        entry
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
        if let Some(&position) = self.flow.blocks[&self.block].positions.get(&operation) {
            assert!(position >= self.position);
            self.position = position;
        }
    }

    /// The positions of the operations of the cursor's block.
    pub fn block_positions(&self) -> &HashMap<OperationId, i64> {
        &self.flow.blocks[&self.block].positions
    }

    /// The positions left in the cursor's block.
    pub fn remaining(&self) -> i64 {
        self.flow.blocks[&self.block].end - self.position
    }

    pub fn lookahead(&self, value: ValueId) -> Summary {
        let block = &self.flow.blocks[&self.block];
        if let Some((positions, summaries)) = block.suffixes.get(&value) {
            let index = positions.partition_point(|&p| p < self.position);
            if index < positions.len() {
                return shift(&summaries[index], positions[index] - self.position).summary();
            }
        }
        match block.at_exit.get(&value) {
            Some(s) => shift(s, block.end - self.position).summary(),
            None => shift(&Packed::empty(&self.flow.empty), block.end - self.position).summary(),
        }
    }
}

/// Lookahead for every block. `copy_register_class` says where a preservation copy of a
/// fixed-register value may live, so that clobber summaries cover every legal representative.
pub fn compute_flow(
    cx: &Context,
    function: &MIFunction,
    liveness: &crate::x86::schedule::pressure::Liveness,
    loops: Rc<LoopInfo<BlockId>>,
    frequencies: Option<Rc<BlockFrequencyInfo<BlockId>>>,
    copy_register_class: Option<RegisterClassOf>,
) -> FlowInfo {
    let blocks = function.blocks(cx);
    let mut possible_units: IdMap<ValueId, RegisterUnits> = IdMap::with_bound(cx.value_bound());
    for &block in blocks {
        for &argument in cx.block(block).arguments() {
            possible_units.insert(argument, units_of(cx, argument, copy_register_class));
        }
        for &operation in cx.block(block).operations() {
            for &result in cx.operation(operation).results() {
                possible_units.insert(result, units_of(cx, result, copy_register_class));
            }
        }
    }
    let mut flow = FlowInfo {
        blocks: blocks
            .iter()
            .map(|&b| (b, block_events(cx, b, liveness, &possible_units)))
            .collect(),
        entries: blocks.iter().map(|&b| (b, HashMap::default())).collect(),
        empty: Rc::new(Shape {
            use_weight: 0.0,
            may_clobber: RegisterUnits::EMPTY,
            affinity_clobbers: RegisterUnits::EMPTY,
            local_before_use: RegisterUnits::EMPTY,
            hints: Vec::new(),
        }),
        loops,
        frequencies,
    };
    // A backward analysis: visit successors before predecessors on the first sweep.
    let mut worklist: VecDeque<BlockId> =
        postorder(blocks.iter().copied(), |b| cx.successors_iter(b)).into();
    let mut pending: IdSet<BlockId> = blocks.iter().copied().collect();
    while let Some(block) = worklist.pop_front() {
        pending.remove(&block);
        let entry = flow.summarize(block);
        if entry == flow.entries[&block] {
            continue;
        }
        flow.entries.insert(block, entry);
        for predecessor in cx.predecessors(block) {
            if pending.insert(predecessor) {
                worklist.push_back(predecessor);
            }
        }
    }
    flow
}
