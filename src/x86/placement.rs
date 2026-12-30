//! Code placement: decide which block each operation belongs in (Python
//! `ir_transform/placement.py`, `ir_transform/cse.py`, `x86/cse.py`, `x86/placement.py`).
//!
//! Everything that is free to move is hoisted as far as the values it reads allow, common
//! subexpressions are merged, and then each operation sinks to the least frequent block between
//! the deepest definition among its operands and the nearest common dominator of its uses. A
//! constant, an operation without operands, gets a copy for each group of uses below the common
//! dominator of its uses where no path runs two copies before reaching that dominator again.

use crate::graph::block_frequency::BlockFrequencyInfo;
use crate::graph::demand_placement::{DemandPlacementIndex, PlacementBudget};
use crate::graph::dominance::DominatorTree;
use crate::graph::loops::compute_loopinfo;
use crate::hash::{HashMap, HashSet};
use crate::ir::ssa_construction::SSAConstruct;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::isel::cse::block_rpo;
use crate::mir::equal_arguments::merge_equal_arguments;
use crate::mir::state::is_arbitrary;
use crate::mir::{Context, GenericOp, MIFunction, OperationProperties, Type, add_mi_operand};
use crate::x86::extension_analysis::{opcode_of, register_extension_of};
use crate::x86::instructions::*;
use crate::x86::operands::PropValue;
use crate::x86::registers::{R_EFLAGS, Register, RegisterClass, SubRegIndex};
use smallvec::SmallVec;
use std::hash::{BuildHasher, Hash, Hasher};

type Registers = [Register];

fn is_unspillable(ty: &Type, registers: &Registers) -> bool {
    matches!(ty, Type::Register(fixed) if registers.iter().any(|r| r.units().intersects(&fixed.register.units())))
}

/// Whether the properties of the operation can be copied: the x86 operations whose properties
/// are plain values (Python's `clone_properties`).
pub(crate) fn clone_properties(
    cx: &Context,
    operation: OperationId,
) -> Option<OperationProperties> {
    let opcode = opcode_of(cx, operation)?;
    let properties = cx.properties::<OperationProperties>(operation)?;
    if properties
        .fields()
        .iter()
        .any(|v| matches!(v, PropValue::Asm(_)))
        || opcode
            .info()
            .properties()
            .iter()
            .any(|field| field.name == "program")
    {
        return None;
    }
    let mut copy = properties.clone();
    copy.operand_constraints = Default::default();
    Some(copy)
}

pub(crate) fn is_frame_ready(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).owner, ValueProducer::Operation(o) if cx.opcode(o) == GenericOp::FrameSetup.id())
}

/// Whether `operation` has to stay in the block it is in: whatever takes part in the state chain,
/// has an effect, reads an unspillable register, or has no position to move, as an uncommitted
/// `arbitrary` that `place_operations` parked in the start block for the time being (`parked`).
fn is_pinned(
    cx: &Context,
    operation: OperationId,
    registers: &Registers,
    parked: &HashSet<OperationId>,
) -> bool {
    // A committed `arbitrary` moves like an instruction (an MIR operation, Python's
    // is_mi_operation); other generic operations stay.
    let mir_operation =
        opcode_of(cx, operation).is_some() || cx.opcode(operation) == GenericOp::Arbitrary.id();
    if !mir_operation
        || cx.has_trait(operation, &Trait::Terminator)
        || cx.has_trait(operation, &Trait::Unscheduled)
        || parked.contains(&operation)
    {
        return true;
    }
    for &operand in cx.operation(operation).operands() {
        let Some(value) = cx.operand(operand).value else {
            return true;
        };
        let ty = &cx.value(value).ty;
        if matches!(ty, Type::State | Type::AntiDependency) {
            if !is_arbitrary(cx, value) && !is_frame_ready(cx, value) {
                return true;
            }
        } else if is_unspillable(ty, registers) {
            return true;
        }
    }
    cx.operation(operation).results().iter().any(|&r| {
        matches!(cx.value(r).ty, Type::State | Type::AntiDependency)
            && !cx.value(r).uses().is_empty()
    })
}

fn use_block(cx: &Context, use_: OperandId) -> BlockId {
    match cx.operand(use_).owner {
        OperandOwner::Edge(edge) => cx.edge(edge).source,
        OperandOwner::Operation(owner) => cx.operation(owner).block.expect("a placed user"),
    }
}

/// Move into `block`, in front of its terminator. The order within a block is the scheduler's
/// business.
fn move_to(cx: &mut Context, operation: OperationId, block: BlockId) {
    // The position before the terminators at the end, among the operations other than
    // `operation`: counted from the end, not over a copy of a block that can be long.
    let operations = cx.block(block).operations();
    let others = operations.len() - usize::from(cx.operation(operation).block == Some(block));
    let terminators = operations
        .iter()
        .rev()
        .filter(|&&o| o != operation)
        .take_while(|&&o| cx.has_trait(o, &Trait::Terminator))
        .count();
    cx.move_operation(operation, block, others - terminators);
}

fn defining_operations(cx: &Context, operation: OperationId) -> Vec<OperationId> {
    cx.operation(operation)
        .operands()
        .iter()
        .filter_map(|&o| cx.operand(o).value)
        .filter_map(|v| match cx.value(v).owner {
            ValueProducer::Operation(owner) => Some(owner),
            _ => None,
        })
        .collect()
}

fn using_operations(cx: &Context, operation: OperationId) -> Vec<OperationId> {
    cx.operation(operation)
        .results()
        .iter()
        .flat_map(|&r| cx.value(r).uses().iter().copied())
        .filter_map(|u| match cx.operand(u).owner {
            OperandOwner::Operation(owner) => Some(owner),
            OperandOwner::Edge(_) => None,
        })
        .collect()
}

/// Move every operation up to the deepest definition among its operands.
fn hoist(
    cx: &mut Context,
    function: &MIFunction,
    tree: &DominatorTree<BlockId>,
    registers: &Registers,
    parked: &HashSet<OperationId>,
) {
    let entry = function.entry(cx).expect("an entry block");
    let mut visited: HashSet<OperationId> = HashSet::default();
    for &start_block in &tree.preorder {
        for start in cx.block(start_block).operations().to_vec() {
            if !visited.insert(start) {
                continue;
            }
            // Definitions first, since where they end up is what counts.
            let mut stack: Vec<(OperationId, Vec<OperationId>, usize)> =
                vec![(start, defining_operations(cx, start), 0)];
            while let Some((operation, definitions, next)) = stack.last_mut() {
                if let Some(&definition) = definitions.get(*next) {
                    *next += 1;
                    if visited.insert(definition) {
                        let nested = defining_operations(cx, definition);
                        stack.push((definition, nested, 0));
                    }
                    continue;
                }
                let operation = *operation;
                stack.pop();
                let block = cx.operation(operation).block.expect("a placed operation");
                if !tree.is_reachable(block) || is_pinned(cx, operation, registers, parked) {
                    continue;
                }
                let mut early = entry;
                for &operand in cx.operation(operation).operands() {
                    let value = cx.operand(operand).value.expect("a resolved operand");
                    let definition_block = cx.value_block(value).expect("a placed definition");
                    if tree.depth(definition_block) > tree.depth(early) {
                        early = definition_block;
                    }
                }
                if early != block {
                    move_to(cx, operation, early);
                }
            }
        }
    }
}

/// The blocks the results of `operation` have to be available in: a value passed along an edge
/// has to be there at the end of the edge's source.
fn use_blocks(cx: &Context, operation: OperationId, tree: &DominatorTree<BlockId>) -> Vec<BlockId> {
    let mut blocks = Vec::new();
    for &result in cx.operation(operation).results() {
        for &use_ in cx.value(result).uses() {
            let block = use_block(cx, use_);
            // Code the entry does not reach holds nothing in place.
            if tree.is_reachable(block) {
                blocks.push(block);
            }
        }
    }
    blocks
}

fn common_dominator(uses: &[BlockId], tree: &DominatorTree<BlockId>) -> BlockId {
    let mut late = uses[0];
    for &block in &uses[1..] {
        late = tree.nearest_common_dominator(late, block);
    }
    late
}

/// The block of lowest frequency on the dominator tree path from a block up to one dominating
/// it, the lowest one nearest the first on ties, as walking up and taking each block of strictly
/// lower frequency finds it. The pass asks for many blocks of a large function: for each block
/// and power of two, the block that many steps up and the lowest of the blocks from it to there
/// are made on first use, and a query combines a logarithmic number of them.
struct DominatorPathMinimum<'a> {
    tree: &'a DominatorTree<BlockId>,
    frequencies: &'a BlockFrequencyInfo<BlockId>,
    /// None where a frequency is NaN, which no order of comparisons of the walk reproduces.
    levels: std::cell::OnceCell<Option<Lifting>>,
    /// By the preorder number of a block, the nearest one above it in the tree that runs less
    /// often.
    rarer: std::cell::OnceCell<Vec<Option<BlockId>>>,
}

/// By the preorder numbers of the tree: `up[k][v]`, the ancestor 2^k steps above `v`, and
/// `lowest[k][v]`, the lowest of the 2^k blocks from `v` upward (where there are that many).
struct Lifting {
    up: Vec<Vec<u32>>,
    lowest: Vec<Vec<u32>>,
    frequency: Vec<f64>,
}

const NONE: u32 = u32::MAX;

impl<'a> DominatorPathMinimum<'a> {
    fn new(tree: &'a DominatorTree<BlockId>, frequencies: &'a BlockFrequencyInfo<BlockId>) -> Self {
        Self {
            tree,
            frequencies,
            levels: std::cell::OnceCell::new(),
            rarer: std::cell::OnceCell::new(),
        }
    }

    fn rarer_above(&self) -> Vec<Option<BlockId>> {
        let tree = self.tree;
        let mut rarer: Vec<Option<BlockId>> = Vec::with_capacity(tree.preorder.len());
        for &block in &tree.preorder {
            let own = self.frequencies.frequency(block);
            let mut above = tree.immediate_dominator(block);
            while let Some(at) = above
                && self.frequencies.frequency(at) >= own
            {
                above = rarer[tree.node(at).pre];
            }
            rarer.push(above);
        }
        rarer
    }

