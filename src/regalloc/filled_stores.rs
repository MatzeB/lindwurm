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
//! does everything else, an uncommitted `arbitrary` included. An immediate is known by its number,
//! apart from any register that holds the same.
//!
//! The numbering is optimistic (Simpson's RPO algorithm): an edge not visited yet does not speak
//! against the others, and the walk repeats until nothing changes.
use crate::hash::{HashMap, HashSet};

use crate::graph::dfs::postorder;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree, dominance_frontiers};
use crate::ir::{BlockId, EdgeId, OperationId, ValueId};
use crate::mir::state::is_arbitrary_instance;
use crate::mir::{Context, MIFunction, Type};
use crate::x86::access::{operand_value, owner_block, value_block, value_of_operand};

use crate::x86::regalloc::hooks::SlotId;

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
    /// Store `constant`, an immediate, into the spill slot: its low `bits` bits, or the contents of
    /// a whole register, as an unsigned number.
    SlotConstant {
        slot: SlotId,
        constant: u64,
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
    Constant(u64),
    /// What a slot holds before any store.
    Initial(SlotId),
    /// What a slot holds where its reaching stores meet, and the edges do not say: the index of
    /// the [`SlotJoin`].
    Join(usize),
    /// The low bits of another number.
    Low(u32, Number),
}

/// What gave a slot its contents at some point.
#[derive(Clone, Copy)]
enum SlotDefinition {
    Store(OperationId),
    /// An index into [`SlotSources::joins`].
    Join(usize),
    /// Nothing has stored to the slot yet.
    Initial(SlotId),
}

/// The contents of one slot where its reaching stores meet.
struct SlotJoin {
    block: BlockId,
    incoming: Vec<SlotDefinition>,
}

#[derive(Default)]
struct SlotSources {
    /// Each load or store reads the value of its reaching definition.
    reaching: HashMap<OperationId, SlotDefinition>,
    joins: Vec<SlotJoin>,
    block_joins: HashMap<BlockId, Vec<usize>>,
}

struct Numbering<'a> {
    blocks: &'a [BlockId],
    /// The edges from reachable blocks.
    edges: &'a HashMap<BlockId, Vec<EdgeId>>,
    events: &'a HashMap<BlockId, Vec<(OperationId, Transfer)>>,
    /// The register block arguments that take what their edges pass.
    arguments: HashMap<BlockId, Vec<ValueId>>,
    slots: &'a SlotSources,
    /// The numbers of `slots.joins`.
    slot_joins: Vec<Number>,
    /// The values a walk gives a number: results of moves and reloads, and the arguments above.
    /// Any other value is its own number.
    tracked: HashSet<ValueId>,
    numbers: HashMap<ValueId, Number>,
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

    fn slot_number(&mut self, definition: SlotDefinition) -> Number {
        match definition {
            SlotDefinition::Store(store) => self.written.get(&store).copied().unwrap_or(TOP),
            SlotDefinition::Join(join) => self.slot_joins[join],
            // A slot has its own initial value before any store.
            SlotDefinition::Initial(slot) => self.intern(Key::Initial(slot)),
        }
    }

    /// Number every tracked value and slot once, blocks in reverse postorder.
    fn walk(&mut self, cx: &Context) {
        self.joins.clear();
        let (blocks, events, slots) = (self.blocks, self.events, self.slots);
        let all_edges = self.edges;
        for &block in blocks {
            let edges = &all_edges[&block];
            for argument in self.arguments.get(&block).cloned().unwrap_or_default() {
                let position = cx.value(argument).number();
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
            for &join in slots.block_joins.get(&block).map_or(&[][..], |j| j) {
                let incoming = slots.joins[join]
                    .incoming
                    .iter()
                    .map(|&definition| self.slot_number(definition))
                    .collect();
                let own = self.intern(Key::Join(join));
                let number = self.join(block, own, incoming);
                if self.slot_joins[join] != number {
                    self.slot_joins[join] = number;
                    self.changed = true;
                }
            }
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
                    Transfer::SlotLoad { result, bits, .. } => {
                        let number = self.slot_number(slots.reaching[&operation]);
                        let number = self.low(number, *bits);
                        self.assign(cx.operation(operation).results()[*result], number);
                    }
                    Transfer::SlotStore { bits, .. } | Transfer::SlotConstant { bits, .. } => {
                        let number = match transfer {
                            Transfer::SlotConstant { constant, .. } => {
                                self.intern(Key::Constant(*constant))
                            }
                            Transfer::SlotStore { operand, .. } => {
                                self.number(operand_value(cx, operation, *operand))
                            }
                            _ => unreachable!("a store"),
                        };
                        let number = self.low(number, *bits);
                        let before = self.slot_number(slots.reaching[&operation]);
                        self.before.insert(operation, before);
                        if self.written.insert(operation, number).unwrap_or(TOP) != number {
                            self.changed = true;
                        }
                    }
                }
            }
        }
    }
}

