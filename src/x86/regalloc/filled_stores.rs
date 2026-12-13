//! Remove spill stores into slots that hold the stored value already (Python
//! `regalloc/filled_stores.py`).
//!
//! [`remove_filled_stores`] runs on allocated MIR, once every store, reload and edge transfer is
//! in place. A store is removed when, on every path to it, the last store into its slot wrote
//! the same bits: the bytes of the frame stay what they were at every point of the function, so
//! nothing else has to change, and whatever only fed the removed store is left to dead-code
//! removal.
//!
//! "The same bits" is proven by value numbering over the allocator's transfers, which the target
//! recognizes ([`Transfer`], `hooks::classify_transfer`): a copy holds what its source holds, a
//! reload what its slot holds, a block argument what its edges pass when they all pass the same,
//! and so does a slot at the top of a block. Two of those in one block that receive the same on
//! every edge hold the same. A slot nothing has stored to yet holds something of its own, and so
//! does everything else, an uncommitted `arbitrary` included.
//!
//! The numbering is optimistic (Simpson's RPO algorithm): an edge not visited yet does not speak
//! against the others, and the walk repeats until nothing changes.
use crate::hash::{HashMap, HashSet};

use crate::graph::dfs::postorder;
use crate::ir::{BlockId, EdgeId, OperationId, ValueId};
use crate::mir::state::is_arbitrary_instance;
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{operand_value, value_of_operand};

use super::hooks::SlotId;

/// What an operation the allocator inserted does with values (Python `regalloc/check.py`
/// `Move`, `SlotStore`, `SlotLoad`). With `bits`, only the low `bits` bits of each register
/// arrive.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Transfer {
    /// Results receive operands: `(operand index, result index)` pairs. All operands are read
    /// before any result is written, so a swap is a move with two crossed pairs.
    Move {
        pairs: Vec<(usize, usize)>,
        bits: Option<u32>,
    },
    /// Store operand `operand` into the spill slot.
    SlotStore {
        slot: SlotId,
        operand: usize,
        bits: Option<u32>,
    },
    /// Result `result` receives the contents of the spill slot.
    SlotLoad {
        slot: SlotId,
        result: usize,
        bits: Option<u32>,
    },
}

/// A value number: everything proven to hold the same bits has the same one.
type Number = u32;
/// What an edge not visited yet passes: nothing known against it.
const TOP: Number = u32::MAX;
/// The walks allowed beyond one per block before the numbering counts as not converging.
const SPARE_WALKS: usize = 16;

/// What a number stands for.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
enum Key {
    Value(ValueId),
    /// What a slot holds at the top of a block, where the edges do not say.
    Entry(BlockId, SlotId),
    /// The low bits of another number.
    Low(u32, Number),
}

struct Numbering<'a> {
    blocks: &'a [BlockId],
    reachable: &'a HashSet<BlockId>,
    events: &'a HashMap<BlockId, Vec<(OperationId, Transfer)>>,
    /// The register block arguments that take what their edges pass.
    arguments: HashMap<BlockId, Vec<ValueId>>,
    /// The slots whose contents a block needs from its predecessors.
    needed: HashMap<BlockId, Vec<SlotId>>,
    /// The values a walk gives a number: results of moves and reloads, and the arguments above.
    /// Any other value is its own number.
    tracked: HashSet<ValueId>,
    numbers: HashMap<ValueId, Number>,
    /// Per block, what each slot holds at its top and at its end.
    entries: HashMap<BlockId, HashMap<SlotId, Number>>,
    exits: HashMap<BlockId, HashMap<SlotId, Number>>,
    /// What a slot held in front of each store, and what the store writes.
    before: HashMap<OperationId, Number>,
    written: HashMap<OperationId, Number>,
    interned: HashMap<Key, Number>,
    keys: Vec<Key>,
    /// One walk's joins by what their edges pass.
    joins: HashMap<(BlockId, Vec<Number>), Number>,
    /// How many low bits a join's number holds, `None` for a whole register: the most any edge
    /// passed in any walk so far. Kept from walk to walk and only ever widened, see `join`.
    widths: HashMap<Number, Option<u32>>,
    changed: bool,
}