    /// Move definitions that cost `cost` together up from `block` towards `top`, both exclusive,
    /// along the one path between: each block that runs less often than what is below takes the
    /// definition. The last to do so, if any, and its frequency.
    fn climb(&self, block: BlockId, top: BlockId, mut cost: f64) -> (Option<BlockId>, f64) {
        let tree = self.tree;
        let rarer = self.rarer.get_or_init(|| self.rarer_above());
        let last = tree.depth(top);
        let start = cost;
        let mut site = None;
        let mut above = tree.immediate_dominator(block);
        while let Some(at) = above
            && tree.depth(at) > last
        {
            let own = self.frequencies.frequency(at);
            above = if own < cost * (1.0 - SITE_TOLERANCE) {
                site = Some(at);
                cost = own;
                tree.immediate_dominator(at)
            } else {
                // Those between run at least as often as `at`.
                rarer[tree.node(at).pre]
            };
        }
        if cfg!(debug_assertions) {
            let walked = self.climb_each(block, top, start);
            assert_eq!((site, cost), walked, "where the definitions climb to");
        }
        (site, cost)
    }

    /// `climb()` by a walk over every block.
    fn climb_each(&self, block: BlockId, top: BlockId, mut cost: f64) -> (Option<BlockId>, f64) {
        let mut site = None;
        let mut above = self.tree.immediate_dominator(block);
        while let Some(at) = above.filter(|&at| at != top) {
            let own = self.frequencies.frequency(at);
            if own < cost * (1.0 - SITE_TOLERANCE) {
                (site, cost) = (Some(at), own);
            }
            above = self.tree.immediate_dominator(at);
        }
        (site, cost)
    }

    /// The least frequent block from `early` down to `late`, which it dominates, preferring the
    /// latest on a tie (Python `_DominatorPathMinimum.sink_below`).
    fn sink_below(&self, early: BlockId, late: BlockId, unspillable: bool) -> BlockId {
        assert!(self.tree.dominates(early, late));
        // Unspillable results stay with their pinned users.
        if unspillable {
            return late;
        }
        self.lowest(early, late)
    }

    fn lowest(&self, early: BlockId, late: BlockId) -> BlockId {
        let tree = self.tree;
        let steps = tree.depth(late) - tree.depth(early);
        // Short paths are walked: most of them, in most functions.
        let lifting = if steps < 32 {
            None
        } else {
            self.levels.get_or_init(|| self.lift()).as_ref()
        };
        let Some(lifting) = lifting else {
            return self.walk(early, late);
        };
        let mut count = steps + 1;
        let mut at = tree.node(late).pre as u32;
        let mut best = at;
        let mut level = 0;
        while count > 0 {
            if count & 1 == 1 {
                let candidate = lifting.lowest[level][at as usize];
                if lifting.frequency[candidate as usize] < lifting.frequency[best as usize] {
                    best = candidate;
                }
                at = lifting.up[level][at as usize];
            }
            count >>= 1;
            level += 1;
        }
        let best = tree.preorder[best as usize];
        if cfg!(debug_assertions) {
            assert_eq!(best, self.walk(early, late), "the lowest block on a path");
        }
        best
    }

    fn walk(&self, early: BlockId, late: BlockId) -> BlockId {
        let mut best = late;
        let mut block = late;
        while block != early {
            block = self.tree.immediate_dominator(block).expect("a dominator");
            if self.frequencies.frequency(block) < self.frequencies.frequency(best) {
                best = block;
            }
        }
        best
    }

    fn lift(&self) -> Option<Lifting> {
        let tree = self.tree;
        let frequency: Vec<f64> = tree
            .preorder
            .iter()
            .map(|&b| self.frequencies.frequency(b))
            .collect();
        if frequency.iter().any(|f| f.is_nan()) {
            return None;
        }
        let parent: Vec<u32> = tree
            .preorder
            .iter()
            .map(|&b| {
                tree.immediate_dominator(b)
                    .map_or(NONE, |d| tree.node(d).pre as u32)
            })
            .collect();
        let mut up = vec![parent];
        let mut lowest = vec![(0..frequency.len() as u32).collect::<Vec<u32>>()];
        while up.last().unwrap().iter().any(|&a| a != NONE) {
            let (previous_up, previous_lowest) = (up.last().unwrap(), lowest.last().unwrap());
            let mut next_up = vec![NONE; frequency.len()];
            let mut next_lowest = vec![NONE; frequency.len()];
            for v in 0..frequency.len() {
                let middle = previous_up[v];
                if middle == NONE {
                    continue;
                }
                next_up[v] = previous_up[middle as usize];
                let (near, far) = (previous_lowest[v], previous_lowest[middle as usize]);
                if near != NONE && far != NONE {
                    next_lowest[v] = if frequency[far as usize] < frequency[near as usize] {
                        far
                    } else {
                        near
                    };
                }
            }
            up.push(next_up);
            lowest.push(next_lowest);
        }
        Some(Lifting {
            up,
            lowest,
            frequency,
        })
    }
}

/// Like `sink_below`, but of the blocks that tie for the lowest frequency the latest above the last
/// block with a call before a use: a long latency chain that sinks below a call starts only when
/// the call returns, where above it it overlaps with the call. Higher, it would be live across the
/// calls before that one as well. The calls of `late` count if `late_calls` (Python
/// `_sink_before_calls`).
fn sink_before_calls(
    cx: &Context,
    early: BlockId,
    late: BlockId,
    late_calls: bool,
    tree: &DominatorTree<BlockId>,
    frequencies: &BlockFrequencyInfo<BlockId>,
) -> BlockId {
    let mut path = vec![late];
    while *path.last().unwrap() != early {
        let dominator = tree
            .immediate_dominator(*path.last().unwrap())
            .expect("a dominator");
        path.push(dominator);
    }
    path.reverse();
    let lowest = path
        .iter()
        .map(|&block| frequencies.frequency(block))
        .fold(f64::INFINITY, f64::min);
    let ties: Vec<usize> = (0..path.len())
        .filter(|&i| frequencies.frequency(path[i]) == lowest)
        .collect();
    // Within a block with a call the scheduler may put the chain after it, so that block must lie
    // below the chosen one. The chain may follow the calls of the chosen block, which come
    // before.
    let mut call_blocks: Vec<usize> = (0..path.len() - 1)
        .filter(|&i| calls(cx, path[i]))
        .collect();
    if late_calls && calls(cx, late) {
        call_blocks.push(path.len() - 1);
    }
    let above = call_blocks
        .last()
        .and_then(|&last| ties.iter().copied().rev().find(|&tie| tie < last));
    path[above.unwrap_or(*ties.last().expect("a tie"))]
}

/// Whether the calls of `late` may be the last before a use of `operation`. Not for a use by a
/// chain operation in `late` that `sink_before_calls` already placed, which the chain stays with,
/// nor for a use behind a call in a block between `late` and it, a call the chain overlaps with
/// after those of `late` (Python `_late_calls`).
fn late_calls(
    cx: &Context,
    operation: OperationId,
    late: BlockId,
    placed: &HashSet<OperationId>,
    tree: &DominatorTree<BlockId>,
) -> bool {
    for &result in cx.operation(operation).results() {
        for &use_ in cx.value(result).uses() {
            let mut block = match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    // The edge's value is read after the calls of its source.
                    let source = cx.edge(edge).source;
                    if source != late && calls(cx, source) {
                        continue;
                    }
                    source
                }
                OperandOwner::Operation(owner) => {
                    let block = cx.operation(owner).block.expect("a placed reader");
                    if block == late && placed.contains(&owner) {
                        continue;
                    }
                    block
                }
            };
            if !tree.is_reachable(block) {
                continue;
            }
            let mut behind_call = false;
            while block != late {
                block = tree.immediate_dominator(block).expect("a dominator");
                if block != late && calls(cx, block) {
                    behind_call = true;
                    break;
                }
            }
            if !behind_call {
                return true;
            }
        }
    }
    false
}

fn calls(cx: &Context, block: BlockId) -> bool {
    cx.block(block).operations().iter().any(|&operation| {
        opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
    })
}

/// Division and square root: what stays above a call to overlap with it.
const LONG_LATENCY: i32 = 10;

fn is_long_latency(cx: &Context, operation: OperationId) -> bool {
    crate::x86::cmov_conversion::instruction_latency(cx, operation) >= LONG_LATENCY
}

/// Whether `operation` is long-latency or computes from one, through at most `depth` operations
/// (Python `_long_latency_chain`).
fn long_latency_chain(
    cx: &Context,
    operation: OperationId,
    known: &mut HashMap<OperationId, bool>,
    depth: u32,
) -> bool {
    if let Some(&result) = known.get(&operation) {
        return result;
    }
    let mut result = is_long_latency(cx, operation);
    if !result && depth > 0 {
        result = cx.operation(operation).operands().iter().any(|&operand| {
            let Some(value) = cx.operand(operand).value else {
                return false;
            };
            match cx.value(value).owner {
                ValueProducer::Operation(owner) if cx.value(value).ty != Type::State => {
                    long_latency_chain(cx, owner, known, depth - 1)
                }
                _ => false,
            }
        });
    }
    known.insert(operation, result);
    result
}

/// Blocks the speculation checks of one placement may visit together.
const SPECULATION_SEARCH_BUDGET: i64 = 1_000_000;

/// Whether a computation at `merged` can run on a path that reaches neither of the `separate`
/// blocks before `merged` again or the function's end.
fn speculates(
    cx: &Context,
    merged: BlockId,
    separate: (BlockId, BlockId),
    tree: &DominatorTree<BlockId>,
    budget: &mut i64,
) -> bool {
    let mut seen: HashSet<BlockId> = [merged, separate.0, separate.1].into_iter().collect();
    let mut stack = vec![merged];
    while let Some(block) = stack.pop() {
        let successors = cx.successors(block);
        if successors.is_empty() {
            return true;
        }
        for successor in successors {
            if successor == merged || !tree.dominates(merged, successor) {
                return true;
            }
            if seen.contains(&successor) {
                continue;
            }
            *budget -= 1;
            if *budget < 0 {
                return false;
            }
            seen.insert(successor);
            stack.push(successor);
        }
    }
    false
}