/// How many register units `value`'s registers have, 0 for none.
fn register_units_of(cx: &Context, value: ValueId) -> usize {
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

/// The maximum of predecessor pairs examined for one missed equality. Each store has the same
/// budget regardless of which other stores were considered.
const EQUALITY_EDGE_LIMIT: usize = 128;

impl Numbering<'_> {
    /// The block whose edges `number` joins, if it stands for a join.
    fn join_block(&self, cx: &Context, number: Number) -> Option<BlockId> {
        match self.keys[number as usize] {
            Key::Join(join) => Some(self.slots.joins[join].block),
            Key::Value(value) if self.tracked.contains(&value) => owner_block(cx, value),
            _ => None,
        }
    }

    /// What the edges of its block pass to the join `number`.
    fn edge_numbers(&mut self, cx: &Context, number: Number, block: BlockId) -> Vec<Number> {
        let (slots, edges) = (self.slots, self.edges);
        match self.keys[number as usize] {
            Key::Join(join) => slots.joins[join]
                .incoming
                .iter()
                .map(|&source| self.slot_number(source))
                .collect(),
            Key::Value(value) => {
                let position = cx.value(value).number();
                edges[&block]
                    .iter()
                    .map(|&edge| {
                        let value = value_of_operand(cx, cx.edge(edge).operands()[position]);
                        self.number(value)
                    })
                    .collect()
            }
            _ => unreachable!("a join"),
        }
    }

    /// Whether `number` means the same on every edge into `block` as in it.
    fn available_on_entry(
        &self,
        cx: &Context,
        tree: &DominatorTree<BlockId>,
        number: Number,
        block: BlockId,
    ) -> bool {
        let definition = match self.keys[number as usize] {
            Key::Value(value) => value_block(cx, value),
            Key::Join(join) => self.slots.joins[join].block,
            Key::Initial(_) | Key::Constant(_) => return true,
            Key::Low(..) => return false,
        };
        tree.strictly_dominates(definition, block)
    }

    /// Prove equality at the store by comparing corresponding incoming edges.
    ///
    /// A slot can pass through a register join with no store frontier of its own there. Project
    /// the later join onto its predecessors while keeping the earlier, dominating number fixed.
    /// For joins at the same entry, advance both together. The visited pairs are obligations of
    /// this one proof: a back edge may repeat a pair, but every path into the cycle must also
    /// agree before any store is removed.
    fn equal_reaching_numbers(
        &mut self,
        cx: &Context,
        tree: &DominatorTree<BlockId>,
        left: Number,
        right: Number,
    ) -> bool {
        let mut pending = vec![(left, right)];
        let mut seen: HashSet<(Number, Number)> = HashSet::default();
        let mut remaining = EQUALITY_EDGE_LIMIT;
        while let Some((left, right)) = pending.pop() {
            if left == TOP || right == TOP {
                return false;
            }
            if left == right || !seen.insert((left, right)) {
                continue;
            }
            let left_block = self.join_block(cx, left);
            let right_block = self.join_block(cx, right);
            let (block, project_left, project_right) = match (left_block, right_block) {
                (Some(a), Some(b)) if a == b => (a, true, true),
                (Some(block), _) if self.available_on_entry(cx, tree, right, block) => {
                    (block, true, false)
                }
                (_, Some(block)) if self.available_on_entry(cx, tree, left, block) => {
                    (block, false, true)
                }
                _ => return false,
            };
            let count = self.edges[&block].len();
            if count > remaining {
                return false;
            }
            remaining -= count;
            let mut side = |number, project| {
                if project {
                    self.edge_numbers(cx, number, block)
                } else {
                    vec![number; count]
                }
            };
            let (lefts, rights) = (side(left, project_left), side(right, project_right));
            assert!(lefts.len() == count && rights.len() == count);
            pending.extend(lefts.into_iter().zip(rights));
        }
        true
    }
}