impl Numbering<'_> {
    fn intern(&mut self, key: Key) -> Number {
        if let Some(&number) = self.interned.get(&key) {
            return number;
        }
        let number = self.keys.len() as Number;
        self.keys.push(key);
        self.interned.insert(key, number);
        number
    }

    /// How many low bits `number` holds at most, `None` for a whole register: a truncation, or
    /// a join of truncations.
    fn bits(&self, number: Number) -> Option<u32> {
        if let Key::Low(bits, _) = self.keys[number as usize] {
            return Some(bits);
        }
        self.widths.get(&number).copied().flatten()
    }

    /// What a transfer of the low `bits` bits leaves of `number`: itself where it holds no
    /// more.
    fn low(&mut self, number: Number, bits: Option<u32>) -> Number {
        let Some(bits) = bits else {
            return number;
        };
        if number == TOP {
            return number;
        }
        if self.bits(number).is_some_and(|held| held <= bits) {
            return number;
        }
        self.intern(Key::Low(bits, number))
    }

    fn number(&mut self, value: ValueId) -> Number {
        if self.tracked.contains(&value) {
            return self.numbers.get(&value).copied().unwrap_or(TOP);
        }
        self.intern(Key::Value(value))
    }

    fn assign(&mut self, value: ValueId, number: Number) {
        if self.numbers.get(&value).copied().unwrap_or(TOP) != number {
            self.numbers.insert(value, number);
            self.changed = true;
        }
    }

    /// The number of what `block` receives as `incoming` on its edges: that of the edges if
    /// they agree, that of an earlier join of the block that receives the same, or `own`.
    ///
    /// A join that every edge passes truncated holds no more bits than the widest of them, and
    /// a truncation of it to that many is the join itself. One of the edges may pass such a
    /// truncation, around a loop: the width is that of the walk before then, and it only grows,
    /// to the whole register at most. Were it worked out anew in each walk, the join would be
    /// narrow in one and whole in the next, without end.
    fn join(&mut self, block: BlockId, own: Number, incoming: Vec<Number>) -> Number {
        let mut first = TOP;
        let mut agree = true;
        let mut widest: Option<u32> = Some(0);
        for &number in &incoming {
            if number == TOP {
                continue;
            }
            widest = match (self.bits(number), widest) {
                (Some(bits), Some(widest)) => Some(widest.max(bits)),
                _ => None,
            };
            if first == TOP {
                first = number;
            } else if number != first {
                agree = false;
            }
        }
        if first == TOP || agree {
            return first;
        }
        let number = *self.joins.entry((block, incoming)).or_insert(own);
        if let Some(&known) = self.widths.get(&number) {
            widest = match (known, widest) {
                (Some(known), Some(widest)) => Some(known.max(widest)),
                _ => None,
            };
            if widest == known {
                return number;
            }
            self.changed = true;
        }
        self.widths.insert(number, widest);
        number
    }

    /// What each slot `block` needs holds at its top. A function of many branches passes most
    /// slots by most joins, so the edges are compared before [`Self::join`] is asked, which returns
    /// what they agree on.
    fn entry_contents(
        &mut self,
        cx: &Context,
        block: BlockId,
        edges: &[EdgeId],
    ) -> HashMap<SlotId, Number> {
        let Some(needed) = self.needed.remove(&block) else {
            return HashMap::default();
        };
        let old = self.entries.remove(&block).unwrap_or_default();
        let mut contents = HashMap::default();
        for &slot in &needed {
            let passed = |exits: &HashMap<BlockId, HashMap<SlotId, Number>>, edge: EdgeId| {
                exits
                    .get(&cx.edge(edge).source)
                    .and_then(|slots| slots.get(&slot))
                    .copied()
                    .unwrap_or(TOP)
            };
            let first = edges.first().map(|&edge| passed(&self.exits, edge));
            let number = match first {
                Some(first) if edges.iter().all(|&e| passed(&self.exits, e) == first) => first,
                _ => {
                    let own = self.intern(Key::Entry(block, slot));
                    if edges.is_empty() {
                        own
                    } else {
                        let incoming = edges.iter().map(|&e| passed(&self.exits, e)).collect();
                        self.join(block, own, incoming)
                    }
                }
            };
            if old.get(&slot).copied().unwrap_or(TOP) != number {
                self.changed = true;
            }
            contents.insert(slot, number);
        }
        self.needed.insert(block, needed);
        contents
    }

    /// Number every tracked value and slot once, blocks in reverse postorder.
    fn walk(&mut self, cx: &Context) {
        self.joins.clear();
        let (blocks, events) = (self.blocks, self.events);
        for &block in blocks {
            let edges: Vec<_> = cx
                .block(block)
                .incoming()
                .iter()
                .copied()
                .filter(|&edge| self.reachable.contains(&cx.edge(edge).source))
                .collect();
            for argument in self.arguments.get(&block).cloned().unwrap_or_default() {
                let position = cx.value(argument).number;
                let incoming: Vec<Number> = edges
                    .iter()
                    .map(|&edge| {
                        let value = value_of_operand(cx, cx.edge(edge).operands()[position]);
                        self.number(value)
                    })
                    .collect();
                let own = self.intern(Key::Value(argument));
                let number = self.join(block, own, incoming);
                self.assign(argument, number);
            }
            let mut contents = self.entry_contents(cx, block, &edges);
            self.entries.insert(block, contents.clone());
            for (operation, transfer) in events.get(&block).map_or(&[][..], |e| e) {
                let operation = *operation;
                match transfer {
                    Transfer::Move { pairs, bits } => {
                        // Every operand is read before any result is written.
                        let moved: Vec<Number> = pairs
                            .iter()
                            .map(|&(operand, _)| {
                                let number = self.number(operand_value(cx, operation, operand));
                                self.low(number, *bits)
                            })
                            .collect();
                        for (&(_, result), number) in pairs.iter().zip(moved) {
                            self.assign(cx.operation(operation).results()[result], number);
                        }
                    }
                    Transfer::SlotLoad { slot, result, bits } => {
                        let number = self.low(contents[slot], *bits);
                        self.assign(cx.operation(operation).results()[*result], number);
                    }
                    Transfer::SlotStore {
                        slot,
                        operand,
                        bits,
                    } => {
                        let number = self.number(operand_value(cx, operation, *operand));
                        let number = self.low(number, *bits);
                        self.before
                            .insert(operation, contents.get(slot).copied().unwrap_or(TOP));
                        self.written.insert(operation, number);
                        contents.insert(*slot, number);
                    }
                }
            }
            self.exits.insert(block, contents);
        }
    }
}