// Common subexpression elimination.

trait CsePolicy {
    fn key(&self, cx: &Context, operation: OperationId) -> Option<Key>;
    fn merge(
        &mut self,
        cx: &mut Context,
        existing: OperationId,
        new: OperationId,
    ) -> Option<OperationId>;
    /// True if the entire ordered scan would decline without side effects.
    /// Reoffers after motion always go through the pairwise scan.
    fn decline_all(
        &mut self,
        _cx: &Context,
        _candidates: &[OperationId],
        _new: OperationId,
    ) -> bool {
        false
    }
    /// Whether the last merge changed its survivor enough to offer it to declined candidates.
    fn moved(&mut self, _cx: &Context, _survivor: OperationId) -> bool {
        false
    }
}

/// Let every use of a result of `operation` use the result of `replacement`, and remove it.
fn replace_operation_with(cx: &mut Context, operation: OperationId, replacement: OperationId) {
    let pairs: Vec<(ValueId, ValueId)> = cx
        .operation(operation)
        .results()
        .iter()
        .copied()
        .zip(cx.operation(replacement).results().iter().copied())
        .collect();
    for (old, new) in pairs {
        cx.replace_uses_with(old, Some(new));
    }
    cx.invalidate_operation(operation);
}

type Results = SmallVec<[Option<(RegisterClass, Option<SubRegIndex>)>; 2]>;
type Read = (
    Option<ValueId>,
    RegisterClass,
    Option<SubRegIndex>,
    Option<RegisterClass>,
);

/// Operand identities are captured when the operation is visited. Keep the
/// large property records in the IR, checking equality on a live representative
/// of each class in the bucket. A hash match alone never permits a merge.
#[derive(PartialEq, Eq, Hash)]
enum Key {
    Structural(
        crate::ir::OpId,
        SmallVec<[Option<ValueId>; 3]>,
        u64,
        Results,
    ),
    Commutative(Opcode, SmallVec<[Read; 3]>, Results),
    SubRegisters(Opcode, SmallVec<[ValueId; 2]>),
    SubImmediate(Opcode, Option<ValueId>, u64),
}

/// `invert_ccode_uses` can change a keyed user's properties, but it also
/// redirects its flags operand to the survivor. No later key can name the
/// dropped flags and reach that user's old bucket.
#[derive(Clone, Copy)]
enum Compare {
    Properties,
    Immediate,
    None,
}

impl Compare {
    fn equal(self, cx: &Context, a: OperationId, b: OperationId) -> bool {
        match self {
            Self::Properties => {
                cx.properties::<OperationProperties>(a) == cx.properties::<OperationProperties>(b)
            }
            Self::Immediate => {
                crate::x86::extension_analysis::property(cx, a, "src2")
                    == crate::x86::extension_analysis::property(cx, b, "src2")
            }
            Self::None => true,
        }
    }
}

fn property_hash(properties: Option<&OperationProperties>) -> u64 {
    let mut h = crate::hash::IdHasher::default();
    if let Some(p) = properties {
        // Hint and ProbeData compare equal regardless of their contents.
        p.fields().hash(&mut h);
        for constraint in &p.operand_constraints {
            constraint.hash(&mut h);
        }
        // Most records here are machine fields or Plain. For generic records
        // use the kind as a bucket and compare the full record on a hit.
        std::mem::discriminant(p.generic()).hash(&mut h);
    }
    h.finish()
}

fn structural_key(cx: &Context, operation: OperationId) -> Key {
    let op = cx.operation(operation);
    Key::Structural(
        op.name,
        op.operands().iter().map(|&o| cx.operand(o).value).collect(),
        property_hash(cx.properties::<OperationProperties>(operation)),
        X86Cse::result_classes(cx, operation),
    )
}

fn subtraction_of(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        SUB32rr | CMP32rr => SUB32rr,
        SUB32ri | CMP32ri => SUB32ri,
        SUB64rr | CMP64rr => SUB64rr,
        SUB64ri32 | CMP64ri32 => SUB64ri32,
        _ => return None,
    })
}

fn is_subtraction(opcode: Opcode) -> bool {
    matches!(opcode, SUB32rr | SUB32ri | SUB64rr | SUB64ri32)
}

/// The users of the flags `value`, if every one of them tests a condition it names in a `cond`
/// property: a branch, a conditional move or a SETcc.
fn condition_users(cx: &Context, value: ValueId) -> Option<Vec<OperationId>> {
    let mut users = Vec::new();
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            return None;
        };
        if !matches!(
            crate::x86::extension_analysis::property(cx, owner, "cond"),
            Some(PropValue::Cond(_))
        ) {
            return None;
        }
        users.push(owner);
    }
    Some(users)
}

fn user_condition(cx: &Context, user: OperationId) -> crate::x86::operands::CondCode {
    match crate::x86::extension_analysis::property(cx, user, "cond") {
        Some(PropValue::Cond(cond)) => *cond,
        _ => unreachable!("a condition user"),
    }
}

/// Whether every user of the flags tests a condition with a counterpart for swapped operands.
pub(crate) fn can_invert_ccode_uses(cx: &Context, value: ValueId) -> bool {
    condition_users(cx, value).is_some_and(|users| {
        users.iter().all(|&user| {
            let cond = user_condition(cx, user);
            cond.swapped().is_some_and(|swapped| {
                opcode_of(cx, user) == Some(JCC_1) || !swapped.needs_parity()
            })
        })
    })
}

fn invert_ccode_uses(cx: &mut Context, value: ValueId) {
    for user in condition_users(cx, value).expect("supported uses") {
        let inverted = user_condition(cx, user).swapped().expect("a counterpart");
        let opcode = opcode_of(cx, user).expect("an instruction");
        let position = opcode
            .info()
            .properties()
            .iter()
            .position(|f| f.name == "cond")
            .expect("a condition");
        cx.properties_mut::<OperationProperties>(user)
            .expect("properties")
            .fields_mut()[position] = PropValue::Cond(inverted);
    }
}

struct X86Cse;

impl X86Cse {
    fn result_classes(cx: &Context, operation: OperationId) -> Results {
        cx.operation(operation)
            .results()
            .iter()
            .map(|&r| match &cx.value(r).ty {
                Type::Class(class) => Some((class.class, class.subregister)),
                _ => None,
            })
            .collect()
    }

    /// The key of an instruction of `COMMUTATIVE`, with its two swappable operands as a set,
    /// each with the part of its value it reads but not the tie, which belongs to the position;
    /// none where its properties hold more than operand constraints, which the key would leave
    /// out, or an operand is not a register of a class (Python `_commutative_key`).
    fn commutative_key(cx: &Context, operation: OperationId) -> Option<Key> {
        let opcode = opcode_of(cx, operation)?;
        if !crate::x86::gen_tables::folds::COMMUTATIVE.contains(&opcode)
            || !opcode.info().properties().is_empty()
        {
            return None;
        }
        let constraints = crate::regalloc::support::operand_constraints(cx, operation);
        let mut reads = SmallVec::new();
        for (index, constraint) in constraints.iter().enumerate() {
            let Some(Type::Class(class)) = constraint else {
                return None;
            };
            let value = cx.operand(cx.operation(operation).operands()[index]).value;
            reads.push((value, class.class, class.subregister, class.outer));
        }
        let first = crate::x86::callee_saves::register_operand(opcode, "src1");
        let second = crate::x86::callee_saves::register_operand(opcode, "src2");
        if reads[first] > reads[second] {
            reads.swap(first, second);
        }
        Some(Key::Commutative(
            opcode,
            reads,
            Self::result_classes(cx, operation),
        ))
    }

    fn flags(cx: &Context, operation: OperationId) -> ValueId {
        *cx.operation(operation).results().last().expect("a result")
    }
}

impl CsePolicy for X86Cse {
    fn key(&self, cx: &Context, operation: OperationId) -> Option<Key> {
        let Some(subtraction) = opcode_of(cx, operation).and_then(subtraction_of) else {
            if cx.has_trait(operation, &Trait::Terminator)
                || cx.has_trait(operation, &Trait::Keep)
                || cx.has_trait(operation, &Trait::Distinct)
            {
                return None;
            }
            return Some(
                Self::commutative_key(cx, operation)
                    .unwrap_or_else(|| structural_key(cx, operation)),
            );
        };
        let mut values = cx
            .operation(operation)
            .operands()
            .iter()
            .map(|&o| cx.operand(o).value);
        if matches!(subtraction, SUB32rr | SUB64rr) {
            let mut set: SmallVec<[ValueId; 2]> = values.flatten().collect();
            set.sort_unstable();
            set.dedup();
            return Some(Key::SubRegisters(subtraction, set));
        }
        let immediate = crate::x86::extension_analysis::property(cx, operation, "src2");
        Some(Key::SubImmediate(
            subtraction,
            values.next().expect("a register"),
            crate::hash::FastBuild::default().hash_one(immediate),
        ))
    }

    fn merge(
        &mut self,
        cx: &mut Context,
        existing: OperationId,
        new: OperationId,
    ) -> Option<OperationId> {
        let existing_opcode = opcode_of(cx, existing);
        if existing_opcode.and_then(subtraction_of).is_none() {
            replace_operation_with(cx, new, existing);
            return Some(existing);
        }
        let existing_is_sub = existing_opcode.is_some_and(is_subtraction);
        let new_is_sub = opcode_of(cx, new).is_some_and(is_subtraction);
        let first = cx.operand(cx.operation(existing).operands()[0]).value;
        let swapped = first != cx.operand(cx.operation(new).operands()[0]).value;
        if existing_is_sub && new_is_sub {
            if swapped {
                return None;
            }
            replace_operation_with(cx, new, existing);
            return Some(existing);
        }
        // The survivor is the subtraction if there is one; the other operation only contributes
        // flags.
        let (survivor, dropped) = if new_is_sub {
            if cx.operation(new).block != cx.operation(existing).block {
                return None;
            }
            (new, existing)
        } else {
            (existing, new)
        };
        let flags = Self::flags(cx, dropped);
        if swapped {
            if !can_invert_ccode_uses(cx, flags) {
                return None;
            }
            invert_ccode_uses(cx, flags);
        }
        let survivor_flags = Self::flags(cx, survivor);
        cx.replace_uses_with(flags, Some(survivor_flags));
        cx.invalidate_operation(dropped);
        Some(survivor)
    }
}