type Events = HashMap<BlockId, Vec<(OperationId, Transfer)>>;

/// Classification already computed for the filled-store walk. The
/// dead-store walk consumes it after redundant stores have gone.
pub(crate) struct SlotTransfer {
    pub slot: SlotId,
    pub bits: Option<u32>,
    pub units: usize,
    pub writes: bool,
}

/// The transfers of each block, and the slots a store may be removed from: those stored to more
/// than once, by transfers of one width, of values in registers of one size. A slot holding a
/// 128-bit value and a 256-bit one is left alone: a copy of the first need not copy all that a
/// store of the second's size writes.
fn candidates(
    cx: &Context,
    function: &MIFunction,
    classify: &dyn Fn(&Context, OperationId) -> Option<Transfer>,
    observe: &mut impl FnMut(&Context, OperationId, Option<SlotTransfer>),
) -> (Events, HashSet<SlotId>) {
    let mut events: Events = HashMap::default();
    let mut stores: HashMap<SlotId, usize> = HashMap::default();
    let mut widths: HashMap<SlotId, Option<u32>> = HashMap::default();
    let mut sizes: HashMap<SlotId, usize> = HashMap::default();
    let mut mixed: HashSet<SlotId> = HashSet::default();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            let Some(transfer) = classify(cx, operation) else {
                observe(cx, operation, None);
                continue;
            };
            // An immediate is in no register.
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
                    (*slot, Some(operand_value(cx, operation, *operand)), *bits)
                }
                Transfer::SlotConstant { slot, bits, .. } => {
                    *stores.entry(*slot).or_default() += 1;
                    (*slot, None, *bits)
                }
                Transfer::SlotLoad { slot, result, bits } => {
                    let value = cx.operation(operation).results()[*result];
                    (*slot, Some(value), *bits)
                }
            };
            if *widths.entry(slot).or_insert(bits) != bits {
                mixed.insert(slot);
            }
            let units = value.map(|value| register_units_of(cx, value));
            observe(
                cx,
                operation,
                Some(SlotTransfer {
                    slot,
                    bits,
                    units: units.unwrap_or(0),
                    writes: !matches!(transfer, Transfer::SlotLoad { .. }),
                }),
            );
            if let Some(size) = units
                && *sizes.entry(slot).or_insert(size) != size
            {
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

/// The accesses of one slot.
struct SlotAccesses {
    slot: SlotId,
    /// The last store of each block.
    stores: HashMap<BlockId, OperationId>,
    reads_at_entry: Vec<(BlockId, OperationId)>,
}

fn frontier_closure(
    stores: &HashMap<BlockId, OperationId>,
    frontiers: &HashMap<BlockId, Vec<BlockId>>,
) -> HashSet<BlockId> {
    let mut pending: Vec<BlockId> = stores.keys().copied().collect();
    let mut joins: HashSet<BlockId> = HashSet::default();
    while let Some(block) = pending.pop() {
        for &join in frontiers.get(&block).map_or(&[][..], |f| f) {
            if joins.insert(join) && !stores.contains_key(&join) {
                pending.push(join);
            }
        }
    }
    joins
}

/// The innermost defining subtree at each change of dominator preorder.
struct DefinitionRanges(Vec<(usize, Option<BlockId>)>);

impl DefinitionRanges {
    /// Each definition's subtree covers one interval. At its end the nearest enclosing definition
    /// resumes, without walking or storing the blocks in between. The order of insertion also
    /// resolves coincident interval boundaries.
    fn new(
        tree: &DominatorTree<BlockId>,
        stores: &HashMap<BlockId, OperationId>,
        joins: &HashSet<BlockId>,
    ) -> Self {
        let only_joins = joins.iter().filter(|join| !stores.contains_key(join));
        let mut nodes: Vec<_> = stores
            .keys()
            .chain(only_joins)
            .map(|&block| tree.node(block))
            .collect();
        nodes.sort_unstable_by_key(|node| node.pre);
        // Positions count from 1, for the range before the first definition.
        let mut ranges = vec![(0, None)];
        let mut enclosing: Vec<(usize, BlockId)> = Vec::new();
        for node in nodes {
            while let Some(&(last, _)) = enclosing.last()
                && last < node.pre
            {
                enclosing.pop();
                ranges.push((last + 2, enclosing.last().map(|&(_, block)| block)));
            }
            ranges.push((node.pre + 1, Some(node.node)));
            enclosing.push((node.last, node.node));
        }
        while let Some((last, _)) = enclosing.pop() {
            ranges.push((last + 2, enclosing.last().map(|&(_, block)| block)));
        }
        DefinitionRanges(ranges)
    }

    fn at(&self, pre: usize) -> Option<BlockId> {
        let after = self.0.partition_point(|&(position, _)| position <= pre + 1);
        self.0[after - 1].1
    }
}

struct SlotResolver<'a> {
    accesses: &'a SlotAccesses,
    tree: &'a DominatorTree<BlockId>,
    ranges: DefinitionRanges,
    sources: &'a mut SlotSources,
    joins: HashMap<BlockId, usize>,
    pending: Vec<usize>,
}