/// How many register units `value`'s registers have, 0 for none.
fn units(cx: &Context, value: ValueId) -> usize {
    match &cx.value(value).ty {
        Type::Register(fixed) => fixed.register.units().iter_units().count(),
        Type::Class(constraint) => constraint
            .class
            .members()
            .map(|register| register.units().iter_units().count())
            .max()
            .unwrap_or(0),
        _ => 0,
    }
}

type Events = HashMap<BlockId, Vec<(OperationId, Transfer)>>;

/// The transfers of each block, and the slots a store may be removed from: those stored to more
/// than once, by transfers of one width, of values in registers of one size. A slot holding a
/// 128-bit value and a 256-bit one is left alone: a copy of the first need not copy all that a
/// store of the second's size writes.
fn candidates(
    cx: &Context,
    function: &MIFunction,
    classify: &dyn Fn(&Context, OperationId) -> Option<Transfer>,
) -> (Events, HashSet<SlotId>) {
    let mut events: Events = HashMap::default();
    let mut stores: HashMap<SlotId, usize> = HashMap::default();
    let mut widths: HashMap<SlotId, (Option<u32>, usize)> = HashMap::default();
    let mut mixed: HashSet<SlotId> = HashSet::default();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            let Some(transfer) = classify(cx, operation) else {
                continue;
            };
            let (slot, value, bits) = match &transfer {
                Transfer::Move { .. } => {
                    events.entry(block).or_default().push((operation, transfer));
                    continue;
                }
                Transfer::SlotStore {
                    slot,
                    operand,
                    bits,
                } => {
                    *stores.entry(*slot).or_default() += 1;
                    (*slot, operand_value(cx, operation, *operand), *bits)
                }
                Transfer::SlotLoad { slot, result, bits } => {
                    (*slot, cx.operation(operation).results()[*result], *bits)
                }
            };
            let width = (bits, units(cx, value));
            if *widths.entry(slot).or_insert(width) != width {
                mixed.insert(slot);
            }
            events.entry(block).or_default().push((operation, transfer));
        }
    }
    let candidates = stores
        .into_iter()
        .filter(|&(slot, count)| count > 1 && !mixed.contains(&slot))
        .map(|(slot, _)| slot)
        .collect();
    (events, candidates)
}

/// The slots each block reads or stores to before it has stored to them itself, and those its
/// successors need that it does not store to: what it has to know of its predecessors' ends.
fn needed_slots(
    cx: &Context,
    blocks: &[BlockId],
    reachable: &HashSet<BlockId>,
    events: &Events,
) -> HashMap<BlockId, Vec<SlotId>> {
    let mut stored: HashMap<BlockId, HashSet<SlotId>> = HashMap::default();
    let mut needed: HashMap<BlockId, Vec<SlotId>> = HashMap::default();
    let mut seen: HashSet<(BlockId, SlotId)> = HashSet::default();
    let mut pending: Vec<(BlockId, SlotId)> = Vec::new();
    for &block in blocks {
        let mut written: HashSet<SlotId> = HashSet::default();
        for (_, transfer) in events.get(&block).map_or(&[][..], |e| e) {
            let (slot, store) = match transfer {
                Transfer::Move { .. } => continue,
                Transfer::SlotStore { slot, .. } => (*slot, true),
                Transfer::SlotLoad { slot, .. } => (*slot, false),
            };
            if !written.contains(&slot) {
                pending.push((block, slot));
            }
            if store {
                written.insert(slot);
            }
        }
        stored.insert(block, written);
    }
    while let Some((block, slot)) = pending.pop() {
        if !seen.insert((block, slot)) {
            continue;
        }
        needed.entry(block).or_default().push(slot);
        for &edge in cx.block(block).incoming() {
            let source = cx.edge(edge).source;
            if reachable.contains(&source) && !stored[&source].contains(&slot) {
                pending.push((source, slot));
            }
        }
    }
    needed
}