fn cse_function<P: CsePolicy>(
    cx: &mut Context,
    policy: &mut P,
    tree: &DominatorTree<BlockId>,
    reconsider: bool,
) {
    let mut table: HashMap<Key, SmallVec<[Vec<OperationId>; 1]>> = HashMap::default();
    for &block in &tree.preorder {
        let roots = cx.block(block).operations().to_vec();
        for operation in block_rpo(cx, &roots) {
            // A merge may have removed it after the order was taken.
            if !cx.operation_exists(operation) || cx.operation(operation).block.is_none() {
                continue;
            }
            let Some(key) = policy.key(cx, operation) else {
                continue;
            };
            let compare = match key {
                Key::Structural(..) => Compare::Properties,
                Key::SubImmediate(..) => Compare::Immediate,
                _ => Compare::None,
            };
            let bucket = table.entry(key).or_default();
            let Some(candidates) = bucket
                .iter_mut()
                .find(|group| compare.equal(cx, group[0], operation))
            else {
                bucket.push(vec![operation]);
                continue;
            };
            if policy.decline_all(cx, candidates, operation) {
                candidates.push(operation);
                continue;
            }
            let mut merged = false;
            for index in 0..candidates.len() {
                let existing = candidates[index];
                let existing_block = cx.operation(existing).block.expect("a placed candidate");
                if existing_block != block && !tree.dominates(existing_block, block) {
                    continue;
                }
                if let Some(survivor) = policy.merge(cx, existing, operation) {
                    candidates[index] = survivor;
                    if reconsider && policy.moved(cx, survivor) {
                        merge_declined(policy, cx, tree, candidates, index);
                    }
                    merged = true;
                    break;
                }
            }
            if !merged {
                candidates.push(operation);
            }
        }
    }
}

/// Offer the survivor at `index` of a merge to the other candidates of its class, which the
/// policy declined to merge before.
fn merge_declined<P: CsePolicy>(
    policy: &mut P,
    cx: &mut Context,
    tree: &DominatorTree<BlockId>,
    candidates: &mut Vec<OperationId>,
    mut index: usize,
) {
    let mut position = 0;
    while position < candidates.len() {
        let survivor = candidates[index];
        let other = candidates[position];
        if position == index {
            position += 1;
            continue;
        }
        let (first, second) = if position < index {
            (other, survivor)
        } else {
            (survivor, other)
        };
        let (first_block, second_block) = (
            cx.operation(first).block.expect("placed"),
            cx.operation(second).block.expect("placed"),
        );
        if first_block != second_block && !tree.dominates(first_block, second_block) {
            position += 1;
            continue;
        }
        let Some(merged) = policy.merge(cx, first, second) else {
            position += 1;
            continue;
        };
        let (low, high) = (position.min(index), position.max(index));
        candidates[low] = merged;
        candidates.remove(high);
        index = low;
    }
}

// Placement with prices.

/// One class of unspillable demands in sibling blocks (Python doc/cse.md).
struct SiblingDemands {
    early: BlockId,
    parent: BlockId,
    representatives: HashSet<OperationId>,
    children: HashSet<BlockId>,
    maximum: f64,
}

impl SiblingDemands {
    fn add(&mut self, cx: &Context, policy: &PlacementCse<'_>, operation: OperationId) -> bool {
        let Some(&Some(late)) = policy.blocks.get(&operation) else {
            return false;
        };
        if cx.operation(operation).block != Some(self.early)
            || policy.lates.get(&operation) != Some(&(late, true))
            || policy.tree.immediate_dominator(late) != Some(self.parent)
            || is_constant(cx, operation)
        {
            return false;
        }
        let cost = policy.frequencies.frequency(late);
        if !cost.is_finite() {
            return false;
        }
        self.representatives.insert(operation);
        self.children.insert(late);
        self.maximum = self.maximum.max(cost);
        true
    }
}

struct PlacementCse<'a> {
    policy: X86Cse,
    tree: &'a DominatorTree<BlockId>,
    frequencies: &'a BlockFrequencyInfo<BlockId>,
    path_minimum: &'a DominatorPathMinimum<'a>,
    registers: &'a Registers,
    parked: &'a HashSet<OperationId>,
    reconsider: Option<fn(&Context, OperationId) -> bool>,
    blocks: HashMap<OperationId, Option<BlockId>>,
    lates: HashMap<OperationId, (BlockId, bool)>,
    search_budget: i64,
    survivor_moved: bool,
    siblings: Option<Box<SiblingDemands>>,
}

impl PlacementCse<'_> {
    fn demands(&self, cx: &Context, operation: OperationId) -> (Vec<BlockId>, bool) {
        let mut blocks = Vec::new();
        let mut unspillable = false;
        for &result in cx.operation(operation).results() {
            for &use_ in cx.value(result).uses() {
                if !self.tree.is_reachable(use_block(cx, use_)) {
                    continue;
                }
                let block = match cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => Some(cx.edge(edge).source),
                    OperandOwner::Operation(owner) => self.blocks[&owner],
                };
                if let Some(block) = block {
                    blocks.push(block);
                    unspillable |= is_unspillable(&cx.value(result).ty, self.registers);
                }
            }
        }
        (blocks, unspillable)
    }

    fn predict(&mut self, cx: &Context, start: OperationId) -> Option<BlockId> {
        // Iterative traversal also handles long computation chains.
        let mut stack = vec![(start, false)];
        while let Some((operation, ready)) = stack.pop() {
            if self.blocks.contains_key(&operation) {
                continue;
            }
            let block = cx.operation(operation).block.expect("a placed operation");
            if !self.tree.is_reachable(block) {
                self.blocks.insert(operation, None);
            } else if is_pinned(cx, operation, self.registers, self.parked) {
                self.blocks.insert(operation, Some(block));
            } else if !ready {
                stack.push((operation, true));
                stack.extend(
                    using_operations(cx, operation)
                        .into_iter()
                        .map(|u| (u, false)),
                );
            } else {
                let (uses, unspillable) = self.demands(cx, operation);
                if uses.is_empty() {
                    self.blocks.insert(operation, None);
                } else {
                    let late = common_dominator(&uses, self.tree);
                    self.lates.insert(operation, (late, unspillable));
                    self.blocks.insert(
                        operation,
                        Some(self.path_minimum.sink_below(block, late, unspillable)),
                    );
                }
            }
        }
        self.blocks[&start]
    }

    /// Whether merging into `merged_block` makes a loop-carried value overlap the block argument
    /// it replaces: the pair computes the next value of an argument it reads, `i + 1` passed back
    /// for `i`, and the argument is still read below `merged_block`. Separately, each computation
    /// sat after those reads on its own path, so the argument ended where its successor began and
    /// both could share a register; the merged one starts while the argument lives on, and the
    /// edge passing it back needs a copy on every iteration (Python `_carries_past_reads`).
    fn carries_past_reads(
        &mut self,
        cx: &Context,
        existing: OperationId,
        new: OperationId,
        merged_block: BlockId,
    ) -> bool {
        let pair = [existing, new];
        let mut carried: HashSet<ValueId> = HashSet::default();
        for operation in pair {
            for &result in cx.operation(operation).results() {
                for &use_ in cx.value(result).uses() {
                    if let OperandOwner::Edge(edge) = cx.operand(use_).owner {
                        carried.insert(
                            cx.block(cx.edge(edge).dest).arguments()[cx.operand(use_).number()],
                        );
                    }
                }
            }
        }
        for &operand in cx.operation(existing).operands() {
            let Some(argument) = cx.operand(operand).value else {
                continue;
            };
            if !carried.contains(&argument) {
                continue;
            }
            for &use_ in cx.value(argument).uses() {
                let block = match cx.operand(use_).owner {
                    OperandOwner::Edge(edge) => Some(cx.edge(edge).source),
                    OperandOwner::Operation(owner) => {
                        if pair.contains(&owner) {
                            continue;
                        }
                        self.predict(cx, owner)
                    }
                };
                if let Some(block) = block
                    && block != merged_block
                    && self.tree.dominates(merged_block, block)
                {
                    return true;
                }
            }
        }
        false
    }

    fn invalidate(&mut self, cx: &Context, mut operations: Vec<OperationId>) {
        while let Some(operation) = operations.pop() {
            if self.blocks.remove(&operation).is_none() {
                continue;
            }
            if self
                .siblings
                .as_ref()
                .is_some_and(|group| group.representatives.contains(&operation))
            {
                self.siblings = None;
            }
            self.lates.remove(&operation);
            // A cached movable definition has cached its users too, so reaching an uncached
            // operation ends this branch of invalidation.
            if cx.operation_exists(operation) {
                operations.extend(defining_operations(cx, operation));
            }
        }
    }
}