impl SlotResolver<'_> {
    fn join(&mut self, block: BlockId) -> SlotDefinition {
        let sources = &mut *self.sources;
        let pending = &mut self.pending;
        SlotDefinition::Join(*self.joins.entry(block).or_insert_with(|| {
            let join = sources.joins.len();
            sources.joins.push(SlotJoin {
                block,
                incoming: Vec::new(),
            });
            sources.block_joins.entry(block).or_default().push(join);
            pending.push(join);
            join
        }))
    }

    /// The definition that reaches the end of `block`, None above the entry.
    fn at_exit(&mut self, block: Option<BlockId>) -> SlotDefinition {
        let Some(definition) = block.and_then(|b| self.ranges.at(self.tree.node(b).pre)) else {
            return SlotDefinition::Initial(self.accesses.slot);
        };
        match self.accesses.stores.get(&definition) {
            Some(&store) => SlotDefinition::Store(store),
            None => self.join(definition),
        }
    }
}

/// Resolve each access to a reaching store, live join or initial value.
fn slot_sources(
    cx: &Context,
    tree: &DominatorTree<BlockId>,
    blocks: &[BlockId],
    edges: &HashMap<BlockId, Vec<EdgeId>>,
    events: &Events,
) -> SlotSources {
    let mut sources = SlotSources::default();
    let mut accesses: Vec<SlotAccesses> = Vec::new();
    let mut numbers: HashMap<SlotId, usize> = HashMap::default();
    for &block in blocks {
        for (operation, transfer) in events.get(&block).map_or(&[][..], |e| e) {
            let (slot, store) = match transfer {
                Transfer::Move { .. } => continue,
                Transfer::SlotStore { slot, .. } | Transfer::SlotConstant { slot, .. } => {
                    (*slot, true)
                }
                Transfer::SlotLoad { slot, .. } => (*slot, false),
            };
            let number = *numbers.entry(slot).or_insert_with(|| {
                accesses.push(SlotAccesses {
                    slot,
                    stores: HashMap::default(),
                    reads_at_entry: Vec::new(),
                });
                accesses.len() - 1
            });
            let of_slot = &mut accesses[number];
            match of_slot.stores.get(&block) {
                None => of_slot.reads_at_entry.push((block, *operation)),
                Some(&previous) => {
                    let previous = SlotDefinition::Store(previous);
                    sources.reaching.insert(*operation, previous);
                }
            }
            if store {
                of_slot.stores.insert(block, *operation);
            }
        }
    }
    let frontiers = dominance_frontiers(tree, |block| cx.predecessors_iter(block));
    for of_slot in &accesses {
        let frontier = frontier_closure(&of_slot.stores, &frontiers);
        let mut resolver = SlotResolver {
            accesses: of_slot,
            tree,
            ranges: DefinitionRanges::new(tree, &of_slot.stores, &frontier),
            sources: &mut sources,
            joins: HashMap::default(),
            pending: Vec::new(),
        };
        for &(block, operation) in &of_slot.reads_at_entry {
            let definition = if frontier.contains(&block) {
                resolver.join(block)
            } else {
                resolver.at_exit(tree.immediate_dominator(block))
            };
            resolver.sources.reaching.insert(operation, definition);
        }
        // A join is only created when an access or another live join reads it.
        while let Some(join) = resolver.pending.pop() {
            let incoming = edges[&resolver.sources.joins[join].block]
                .iter()
                .map(|&edge| resolver.at_exit(Some(cx.edge(edge).source)))
                .collect();
            resolver.sources.joins[join].incoming = incoming;
        }
    }
    sources
}

