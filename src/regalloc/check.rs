//! Check that allocation preserved the value behind each register read
//! (Python regalloc/check.py). Only the original snapshot and the current
//! MIR are inputs. No allocator choices, liveness or spill maps are trusted.
use super::filled_stores::Transfer;
use crate::bytes::ByteString;
use crate::graph::dfs::postorder;
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, EdgeId, OpId, OperationId, Trait, ValueId};
use crate::mir::dead_code::has_effect;
use crate::mir::equal_arguments::equal_arguments;
use crate::mir::state::is_arbitrary;
use crate::mir::x86_instructions::instruction_of;
use crate::mir::{Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{operand_value, value_of_operand};
use crate::x86::placement::is_frame_ready;
use crate::x86::regalloc::hooks::value_flow::{self, ConstantRead, OperandSource};
use crate::x86::regalloc::hooks::{self, SlotId};
use std::cell::OnceCell;
use std::collections::{BTreeSet, VecDeque};
use std::rc::Rc;
mod report;

fn register(cx: &Context, v: ValueId) -> bool {
    matches!(cx.value(v).ty, Type::Class(_) | Type::Register(_)) && !is_arbitrary(cx, v)
}
fn invariant(cx: &Context, op: OperationId) -> bool {
    !cx.has_trait(op, &Trait::Distinct)
        && cx.operation(op).operands().iter().all(|&id| {
            let v = value_of_operand(cx, id);
            is_arbitrary(cx, v) || is_frame_ready(cx, v)
        })
}
fn slots(f: &MIFunction) -> HashMap<ByteString, SlotId> {
    f.stack_objects
        .iter()
        .enumerate()
        .filter(|(_, s)| s.incoming_offset.is_none())
        .map(|(i, s)| (s.name.clone(), SlotId(i)))
        .collect()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
struct Item(ValueId, Option<u32>);
// Sorted and duplicate-free. Copies of equal constants can carry many identities.
type Contents = Rc<[Item]>;
fn contents(mut items: Vec<Item>) -> Contents {
    items.sort_unstable();
    items.dedup();
    items.into()
}
fn whole(v: ValueId) -> Contents {
    Rc::from([Item(v, None)])
}

struct Original {
    name: OpId,
    operands: Vec<Option<ValueId>>,
    swaps: Vec<(usize, usize)>,
    removable: bool,
}

struct Recipe {
    properties: Option<OperationProperties>,
    results: Vec<ValueId>,
}

fn properties(cx: &Context, op: OperationId) -> Option<OperationProperties> {
    cx.properties::<OperationProperties>(op)
        .cloned()
        .map(|mut p| {
            p.operand_constraints = Default::default();
            p
        })
}

/// IDs are append-only in one Context, including deleted operations and
/// edges. Save their opcode and operands before they can be invalidated.
#[derive(Default)]
pub struct ValueFlowSnapshot {
    operations: HashMap<OperationId, Original>,
    // An allocated copy may move from a jump block to its sole predecessor.
    hoisted: HashMap<(OperationId, BlockId), Vec<Option<ValueId>>>,
    order: Vec<OperationId>,
    producers: HashMap<ValueId, OperationId>,
    definitions: HashSet<ValueId>,
    incoming: HashMap<EdgeId, HashMap<ValueId, ValueId>>,
    arguments: HashMap<BlockId, Vec<ValueId>>,
    argument_blocks: HashMap<ValueId, BlockId>,
    invariant: HashMap<OpId, Vec<Recipe>>,
    invariant_values: HashSet<ValueId>,
    constant_reads: HashMap<ConstantRead, Vec<Item>>,
    register_constants: HashMap<u64, Vec<ValueId>>,
    narrow_moves: HashMap<(ValueId, u32, OpId), Vec<ValueId>>,
    names: HashMap<ValueId, String>,
    leaders: HashMap<ValueId, ValueId>,
    twins: HashMap<ValueId, Contents>,
}
impl ValueFlowSnapshot {
    fn missing(&self, cx: &Context, present: impl Fn(OperationId) -> bool) -> Vec<String> {
        let mut errors = vec![];
        for &op in &self.order {
            let original = &self.operations[&op];
            if !original.removable && !present(op) {
                errors.push(format!(
                    "{}, reading registers or ordered by state, was removed",
                    cx.op_name(original.name).name
                ));
            }
        }
        errors
    }
    fn leader(&self, v: ValueId) -> ValueId {
        self.leaders.get(&v).copied().unwrap_or(v)
    }
}

pub fn snapshot_value_flow(cx: &Context, f: &MIFunction) -> ValueFlowSnapshot {
    let mut s = ValueFlowSnapshot {
        names: crate::mir_print::value_names(cx, f),
        leaders: equal_arguments(cx, f, &|_, _| true).into_iter().collect(),
        ..Default::default()
    };
    let slots = slots(f);
    let allocated = f
        .properties
        .contains(&crate::mir::FunctionProperty::RegistersAssigned);
    for &block in f.blocks(cx) {
        let b = cx.block(block);
        let args: Vec<_> = b
            .arguments()
            .iter()
            .copied()
            .filter(|&v| register(cx, v))
            .collect();
        for &v in &args {
            s.argument_blocks.insert(v, block);
        }
        for &edge in b.incoming() {
            let mut incoming = HashMap::default();
            for &arg in &args {
                let v = value_of_operand(cx, cx.edge(edge).operands()[cx.value(arg).number()]);
                if register(cx, v) {
                    incoming.insert(arg, v);
                }
            }
            s.incoming.insert(edge, incoming);
        }
        s.arguments.insert(block, args);
        for &op in b.operations() {
            let operation = cx.operation(op);
            let name = operation.name;
            let operands = operation
                .operands()
                .iter()
                .map(|&id| {
                    let v = value_of_operand(cx, id);
                    register(cx, v).then_some(v)
                })
                .collect();
            let swaps = hooks::can_commute(cx, op)
                .iter()
                .map(|swap| (swap.index0, swap.index1))
                .collect();
            let inv = invariant(cx, op);
            s.order.push(op);
            s.operations.insert(
                op,
                Original {
                    name,
                    operands,
                    swaps,
                    removable: inv || !has_effect(cx, op),
                },
            );
            let mut registers = Vec::new();
            for &v in operation.results() {
                s.producers.insert(v, op);
                if register(cx, v) {
                    s.definitions.insert(v);
                    registers.push(v);
                }
            }
            if let Some(Transfer::Move { pairs, bits }) = hooks::classify_transfer(cx, op, &slots) {
                if let Some(bits) = bits {
                    for (i, j) in pairs {
                        let v = s.leader(operand_value(cx, op, i));
                        s.narrow_moves
                            .entry((v, bits, name))
                            .or_default()
                            .push(operation.results()[j]);
                    }
                } else if allocated
                    && let [edge] = b.incoming()
                    && let &[(index, _)] = pairs.as_slice()
                    && cx.edge(*edge).source != block
                    && let Some(&source) = s.incoming[edge].get(&operand_value(cx, op, index))
                {
                    // Keep the incoming name before hoisting removes the argument.
                    let mut inputs = s.operations[&op].operands.clone();
                    inputs[index] = Some(source);
                    s.hoisted.insert((op, cx.edge(*edge).source), inputs);
                }
            }
            if inv && !registers.is_empty() {
                s.invariant.entry(name).or_default().push(Recipe {
                    properties: properties(cx, op),
                    results: operation.results().to_vec(),
                });
                s.invariant_values.extend(operation.results());
                if let Some(key) = value_flow::constant_read(cx, f, op) {
                    s.constant_reads
                        .entry(key)
                        .or_default()
                        .extend(registers.iter().map(|&v| Item(v, None)));
                }
                if let Some(k) = hooks::register_constant(cx, op) {
                    s.register_constants.entry(k).or_default().extend(registers);
                }
            }
        }
    }
    s.twins = sibling_twins(cx, f, &s);
    s
}

/// Edge moves can hoist one common computation from sibling blocks. Only
/// results in different blocks with identical inputs and properties qualify.
fn sibling_twins(
    cx: &Context,
    f: &MIFunction,
    s: &ValueFlowSnapshot,
) -> HashMap<ValueId, Contents> {
    use crate::mir::verify_registers::assigned_register;
    use crate::x86::registers::Register;
    type Groups =
        HashMap<(BlockId, OpId, Vec<ValueId>, Vec<Option<Register>>), Vec<Vec<OperationId>>>;
    let allocated = f
        .properties
        .contains(&crate::mir::FunctionProperty::RegistersAssigned);
    let mut groups = Groups::default();
    for &b in f.blocks(cx) {
        let [e] = cx.block(b).incoming() else {
            continue;
        };
        for &op in cx.block(b).operations() {
            let o = cx.operation(op);
            if has_effect(cx, op)
                || cx.has_trait(op, &Trait::Distinct)
                || invariant(cx, op)
                || !o.results().iter().any(|v| s.definitions.contains(v))
            {
                continue;
            }
            let Some(read) = s.operations[&op]
                .operands
                .iter()
                .map(|v| v.map(|v| s.leader(v)))
                .collect::<Option<Vec<_>>>()
            else {
                continue;
            };
            // Allocated siblings may copy a single source to several
            // destinations in different orders. Match by destination too.
            let writes = if allocated {
                o.results()
                    .iter()
                    .map(|&v| assigned_register(cx, v))
                    .collect()
            } else {
                Vec::new()
            };
            let candidates = groups
                .entry((cx.edge(*e).source, o.name, read, writes))
                .or_default();
            if let Some(g) = candidates.iter_mut().find(|g| {
                cx.operation(g[0]).block != Some(b) && properties(cx, g[0]) == properties(cx, op)
            }) {
                g.push(op)
            } else {
                candidates.push(vec![op])
            }
        }
    }
    let mut twins = HashMap::default();
    for group in groups.into_values().flatten().filter(|g| g.len() > 1) {
        for i in 0..cx.operation(group[0]).results().len() {
            let results = contents(
                group
                    .iter()
                    .map(|&o| Item(cx.operation(o).results()[i], None))
                    .collect(),
            );
            for &Item(v, _) in results.iter() {
                if s.definitions.contains(&v) {
                    twins.insert(v, results.clone());
                }
            }
        }
    }
    twins
}

type Values = HashSet<ValueId>;
/// Compute live-ins afresh, including uses on outgoing edges.
fn live_ins(cx: &Context, f: &MIFunction) -> HashMap<BlockId, Values> {
    let mut defs = HashMap::default();
    let mut live = HashMap::default();
    for &b in f.blocks(cx) {
        let block = cx.block(b);
        let mut defined: Values = block.arguments().iter().copied().collect();
        let mut used = Values::default();
        let mut read = |ops: &[_], defined: &Values| {
            for &id in ops {
                let v = value_of_operand(cx, id);
                if !defined.contains(&v) && register(cx, v) {
                    used.insert(v);
                }
            }
        };
        for &op in block.operations() {
            read(cx.operation(op).operands(), &defined);
            defined.extend(cx.operation(op).results());
        }
        for &e in block.outgoing() {
            read(cx.edge(e).operands(), &defined);
        }
        live.insert(b, used);
        defs.insert(b, defined);
    }
    // Union only grows. Propagate from each changed block to its predecessors.
    let mut queue: VecDeque<_> = f.blocks(cx).iter().rev().copied().collect();
    let mut queued: HashSet<_> = queue.iter().copied().collect();
    while let Some(b) = queue.pop_front() {
        queued.remove(&b);
        for p in cx.predecessors_iter(b) {
            if p == b {
                continue;
            }
            let [Some(from), Some(to)] = live.get_disjoint_mut([&b, &p]) else {
                unreachable!()
            };
            let n = to.len();
            to.extend(from.difference(&defs[&p]).copied());
            if to.len() != n && queued.insert(p) {
                queue.push_back(p)
            }
        }
    }
    live
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Location {
    Register(ValueId),
    Slot(SlotId),
}
type FlowState = HashMap<Location, Contents>;
fn get(state: &FlowState, loc: Location) -> &[Item] {
    state.get(&loc).map_or(&[], AsRef::as_ref)
}

#[derive(Clone, Copy)]
enum Source {
    Moved(ValueId),
    Loaded(SlotId, BlockId),
    Joined(BlockId, usize),
    Inserted(OperationId),
}

struct Checker<'a> {
    cx: &'a Context,
    f: &'a MIFunction,
    s: &'a ValueFlowSnapshot,
    live: HashMap<BlockId, Values>,
    exit: HashMap<BlockId, FlowState>,
    slots: HashMap<ByteString, SlotId>,
    stores: BTreeSet<SlotId>,
    transfers: HashMap<OperationId, Transfer>,
    replaced: HashSet<OperationId>,
    recreated: HashMap<OperationId, Vec<Contents>>,
    truncations: BTreeSet<u32>,
    present: Values,
    sources: HashMap<ValueId, Source>,
    names: OnceCell<HashMap<ValueId, String>>,
    errors: Vec<String>,
    reported: HashMap<ValueId, (usize, usize)>,
    traced: Values,
    value_bits: fn(&Context, ValueId) -> Option<u32>,
    operand_bits: fn(&Context, OperationId, usize) -> Option<u32>,
}

impl<'a> Checker<'a> {
    fn new(cx: &'a Context, f: &'a MIFunction, s: &'a ValueFlowSnapshot) -> Self {
        let slots = slots(f);
        let mut transfers = HashMap::default();
        let mut stores = BTreeSet::new();
        for &b in f.blocks(cx) {
            for &op in cx.block(b).operations() {
                if !s.operations.contains_key(&op)
                    && let Some(t) = hooks::classify_transfer(cx, op, &slots)
                {
                    if let Transfer::SlotStore { slot, .. } | Transfer::SlotConstant { slot, .. } =
                        t
                    {
                        stores.insert(slot);
                    }
                    transfers.insert(op, t);
                }
            }
        }
        Self {
            cx,
            f,
            s,
            live: live_ins(cx, f),
            slots,
            transfers,
            stores,
            value_bits: value_flow::value_bits,
            operand_bits: hooks::operand_bits,
            exit: Default::default(),
            replaced: Default::default(),
            recreated: Default::default(),
            truncations: Default::default(),
            present: Default::default(),
            sources: Default::default(),
            names: Default::default(),
            errors: vec![],
            reported: Default::default(),
            traced: Default::default(),
        }
    }
    fn low(&self, item: Item, bits: u32) -> Item {
        match item.1 {
            Some(w) if w <= bits => item,
            None if (self.value_bits)(self.cx, item.0).is_some_and(|w| w <= bits) => item,
            _ => Item(item.0, Some(bits)),
        }
    }
    fn truncate(&mut self, items: &[Item], bits: Option<u32>) -> Contents {
        let Some(bits) = bits else {
            return Rc::from(items);
        };
        let mut result = Vec::new();
        for &v in items {
            let low = self.low(v, bits);
            if v.1.is_none() && low != v {
                self.truncations.insert(bits);
            }
            result.push(low)
        }
        contents(result)
    }
    fn holds(&self, c: &[Item], v: ValueId, bits: Option<u32>) -> bool {
        let v = self.s.leader(v);
        c.contains(&Item(v, None))
            || bits.is_some_and(|n| {
                self.truncations
                    .range(n..)
                    .any(|&b| c.contains(&Item(v, Some(b))))
            })
    }
    fn kill(&self, state: &mut FlowState, v: ValueId) {
        if self.s.invariant_values.contains(&v) || !self.present.contains(&v) {
            return;
        }
        for c in state.values_mut() {
            if c.iter().any(|i| i.0 == v) {
                *c = c.iter().copied().filter(|i| i.0 != v).collect();
            }
        }
    }
    fn put(&mut self, state: &mut FlowState, loc: Location, c: Contents) {
        self.present.extend(c.iter().map(|i| i.0));
        state.insert(loc, c);
    }
    // Unvisited predecessors impose no constraint. Intersect the known
    // contents (including implied low bits), and add the arguments that
    // every incoming value satisfies. An omitted incoming read is arbitrary.
    fn join(&self, b: BlockId, loc: impl Fn(EdgeId) -> Location) -> Contents {
        let own = self.s.arguments.get(&b).map_or(&[][..], Vec::as_slice);
        let mut matched = own.to_vec();
        let mut result: Option<Vec<Item>> = None;
        for &e in self.cx.block(b).incoming() {
            let Some(exit) = self.exit.get(&self.cx.edge(e).source) else {
                continue;
            };
            let c = get(exit, loc(e));
            let expanded;
            let incoming = if self.truncations.is_empty() || c.is_empty() {
                c
            } else {
                let mut low = c.to_vec();
                for &item in c {
                    for &bits in &self.truncations {
                        low.push(self.low(item, bits));
                    }
                }
                low.sort_unstable();
                low.dedup();
                expanded = low;
                &expanded
            };
            if let Some(items) = &mut result {
                items.retain(|v| incoming.binary_search(v).is_ok());
            } else {
                result = Some(incoming.to_vec())
            }
            if let Some(expected) = self.s.incoming.get(&e) {
                matched.retain(|arg| {
                    expected
                        .get(arg)
                        .is_none_or(|&v| self.holds(incoming, v, (self.value_bits)(self.cx, *arg)))
                });
            } else {
                matched.clear()
            }
            if matched.is_empty() && result.as_ref().is_some_and(Vec::is_empty) {
                return Rc::default();
            }
        }
        let mut result = result.unwrap_or_default();
        result.retain(|item| item.1.is_some() || !own.contains(&item.0));
        result.extend(matched.into_iter().map(|v| Item(self.s.leader(v), None)));
        contents(result)
    }
    fn entry_state(&self, b: BlockId) -> FlowState {
        let mut state = FlowState::default();
        let own = self.s.arguments.get(&b).map_or(&[][..], Vec::as_slice);
        if Some(b) == self.f.entry(self.cx) {
            for &v in own {
                state.insert(Location::Register(v), whole(v));
            }
            return state;
        }
        let known: Vec<_> = self
            .cx
            .predecessors_iter(b)
            .filter_map(|p| self.exit.get(&p))
            .collect();
        if known.is_empty() {
            return state;
        }
        let mut include = |loc| {
            let c = self.join(b, |_| loc);
            if !c.is_empty() {
                state.insert(loc, c);
            }
        };
        for &v in &self.live[&b] {
            include(Location::Register(v));
        }
        if own.is_empty() {
            let slots: BTreeSet<_> = known
                .iter()
                .flat_map(|s| s.keys())
                .filter_map(|l| match l {
                    Location::Slot(s) => Some(*s),
                    _ => None,
                })
                .collect();
            for slot in slots {
                include(Location::Slot(slot));
            }
        } else {
            // An unseen back edge may yet fill any slot with an argument.
            for &slot in &self.stores {
                include(Location::Slot(slot));
            }
        }
        for &arg in self.cx.block(b).arguments() {
            if !register(self.cx, arg) {
                continue;
            }
            let value = if own.contains(&arg) {
                whole(self.s.leader(arg))
            } else {
                let n = self.cx.value(arg).number();
                self.join(b, |e| {
                    Location::Register(value_of_operand(self.cx, self.cx.edge(e).operands()[n]))
                })
            };
            state.insert(Location::Register(arg), value);
        }
        state
    }
    fn recreated(&self, op: OperationId) -> Vec<Contents> {
        let o = self.cx.operation(op);
        let mut values = vec![Vec::new(); o.results().len()];
        if invariant(self.cx, op) {
            let p = properties(self.cx, op);
            let same = self
                .s
                .invariant
                .get(&o.name)
                .into_iter()
                .flatten()
                .filter(|r| r.results.len() == o.results().len() && r.properties == p);
            let equivalent = value_flow::recreated_constants(self.cx, op)
                .and_then(|other| self.s.invariant.get(&other.op_id()))
                .into_iter()
                .flatten();
            for r in same.chain(equivalent) {
                for (set, &v) in values.iter_mut().zip(&r.results) {
                    set.push(Item(v, None));
                }
            }
        }
        values.into_iter().map(contents).collect()
    }
    fn rematerialized(&mut self, op: OperationId, state: &mut FlowState) {
        if !self.recreated.contains_key(&op) {
            self.recreated.insert(op, self.recreated(op));
        }
        for (n, &v) in self.cx.operation(op).results().iter().enumerate() {
            if register(self.cx, v) {
                self.put(state, Location::Register(v), self.recreated[&op][n].clone());
                self.sources.insert(v, Source::Inserted(op));
            }
        }
    }
    fn transfer(&mut self, b: BlockId, state: &mut FlowState, check: bool) {
        use Location::{Register, Slot};
        self.present.clear();
        self.present
            .extend(state.values().flat_map(|c| c.iter().map(|i| i.0)));
        let cx = self.cx;
        for &op in cx.block(b).operations() {
            let o = cx.operation(op);
            let results = o.results();
            if let Some(original) = self.s.operations.get(&op) {
                if check {
                    self.check_operation(b, op, original, state);
                }
                if results.iter().any(|v| self.s.invariant_values.contains(v)) {
                    self.rematerialized(op, state);
                    continue;
                }
                // A committed ARBITRARY can have only the store as a
                // remaining reader. Trust its original classification.
                for &v in results {
                    if self.s.definitions.contains(&v) {
                        self.kill(state, v);
                        let c = self.s.twins.get(&v).cloned().unwrap_or_else(|| whole(v));
                        self.put(state, Register(v), c);
                    }
                }
                continue;
            }
            if let Some(&old) = results.iter().find_map(|v| self.s.producers.get(v)) {
                self.replaced.insert(old);
                if check {
                    self.check_replacement(b, op, old, state);
                }
                for &v in results {
                    if self.s.definitions.contains(&v) {
                        self.kill(state, v);
                        self.put(state, Register(v), whole(v));
                    }
                }
                continue;
            }
            match self.transfers.get(&op) {
                Some(Transfer::Move { pairs, bits }) => {
                    let bits = *bits;
                    let moved: Vec<_> = pairs
                        .iter()
                        .map(|&(i, j)| {
                            let v = operand_value(cx, op, i);
                            (
                                v,
                                results[j],
                                state.get(&Register(v)).cloned().unwrap_or_default(),
                            )
                        })
                        .collect();
                    for (source, v, c) in moved {
                        let mut moved = self.truncate(&c, bits);
                        if let Some(width) = bits {
                            let mut same = Vec::new();
                            for &Item(item, w) in moved.iter() {
                                if (w.is_none() || w == bits)
                                    && let Some(values) =
                                        self.s.narrow_moves.get(&(item, width, o.name))
                                {
                                    same.extend(values.iter().map(|&x| Item(x, None)));
                                }
                            }
                            if !same.is_empty() {
                                same.extend(moved.iter().copied());
                                moved = contents(same);
                            }
                        }
                        self.put(state, Register(v), moved);
                        self.sources.insert(v, Source::Moved(source));
                    }
                }
                Some(&Transfer::SlotStore {
                    slot,
                    operand,
                    bits,
                }) => {
                    let c =
                        self.truncate(get(state, Register(operand_value(cx, op, operand))), bits);
                    self.put(state, Slot(slot), c);
                }
                Some(&Transfer::SlotConstant {
                    slot,
                    constant,
                    bits,
                }) => {
                    let mask = bits.map_or(u64::MAX, |n| u64::MAX >> (64 - n));
                    let mut items = vec![];
                    for (&k, values) in &self.s.register_constants {
                        if k & mask == constant {
                            items.extend(values.iter().map(|&x| Item(x, None)));
                        }
                    }
                    let c = self.truncate(&contents(items), bits);
                    self.put(state, Slot(slot), c);
                }
                Some(&Transfer::SlotLoad { slot, result, bits }) => {
                    let v = results[result];
                    let c = self.truncate(get(state, Slot(slot)), bits);
                    self.put(state, Register(v), c);
                    self.sources.insert(v, Source::Loaded(slot, b));
                }
                None => self.rematerialized(op, state),
            }
        }
    }
    fn check_operation(
        &mut self,
        b: BlockId,
        op: OperationId,
        original: &Original,
        state: &FlowState,
    ) {
        let cx = self.cx;
        let operands = cx.operation(op).operands();
        let expected = self.s.hoisted.get(&(op, b)).unwrap_or(&original.operands);
        if operands.len() < expected.len()
            || operands[expected.len()..].iter().any(|&id| {
                !matches!(
                    cx.value(value_of_operand(cx, id)).ty,
                    Type::StackContents(_)
                )
            })
        {
            self.errors.push(format!(
                "{} has {} operands, {} before allocation",
                self.where_(b, op),
                operands.len(),
                expected.len()
            ));
            return;
        }
        let actual = |i| operand_value(cx, op, i);
        let holds = |i: usize, j: usize| {
            expected[i].is_none_or(|v| {
                self.holds(
                    get(state, Location::Register(actual(j))),
                    v,
                    (self.operand_bits)(cx, op, j),
                )
            })
        };
        if (0..expected.len()).all(|i| holds(i, i)) {
            return;
        }
        for &(a, b) in &original.swaps {
            if (0..expected.len()).all(|i| {
                holds(
                    i,
                    if i == a {
                        b
                    } else if i == b {
                        a
                    } else {
                        i
                    },
                )
            }) {
                return;
            }
        }
        let wrong: Vec<_> = (0..expected.len()).filter(|&i| !holds(i, i)).collect();
        for i in wrong {
            self.mismatch(
                format!("{} operand {i}", self.where_(b, op)),
                expected[i].unwrap(),
                actual(i),
                state,
            );
        }
    }
    fn check_replacement(
        &mut self,
        b: BlockId,
        op: OperationId,
        old: OperationId,
        state: &FlowState,
    ) {
        use OperandSource::*;
        let original = &self.s.operations[&old];
        let cx = self.cx;
        let mappings = instruction_of(cx, original.name)
            .map(|name| value_flow::replacement_operands(cx, self.f, &self.slots, name, op))
            .unwrap_or_default();
        let read = |i: usize| {
            cx.operation(op)
                .operands()
                .get(i)
                .map(|&id| value_of_operand(cx, id))
        };
        let resolve = |source: &OperandSource| match source {
            Register(i) => read(*i)
                .map(|v| {
                    (
                        get(state, Location::Register(v)),
                        (self.operand_bits)(cx, op, *i),
                    )
                })
                .unwrap_or((&[], None)),
            Slot(slot, bits) => (get(state, Location::Slot(*slot)), *bits),
            Constant(key) => (
                self.s
                    .constant_reads
                    .get(key)
                    .map_or(&[][..], Vec::as_slice),
                None,
            ),
            Missing => (&[][..], None),
        };
        let wrong = |mapping: &[OperandSource], i: usize| {
            let (c, w) = resolve(mapping.get(i).unwrap_or(&Missing));
            original.operands[i].is_some_and(|v| !self.holds(c, v, w))
        };
        if mappings
            .iter()
            .any(|m| !(0..original.operands.len()).any(|i| wrong(m, i)))
        {
            return;
        }
        let place = format!(
            "{} replacing {}",
            self.where_(b, op),
            cx.op_name(original.name).name
        );
        let Some(first) = mappings.first() else {
            self.errors
                .push(format!("{place} is not a known replacement"));
            return;
        };
        let failures: Vec<_> = (0..original.operands.len())
            .filter(|&i| wrong(first, i))
            .map(|i| {
                let source = first.get(i).unwrap_or(&Missing);
                (i, source, resolve(source).0)
            })
            .collect();
        for (i, source, c) in failures {
            let expected = original.operands[i].unwrap();
            let at = format!("{place} operand {i}");
            let prefix = format!("{at}: expected {}", self.name(expected));
            match source {
                Slot(slot, _) => self.errors.push(format!(
                    "{prefix}, read from a slot holding {}\n    {}",
                    self.describe(c),
                    self.trace_slot(*slot, b, expected)
                )),
                Constant(_) => self.errors.push(format!(
                    "{prefix}, read from constant memory holding {}",
                    self.describe(c)
                )),
                Register(n) if read(*n).is_some() => {
                    self.mismatch(at, expected, read(*n).unwrap(), state)
                }
                _ => self.errors.push(format!("{prefix}, not read")),
            }
        }
    }
    fn check_edges(&mut self, b: BlockId, state: &FlowState) {
        let cx = self.cx;
        for &e in cx.block(b).outgoing() {
            let edge = cx.edge(e);
            let dest = edge.dest;
            let Some(arguments) = self.s.arguments.get(&dest) else {
                continue;
            };
            for &arg in arguments {
                let n = cx.value(arg).number();
                if cx.block(dest).arguments().get(n) != Some(&arg) {
                    continue;
                }
                let edge_name = || {
                    format!(
                        "edge {} -> {}",
                        cx.block(b).label.to_text(),
                        cx.block(dest).label.to_text()
                    )
                };
                let Some(incoming) = self.s.incoming.get(&e) else {
                    self.errors.push(format!(
                        "{} is new and feeds original argument {}",
                        edge_name(),
                        self.name(arg)
                    ));
                    continue;
                };
                let Some(&expected) = incoming.get(&arg) else {
                    continue;
                };
                let v = value_of_operand(cx, edge.operands()[n]);
                if !self.holds(
                    get(state, Location::Register(v)),
                    expected,
                    (self.value_bits)(cx, arg),
                ) {
                    self.mismatch(
                        format!("{} argument {}", edge_name(), self.name(arg)),
                        expected,
                        v,
                        state,
                    );
                }
            }
        }
    }
    fn run(mut self) -> Vec<String> {
        let cx = self.cx;
        let mut order = postorder(self.f.entry(cx), |b| cx.successors_iter(b));
        order.reverse();
        let mut queue: VecDeque<_> = order.iter().copied().collect();
        let mut queued: HashSet<_> = order.iter().copied().collect();
        // Meet only visited predecessors. Report reads only after convergence.
        while let Some(b) = queue.pop_front() {
            queued.remove(&b);
            let mut state = self.entry_state(b);
            self.transfer(b, &mut state, false);
            if self.exit.get(&b) == Some(&state) {
                continue;
            }
            self.exit.insert(b, state);
            for next in cx.successors_iter(b) {
                if queued.insert(next) {
                    queue.push_back(next)
                }
            }
        }
        for b in order {
            let mut state = self.entry_state(b);
            self.transfer(b, &mut state, true);
            self.check_edges(b, &state);
        }
        for &(index, count) in self.reported.values() {
            if count > 0 {
                let msg = &mut self.errors[index];
                msg.insert_str(
                    msg.find('\n').unwrap_or(msg.len()),
                    &format!(
                        "  ({count} more read{} of it)",
                        if count > 1 { "s" } else { "" }
                    ),
                );
            }
        }
        let live: HashSet<_> = self
            .f
            .blocks(cx)
            .iter()
            .flat_map(|&b| cx.block(b).operations().iter().copied())
            .collect();
        self.errors.extend(
            self.s
                .missing(cx, |op| live.contains(&op) || self.replaced.contains(&op)),
        );
        for &b in self.f.blocks(cx) {
            for &op in cx.block(b).operations() {
                for msg in
                    crate::mir::verify_registers::clobber_overlaps(cx, op, |v| self.current_name(v))
                {
                    self.errors
                        .push(format!("{}: {msg}", cx.operation_name(op)));
                }
            }
        }
        self.errors
    }
}

pub fn check_value_flow(cx: &Context, f: &MIFunction, snapshot: &ValueFlowSnapshot) -> Vec<String> {
    Checker::new(cx, f, snapshot).run()
}

#[cfg(test)]
mod tests;