impl CsePolicy for PlacementCse<'_> {
    fn key(&self, cx: &Context, operation: OperationId) -> Option<Key> {
        self.policy.key(cx, operation)
    }

    fn decline_all(&mut self, cx: &Context, candidates: &[OperationId], new: OperationId) -> bool {
        let count = candidates.len();
        if count < 32 {
            return false;
        }
        let early = cx.operation(new).block.expect("placed");
        // Take the active group before any fallback that could change its members.
        let mut group = if self
            .siblings
            .as_ref()
            .is_some_and(|g| g.representatives.contains(&candidates[0]))
        {
            self.siblings.take().unwrap()
        } else {
            // Bound unsuccessful builds. Only use predictions already cached.
            if !count.is_power_of_two() {
                return false;
            }
            let Some(&Some(first)) = self.blocks.get(&candidates[0]) else {
                return false;
            };
            let Some(parent) = self.tree.immediate_dominator(first) else {
                return false;
            };
            let mut group = Box::new(SiblingDemands {
                early,
                parent,
                representatives: HashSet::default(),
                children: HashSet::default(),
                maximum: 0.0,
            });
            for &operation in candidates {
                if !group.add(cx, self, operation) {
                    return false;
                }
            }
            self.siblings = None;
            group
        };
        if count != group.representatives.len() || early != group.early || is_constant(cx, new) {
            return false;
        }
        // The first ordinary pair would make this prediction too.
        let Some(late) = self.predict(cx, new) else {
            return false;
        };
        let maximum = group.maximum;
        if group.children.contains(&late) || !group.add(cx, self, new) {
            return false;
        }
        let bound = (maximum + self.frequencies.frequency(late)) * 1.0 * (1.0 + 1e-9);
        if [group.parent, group.early].into_iter().all(|block| {
            let cost = self.frequencies.frequency(block);
            cost.is_finite() && cost > bound
        }) {
            self.siblings = Some(group);
            return true;
        }
        false
    }

    fn moved(&mut self, cx: &Context, survivor: OperationId) -> bool {
        self.survivor_moved && self.reconsider.is_some_and(|f| f(cx, survivor))
    }

    fn merge(
        &mut self,
        cx: &mut Context,
        existing: OperationId,
        new: OperationId,
    ) -> Option<OperationId> {
        // Equal constants merge without the preview: `sink()` chooses their definitions for all
        // their uses together (`constant_sites`), which must not depend on how many definitions
        // they came as.
        if is_constant(cx, existing) && is_constant(cx, new) {
            self.survivor_moved = false;
            return self.policy.merge(cx, existing, new);
        }
        let first = self.predict(cx, existing);
        let second = self.predict(cx, new);
        let separate: f64 = [first, second]
            .iter()
            .flatten()
            .map(|&b| self.frequencies.frequency(b))
            .sum();
        let merged_block = if is_pinned(cx, existing, self.registers, self.parked)
            || is_pinned(cx, new, self.registers, self.parked)
        {
            cx.operation(existing).block
        } else {
            let demands: Vec<(BlockId, bool)> = [existing, new]
                .iter()
                .filter_map(|o| self.lates.get(o).copied())
                .collect();
            if demands.is_empty() {
                None
            } else {
                let mut late = demands[0].0;
                for &(block, _) in &demands[1..] {
                    late = self.tree.nearest_common_dominator(late, block);
                }
                let existing_block = cx.operation(existing).block.expect("placed");
                Some(self.path_minimum.sink_below(
                    existing_block,
                    late,
                    demands.iter().any(|d| d.1),
                ))
            }
        };
        let merged = merged_block.map_or(0.0, |b| self.frequencies.frequency(b));
        // Equality is profitable for size. A small relative tolerance avoids rejecting it
        // because branch probabilities were rounded differently.
        if merged > separate * 1.0 * (1.0 + 1e-9) {
            return None;
        }
        // Without an allowance for extra execution, the merged computation must not run on
        // paths where neither of the separate ones would.
        if let (Some(merged_block), Some(first), Some(second)) = (merged_block, first, second)
            && !self.tree.dominates(first, merged_block)
            && !self.tree.dominates(second, merged_block)
        {
            let mut budget = self.search_budget;
            let speculative = speculates(cx, merged_block, (first, second), self.tree, &mut budget);
            self.search_budget = budget;
            if speculative {
                return None;
            }
        }
        if let (Some(merged_block), Some(first), Some(second)) = (merged_block, first, second)
            && !self.tree.dominates(first, merged_block)
            && !self.tree.dominates(second, merged_block)
            && self.carries_past_reads(cx, existing, new, merged_block)
        {
            return None;
        }
        // Save definitions before the policy removes either operation's inputs.
        let mut definitions = defining_operations(cx, existing);
        definitions.extend(defining_operations(cx, new));
        let survivor = self.policy.merge(cx, existing, new);
        if survivor.is_some() {
            let mut all = vec![existing, new];
            all.extend(definitions);
            self.invalidate(cx, all);
            self.survivor_moved = merged_block.is_some() && merged_block != first;
        }
        survivor
    }
}

// Sinking.

/// Blocks the searches for a path without a definition may visit in one placement. Beyond this,
/// the estimated frequencies decide alone.
const SITE_SEARCH_BUDGET: i64 = 1_000_000;

/// Whether `operation` computes its results from nothing, which the register allocator
/// rematerializes wherever it would otherwise spill them.
fn is_constant(cx: &Context, operation: OperationId) -> bool {
    cx.operation(operation).operands().is_empty()
        && !cx.has_trait(operation, &Trait::Keep)
        && !cx.has_trait(operation, &Trait::Distinct)
        && !cx.has_trait(operation, &Trait::Clobbers)
        && cx
            .operation(operation)
            .results()
            .iter()
            .all(|&r| cx.value(r).uses().is_empty() || matches!(cx.value(r).ty, Type::Class(_)))
}

/// A copy of `operation` with `properties`, at the end of `block`.
fn clone_operation(
    cx: &mut Context,
    operation: OperationId,
    block: BlockId,
    properties: OperationProperties,
) -> OperationId {
    let name = cx.operation(operation).name;
    let constraints = cx
        .properties::<OperationProperties>(operation)
        .expect("properties")
        .operand_constraints
        .clone();
    let operands: Vec<Option<ValueId>> = cx
        .operation(operation)
        .operands()
        .iter()
        .map(|&o| cx.operand(o).value)
        .collect();
    let clone = cx.add_operation(block, name, properties);
    for (value, constraint) in operands.into_iter().zip(constraints) {
        add_mi_operand(cx, clone, value, constraint);
    }
    for result in cx.operation(operation).results().to_vec() {
        let ty = cx.value(result).ty.clone();
        cx.add_result(clone, ty);
    }
    move_to(cx, clone, block);
    clone
}

type Uses = Vec<OperandId>;

/// How much less often than the definitions below it a block has to run to hold one definition
/// for them: sums of estimated frequencies that describe the same paths differ by rounding.
const SITE_TOLERANCE: f64 = 1e-9;

/// The blocks to define constant `operation` in, each with the uses its definition serves, in
/// preorder of the dominator tree; none if a use is unreachable (Python `_constant_sites`).
///
/// Below the block of `operation`, only the blocks on the dominator tree's paths to the uses
/// matter. From the uses up, each either holds a definition for everything below it or leaves the
/// definitions below where they are: a block that uses the constant holds it; a block with one
/// path below it holds the definition if it runs less often; a block where the paths to several
/// definitions part holds one for all of them if it runs less often than they do together and no
/// path from it avoids them all (`avoidable`).
///
/// Only the blocks with uses and those where paths part are looked at one by one; `path_minimum`
/// knows what matters on the paths between them.
fn constant_sites(
    cx: &Context,
    operation: OperationId,
    tree: &DominatorTree<BlockId>,
    path_minimum: &DominatorPathMinimum<'_>,
    budget: &mut i64,
) -> Vec<(BlockId, Uses)> {
    let early = cx.operation(operation).block.expect("a placed operation");
    let mut own: HashMap<BlockId, Uses> = HashMap::default();
    for &result in cx.operation(operation).results() {
        for &use_ in cx.value(result).uses() {
            let block = use_block(cx, use_);
            if !tree.is_reachable(block) {
                return Vec::new();
            }
            own.entry(block).or_default().push(use_);
        }
    }
    let (order, children) = joined_paths(early, own.keys().copied(), tree);
    let frequency = |block| path_minimum.frequencies.frequency(block);
    let mut cost: HashMap<BlockId, f64> = HashMap::default();
    // The highest block with a definition on the path from each block up to the next in `order`,
    // itself included; none if its definitions are below.
    let mut holder: HashMap<BlockId, Option<BlockId>> = HashMap::default();
    for &(block, parent) in order.iter().rev() {
        let below = children.get(&block).map_or(&[][..], |below| below);
        let copies = crate::graph::block_frequency::py_sum(below.iter().map(|child| cost[child]));
        let held = own.contains_key(&block)
            || (frequency(block) < copies * (1.0 - SITE_TOLERANCE)
                && (below.len() == 1
                    || !avoidable(
                        cx,
                        block,
                        &sites_below(block, &children, &holder),
                        tree,
                        budget,
                    )));
        let mut site = held.then_some(block);
        let mut total = if held { frequency(block) } else { copies };
        if let Some(parent) = parent {
            let (higher, cost) = path_minimum.climb(block, parent, total);
            site = higher.or(site);
            total = cost;
        }
        cost.insert(block, total);
        holder.insert(block, site);
    }
    let mut sites: Vec<(BlockId, Uses)> = Vec::new();
    for &(block, _) in &order {
        // In preorder, what a site serves follows it directly.
        if let Some(last) = sites.last_mut()
            && tree.dominates(last.0, block)
        {
            last.1
                .extend(own.get(&block).into_iter().flatten().copied());
        } else if let Some(site) = holder[&block] {
            sites.push((site, own.get(&block).cloned().unwrap_or_default()));
        }
    }
    sites
}

/// Blocks in preorder, each with the next one above, and the children of each, last in preorder
/// first.
type JoinedPaths = (
    Vec<(BlockId, Option<BlockId>)>,
    HashMap<BlockId, Vec<BlockId>>,
);

/// The dominator tree's paths from `top` down to `ends`, as a tree of `top`, the ends and the
/// blocks where paths part.
fn joined_paths(
    top: BlockId,
    ends: impl Iterator<Item = BlockId>,
    tree: &DominatorTree<BlockId>,
) -> JoinedPaths {
    let mut ends: Vec<BlockId> = ends.filter(|&end| end != top).collect();
    ends.sort_unstable_by_key(|&end| tree.node(end).pre);
    let mut parents: HashMap<BlockId, Option<BlockId>> = HashMap::default();
    parents.insert(top, None);
    // The path down to the last end so far.
    let mut path = vec![top];
    for block in ends {
        let join = tree.nearest_common_dominator(path[path.len() - 1], block);
        let depth = tree.depth(join);
        let mut below = None;
        while tree.depth(path[path.len() - 1]) > depth {
            below = path.pop();
        }
        let above = path[path.len() - 1];
        if above != join {
            parents.insert(join, Some(above));
            parents.insert(below.expect("a block below the join"), Some(join));
            path.push(join);
        }
        parents.insert(block, Some(join));
        path.push(block);
    }
    let mut order: Vec<(BlockId, Option<BlockId>)> = parents.into_iter().collect();
    order.sort_unstable_by_key(|&(block, _)| tree.node(block).pre);
    let mut children: HashMap<BlockId, Vec<BlockId>> = HashMap::default();
    for &(block, parent) in order.iter().rev() {
        if let Some(parent) = parent {
            children.entry(parent).or_default().push(block);
        }
    }
    (order, children)
}