/// Remove the stores into the allocator's slots that write what the slot holds on every path to
/// them; return how many went.
///
/// `classify` recognizes the allocator's transfers and takes only stores into and loads from its
/// own slots for slot transfers. Call it once the function's stores and edge transfers are
/// complete.
pub fn remove_filled_stores(
    cx: &mut Context,
    function: &MIFunction,
    classify: &dyn Fn(&Context, OperationId) -> Option<Transfer>,
) -> usize {
    let (mut events, candidates) = candidates(cx, function, classify);
    if candidates.is_empty() {
        return 0;
    }
    let entry = function.entry(cx).expect("an entry block");
    let mut blocks = postorder([entry], |block| cx.successors_iter(block));
    blocks.reverse();
    let reachable: HashSet<BlockId> = blocks.iter().copied().collect();
    let mut tracked: HashSet<ValueId> = HashSet::default();
    for &block in &blocks {
        let Some(all) = events.remove(&block) else {
            continue;
        };
        let mut kept = Vec::new();
        for (operation, transfer) in all {
            match &transfer {
                Transfer::Move { pairs, .. } => {
                    if pairs.iter().any(|&(operand, _)| {
                        is_arbitrary_instance(cx, operand_value(cx, operation, operand))
                    }) {
                        continue;
                    }
                    let results = cx.operation(operation).results();
                    tracked.extend(pairs.iter().map(|&(_, result)| results[result]));
                }
                Transfer::SlotStore { slot, .. } => {
                    if !candidates.contains(slot) {
                        continue;
                    }
                }
                Transfer::SlotLoad { slot, result, .. } => {
                    if !candidates.contains(slot) {
                        continue;
                    }
                    tracked.insert(cx.operation(operation).results()[*result]);
                }
            }
            kept.push((operation, transfer));
        }
        events.insert(block, kept);
    }
    let mut arguments: HashMap<BlockId, Vec<ValueId>> = HashMap::default();
    for &block in &blocks {
        let incoming = cx.block(block).incoming();
        if incoming.is_empty() {
            continue;
        }
        let joined: Vec<ValueId> = cx
            .block(block)
            .arguments()
            .iter()
            .copied()
            .filter(|&argument| {
                let position = cx.value(argument).number;
                matches!(cx.value(argument).ty, Type::Class(_) | Type::Register(_))
                    && !incoming.iter().any(|&edge| {
                        let value = value_of_operand(cx, cx.edge(edge).operands()[position]);
                        is_arbitrary_instance(cx, value)
                    })
            })
            .collect();
        if !joined.is_empty() {
            tracked.extend(joined.iter().copied());
            arguments.insert(block, joined);
        }
    }
    let needed = needed_slots(cx, &blocks, &reachable, &events);
    let mut numbering = Numbering {
        blocks: &blocks,
        reachable: &reachable,
        events: &events,
        arguments,
        needed,
        tracked,
        numbers: HashMap::default(),
        entries: HashMap::default(),
        exits: HashMap::default(),
        before: HashMap::default(),
        written: HashMap::default(),
        interned: HashMap::default(),
        keys: Vec::new(),
        joins: HashMap::default(),
        widths: HashMap::default(),
        changed: false,
    };
    let mut walks = 0;
    loop {
        numbering.changed = false;
        numbering.walk(cx);
        if !numbering.changed {
            break;
        }
        // A handful of walks is the rule; without an end to them a number is going back and
        // forth, which is a bug here.
        walks += 1;
        assert!(
            walks <= blocks.len() + SPARE_WALKS,
            "numbering does not settle"
        );
    }
    let mut filled: Vec<(OperationId, usize)> = Vec::new();
    for &block in &blocks {
        for (operation, transfer) in events.get(&block).map_or(&[][..], |e| e) {
            let Transfer::SlotStore { operand, .. } = transfer else {
                continue;
            };
            let held = numbering.before[operation];
            if held != TOP && held == numbering.written[operation] {
                filled.push((*operation, *operand));
            }
        }
    }
    let mut removed = 0;
    for (operation, operand) in filled {
        if is_arbitrary_instance(cx, operand_value(cx, operation, operand)) {
            continue;
        }
        let state = cx
            .operation(operation)
            .operands()
            .iter()
            .map(|&operand| value_of_operand(cx, operand))
            .find(|&value| cx.value(value).ty == Type::State)
            .expect("a state operand");
        for result in cx.operation(operation).results().to_vec() {
            assert!(cx.value(result).ty == Type::State);
            cx.replace_uses_with(result, Some(state));
        }
        cx.invalidate_operation(operation);
        removed += 1;
    }
    removed
}