/// Remove the stores into the allocator's slots that write what the slot holds on every path to
/// them; return how many went.
///
/// `classify` recognizes the allocator's transfers and takes only stores into and loads from its
/// own slots for slot transfers. Call it once the function's stores and edge transfers are
/// complete.
pub(crate) fn remove_filled_stores(
    cx: &mut Context,
    function: &MIFunction,
    classify: &dyn Fn(&Context, OperationId) -> Option<Transfer>,
    observe: &mut impl FnMut(&Context, OperationId, Option<SlotTransfer>),
) -> usize {
    let (mut events, candidates) = candidates(cx, function, classify, observe);
    if candidates.is_empty() {
        return 0;
    }
    let entry = function.entry(cx).expect("an entry block");
    let mut blocks = postorder([entry], |block| cx.successors_iter(block));
    blocks.reverse();
    let reachable: HashSet<BlockId> = blocks.iter().copied().collect();
    let edges: HashMap<BlockId, Vec<EdgeId>> = blocks
        .iter()
        .map(|&block| {
            let edges = cx.block(block).incoming().iter().copied();
            let edges = edges.filter(|&edge| reachable.contains(&cx.edge(edge).source));
            (block, edges.collect())
        })
        .collect();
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
                Transfer::SlotStore { slot, .. } | Transfer::SlotConstant { slot, .. } => {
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
                let position = cx.value(argument).number();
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
    let tree = compute_dominator_tree(
        blocks[0],
        |block| cx.predecessors_iter(block),
        |block| cx.successors_iter(block),
    );
    let slots = slot_sources(cx, &tree, &blocks, &edges, &events);
    let mut numbering = Numbering {
        blocks: &blocks,
        edges: &edges,
        events: &events,
        arguments,
        slots: &slots,
        slot_joins: vec![TOP; slots.joins.len()],
        tracked,
        numbers: HashMap::default(),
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
    let mut filled: Vec<(OperationId, Option<usize>)> = Vec::new();
    for &block in &blocks {
        for (operation, transfer) in events.get(&block).map_or(&[][..], |e| e) {
            let operand = match transfer {
                Transfer::SlotStore { operand, .. } => Some(*operand),
                Transfer::SlotConstant { .. } => None,
                _ => continue,
            };
            let held = numbering.before[operation];
            let written = numbering.written[operation];
            if held != TOP
                && (held == written || numbering.equal_reaching_numbers(cx, &tree, held, written))
            {
                filled.push((*operation, operand));
            }
        }
    }
    let mut removed = 0;
    for (operation, operand) in filled {
        if operand
            .is_some_and(|operand| is_arbitrary_instance(cx, operand_value(cx, operation, operand)))
        {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::x86::regalloc::hooks::classify_transfer;

    /// Python's `test_filled_stores.py`: how many stores of @f go, and the values the others
    /// write.
    fn removed(body: &str) -> (usize, Vec<String>) {
        removed_from("%0:state, %x:x.rdi, %y:x.rsi", body)
    }

    fn removed_from(arguments: &str, body: &str) -> (usize, Vec<String>) {
        let text = format!(
            r#"target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
g = import generic
x = import x86
func @f scheduled registers_assigned {{
  ^entry({arguments}):
    %3:state = g.frame_setup %0:state
{body}  ^exit(%90:state, %91:x.rax):
  frame {{
    stack: size=8, align=8, does_not_escape=true, model=direct
  }}
}}
"#
        );
        let mut module = crate::mir_parse::parse_file(text).unwrap();
        let function = &module.functions[0];
        let cx = &mut module.contexts[0];
        let slots: HashMap<_, _> = function
            .stack_objects
            .iter()
            .enumerate()
            .map(|(index, slot)| (slot.name.clone(), SlotId(index)))
            .collect();
        let classify = |cx: &Context, operation| classify_transfer(cx, operation, &slots);
        let count = remove_filled_stores(cx, function, &classify, &mut |_, _, _| {});
        let mut stores = Vec::new();
        for &block in function.blocks(cx) {
            for &operation in cx.block(block).operations() {
                if let Some(Transfer::SlotStore { operand, .. }) = classify(cx, operation) {
                    let value = operand_value(cx, operation, operand);
                    stores.push(cx.value_name(value).unwrap().0.to_text().to_string());
                }
            }
        }
        (count, stores)
    }

    #[test]
    fn a_dominating_store_resumes_beyond_one_subtree() {
        let (count, stores) = removed(
            "    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %5:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %5:x.eflags
    > ^left %0
    > ^right %0
  ^left(%6:state):
    %7:state = x.MOV64mr [stack] %3:state, %y:x.gr64
    x.RET64 %6:state
    > ^exit %6, %x
  ^right(%8:state):
    x.JMP_1
    > ^done %8
  ^done(%9:state):
    %10:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %11:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %9:state
    > ^exit %9, %r
",
        );
        assert_eq!(count, 1);
        assert_eq!(stores, ["x", "y"]);
    }

    #[test]
    fn a_constant_goes_when_every_path_stored_the_same_number() {
        for (right, gone) in [(7, 2), (8, 0)] {
            let (count, _) = removed(&format!(
                "    %4:state = x.MOV64mi32 [stack, 7] %3:state
    %5:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %5:x.eflags
    > ^left %0
    > ^right %0
  ^left(%6:state):
    x.JMP_1
    > ^join %6
  ^right(%7:state):
    %11:state = x.MOV64mi32 [stack, {right}] %3:state
    x.JMP_1
    > ^join %7
  ^join(%8:state):
    %12:state = x.MOV64mi32 [stack, 7] %3:state
    %13:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %8:state
    > ^exit %8, %r
"
            ));
            assert_eq!(count, gone);
        }
    }

    #[test]
    fn a_slot_at_a_rotated_header() {
        // The latch either writes the next iteration's %a, or leaves the slot one iteration
        // behind. On entry both paths hold %a.
        for (back_a, back_b, update, expected) in [
            ("b", "a", "b", ["x", "saved"]),
            ("b", "a", "a", ["x", "a"]),
            ("b", "c", "b", ["x", "saved"]),
            ("b", "c", "a", ["x", "a"]),
        ] {
            let (count, stores) = removed(&format!(
                "    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^head %0, %x, %y, %x
  ^head(%5:state, %a:x.gr64[x.rdi], %b:x.gr64[x.rsi], %c:x.gr64[x.rdx]):
    %6:state = x.MOV64mr [stack] %3:state, %a:x.gr64
    %7:x.eflags = x.TEST64rr %y:x.gr64, %y:x.gr64
    x.JCC_1 [$x.not_equal] %7:x.eflags
    > ^latch %5
    > ^done %5
  ^latch(%8:state):
    %saved:x.gr64[x.rcx] = x.MOV64rr %{update}:x.gr64
    %9:state = x.MOV64mr [stack] %3:state, %saved:x.gr64
    x.JMP_1
    > ^head %8, %{back_a}, %{back_b}, %a
  ^done(%10:state):
    %11:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %10:state
    > ^exit %10, %r
"
            ));
            assert_eq!(count, 1);
            assert_eq!(stores, expected);
        }
    }

    #[test]
    fn a_register_join_without_a_slot_join() {
        // %q has a register join but the store of %a dominates both arrivals. For the store of %a
        // to be redundant on the back edge, %b has to agree with %a as well. They take different
        // arguments around the loop.
        for (initial_b, expected) in [("x", &["x", "y"][..]), ("y", &["x", "a", "y"][..])] {
            let (count, stores) = removed(&format!(
                "    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^head %0, %x, %{initial_b}
  ^head(%5:state, %a:x.gr64[x.rdi], %b:x.gr64[x.rsi]):
    %6:state = x.MOV64mr [stack] %3:state, %a:x.gr64
    %7:x.eflags = x.TEST64rr %a:x.gr64, %a:x.gr64
    x.JCC_1 [$x.not_equal] %7:x.eflags
    > ^left %5
    > ^right %5
  ^left(%8:state):
    x.JMP_1
    > ^late %8, %a
  ^right(%9:state):
    x.JMP_1
    > ^late %9, %b
  ^late(%10:state, %q:x.gr64[x.rsi]):
    %11:x.eflags = x.TEST64rr %q:x.gr64, %q:x.gr64
    x.JCC_1 [$x.not_equal] %11:x.eflags
    > ^back %10
    > ^reset %10
  ^back(%12:state):
    x.JMP_1
    > ^head %12, %q, %a
  ^reset(%13:state):
    %14:state = x.MOV64mr [stack] %3:state, %y:x.gr64
    %15:x.eflags = x.TEST64rr %b:x.gr64, %b:x.gr64
    x.JCC_1 [$x.not_equal] %15:x.eflags
    > ^head %13, %y, %y
    > ^done %13
  ^done(%16:state):
    %17:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %16:state
    > ^exit %16, %r
"
            ));
            assert_eq!(count, 3 - expected.len());
            assert_eq!(stores, expected);
        }
    }

    #[test]
    fn a_restored_value_stored_back_in_a_loop_goes() {
        let (count, stores) = removed(
            "    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    x.JMP_1
    > ^loop %0
  ^loop(%5:state):
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    %8:state = x.MOV64mr [stack] %3:state, %r:x.gr64
    %9:x.eflags = x.TEST64rr %r:x.gr64, %r:x.gr64
    x.JCC_1 [$x.not_equal] %9:x.eflags
    > ^loop %5
    > ^done %5
  ^done(%10:state):
    x.RET64 %10:state
    > ^exit %10, %r
",
        );
        assert_eq!(count, 1);
        assert_eq!(stores, ["x"]);
    }

    /// `%x` arrives with anything in its upper half. Its 32-bit copy has zeros there, and the
    /// 8-byte reload reads them.
    #[test]
    fn a_narrow_copy_of_a_narrow_argument_is_not_the_argument() {
        let (count, stores) = removed_from(
            "%0:state, %x:x.rdi<sub_32bit>",
            "    %4:state = x.MOV64mr [stack] %3:state, %x:x.gr64
    %c:x.gr64[x.rcx] = x.MOV32rr %x:x.gr64<sub_32bit>
    %5:state = x.MOV64mr [stack] %3:state, %c:x.gr64
    %6:state, %r:x.gr64[x.rax] = x.MOV64rm [stack] %3:state
    x.RET64 %0:state
    > ^exit %0, %r
",
        );
        assert_eq!(count, 0);
        assert_eq!(stores, ["x", "c"]);
    }
}