/// The highest blocks below `top` that hold a definition.
fn sites_below(
    top: BlockId,
    children: &HashMap<BlockId, Vec<BlockId>>,
    holder: &HashMap<BlockId, Option<BlockId>>,
) -> Vec<BlockId> {
    let mut sites = Vec::new();
    let mut stack: Vec<BlockId> = children[&top].clone();
    while let Some(block) = stack.pop() {
        if let Some(site) = holder[&block] {
            sites.push(site);
        } else {
            stack.extend(children[&block].iter().copied());
        }
    }
    sites
}

/// Whether a path from `top`, which dominates `sites`, reaches none of them before `top` again or
/// the function's end: whether a definition at `top` would run where none of those at `sites`
/// does. False once `budget` is spent. A path that leaves the dominance region of `top` can only
/// come back through `top`, so leaving it already decides.
fn avoidable(
    cx: &Context,
    top: BlockId,
    sites: &[BlockId],
    tree: &DominatorTree<BlockId>,
    budget: &mut i64,
) -> bool {
    let mut seen: HashSet<BlockId> = sites.iter().copied().collect();
    seen.insert(top);
    let mut stack = vec![top];
    while let Some(block) = stack.pop() {
        let successors = cx.successors(block);
        if successors.is_empty() {
            return true;
        }
        for successor in successors {
            if successor == top || !tree.dominates(top, successor) {
                return true;
            }
            if seen.contains(&successor) {
                continue;
            }
            *budget -= 1;
            if *budget < 0 {
                return false;
            }
            seen.insert(successor);
            stack.push(successor);
        }
    }
    false
}

/// Move constant `operation` to the first of `sites`, several blocks with the uses to serve from
/// each, and make a copy for each of the others; the copies, or None if the target declines to
/// copy it. Copies need no block arguments, since each dominates its uses, and stay
/// rematerializable for register allocation, which a join of copies would not.
fn copy_constant(
    cx: &mut Context,
    operation: OperationId,
    sites: &[(BlockId, Uses)],
) -> Option<Vec<OperationId>> {
    let mut properties = Vec::new();
    for _ in &sites[1..] {
        properties.push(clone_properties(cx, operation)?);
    }
    if cx.operation(operation).block != Some(sites[0].0) {
        move_to(cx, operation, sites[0].0);
    }
    let results = cx.operation(operation).results().to_vec();
    let mut copies = Vec::new();
    for ((site, site_uses), properties) in sites[1..].iter().zip(properties) {
        let clone = clone_operation(cx, operation, *site, properties);
        copies.push(clone);
        for &use_ in site_uses {
            let old = cx.operand(use_).value.expect("a value");
            let number = results.iter().position(|&r| r == old).expect("a result");
            let new = cx.operation(clone).results()[number];
            cx.set_operand(use_, Some(new));
        }
    }
    Some(copies)
}

/// Validate and cost a complete plan before mutating any IR: copies of `operation` on the
/// alternative paths that demand it, when they run less often than at `baseline`.
#[allow(clippy::too_many_arguments)]
fn place_demands(
    cx: &mut Context,
    operation: OperationId,
    demands: &[BlockId],
    baseline: BlockId,
    tree: &DominatorTree<BlockId>,
    frequencies: &BlockFrequencyInfo<BlockId>,
    index: &DemandPlacementIndex<BlockId>,
    budget: &mut PlacementBudget,
) -> Option<Vec<OperationId>> {
    let block = cx.operation(operation).block.expect("a block");
    if budget.remaining == 0
        || demands.contains(&baseline)
        || index.in_cycle(block)
        || cx.has_trait(operation, &Trait::Keep)
        || cx.has_trait(operation, &Trait::Clobbers)
        || cx
            .operation(operation)
            .results()
            .iter()
            .any(|&r| !cx.value(r).uses().is_empty() && !matches!(cx.value(r).ty, Type::Class(_)))
    {
        return None;
    }
    let plan = index.plan(demands.iter().copied(), budget)?;
    if plan.sites.iter().any(|&site| !tree.dominates(block, site)) {
        return None;
    }
    let old_cost = frequencies.frequency(baseline);
    let new_cost =
        crate::graph::block_frequency::py_sum(plan.sites.iter().map(|&s| frequencies.frequency(s)));
    // Strict benefit avoids duplicating work that already runs on every path, and a tolerance
    // makes that decision insensitive to floating-point noise.
    if new_cost >= old_cost * (1.0 - 1e-9) || new_cost.is_nan() {
        return None;
    }
    let sites: HashSet<BlockId> = plan.sites.iter().copied().collect();
    // In plan order: SSA construction seals the blocks in turn.
    let mut region_order: Vec<BlockId> = Vec::new();
    for &block in plan.covered.iter().chain(plan.sites.iter()) {
        if !region_order.contains(&block) {
            region_order.push(block);
        }
    }
    let region: HashSet<BlockId> = region_order.iter().copied().collect();
    // The index covers reachable edges only. Reject a region whose SSA reads could escape
    // through an unreachable predecessor with no definition.
    for &covered in &plan.covered {
        if !sites.contains(&covered)
            && cx
                .block(covered)
                .incoming()
                .iter()
                .any(|&e| !region.contains(&cx.edge(e).source))
        {
            return None;
        }
    }
    let results: Vec<ValueId> = cx.operation(operation).results().to_vec();
    let uses: Vec<(ValueId, Vec<OperandId>)> = results
        .iter()
        .filter(|&&r| !cx.value(r).uses().is_empty())
        .map(|&r| (r, cx.value(r).uses().to_vec()))
        .collect();
    if uses
        .iter()
        .any(|(_, us)| us.iter().any(|&u| !region.contains(&use_block(cx, u))))
    {
        return None;
    }
    let work = region
        .iter()
        .map(|&b| 1 + cx.block(b).incoming().len())
        .sum::<usize>()
        * uses.len()
        + uses.iter().map(|(_, us)| us.len()).sum::<usize>()
        + plan.sites.len() * (1 + cx.operation(operation).operands().len() + results.len());
    if work > budget.remaining.min(budget.per_query) {
        budget.remaining -= work.min(budget.remaining);
        return None;
    }
    budget.remaining -= work;
    let mut properties = Vec::new();
    for _ in &plan.sites {
        properties.push(clone_properties(cx, operation)?);
    }
    let mut construct = SSAConstruct::new();
    let mut copies = Vec::new();
    for (&site, properties) in plan.sites.iter().zip(properties) {
        let clone = clone_operation(cx, operation, site, properties);
        copies.push(clone);
        for (variable, (result, _)) in uses.iter().enumerate() {
            let number = results.iter().position(|r| r == result).expect("a result");
            construct.write(site, variable, cx.operation(clone).results()[number]);
        }
    }
    for &b in &region_order {
        construct.seal_predecessors(cx, b);
    }
    for (variable, (result, result_uses)) in uses.iter().enumerate() {
        let Type::Class(constraint) = cx.value(*result).ty.clone() else {
            unreachable!("a class result")
        };
        let ty = Type::Class(crate::mir::ClassConstraint::new(constraint.class));
        for &use_ in result_uses {
            let at = use_block(cx, use_);
            let value = construct.read(cx, at, variable, ty.clone());
            cx.set_operand(use_, Some(value));
        }
    }
    cx.invalidate_operation(operation);
    Some(copies)
}

/// Move every operation down towards its uses, and out of loops. Where blocks tie, a long-latency
/// operation (division, square root), or one computing from such an operation, does not sink past
/// the last call before its use (`sink_before_calls`). An operation nothing uses is removed.
// Python's parameters, and the table it walks instead.
#[allow(clippy::too_many_arguments)]
fn sink(
    cx: &mut Context,
    tree: &DominatorTree<BlockId>,
    frequencies: &BlockFrequencyInfo<BlockId>,
    path_minimum: &DominatorPathMinimum,
    registers: &Registers,
    demand_index: Option<&DemandPlacementIndex<BlockId>>,
    budget: &mut PlacementBudget,
    parked: &HashSet<OperationId>,
) {
    let mut visited: HashSet<OperationId> = HashSet::default();
    let mut chains: HashMap<OperationId, bool> = HashMap::default();
    // Operations of long-latency chains, once placed.
    let mut chain_placed: HashSet<OperationId> = HashSet::default();
    let mut site_budget = SITE_SEARCH_BUDGET;
    for &start_block in tree.preorder.iter().rev() {
        let mut operations = cx.block(start_block).operations().to_vec();
        operations.reverse();
        for start in operations {
            if !visited.insert(start) {
                continue;
            }
            // Users first, since where they end up is what counts.
            let mut stack: Vec<(OperationId, Vec<OperationId>, usize)> =
                vec![(start, using_operations(cx, start), 0)];
            while let Some((operation, users, next)) = stack.last_mut() {
                if let Some(&user) = users.get(*next) {
                    *next += 1;
                    if visited.insert(user) {
                        let nested = using_operations(cx, user);
                        stack.push((user, nested, 0));
                    }
                    continue;
                }
                let operation = *operation;
                stack.pop();
                if !cx.operation_exists(operation) {
                    continue;
                }
                let Some(block) = cx.operation(operation).block else {
                    continue;
                };
                if !tree.is_reachable(block) || is_pinned(cx, operation, registers, parked) {
                    continue;
                }
                if cx
                    .operation(operation)
                    .results()
                    .iter()
                    .all(|&r| cx.value(r).uses().is_empty())
                {
                    cx.invalidate_operation(operation);
                    continue;
                }
                let blocks = use_blocks(cx, operation, tree);
                if blocks.is_empty() {
                    continue;
                }
                let early = block;
                let late = common_dominator(&blocks, tree);
                let unspillable = cx.operation(operation).results().iter().any(|&r| {
                    !cx.value(r).uses().is_empty() && is_unspillable(&cx.value(r).ty, registers)
                });
                let mut best = if !unspillable && long_latency_chain(cx, operation, &mut chains, 16)
                {
                    let late_calls = late_calls(cx, operation, late, &chain_placed, tree);
                    chain_placed.insert(operation);
                    sink_before_calls(cx, early, late, late_calls, tree, frequencies)
                } else {
                    path_minimum.sink_below(early, late, unspillable)
                };
                if !unspillable && is_constant(cx, operation) {
                    let sites = constant_sites(cx, operation, tree, path_minimum, &mut site_budget);
                    if sites.len() == 1 {
                        best = sites[0].0;
                    } else if !sites.is_empty()
                        && let Some(copies) = copy_constant(cx, operation, &sites)
                    {
                        visited.extend(copies);
                        continue;
                    }
                }
                if let Some(index) = demand_index
                    && let Some(copies) = place_demands(
                        cx,
                        operation,
                        &blocks,
                        best,
                        tree,
                        frequencies,
                        index,
                        budget,
                    )
                {
                    visited.extend(copies);
                    continue;
                }
                if best != early {
                    move_to(cx, operation, best);
                }
            }
        }
    }
}

/// Put what is in `block` as it was before back into the order it had.
fn restore_order(cx: &mut Context, block: BlockId, original: &[OperationId]) {
    let operations = cx.block(block).operations().to_vec();
    let arrived: HashSet<OperationId> = {
        let before: HashSet<OperationId> = original.iter().copied().collect();
        operations
            .iter()
            .copied()
            .filter(|o| !before.contains(o))
            .collect()
    };
    let terminators: Vec<OperationId> = operations
        .iter()
        .copied()
        .filter(|&o| cx.has_trait(o, &Trait::Terminator))
        .collect();
    let stayed: Vec<OperationId> = original
        .iter()
        .copied()
        .filter(|&o| {
            cx.operation_exists(o)
                && cx.operation(o).block == Some(block)
                && !cx.has_trait(o, &Trait::Terminator)
        })
        .collect();
    let mut order = stayed;
    order.extend(operations.iter().copied().filter(|o| arrived.contains(o)));
    order.extend(terminators);
    cx.reorder_operations(block, order);
}

fn is_sign_extension(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation)
        .and_then(register_extension_of)
        .is_some_and(|(_, signed, _)| signed)
}

fn placement_frequencies(
    cx: &Context,
    function: &MIFunction,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> std::rc::Rc<BlockFrequencyInfo<BlockId>> {
    let mut frequencies = am.get_analysis((cx, function), crate::mir::analyses::frequencies);
    if let Some(dispatch) = crate::mir::returns_twice::dispatch_block(cx, function) {
        // Nothing is emitted for it, so it is never the place for code, as rare as it is
        // (doc/returns_twice.md).
        std::rc::Rc::make_mut(&mut frequencies)
            .frequencies
            .insert(dispatch, f64::INFINITY);
    }
    frequencies
}

/// Put every operation that is free to move into the block that suits it.
/// Move each uncommitted `arbitrary` with a reader to the start block, and pin it there: its reader
/// may then move as if it read nothing, as it does (Python `_park_uncommitted`).
fn park_uncommitted(cx: &mut Context, function: &MIFunction) -> Vec<OperationId> {
    let entry = function.entry(cx).expect("an entry block");
    let mut parked = Vec::new();
    for &block in function.blocks(cx) {
        for &operation in cx.block(block).operations() {
            if cx.opcode(operation) != GenericOp::Arbitrary.id() {
                continue;
            }
            let Some(&result) = cx.operation(operation).results().first() else {
                continue;
            };
            if cx.value(result).uses().len() == 1 && is_arbitrary(cx, result) {
                parked.push(operation);
            }
        }
    }
    for &operation in &parked {
        cx.move_operation(operation, entry, 0);
    }
    parked
}

/// Move each parked `arbitrary` into the block of its reader, wherever placement put that, so that
/// it stays uncommitted; one whose reader went goes as well. One that demand placement's copies of
/// its reader all read stays in the start block, committed: the copies stand for one value (Python
/// `_unpark`).
fn unpark(cx: &mut Context, parked: &[OperationId]) {
    for &operation in parked {
        let result = cx.operation(operation).results()[0];
        let uses = cx.value(result).uses().to_vec();
        if uses.is_empty() {
            cx.invalidate_operation(operation);
        } else if uses.len() == 1 {
            let block = use_block(cx, uses[0]);
            move_to(cx, operation, block);
        }
    }
}

/// How often placement hoists and merges again after replacing equal block arguments.
const MERGE_ROUNDS: usize = 4;

/// Put every operation that is free to move into the block that suits it. `merge_arguments`
/// replaces the block arguments that hold what another value holds once CSE has run, which is
/// what makes most of them equal (`mir::equal_arguments`), and hoists and merges again what
/// read them.
pub fn place_operations(
    cx: &mut Context,
    function: &MIFunction,
    demand_placement: bool,
    merge_arguments: bool,
    am: &mut crate::mir::analyses::Manager<'_>,
) {
    let registers = [R_EFLAGS];
    let original: Vec<(BlockId, Vec<OperationId>)> = function
        .blocks(cx)
        .iter()
        .map(|&b| (b, cx.block(b).operations().to_vec()))
        .collect();
    let parked_order = park_uncommitted(cx, function);
    let parked: HashSet<OperationId> = parked_order.iter().copied().collect();
    let tree = am.get_analysis((cx, function), crate::mir::analyses::dominators);
    hoist(cx, function, &tree, &registers, &parked);
    let loops = am.get_analysis((cx, function), crate::mir::analyses::loops);
    let frequencies = placement_frequencies(cx, function, am);
    let path_minimum = DominatorPathMinimum::new(&tree, &frequencies);
    let mut rounds = 0;
    loop {
        let mut policy = PlacementCse {
            policy: X86Cse,
            tree: &tree,
            frequencies: &frequencies,
            path_minimum: &path_minimum,
            registers: &registers,
            parked: &parked,
            reconsider: Some(is_sign_extension),
            blocks: HashMap::default(),
            lates: HashMap::default(),
            search_budget: SPECULATION_SEARCH_BUDGET,
            survivor_moved: false,
            siblings: None,
        };
        cse_function(cx, &mut policy, &tree, true);
        // Operations merged into one make the arguments they were passed to equal, and an
        // argument replaced by what it holds lets its readers go further up and meet others:
        // once more then, a few times at most.
        if !merge_arguments || rounds == MERGE_ROUNDS {
            break;
        }
        // Not one of the function's results, which are the arguments of its exit, nor of a
        // landing pad, which the unwinder enters.
        let exit = function.exit(cx).expect("an exit block");
        let merged = merge_equal_arguments(cx, function, &|cx, argument| {
            let ValueProducer::Block(block) = cx.value(argument).owner else {
                panic!("a block argument")
            };
            block != exit
                && !cx.block(block).properties.landing_pad
                && !cx.block(block).properties.abnormal_entry
        });
        if merged == 0 {
            break;
        }
        rounds += 1;
        hoist(cx, function, &tree, &registers, &parked);
    }
    let index =
        demand_placement.then(|| DemandPlacementIndex::build(&loops, |b| cx.successors(b), None));
    sink(
        cx,
        &tree,
        &frequencies,
        &path_minimum,
        &registers,
        index.as_ref(),
        &mut PlacementBudget::default(),
        &parked,
    );
    unpark(cx, &parked_order);
    for (block, operations) in original {
        restore_order(cx, block, &operations);
    }
}

// ---- fixed addresses in large cleanup graphs (Python `x86/placement.py`)

/// Below this potential number of cross-block facts, keep ordinary placement. Large cleanup
/// ladders can otherwise carry hundreds of fixed addresses through thousands of blocks, even
/// though each address has a few readers.
const FIXED_ADDRESS_BUDGET: usize = 1 << 17;

/// The address an `LEA64r` computes if it is fixed: a frame slot outside the argument areas, or a
/// RIP-relative symbol, with no base, index or segment, reading nothing but the frame-ready state
/// (Python's `_fixed_address`).
fn fixed_address(
    cx: &Context,
    function: &MIFunction,
    operation: OperationId,
) -> Option<crate::x86::operands::ConstantAddress> {
    use crate::x86::operands::{AddressTarget, Relocation};
    let Some(PropValue::Mem(source)) =
        crate::x86::extension_analysis::property(cx, operation, "src")
    else {
        return None;
    };
    let address = source.address.as_ref()?;
    if source.base >= 0
        || source.index >= 0
        || source.segment.is_some()
        || cx
            .operation(operation)
            .operands()
            .iter()
            .any(|&operand| !is_frame_ready(cx, cx.operand(operand).value.expect("an operand")))
    {
        return None;
    }
    match (&address.relocation, &address.target) {
        (Relocation::RipRel, AddressTarget::Symbol(_)) => Some(address.clone()),
        (Relocation::StackAddress, AddressTarget::FrameSlot(name)) => {
            let slot = function.stack_objects.iter().find(|s| &s.name == name)?;
            (slot.incoming_offset.is_none() && slot.outgoing_offset.is_none())
                .then(|| address.clone())
        }
        _ => None,
    }
}

/// Recreate fixed frame and symbol addresses in large EH graphs, once per reading block (Python's
/// `localize_fixed_addresses`).
///
/// This runs after CSE and before the first scheduler/allocator liveness walk. With one
/// definition per reading block, these recipes have no long live-through ranges. No
/// materialization goes into a new loop.
pub fn localize_fixed_addresses(cx: &mut Context, function: &MIFunction) {
    localize_fixed_addresses_with_budget(cx, function, FIXED_ADDRESS_BUDGET);
}

pub fn localize_fixed_addresses_with_budget(
    cx: &mut Context,
    function: &MIFunction,
    budget: usize,
) {
    if function.type_infos.is_none() {
        return;
    }
    let blocks = function.blocks(cx).to_vec();
    let mut candidates: Vec<(ValueId, crate::x86::operands::ConstantAddress)> = Vec::new();
    for &block in &blocks {
        for &operation in cx.block(block).operations() {
            if opcode_of(cx, operation) != Some(LEA64r) {
                continue;
            }
            let Some(address) = fixed_address(cx, function, operation) else {
                continue;
            };
            let value = cx.operation(operation).results()[0];
            // Frequently read addresses are worth sharing. This bounds the rewriting work too.
            if !matches!(cx.value(value).ty, Type::Class(_)) || cx.value(value).uses().len() > 128 {
                continue;
            }
            if cx
                .value(value)
                .uses()
                .iter()
                .any(|&use_| use_block(cx, use_) != block)
            {
                candidates.push((value, address));
            }
        }
    }
    if candidates.len() * blocks.len() <= budget {
        return;
    }

    crate::mir::definition_order::sort_into_definition_order(cx, function);
    let entry = function.entry(cx).expect("an entry block");
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let loop_of = |block: BlockId| {
        loops
            .node_to_loop
            .get(&block)
            .copied()
            .unwrap_or(loops.root)
    };
    let mut recipes: HashMap<ValueId, crate::x86::operands::ConstantAddress> = HashMap::default();
    let mut recipe_order: Vec<ValueId> = Vec::new();
    for (value, address) in candidates {
        let ValueProducer::Operation(definition) = cx.value(value).owner else {
            unreachable!("an LEA result")
        };
        let home = loop_of(cx.operation(definition).block.expect("a placed LEA"));
        if cx.value(value).uses().iter().all(|&use_| {
            let destination = loop_of(use_block(cx, use_));
            destination == home || destination == loops.root
        }) {
            recipes.insert(value, address);
            recipe_order.push(value);
        }
    }

    for &block in &blocks {
        let mut local: HashMap<ValueId, ValueId> = HashMap::default();
        let mut operands: Vec<OperandId> = cx
            .block(block)
            .operations()
            .iter()
            .flat_map(|&operation| cx.operation(operation).operands().to_vec())
            .collect();
        for &edge in cx.block(block).outgoing() {
            operands.extend_from_slice(cx.edge(edge).operands());
        }
        for operand in operands {
            let value = cx.operand(operand).value.expect("an operand");
            let Some(address) = recipes.get(&value) else {
                continue;
            };
            let ValueProducer::Operation(definition) = cx.value(value).owner else {
                unreachable!("an LEA result")
            };
            if cx.operation(definition).block == Some(block) {
                continue;
            }
            let result = match local.get(&value) {
                Some(&result) => result,
                None => {
                    let frame = cx
                        .operation(definition)
                        .operands()
                        .first()
                        .map(|&o| cx.operand(o).value.expect("the frame state"));
                    let mut builder = crate::x86::builder::MachineBuilder::new(LEA64r, block)
                        .address(
                            "src",
                            crate::x86::builder::Address::constant(address.clone()),
                        );
                    if let Some(frame) = frame {
                        builder = builder.frame_state(crate::x86::builder::Input::Now(frame));
                    }
                    let built = builder.build(cx).expect("an LEA");
                    let result = built.result("dst");
                    let ty = cx.value(value).ty.clone();
                    cx.set_value_type(result, ty);
                    local.insert(value, result);
                    result
                }
            };
            cx.set_operand(operand, Some(result));
        }
    }

    for value in recipe_order {
        if cx.value(value).uses().is_empty() {
            let ValueProducer::Operation(definition) = cx.value(value).owner else {
                unreachable!("an LEA result")
            };
            cx.invalidate_operation(definition);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::mir::{generic::FConst, new_context, x86_instructions::instruction_op};
    use crate::x86::operands::{select_hints_mut, unpredictable_mut};

    #[test]
    fn placement_keys_ignore_select_hints() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "hints");
        let block = cx.add_block(function.body, "entry", Default::default());
        let name = instruction_op(&mut cx, CMOV64rr);
        let a = cx.add_operation(block, name, OperationProperties::machine(CMOV64rr));
        let mut props = OperationProperties::machine(CMOV64rr);
        let (probabilities, profiled) = select_hints_mut(props.fields_mut()).unwrap();
        *probabilities = Some(vec![35, 65]);
        *profiled = true;
        *unpredictable_mut(props.fields_mut()).unwrap() = true;
        let b = cx.add_operation(block, name, props);
        assert!(structural_key(&cx, a) == structural_key(&cx, b));
        assert!(Compare::Properties.equal(&cx, a, b));
    }

    #[test]
    fn placement_checks_the_record_on_a_property_hash_collision() {
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "collision");
        let block = cx.add_block(function.body, "entry", Default::default());
        // Generic records of one kind share a property hash. Distinct
        // floating-point encodings in that bucket must still compare unequal.
        let [a, b, c] = [
            "0x7ff8000000000001",
            "0x7ff8000000000002",
            "0x7ff8000000000001",
        ]
        .map(|text| {
            cx.add_operation(
                block,
                GenericOp::Fconst.id(),
                OperationProperties::new(FConst {
                    text: text.to_owned(),
                }),
            )
        });
        assert!(structural_key(&cx, a) == structural_key(&cx, b));
        assert!(!Compare::Properties.equal(&cx, a, b));
        assert!(Compare::Properties.equal(&cx, a, c));
    }

    #[derive(Default)]
    struct Trace {
        accepted: Vec<(OperationId, OperationId, OperationId)>,
        attempts: usize,
        invalidated: bool,
    }

    struct TracingCse<'a> {
        inner: PlacementCse<'a>,
        filtered: bool,
        trace: Trace,
    }

    impl CsePolicy for TracingCse<'_> {
        fn key(&self, cx: &Context, op: OperationId) -> Option<Key> {
            self.inner.key(cx, op)
        }

        fn decline_all(
            &mut self,
            cx: &Context,
            candidates: &[OperationId],
            new: OperationId,
        ) -> bool {
            self.filtered && self.inner.decline_all(cx, candidates, new)
        }

        fn moved(&mut self, cx: &Context, survivor: OperationId) -> bool {
            self.inner.moved(cx, survivor)
        }

        fn merge(
            &mut self,
            cx: &mut Context,
            existing: OperationId,
            new: OperationId,
        ) -> Option<OperationId> {
            self.trace.attempts += 1;
            let tracked = self.inner.siblings.is_some() && opcode_of(cx, existing) == Some(SETCCr);
            let survivor = self.inner.merge(cx, existing, new)?;
            self.trace.accepted.push((existing, new, survivor));
            if tracked {
                self.trace.invalidated = self.inner.siblings.is_none();
            }
            Some(survivor)
        }
    }

    // The comparisons in the entry are demanded by pinned SETCCs in
    // individual switch arms. Arm zero is a demand in the entry itself.
    fn sibling_trace(arms: &[usize], duplicate: Option<usize>, filtered: bool) -> Trace {
        use crate::graph::dominance::compute_dominator_tree;
        use crate::mir::ClassConstraint;
        use crate::x86::{builder::MachineBuilder, operands::CondCode, registers::CLS_GR8};
        let mut cx = new_context();
        let function = MIFunction::new(&mut cx, "siblings");
        let blocks: Vec<_> = (0..=*arms.iter().max().unwrap())
            .map(|_| cx.add_block(function.body, "", Default::default()))
            .collect();
        let entry = blocks[0];
        for &block in &blocks[1..] {
            cx.add_successor(entry, block, &[]);
        }
        let arg = cx.add_argument(entry, Type::Class(ClassConstraint::new(CLS_GR8)));
        // block_rpo visits independent roots in reverse list order.
        for &arm in arms.iter().rev() {
            let flags = MachineBuilder::new(CMP8ri, entry)
                .reg("src1", arg)
                .imm("src2", 10)
                .build(&mut cx)
                .unwrap()
                .result("eflags");
            for _ in 0..=usize::from(duplicate == Some(arm)) {
                MachineBuilder::new(SETCCr, blocks[arm])
                    .reg("eflags", flags)
                    .cond("cond", CondCode::EQUAL)
                    .build(&mut cx)
                    .unwrap();
            }
        }
        let tree = compute_dominator_tree(
            entry,
            |b| (b != entry).then_some(entry),
            |b| {
                if b == entry {
                    blocks[1..].to_vec()
                } else {
                    vec![]
                }
            },
        );
        let mut weights: HashMap<_, _> = blocks
            .iter()
            .map(|&block| (block, 1.0 / (blocks.len() - 1) as f64))
            .collect();
        weights.insert(entry, 1.0);
        let frequencies = BlockFrequencyInfo::new(weights);
        let mut policy = TracingCse {
            inner: PlacementCse {
                policy: X86Cse,
                tree: &tree,
                frequencies: &frequencies,
                path_minimum: &DominatorPathMinimum::new(&tree, &frequencies),
                registers: &[R_EFLAGS],
                parked: &HashSet::default(),
                reconsider: Some(|_, _| true),
                blocks: HashMap::default(),
                lates: HashMap::default(),
                search_budget: SPECULATION_SEARCH_BUDGET,
                survivor_moved: false,
                siblings: None,
            },
            filtered,
            trace: Trace::default(),
        };
        cse_function(&mut cx, &mut policy, &tree, true);
        policy.trace
    }

    #[test]
    fn sibling_demands_invalidation_and_order() {
        let mut seed = 461u32;
        let mut pick = |n| {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            seed as usize % n
        };
        for _ in 0..25 {
            let mut arms: Vec<_> = (1..36 + pick(34)).collect();
            for i in (1..arms.len()).rev() {
                arms.swap(i, pick(i + 1));
            }
            // Merging the two SETCCs invalidates the comparison in another class.
            let duplicate = Some(arms[pick(arms.len())]);
            let expected = sibling_trace(&arms, duplicate, false);
            let actual = sibling_trace(&arms, duplicate, true);
            assert!(actual.invalidated && actual.attempts < expected.attempts);
            assert_eq!(actual.accepted, expected.accepted);
            let n = arms.len();
            for _ in 0..8 {
                arms.push(arms[pick(n)]);
            }
            assert_eq!(
                sibling_trace(&arms, None, true).accepted,
                sibling_trace(&arms, None, false).accepted
            );
        }
    }

    #[test]
    fn late_entry_demand_reoffers_the_moved_survivor() {
        let mut arms: Vec<_> = (1..=40).collect();
        arms.push(0);
        let expected = sibling_trace(&arms, None, false);
        let actual = sibling_trace(&arms, None, true);
        assert!(actual.attempts < expected.attempts);
        assert_eq!(actual.accepted, expected.accepted);
        assert_eq!(actual.accepted.len(), 80);
    }
}
