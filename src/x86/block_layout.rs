//! `layout_blocks` (Python `scheduler/block_layout.py`, called from `x86/passes.py` with the policy
//! loop alignment and `x86_calls_itself`): the order in which the blocks of a function are
//! emitted. Forwarding edges are rewritten, unreachable and forwarded blocks removed, the entry
//! comes first and the ABI exit last, and hot loop blocks mostly entered by a jump get the loop
//! alignment. The order is libfirm's greedy block scheduler with a preference for fall-through
//! loop exits, then loops are compacted from inner scopes outward and rotated.
use crate::hash::{HashMap, HashSet};
use std::cmp::Ordering;
use std::collections::BinaryHeap;

use crate::graph::block_frequency::{
    BlockFrequencyInfo, BranchProbabilityInfo, compute_block_frequencies,
};
use crate::graph::dfs::postorder;
use crate::graph::dominance::compute_dominator_tree;
use crate::graph::loops::{LoopId, LoopInfo, Member, compute_loopinfo};
use crate::ir::{BlockId, OperandOwner, OperationId, ValueId, ValueProducer};
use crate::mir::branch_probability::{estimate_zero_back_edges, mir_branch_probabilities};
use crate::mir::cold_blocks::is_cold_frequency;
use crate::mir::generic::{ControlFlow as GenericFlow, GenericOp, GenericTrait};
use crate::mir::{Context, FunctionProperty, MIFunction};
use crate::x86::access::{operand_value, owner_of, value_of_operand};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::{
    CALL64pcrel32, CALL64pcrel32_INVOKE, ControlFlow, JCC_1, OperandSpec, TEST8ri, TEST16ri,
    TEST32ri, TEST64ri32, traits,
};
use crate::x86::operands::{AddressTarget, PropValue};
use crate::x86::policy::X86Policy;
use crate::x86::regalloc::ordered::{OrderedMap, OrderedSet};
use crate::x86::regalloc::support::DEFAULT_MAX_FREQUENCY;

/// The header of an innermost loop is aligned even when it is entered by falling through more
/// than once per function entry, if it runs at least this many times for each fall-through,
/// which executes the padding.
const PADDED_ITERATIONS: f64 = 8.0;

/// A block runs less than this share of the entry or of its loop's header is cold, and so is a
/// fall-through edge carrying less than this share of the block's visits (LLVM's
/// MachineBlockPlacement::alignBlocks()).
const COLD: f64 = 0.2;

/// Relative tolerance for comparing sums of frequencies.
const EPSILON: f64 = 1e-9;

/// What the placement reads of the function besides the IR.
struct Analysis {
    loops: LoopInfo<BlockId>,
    branches: BranchProbabilityInfo<BlockId>,
    frequencies: BlockFrequencyInfo<BlockId>,
    /// Blocks that hold nothing but a jump, each mapped to where following such jumps ends up.
    forward: HashMap<BlockId, BlockId>,
}

impl Analysis {
    /// `BlockFrequencyInfo::scaled_weight` with the default maximum.
    fn scaled_weight(&self, block: BlockId) -> f64 {
        self.frequencies.scaled_weight(block, DEFAULT_MAX_FREQUENCY)
    }

    fn edge_frequency(&self, block: BlockId, index: usize) -> f64 {
        let probability = self.branches.probabilities[&block][index];
        if probability != 0.0 {
            self.frequencies.frequency(block) * probability
        } else {
            0.0
        }
    }

    /// The share of `scaled_weight` that takes the edge (Python `scaled_edge_weight`).
    fn edge_weight(&self, block: BlockId, index: usize) -> f64 {
        let probability = self.branches.probabilities[&block][index];
        if probability != 0.0 {
            self.scaled_weight(block) * probability
        } else {
            0.0
        }
    }

    fn target(&self, cx: &Context, block: BlockId, index: usize) -> BlockId {
        let dest = cx.edge(cx.block(block).outgoing()[index]).dest;
        self.forward.get(&dest).copied().unwrap_or(dest)
    }

    fn loop_of(&self, block: BlockId) -> LoopId {
        self.loops.node_to_loop[&block]
    }

    fn depth(&self, id: LoopId) -> usize {
        self.loops.loops[id.0].depth
    }

    fn parent(&self, id: LoopId) -> Option<LoopId> {
        self.loops.loops[id.0].parent
    }

    /// `loop` and every loop around it.
    fn ancestors(&self, mut id: Option<LoopId>) -> Vec<LoopId> {
        let mut result = Vec::new();
        while let Some(l) = id {
            result.push(l);
            id = self.parent(l);
        }
        result
    }

    fn innermost(&self, id: LoopId) -> bool {
        !self.loops.loops[id.0]
            .members
            .iter()
            .any(|m| matches!(m, Member::Loop(_)))
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Mem {
    Block(BlockId),
    Loop(LoopId),
}

/// Which edge of a conditional branch wins a frequency tie: the one not taken (the IR branch's
/// false target), the taken one (its true target, LLVM's choice) in the order of edges, or that in
/// simple diamonds too; `Ladders`, the default, the one not taken except for the next test of an
/// else-if ladder (Python `LayoutTies`, doc/block_layout.md, "Ties between the arms of a
/// branch").
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LayoutTies {
    NotTaken,
    Taken,
    TakenDiamonds,
    /// Not taken, but an edge into a block whose branch tests the same value as the source's (an
    /// else-if ladder of tests on one value) first.
    Ladders,
}

impl LayoutTies {
    /// The value of `--layout-ties` that names `self`.
    pub fn named(name: &str) -> Option<LayoutTies> {
        Some(match name {
            "not-taken" => LayoutTies::NotTaken,
            "taken" => LayoutTies::Taken,
            "taken-diamonds" => LayoutTies::TakenDiamonds,
            "ladders" => LayoutTies::Ladders,
            _ => return None,
        })
    }
}

struct Edge {
    source: BlockId,
    target: BlockId,
    /// Index among the outgoing edges of `source`.
    index: usize,
    frequency: f64,
    /// Negative for an edge that leaves a loop, the more so the hotter the loop; 0 for every
    /// other edge.
    exit_penalty: f64,
    /// Whether this is the most frequent edge into `target`.
    hottest_in: bool,
}

/// What the operation does to control flow, state it reads and writes, and whether it emits
/// nothing: machine instructions and the generic operations that survive selection.
struct Shape {
    flow: ControlFlow,
    no_code: bool,
    reads: Vec<usize>,
    writes: Vec<usize>,
}

fn shape_of(cx: &Context, operation: OperationId) -> Option<Shape> {
    if let Some(opcode) = opcode_of(cx, operation) {
        let info = opcode.info();
        let mut shape = Shape {
            flow: info.control_flow,
            no_code: info.has_trait(traits::NO_CODE),
            reads: vec![],
            writes: vec![],
        };
        for spec in info.operands() {
            match spec {
                OperandSpec::ReadState { operand } => shape.reads.push(usize::from(*operand)),
                OperandSpec::WriteState { result } => shape.writes.push(usize::from(*result)),
                _ => {}
            }
        }
        return Some(shape);
    }
    if let Some(x86_op) = crate::mir::x86_ops::X86Op::from_id(cx.opcode(operation)) {
        let mut shape = Shape {
            flow: ControlFlow::None,
            no_code: false,
            reads: vec![],
            writes: vec![],
        };
        for &(is_result, index) in x86_op.state_slots() {
            if is_result {
                shape.writes.push(usize::from(index))
            } else {
                shape.reads.push(usize::from(index))
            }
        }
        return Some(shape);
    }
    let generic = GenericOp::from_id(cx.opcode(operation))?;
    let info = generic.info();
    let flow = match info.control_flow {
        GenericFlow::None => ControlFlow::None,
        GenericFlow::Jump => ControlFlow::Jump,
        GenericFlow::Indirect => ControlFlow::Indirect,
        GenericFlow::Conditional => ControlFlow::Conditional,
        GenericFlow::ConditionalFixed => ControlFlow::ConditionalFixed,
        GenericFlow::Exit => ControlFlow::Exit,
        GenericFlow::Noreturn => ControlFlow::NoReturn,
        GenericFlow::Always => ControlFlow::Always,
        GenericFlow::Dispatch => ControlFlow::Dispatch,
        GenericFlow::Invoke => ControlFlow::Invoke,
        GenericFlow::AsmGoto => ControlFlow::AsmGoto,
    };
    let mut shape = Shape {
        flow,
        no_code: generic.has_trait(GenericTrait::NoCode),
        reads: vec![],
        writes: vec![],
    };
    for &(is_result, index) in info.state_slots {
        if is_result {
            shape.writes.push(usize::from(index))
        } else {
            shape.reads.push(usize::from(index))
        }
    }
    Some(shape)
}

fn flow_of(cx: &Context, block: BlockId) -> ControlFlow {
    let terminator = cx.block(block).terminator().expect("a terminator");
    shape_of(cx, terminator)
        .expect("a terminator with a known shape")
        .flow
}

/// Whether the successor `index` of `block`, placed right after it, can be entered without a
/// transfer (Python `ControlFlowShape.can_fall_through`).
pub(crate) fn can_fall_through(cx: &Context, block: BlockId, index: usize) -> bool {
    match flow_of(cx, block) {
        ControlFlow::Jump | ControlFlow::Conditional => true,
        ControlFlow::ConditionalFixed => index == 1,
        ControlFlow::Invoke | ControlFlow::Always | ControlFlow::AsmGoto => index == 0,
        _ => false,
    }
}

/// The header of `id`, its first member.
fn loop_header(a: &Analysis, id: LoopId) -> BlockId {
    match a.loops.loops[id.0].members[0] {
        Member::Node(block) => block,
        Member::Loop(_) => panic!("a loop's first member is its header block"),
    }
}

/// Whether `edge` leaves the header of a loop for a latch that would rather go above it
/// (`latch_wants_top()`), and the latch already leads back to the header (Python
/// `_header_waits`). Linked, the edge closes the ring and takes the header's fall-through from the
/// loop's other member; rotation then cuts one of the ring's links again, and the other member
/// keeps none.
fn header_waits(
    a: &Analysis,
    edge: &Edge,
    next_block: &HashMap<BlockId, BlockId>,
    successors: &dyn Fn(BlockId) -> Vec<BlockId>,
) -> bool {
    let id = a.loop_of(edge.target);
    let header = loop_header(a, id);
    if a.forward.get(&header).copied().unwrap_or(header) != edge.source {
        return false;
    }
    if !latch_wants_top(a, edge.target, id, successors) {
        return false;
    }
    let mut block = Some(edge.target);
    while let Some(current) = block {
        if current == edge.source {
            return true;
        }
        block = next_block.get(&current).copied();
    }
    false
}

/// Whether `block` is a latch of loop `id` that the header branches to, besides another block of
/// the loop (Python `_latch_wants_top`): the latch then competes with that block for the header's
/// fall-through, and above the header it leaves the fall-through to the other block. A loop of
/// one block has no other member to put above it.
fn latch_wants_top(
    a: &Analysis,
    block: BlockId,
    id: LoopId,
    successors: &dyn Fn(BlockId) -> Vec<BlockId>,
) -> bool {
    let header = loop_header(a, id);
    let header = a.forward.get(&header).copied().unwrap_or(header);
    if block == header || !successors(block).contains(&header) {
        return false;
    }
    let targets = successors(header);
    targets.contains(&block)
        && targets
            .iter()
            .any(|&target| target != block && a.ancestors(Some(a.loop_of(target))).contains(&id))
}

/// Whether `block`, outside the loop `header` heads, may take the slot in front of the header from
/// the latch linked there (Python `_latch_yields`).
///
/// Linking put a latch above its header, so the header can fall out of the loop. Rotation cuts the
/// loop's ring again once compaction has ordered its members, and may put the header first; but by
/// then the block in front of the loop has fallen into its other successor, and that stays between
/// them. The latch gives way while it is not placed yet, and only to a branch; loops around a call
/// of the function itself keep the greedy cut.
#[allow(clippy::too_many_arguments)] // Python's parameter list
fn latch_yields(
    cx: &Context,
    a: &Analysis,
    block: BlockId,
    header: BlockId,
    prev_block: &HashMap<BlockId, BlockId>,
    next_block: &HashMap<BlockId, BlockId>,
    visited: &HashSet<BlockId>,
    called: &HashSet<LoopId>,
) -> bool {
    // Only a branch: a block with the header as its one successor gains nothing over the jump into
    // the rotated loop.
    let targets: HashSet<BlockId> = cx
        .block(block)
        .outgoing()
        .iter()
        .map(|&edge| {
            let dest = cx.edge(edge).dest;
            a.forward.get(&dest).copied().unwrap_or(dest)
        })
        .collect();
    if targets.len() < 2 {
        return false;
    }
    let id = a.loop_of(header);
    let first = loop_header(a, id);
    if a.forward.get(&first).copied().unwrap_or(first) != header || called.contains(&id) {
        return false;
    }
    let latch = prev_block[&header];
    if visited.contains(&latch) || !a.ancestors(Some(a.loop_of(latch))).contains(&id) {
        return false;
    }
    // Only a header linked out of its loop: one linked to another member chose that member over
    // its latch (`latch_wants_top()`).
    let Some(&after) = next_block.get(&header) else {
        return false;
    };
    if a.ancestors(Some(a.loop_of(after))).contains(&id) {
        return false;
    }
    !a.ancestors(Some(a.loop_of(block))).contains(&id)
}

fn cmp_f64(a: f64, b: f64) -> Ordering {
    a.partial_cmp(&b).unwrap_or(Ordering::Equal)
}

// ---- forwarding

/// The state that `operation` reads, if it emits nothing, passes that state on as its only
/// result with uses, and is no terminator.
fn passed_state(cx: &Context, operation: OperationId) -> Option<ValueId> {
    let Shape {
        flow,
        no_code,
        reads,
        writes,
    } = shape_of(cx, operation)?;
    if !no_code || flow != ControlFlow::None {
        return None;
    }
    if reads.len() != 1 || writes.len() != 1 {
        return None;
    }
    let other_used = cx
        .operation(operation)
        .results()
        .iter()
        .enumerate()
        .any(|(index, &result)| index != writes[0] && !cx.value(result).uses().is_empty());
    if other_used {
        return None;
    }
    Some(operand_value(cx, operation, reads[0]))
}

fn local_use(cx: &Context, operand: crate::ir::OperandId, block: BlockId) -> bool {
    match cx.operand(operand).owner {
        OperandOwner::Edge(edge) => cx.edge(edge).source == block,
        OperandOwner::Operation(operation) => cx.operation(operation).block == Some(block),
    }
}

/// An uncommitted `arbitrary` that only the edge out of `block` reads: the edges that bypass
/// `block` read bits of their own instead (Python `_edge_arbitrary`).
fn edge_arbitrary(cx: &Context, operation: OperationId, block: BlockId) -> bool {
    if cx.opcode(operation) != crate::mir::GenericOp::Arbitrary.id() {
        return false;
    }
    let result = cx.operation(operation).results()[0];
    crate::mir::state::is_arbitrary(cx, result)
        && cx.value(result).uses().iter().all(|&u| {
            matches!(cx.operand(u).owner, OperandOwner::Edge(edge) if cx.edge(edge).source == block)
        })
}

/// What an edge that bypasses the jump-only `block` passes for `value`, which the edge out of
/// `block` passes: the state read by the operations that `forwarding_blocks` let stay in it, not
/// their results.
pub(crate) fn forwarded_value(cx: &Context, mut value: ValueId, block: BlockId) -> ValueId {
    while let ValueProducer::Operation(operation) = cx.value(value).owner {
        if cx.operation(operation).block != Some(block) {
            break;
        }
        if cx.opcode(operation) == crate::mir::GenericOp::Arbitrary.id() {
            // The bypassing edge reads it; localize_unallocated_arbitrary gives that read an
            // instance of its own.
            return value;
        }
        value = passed_state(cx, operation).expect("a passed state");
    }
    value
}

/// Blocks that hold nothing but a jump, each mapped to where following such jumps ends up. The
/// entry block stays, as what the function begins with, and so does a ring of such blocks.
pub(crate) fn forwarding_blocks(cx: &Context, function: &MIFunction) -> HashMap<BlockId, BlockId> {
    let entry = function.entry(cx).expect("an entry block");
    let mut jumps: OrderedMap<BlockId, BlockId> = OrderedMap::new();
    for &block in function.blocks(cx) {
        let data = cx.block(block);
        if block == entry || data.outgoing().len() != 1 || data.operations().is_empty() {
            continue;
        }
        // The unwinder lands there, whatever it holds, an indirect branch, or a second return.
        if data.properties.landing_pad
            || data.properties.abnormal_entry
            || data.properties.block_address.is_some()
        {
            continue;
        }
        let terminator = data.terminator().expect("a terminator");
        match shape_of(cx, terminator) {
            Some(shape) if shape.flow == ControlFlow::Jump => {}
            _ => continue,
        }
        // Keep definitions with uses outside the block and its outgoing edge: bypassing the
        // block must not leave a value without a dominating definition. Operations that emit
        // nothing and pass state on may stay behind; a bypassing edge passes the state they read.
        let outgoing = data.outgoing()[0];
        let operations = data.operations();
        if !cx.operation(terminator).results().is_empty()
            || !operations[..operations.len() - 1]
                .iter()
                .all(|&o| passed_state(cx, o).is_some() || edge_arbitrary(cx, o, block))
        {
            continue;
        }
        let definitions = data.arguments().iter().copied().chain(
            operations
                .iter()
                .flat_map(|&o| cx.operation(o).results().iter().copied()),
        );
        let mut foreign = false;
        for value in definitions {
            if cx
                .value(value)
                .uses()
                .iter()
                .any(|&u| !local_use(cx, u, block))
            {
                foreign = true;
                break;
            }
        }
        if foreign {
            continue;
        }
        jumps.insert(block, cx.edge(outgoing).dest);
    }

    // Resolve each jump once, including paths into rings. None means that the path never
    // reaches a non-jump block, so every block on it stays.
    let mut resolved: HashMap<BlockId, Option<BlockId>> = HashMap::default();
    for block in jumps.keys() {
        if resolved.contains_key(&block) {
            continue;
        }
        let mut seen: OrderedSet<BlockId> = OrderedSet::new();
        let mut target = block;
        while jumps.contains_key(&target)
            && !resolved.contains_key(&target)
            && !seen.contains(&target)
        {
            seen.insert(target);
            target = jumps[&target];
        }
        let destination = if seen.contains(&target) {
            None
        } else {
            Some(resolved.get(&target).copied().unwrap_or(Some(target)))
        };
        let destination = destination.flatten();
        for member in seen.iter() {
            resolved.insert(member, destination);
        }
    }
    let mut forward = HashMap::default();
    for block in jumps.keys() {
        if let Some(Some(target)) = resolved.get(&block) {
            forward.insert(block, *target);
        }
    }
    forward
}

// ---- constraints on the greedy order

type Pair = (BlockId, BlockId);

/// The odds by which a forward edge must beat a competing predecessor of its target before
/// layout breaks CFG order for it, LLVM's MachineBlockPlacement thresholds
/// (`getLayoutSuccessorProbThreshold()`) as likely : other. Without profile data, 80%
/// (`StaticLikelyProb`), 4 : 1.
const STATIC_ODDS: f64 = 4.0;
/// With it, 51% (`ProfileLikelyProb`).
const PROFILE_ODDS: f64 = 51.0 / 49.0;
/// With it, from a branch to a triangle, whose arm needs a jump back once outlined: two thirds of
/// 102%, 68%.
const PROFILE_TRIANGLE_ODDS: f64 = 102.0 / 48.0;
// A join that is its loop's latch keeps STATIC_ODDS even with profile data where the competing
// arm runs more often than the loop is entered (twice as often for a diamond's arm): rotation then
// lets either way into the latch take one branch per iteration, for a branch into and one out of
// the loop per entry, where the arm outlined from the loop takes two more each time it runs. LLVM
// weighs the same in `findBestLoopTop()` (`FallThroughGains()`).

/// The odds a forward edge needs over a competing predecessor of its target, by the function's
/// profile and the shape around the edge.
struct JoinOdds {
    profiled: bool,
    /// Blocks branching to a triangle: one target is a successor of the other.
    triangles: HashSet<BlockId>,
    /// Blocks with an edge back to the header of their loop, and how often that loop is entered.
    latches: HashMap<BlockId, f64>,
}

impl JoinOdds {
    /// The odds for an edge from `source` to `join` against a competing predecessor whose edge
    /// into `join` runs `other` times. A branch whose probabilities are the static estimate, one
    /// training never reached or a pass made without weights, keeps STATIC_ODDS.
    fn of(&self, cx: &Context, source: BlockId, join: BlockId, other: f64) -> f64 {
        if !self.profiled || !crate::mir::branch_probability::has_profiled_probabilities(cx, source)
        {
            return STATIC_ODDS;
        }
        let triangle = self.triangles.contains(&source);
        if let Some(&entries) = self.latches.get(&join)
            && other > if triangle { 1.0 } else { 2.0 } * entries
        {
            return STATIC_ODDS;
        }
        if triangle {
            PROFILE_TRIANGLE_ODDS
        } else {
            PROFILE_ODDS
        }
    }
}

fn join_odds(
    cx: &Context,
    function: &MIFunction,
    blocks: &[BlockId],
    a: &Analysis,
    successors: &dyn Fn(BlockId) -> Vec<BlockId>,
) -> JoinOdds {
    if !function.properties.contains(&FunctionProperty::Profiled) {
        return JoinOdds {
            profiled: false,
            triangles: HashSet::default(),
            latches: HashMap::default(),
        };
    }
    let mut triangles = HashSet::default();
    let mut latches = HashMap::default();
    let mut entries: HashMap<LoopId, f64> = HashMap::default();
    for &block in blocks {
        let targets = successors(block);
        if cx.block(block).outgoing().len() == 2 && targets.len() == 2 {
            let (first, second) = (targets[0], targets[1]);
            if successors(second).contains(&first) || successors(first).contains(&second) {
                triangles.insert(block);
            }
        }
        let loop_id = a.loop_of(block);
        if a.depth(loop_id) == 0 || !targets.contains(&a.loops.header(loop_id)) {
            continue;
        }
        let count = *entries
            .entry(loop_id)
            .or_insert_with(|| loop_entries(cx, a, loop_id));
        latches.insert(block, count);
    }
    JoinOdds {
        profiled: true,
        triangles,
        latches,
    }
}

/// How often control enters `loop_id` at its header from outside it.
fn loop_entries(cx: &Context, a: &Analysis, loop_id: LoopId) -> f64 {
    let header = a.loops.header(loop_id);
    let mut total = 0.0;
    for &edge in cx.block(header).incoming() {
        let source = cx.edge(edge).source;
        if a.ancestors(a.loops.node_to_loop.get(&source).copied())
            .contains(&loop_id)
        {
            continue;
        }
        for (index, &out) in cx.block(source).outgoing().iter().enumerate() {
            if out == edge {
                total += a.edge_weight(source, index);
            }
        }
    }
    total
}

/// Keep simple diamond arms inline with the likely arm next to the join. Either arm needs one
/// jump over its sibling; give that jump to the less frequent arm, using the original not-taken
/// arm on a frequency tie as the likely one. A diamond whose likely arm carries more than its
/// `odds` times the other keeps the outlining rule.
fn diamond_constraints(
    cx: &Context,
    edges: &[Edge],
    incoming: &HashMap<BlockId, Vec<usize>>,
    a: &Analysis,
    odds: &JoinOdds,
    ties: LayoutTies,
) -> (HashSet<Pair>, HashSet<Pair>) {
    let mut outgoing: HashMap<BlockId, Vec<usize>> = HashMap::default();
    let mut sources: Vec<BlockId> = Vec::new();
    for (i, edge) in edges.iter().enumerate() {
        let list = outgoing.entry(edge.source).or_default();
        if list.is_empty() {
            sources.push(edge.source);
        }
        list.push(i);
    }
    let mut preferred = HashSet::default();
    let mut rejected = HashSet::default();
    for source in sources {
        let branches = &outgoing[&source];
        if branches.len() != 2 {
            continue;
        }
        let (first, second) = (&edges[branches[0]], &edges[branches[1]]);
        let arms: Vec<&[usize]> = [first, second]
            .iter()
            .map(|e| outgoing.get(&e.target).map(|v| v.as_slice()).unwrap_or(&[]))
            .collect();
        if arms.iter().any(|arm| arm.len() != 1) {
            continue;
        }
        let join = edges[arms[0][0]].target;
        if edges[arms[1][0]].target != join {
            continue;
        }
        let distinct: HashSet<BlockId> = [source, first.target, second.target, join]
            .into_iter()
            .collect();
        if distinct.len() != 4
            || incoming[&join].len() != 2
            || [first, second]
                .iter()
                .any(|e| cx.block(e.target).outgoing().len() != 1)
            || [first, second]
                .iter()
                .any(|e| incoming[&e.target].len() != 1)
            || [first.target, second.target, join]
                .iter()
                .any(|&b| a.loop_of(b) != a.loop_of(source))
        {
            continue;
        }
        let taken_likely = if ties == LayoutTies::TakenDiamonds {
            first.frequency >= second.frequency
        } else {
            first.frequency > second.frequency
        };
        let (likely, other) = if taken_likely {
            (first, second)
        } else {
            (second, first)
        };
        if likely.frequency > odds.of(cx, source, join, other.frequency) * other.frequency {
            continue;
        }
        preferred.insert((likely.target, join));
        rejected.insert((other.target, join));
        rejected.insert((source, likely.target));
    }
    (preferred, rejected)
}

/// The edge out of `block` if it is the block of one edge (Python's `_edge_block_target`): one
/// way in, one jump out, and nothing but what the edge alone needs, copies and constants
/// allocation put there. A branch into it is a branch into where it jumps; an arm that computes
/// something is an arm of its own.
fn edge_block_target(
    cx: &Context,
    block: BlockId,
    incoming: &HashMap<BlockId, Vec<usize>>,
    outgoing: &HashMap<BlockId, Vec<usize>>,
) -> Option<usize> {
    let ins = incoming.get(&block).map_or(&[][..], Vec::as_slice);
    let outs = outgoing.get(&block).map_or(&[][..], Vec::as_slice);
    if ins.len() != 1 || outs.len() != 1 || cx.block(block).outgoing().len() != 1 {
        return None;
    }
    let operations = cx.block(block).operations();
    let body = &operations[..operations.len().saturating_sub(1)];
    if !body.iter().all(|&operation| edge_move(cx, operation)) {
        return None;
    }
    Some(outs[0])
}

/// Whether `operation` is a copy or constant: one result from at most one operand, no state, no
/// clobbers (Python's `_edge_move`).
///
/// Python's MIR operation names include the MIR-level `arbitrary` and `arbitrary_state`, which
/// have no state operand specs; the other MIR-level ones (`frame_setup`, `state_join`,
/// `loop_infinite`) fail the test by their specs or results.
fn edge_move(cx: &Context, operation: OperationId) -> bool {
    let shape = cx.operation(operation).results().len() == 1
        && cx.operation(operation).operands().len() <= 1;
    let Some(opcode) = opcode_of(cx, operation) else {
        let opcode = cx.opcode(operation);
        return shape
            && (opcode == crate::mir::GenericOp::Arbitrary.id()
                || opcode == crate::mir::GenericOp::ArbitraryState.id());
    };
    let info = opcode.info();
    shape
        && !info.has_trait(traits::CLOBBERS)
        && !info.operands().iter().any(|spec| {
            matches!(
                spec,
                OperandSpec::ReadState { .. } | OperandSpec::WriteState { .. }
            )
        })
}

/// Keep forward join predecessors inline absent a strong frequency bias. Outlining an ordinary
/// triangle arm introduces a jump back to the join. Like LLVM's placement rule, require a
/// candidate to carry more than its `odds` times a competing edge before breaking the CFG order.
/// Loop backedges and exits keep the separate rotation/exit policy.
///
/// A conditional edge into the block of an edge counts as an edge into the block it jumps to,
/// and so does that block's jump, which then stands or falls with it. The join may be the header
/// of a loop nested in the source's: a search that ends in a linear scan loop enters the loop
/// from its arm or straight from the test in front of the arm.
#[allow(clippy::too_many_arguments)] // As Python's `_preserves_join_order`.
fn preserves_join_order(
    cx: &Context,
    index: usize,
    edges: &[Edge],
    incoming: &HashMap<BlockId, Vec<usize>>,
    outgoing: &HashMap<BlockId, Vec<usize>>,
    position: &HashMap<BlockId, usize>,
    a: &Analysis,
    odds: &JoinOdds,
) -> bool {
    let edge = &edges[index];
    let mut source = edge.source;
    let mut frequency = edge.frequency;
    let bypass;
    let join;
    if cx.block(source).outgoing().len() == 1 {
        // The block of an edge from a conditional branch: judge the branch's edge, through this
        // block, to where it jumps.
        let ins = incoming.get(&source).map_or(&[][..], Vec::as_slice);
        if ins.len() != 1
            || edge_block_target(cx, source, incoming, outgoing) != Some(index)
            || cx.block(edges[ins[0]].source).outgoing().len() == 1
        {
            // An unconditional predecessor cannot bypass a conditional arm itself. Preserve its
            // greedy fall-through choice for complex diamonds.
            return true;
        }
        bypass = index;
        (source, frequency) = (edges[ins[0]].source, edges[ins[0]].frequency);
        join = edge.target;
    } else {
        bypass = edge_block_target(cx, edge.target, incoming, outgoing).unwrap_or(index);
        join = edges[bypass].target;
    }
    let loop_id = a.loop_of(source);
    let join_loop = a.loop_of(join);
    if join_loop != loop_id
        && !(a.parent(join_loop) == Some(loop_id)
            && matches!(
                a.loops.loops[join_loop.0].members.first(),
                Some(crate::graph::loops::Member::Node(header)) if *header == join
            ))
    {
        return true;
    }
    let (start, end) = (position[&source], position[&join]);
    let joins = &incoming[&join];
    if joins.len() > 1000 {
        return true; // Bound predecessor scans for unusually large joins.
    }
    for &other_index in joins {
        let other = &edges[other_index];
        let at = position[&other.source];
        if other_index != bypass
            && start < at
            && at < end
            && a.loop_of(other.source) == loop_id
            && frequency <= odds.of(cx, source, join, other.frequency) * other.frequency
        {
            return false;
        }
    }
    true
}

// ---- alignment

/// Align the blocks in loops that are mostly entered by a jump. Limit executed padding to at most
/// one estimated visit per function entry. A nested loop's back edges can dominate its visits
/// even when its entry fall-through is hot; comparing only with the target hides that cost. The
/// header of an innermost loop running `PADDED_ITERATIONS` times per fall-through or more is
/// aligned all the same. Loops a profile calls cold are not aligned at all (`mir/cold_blocks.rs`).
// An innermost loop of at most this many instructions, about four bytes each, fits in 32 bytes:
// aligned to 32 rather than 16, it never straddles a 64-byte line (`small_loop_alignment`).
const SMALL_LOOP_INSTRUCTIONS: usize = 8;

// Python's parameters, with the function it finds from the blocks.
#[allow(clippy::too_many_arguments)]
fn align_loop_blocks(
    cx: &mut Context,
    function: &MIFunction,
    placed: &[BlockId],
    a: &Analysis,
    alignment: usize,
    small_loop_alignment: usize,
    line_runs: bool,
    line_run_rounds: i64,
) {
    for &block in placed {
        if cx.block(block).properties.alignment != 1 {
            cx.block_properties_mut(block).alignment = 1;
        }
        if cx.block(block).properties.line_run != 0 {
            cx.block_properties_mut(block).line_run = 0;
        }
    }
    if alignment == 1 {
        return;
    }
    if line_runs {
        mark_line_runs(cx, function, placed, a, line_run_rounds as f64);
    }
    let entry_frequency = a.scaled_weight(placed[0]);
    let mut aligned = Vec::new();
    // The blocks whose padding runs at most once per function entry.
    let mut jumped_to: HashSet<BlockId> = HashSet::default();
    for pair in placed.windows(2) {
        let (previous, block) = (pair[0], pair[1]);
        let Some(&loop_id) = a.loops.node_to_loop.get(&block) else {
            continue;
        };
        if a.depth(loop_id) == 0 {
            continue;
        }
        let frequency = a.scaled_weight(block);
        let header = a.loops.header(loop_id);
        if frequency < entry_frequency * COLD {
            continue;
        }
        if is_cold_frequency(function, a.frequencies.frequency(block)) {
            continue;
        }
        if frequency < a.scaled_weight(header) * COLD {
            continue;
        }
        let mut parts = Vec::new();
        for (index, &edge) in cx.block(previous).outgoing().iter().enumerate() {
            if cx.edge(edge).dest == block && can_fall_through(cx, previous, index) {
                parts.push(a.edge_weight(previous, index));
            }
        }
        let fallthrough = crate::graph::block_frequency::py_sum(parts);
        let limit = frequency * COLD;
        let limit = if entry_frequency < limit {
            entry_frequency
        } else {
            limit
        };
        if fallthrough <= limit {
            aligned.push(block);
            jumped_to.insert(block);
        } else if a.innermost(loop_id)
            && header == block
            && fallthrough * PADDED_ITERATIONS <= frequency
        {
            aligned.push(block);
        }
    }
    for block in aligned {
        cx.block_properties_mut(block).alignment = alignment as u32;
    }
    if small_loop_alignment > alignment {
        align_small_loops(cx, placed, a, &jumped_to, small_loop_alignment);
        align_fitting_loops(cx, placed, a, alignment, small_loop_alignment);
    }
}

/// Mark the first block of each hot innermost loop whose blocks, as far as they are hot, come in a
/// row and do not call, with the number of blocks in that row up to the last that branches back to
/// the first (`line_run`), for emission to keep them within as few fetch lines as their bytes need
/// (Python `_mark_line_runs`).
///
/// Whether a loop crosses a line depends on the bytes before it, which layout does not know:
/// emission estimates the row's bytes and has the assembler pad only where it would cross one more
/// line, which an unconditional alignment cannot express. The padding runs whenever control falls
/// into the row, so the loop must run `rounds` rounds per fall-through (the policy's
/// `line_run_rounds`, five by default: a few long nops against a cycle a round).
fn mark_line_runs(
    cx: &mut Context,
    function: &MIFunction,
    placed: &[BlockId],
    a: &Analysis,
    rounds: f64,
) {
    let entry_frequency = a.scaled_weight(placed[0]);
    let position: HashMap<BlockId, usize> =
        placed.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    let mut seen = HashSet::default();
    for &block in placed {
        let Some(&loop_id) = a.loops.node_to_loop.get(&block) else {
            continue;
        };
        if a.depth(loop_id) == 0 || !seen.insert(loop_id) {
            continue;
        }
        if !a.innermost(loop_id) {
            continue;
        }
        let header = a.loops.header(loop_id);
        let header_frequency = a.scaled_weight(header);
        if header_frequency < entry_frequency * COLD
            || is_cold_frequency(function, a.frequencies.frequency(header))
        {
            continue;
        }
        let members: Vec<BlockId> = a.loops.loops[loop_id.0]
            .members
            .iter()
            .filter_map(|m| match m {
                crate::graph::loops::Member::Node(b) if position.contains_key(b) => Some(*b),
                _ => None,
            })
            .collect();
        let start = members
            .iter()
            .map(|b| position[b])
            .min()
            .expect("a placed member");
        let member_set: HashSet<BlockId> = members.iter().copied().collect();
        let mut end = start;
        while end < placed.len() && member_set.contains(&placed[end]) {
            end += 1;
        }
        let run = &placed[start..end];
        if members
            .iter()
            .any(|m| !run.contains(m) && a.scaled_weight(*m) >= header_frequency * COLD)
        {
            continue;
        }
        if run.iter().any(|&m| {
            cx.block(m).operations().iter().any(|&o| {
                opcode_of(cx, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
            })
        }) {
            continue;
        }
        let first = run[0];
        let mut fallthrough = 0.0;
        if start > 0 {
            let previous = placed[start - 1];
            let mut parts = Vec::new();
            for (index, &edge) in cx.block(previous).outgoing().iter().enumerate() {
                if cx.edge(edge).dest == first && can_fall_through(cx, previous, index) {
                    parts.push(a.edge_weight(previous, index));
                }
            }
            fallthrough = crate::graph::block_frequency::py_sum(parts);
        }
        if fallthrough * rounds > header_frequency {
            continue;
        }
        // The cycle ends with the last block branching back to the first; blocks behind it, such
        // as a side path jumping back in, take no part in where the cycle's bytes lie.
        let last = run
            .iter()
            .enumerate()
            .filter(|&(_, &m)| {
                cx.block(m)
                    .outgoing()
                    .iter()
                    .any(|&e| cx.edge(e).dest == first)
            })
            .map(|(index, _)| index)
            .max()
            .expect("a back edge to the first block");
        cx.block_properties_mut(first).line_run = (last + 1) as u32;
    }
}

/// Extend alignment only to proven single-block, intermediate-size loops (Python
/// `_align_fitting_loops`).
///
/// The ordinary hotness and padding-amortization gates have already run. The target supplies
/// conservative byte bounds (`x86::loop_alignment`); unknown encodings and loops already fitting
/// the smaller boundary keep their alignment. The exit must fall through so the sole local back
/// edge is a short branch when the bound fits.
fn align_fitting_loops(
    cx: &mut Context,
    placed: &[BlockId],
    a: &Analysis,
    alignment: usize,
    small_alignment: usize,
) {
    let present: HashSet<BlockId> = placed.iter().copied().collect();
    for pair in placed.windows(2) {
        let (block, following) = (pair[0], pair[1]);
        if cx.block(block).properties.alignment as usize != alignment {
            continue;
        }
        let Some(&loop_id) = a.loops.node_to_loop.get(&block) else {
            continue;
        };
        if a.depth(loop_id) == 0 || !a.innermost(loop_id) {
            continue;
        }
        let members: Vec<BlockId> = a.loops.loops[loop_id.0]
            .members
            .iter()
            .filter_map(|m| match m {
                crate::graph::loops::Member::Node(b) if present.contains(b) => Some(*b),
                _ => None,
            })
            .collect();
        if members != [block] || cx.block(block).outgoing().len() != 2 {
            continue;
        }
        let outgoing = cx.block(block).outgoing().to_vec();
        if !outgoing.iter().any(|&e| cx.edge(e).dest == block) {
            continue;
        }
        if !outgoing
            .iter()
            .enumerate()
            .any(|(index, &e)| cx.edge(e).dest == following && can_fall_through(cx, block, index))
        {
            continue;
        }
        if let Some((lower, upper)) = crate::x86::loop_alignment::small_loop_size(cx, block)
            && (alignment as u32) < lower
            && lower <= upper
            && upper <= small_alignment as u32
        {
            cx.block_properties_mut(block).alignment = small_alignment as u32;
        }
    }
}

/// Give the first block of each small innermost loop whose blocks come in a row
/// `small_loop_alignment`, where it is aligned and its padding runs at most once per function
/// entry (`jumped_to`): a loop that fits in that many bytes then stays within one fetch line of
/// twice that. A loop fallen into on every outer iteration keeps the smaller padding, which runs
/// each time, and so does a loop that calls: the call leaves the line anyway.
fn align_small_loops(
    cx: &mut Context,
    placed: &[BlockId],
    a: &Analysis,
    jumped_to: &HashSet<BlockId>,
    small_loop_alignment: usize,
) {
    let position: HashMap<BlockId, usize> =
        placed.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    for &block in placed {
        if !jumped_to.contains(&block) {
            continue;
        }
        let Some(&loop_id) = a.loops.node_to_loop.get(&block) else {
            continue;
        };
        if a.depth(loop_id) == 0 || !a.innermost(loop_id) {
            continue;
        }
        // Blocks that forwarding took out emit nothing.
        let members: Vec<BlockId> = a.loops.loops[loop_id.0]
            .members
            .iter()
            .filter_map(|m| match m {
                crate::graph::loops::Member::Node(b) if position.contains_key(b) => Some(*b),
                _ => None,
            })
            .collect();
        let mut indices: Vec<usize> = members.iter().map(|b| position[b]).collect();
        indices.sort_unstable();
        if indices[0] != position[&block]
            || indices[indices.len() - 1] - indices[0] != indices.len() - 1
        {
            continue;
        }
        let operations = || {
            members
                .iter()
                .flat_map(|&m| cx.block(m).operations().iter().copied())
        };
        let instructions = operations()
            .filter(|&o| passed_state(cx, o).is_none())
            .count();
        let calls = operations().any(|o| {
            opcode_of(cx, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
        });
        if instructions <= SMALL_LOOP_INSTRUCTIONS && !calls {
            cx.block_properties_mut(block).alignment = small_loop_alignment as u32;
        }
    }
}

// ---- loop compaction

/// How often the branches ending `block` are taken to blocks in `inside`, taken to other
/// blocks, and not taken, when `following` comes next. A conditional branch that falls through
/// into neither target needs a jump behind it, taken whenever the branch is not.
fn branch_cost(
    cx: &Context,
    a: &Analysis,
    block: BlockId,
    following: Option<BlockId>,
    inside: &HashSet<BlockId>,
) -> [f64; 3] {
    let shape = flow_of(cx, block);
    let count = cx.block(block).outgoing().len();
    let targets: Vec<BlockId> = (0..count).map(|i| a.target(cx, block, i)).collect();
    let weights: Vec<f64> = (0..count).map(|i| a.edge_weight(block, i)).collect();
    let mut taken: Vec<usize> = Vec::new();
    let mut not_taken = 0.0;
    let is_following = |index: usize| Some(targets[index]) == following;
    if shape == ControlFlow::Jump || (shape == ControlFlow::Conditional && targets[0] == targets[1])
    {
        if !is_following(0) {
            taken = (0..count).collect();
        }
    } else if shape == ControlFlow::Invoke || shape == ControlFlow::Always {
        if !is_following(0) {
            taken = vec![0];
        }
    } else if shape == ControlFlow::AsmGoto {
        // The template's jumps are taken wherever their targets are.
        taken = (0..count)
            .filter(|&index| index != 0 || !is_following(0))
            .collect();
    } else if shape == ControlFlow::Conditional && is_following(0) {
        taken = vec![1];
        not_taken = weights[0];
    } else if shape == ControlFlow::Conditional || shape == ControlFlow::ConditionalFixed {
        taken = if is_following(1) { vec![0] } else { vec![0, 1] };
        not_taken = weights[1];
    }
    let part = |within: bool| {
        crate::graph::block_frequency::py_sum(
            taken
                .iter()
                .filter(|&&index| inside.contains(&targets[index]) == within)
                .map(|&index| weights[index]),
        )
    };
    [part(true), part(false), not_taken]
}

/// The most frequent target outside `inside` that `block` can fall into.
fn exit_target(
    cx: &Context,
    a: &Analysis,
    block: BlockId,
    inside: &HashSet<BlockId>,
) -> Option<BlockId> {
    let mut best = None;
    let mut best_weight = -1.0;
    for index in 0..cx.block(block).outgoing().len() {
        let target = a.target(cx, block, index);
        let weight = a.edge_weight(block, index);
        if !inside.contains(&target) && can_fall_through(cx, block, index) && weight > best_weight {
            best = Some(target);
            best_weight = weight;
        }
    }
    best
}

/// Whether `key` is lexicographically less than `other`, as far as the tolerance tells them
/// apart.
fn less(key: &[f64], other: &[f64], tolerance: f64) -> bool {
    for (value, other_value) in key.iter().zip(other) {
        if *value < other_value - tolerance {
            return true;
        }
        if *value > other_value + tolerance {
            return false;
        }
    }
    false
}

/// Rotate a compacted loop to take the fewest branches. The loop's cyclic order stays, and inner
/// loops stay whole. Every cut in front of a member makes the edge across it a taken branch, lets
/// the new last block fall out of the loop and a block outside fall into the new first one,
/// unless greedy placement put behind that block another one outside the loop that it falls into
/// (`greedy_next`). Choose the cut that takes the fewest branches within the loop, then the fewest into and out of
/// it, then executes the fewest branches not taken, then puts the most frequent block first, the
/// one loop alignment pads; on a tie the `preferred` cut.
fn rotate_loop(
    cx: &Context,
    a: &Analysis,
    order: &[BlockId],
    boundaries: &[usize],
    preferred: usize,
    fallthrough_in: &HashMap<BlockId, Vec<(BlockId, f64)>>,
    greedy_next: &HashMap<BlockId, BlockId>,
) -> Vec<BlockId> {
    let inside: HashSet<BlockId> = order.iter().copied().collect();
    let size = order.len();
    // Only the tails of members change their successor between rotations.
    let cyclic: Vec<[f64; 3]> = boundaries
        .iter()
        .map(|&boundary| {
            branch_cost(
                cx,
                a,
                order[boundary - 1],
                Some(order[boundary % size]),
                &inside,
            )
        })
        .collect();
    let base: [f64; 3] = std::array::from_fn(|part| {
        crate::graph::block_frequency::py_sum(cyclic.iter().map(|cost| cost[part]))
    });
    let total = crate::graph::block_frequency::py_sum(base);
    let tolerance = EPSILON * if total > 1.0 { total } else { 1.0 };
    let mut best: Vec<f64> = Vec::new();
    let mut best_cut = preferred % size;
    for (position, &boundary) in boundaries.iter().enumerate() {
        let cut = boundary % size;
        let tail = order[(cut + size - 1) % size];
        let first = order[cut];
        let outside = exit_target(cx, a, tail, &inside);
        let cost = branch_cost(cx, a, tail, outside, &inside);
        let mut entry = 0.0;
        let mut seen = false;
        for &(source, weight) in fallthrough_in
            .get(&first)
            .map(|v| v.as_slice())
            .unwrap_or(&[])
        {
            if !inside.contains(&source)
                && !falls_elsewhere(cx, a, source, &inside, greedy_next)
                && (!seen || weight > entry)
            {
                entry = weight;
                seen = true;
            }
        }
        let mut key: Vec<f64> = (0..3)
            .map(|part| base[part] - cyclic[position][part] + cost[part])
            .collect();
        key[1] -= entry;
        key.push(-a.scaled_weight(first));
        if best.is_empty() || less(&key, &best, tolerance) {
            best = key;
            best_cut = cut;
        } else if cut == preferred % size && !less(&best, &key, tolerance) {
            best_cut = cut;
        }
    }
    let mut result = order[best_cut..].to_vec();
    result.extend_from_slice(&order[..best_cut]);
    result
}

/// Whether greedy placement put a block outside `inside` behind `source` that `source` can fall
/// into: then `source` jumps into the loop wherever it is cut.
fn falls_elsewhere(
    cx: &Context,
    a: &Analysis,
    source: BlockId,
    inside: &HashSet<BlockId>,
    greedy_next: &HashMap<BlockId, BlockId>,
) -> bool {
    greedy_next.get(&source).is_some_and(|&following| {
        !inside.contains(&following)
            && (0..cx.block(source).outgoing().len()).any(|index| {
                a.target(cx, source, index) == following && can_fall_through(cx, source, index)
            })
    })
}

/// A pending member for the block `tail` to fall into, when it cannot fall into the next one in
/// greedy order. A rotated loop no longer begins with the block a branch in front of it enters,
/// and that branch would need a jump behind it. Take a member that the branch's other edge enters
/// instead, provided its greedy predecessor does not fall into it: moving a block away from a
/// predecessor that falls into it trades one fall-through for another on estimates alone.
/// Whether `previous`, the block greedy placement put in front of `target`, is another block than
/// `tail` and can fall into it.
fn falls_into(
    cx: &Context,
    a: &Analysis,
    previous: Option<BlockId>,
    target: BlockId,
    tail: BlockId,
) -> bool {
    previous.is_some_and(|previous| {
        previous != tail
            && (0..cx.block(previous).outgoing().len()).any(|index| {
                a.target(cx, previous, index) == target && can_fall_through(cx, previous, index)
            })
    })
}

/// How often `previous` falls into `target` where it is placed in front of it, or -1 where it
/// cannot.
fn fall_frequency(cx: &Context, a: &Analysis, previous: Option<BlockId>, target: BlockId) -> f64 {
    let Some(previous) = previous else {
        return -1.0;
    };
    (0..cx.block(previous).outgoing().len())
        .filter(|&index| {
            a.target(cx, previous, index) == target && can_fall_through(cx, previous, index)
        })
        .map(|index| a.edge_frequency(previous, index))
        .fold(
            -1.0,
            |best: f64, frequency| {
                if frequency > best { frequency } else { best }
            },
        )
}

fn fallthrough_member(
    cx: &Context,
    a: &Analysis,
    tail: BlockId,
    pending: &OrderedSet<Mem>,
    heads: &HashMap<BlockId, Mem>,
    greedy_prev: &HashMap<BlockId, BlockId>,
) -> Option<Mem> {
    let targets: Vec<(BlockId, f64)> = (0..cx.block(tail).outgoing().len())
        .filter(|&index| can_fall_through(cx, tail, index))
        .map(|index| (a.target(cx, tail, index), a.edge_weight(tail, index)))
        .collect();
    let following = pending.iter().next()?;
    if targets
        .iter()
        .any(|(target, _)| heads.get(target) == Some(&following))
    {
        return None;
    }
    let mut best = None;
    let mut best_weight = 0.0;
    for &(target, weight) in &targets {
        let Some(&candidate) = heads.get(&target) else {
            continue;
        };
        if !pending.contains(&candidate) || weight <= best_weight {
            continue;
        }
        if falls_into(cx, a, greedy_prev.get(&target).copied(), target, tail) {
            continue;
        }
        best = Some(candidate);
        best_weight = weight;
    }
    best
}

/// Natural innermost loops with a call on every completed iteration. A call block must dominate
/// every backedge and every exit, not merely occur on a rare recovery path. Keep irreducible
/// loops unchanged.
fn called_loop_iterations(
    cx: &Context,
    a: &Analysis,
    placed: &[BlockId],
    candidates: HashSet<LoopId>,
) -> HashSet<LoopId> {
    let candidates: HashSet<LoopId> = candidates.into_iter().filter(|&l| a.innermost(l)).collect();
    if candidates.is_empty() {
        return HashSet::default();
    }
    let calls: HashSet<BlockId> = placed
        .iter()
        .copied()
        .filter(|&block| {
            cx.block(block).operations().iter().any(|&o| {
                opcode_of(cx, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
            })
        })
        .collect();
    if calls.is_empty() {
        return HashSet::default();
    }
    let mut scopes: HashMap<LoopId, HashSet<BlockId>> = candidates
        .iter()
        .map(|&l| (l, HashSet::default()))
        .collect();
    for (&block, &owner) in &a.loops.node_to_loop {
        for l in a.ancestors(Some(owner)) {
            if let Some(scope) = scopes.get_mut(&l) {
                scope.insert(block);
            }
        }
    }
    let tree = compute_dominator_tree(
        placed[0],
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let mut eligible = HashSet::default();
    for (&l, inside) in &scopes {
        let header = a.loops.header(l);
        if !inside.iter().all(|&block| tree.dominates(header, block)) {
            continue;
        }
        let boundary: Vec<BlockId> = inside
            .iter()
            .copied()
            .filter(|&block| {
                let outs = cx.block(block).outgoing();
                outs.is_empty()
                    || outs.iter().any(|&e| {
                        let dest = cx.edge(e).dest;
                        !inside.contains(&dest) || dest == header
                    })
            })
            .collect();
        if boundary.is_empty() {
            continue;
        }
        let mut common = boundary[0];
        for &block in &boundary[1..] {
            common = tree.nearest_common_dominator(common, block);
        }
        if calls
            .iter()
            .any(|&call| inside.contains(&call) && tree.dominates(call, common))
        {
            eligible.insert(l);
        }
    }
    eligible
}

/// Keep each loop contiguous, treating an inner loop as one outer member. Preserve the greedy
/// cyclic order within every scope. When a completed inner loop can fall through to a remaining
/// member, put that member next; a block only when it could not fall into the member that follows
/// otherwise. Building scopes inside out prevents early exits from splitting a loop into several
/// distant chains.
/// The weight with which `source` can fall into `target`.
fn fall(falls: &HashMap<(BlockId, BlockId), f64>, source: BlockId, target: BlockId) -> f64 {
    falls.get(&(source, target)).copied().unwrap_or(0.0)
}

/// Move the members behind a loop's closing member to a better place.
///
/// Compaction appends the members left over once no member falls into another, and the end of a
/// loop's order is where its ring closes: the member that falls into the first one, a latch into
/// its header, should be last. Members behind it sit between the two, and no rotation lets the
/// one fall into the other. Moved as they are to the boundary where the cyclic order keeps the
/// most fall-through weight, typically behind a member that cannot fall through at all, they let
/// rotation put the latch on top.
///
/// The members go only where nothing falls through now, and an inner loop among them keeps its
/// place: breaking a fall-through to make room, or moving a nested loop, trades a layout chosen
/// for its own reasons for the latch's one branch.
fn close_ring(
    a: &Analysis,
    result: &mut Vec<BlockId>,
    boundaries: &mut [usize],
    fallthrough_in: &HashMap<BlockId, Vec<(BlockId, f64)>>,
    scope: LoopId,
) {
    if boundaries.len() < 3 {
        return;
    }
    let first = result[0];
    let mut falls: HashMap<(BlockId, BlockId), f64> = HashMap::default();
    let members: HashSet<BlockId> = result.iter().copied().collect();
    for &block in result.iter() {
        for &(source, weight) in fallthrough_in.get(&block).map(Vec::as_slice).unwrap_or(&[]) {
            if members.contains(&source) {
                *falls.entry((source, block)).or_insert(0.0) += weight;
            }
        }
    }

    // The last member end that falls into the first member.
    let Some(closing) = (0..boundaries.len() - 1)
        .rev()
        .find(|&index| fall(&falls, result[boundaries[index] - 1], first) != 0.0)
    else {
        return;
    };
    let end = boundaries[closing];
    let latch = result[end - 1];
    let segment: Vec<BlockId> = result[end..].to_vec();
    if fall(&falls, latch, segment[0]) != 0.0 {
        return;
    }
    // An inner loop behind the latch keeps its place, laid out for itself.
    if segment
        .iter()
        .any(|block| a.loops.node_to_loop.get(block) != Some(&scope))
    {
        return;
    }
    // Taking the segment out lets the latch fall into the first member.
    let last = *segment.last().expect("a member behind the latch");
    let removed = fall(&falls, latch, first) - fall(&falls, last, first);
    let mut best: Option<usize> = None;
    let mut best_gain = 0.0;
    for &boundary in &boundaries[..closing] {
        let (before, after) = (result[boundary - 1], result[boundary]);
        if fall(&falls, before, after) != 0.0 {
            continue;
        }
        let gain = removed + fall(&falls, before, segment[0]) + fall(&falls, last, after);
        if gain > best_gain {
            best = Some(boundary);
            best_gain = gain;
        }
    }
    let Some(best) = best else {
        return;
    };
    let lengths: Vec<usize> = boundaries
        .iter()
        .scan(0, |start, &boundary| {
            let length = boundary - *start;
            *start = boundary;
            Some(length)
        })
        .collect();
    let moved = &lengths[closing + 1..];
    let index = boundaries
        .iter()
        .position(|&boundary| boundary == best)
        .expect("a boundary");
    let order: Vec<usize> = lengths[..=index]
        .iter()
        .chain(moved)
        .chain(&lengths[index + 1..=closing])
        .copied()
        .collect();
    let mut reordered = result[..best].to_vec();
    reordered.extend_from_slice(&segment);
    reordered.extend_from_slice(&result[best..end]);
    *result = reordered;
    let mut total = 0;
    for (position, length) in order.into_iter().enumerate() {
        total += length;
        boundaries[position] = total;
    }
}

fn compact_loops(
    cx: &Context,
    a: &Analysis,
    placed: Vec<BlockId>,
    recursive: &HashSet<BlockId>,
) -> Vec<BlockId> {
    // Greedy placement has already put exceptionally cold arms at the end. Pulling them back
    // into a loop can separate its entry from its hot body and make every entry jump over a
    // path almost never executed. Keep that suffix out of rotation, then attach each arm after
    // the hot members of its own loop. Restrict this to innermost loops with a call on every
    // completed iteration. Loop headers, even when forwarded, stay with their scopes.
    let mut headers: HashSet<BlockId> = HashSet::default();
    for &l in a.loops.node_to_loop.values() {
        let header = a.loops.header(l);
        headers.insert(a.forward.get(&header).copied().unwrap_or(header));
    }
    let mut cut = placed.len();
    let entry_frequency = a.scaled_weight(placed[0]);
    while cut > 1 {
        let block = placed[cut - 1];
        let l = a.loop_of(block);
        if a.parent(l).is_none()
            || headers.contains(&block)
            || a.scaled_weight(block) >= entry_frequency * COLD
        {
            break;
        }
        cut -= 1;
    }
    let candidates: HashSet<LoopId> = placed[cut..].iter().map(|&b| a.loop_of(b)).collect();
    let mut eligible = called_loop_iterations(cx, a, &placed, candidates);
    for &block in recursive {
        for l in a.ancestors(Some(a.loop_of(block))) {
            eligible.remove(&l);
        }
    }
    let mut end = placed.len();
    while end > cut && eligible.contains(&a.loop_of(placed[end - 1])) {
        end -= 1;
    }
    let cut = end;
    let cold: Vec<BlockId> = placed[cut..].to_vec();
    let placed: Vec<BlockId> = placed[..cut].to_vec();
    let greedy_next: HashMap<BlockId, BlockId> = placed.windows(2).map(|w| (w[0], w[1])).collect();
    let greedy_prev: HashMap<BlockId, BlockId> = placed.windows(2).map(|w| (w[1], w[0])).collect();
    let mut fallthrough_in: HashMap<BlockId, Vec<(BlockId, f64)>> = HashMap::default();
    for &block in &placed {
        for index in 0..cx.block(block).outgoing().len() {
            if can_fall_through(cx, block, index) {
                let target = a.target(cx, block, index);
                fallthrough_in
                    .entry(target)
                    .or_default()
                    .push((block, a.edge_weight(block, index)));
            }
        }
    }
    let mut members: OrderedMap<LoopId, OrderedSet<Mem>> = OrderedMap::new();
    for &block in &placed {
        let mut scope = a.loop_of(block);
        let mut member = Mem::Block(block);
        loop {
            members
                .get_or_insert_with(scope, OrderedSet::new)
                .insert(member);
            match a.parent(scope) {
                None => break,
                Some(parent) => {
                    member = Mem::Loop(scope);
                    scope = parent;
                }
            }
        }
    }
    let mut scopes: Vec<LoopId> = members.keys().collect();
    scopes.sort_by_key(|&l| std::cmp::Reverse(a.depth(l)));
    let mut orders: HashMap<LoopId, Vec<BlockId>> = HashMap::default();
    for scope in scopes {
        let mut pending = members[&scope].clone();
        let heads: HashMap<BlockId, Mem> = pending
            .iter()
            .map(|member| match member {
                Mem::Loop(l) => (orders[&l][0], member),
                Mem::Block(b) => (b, member),
            })
            .collect();
        let mut result: Vec<BlockId> = Vec::new();
        let mut boundaries: Vec<usize> = Vec::new();
        let mut chosen: Option<Mem> = None;
        while !pending.is_empty() {
            let member = chosen.unwrap_or_else(|| pending.iter().next().expect("a pending member"));
            pending.remove(&member);
            chosen = None;
            match member {
                Mem::Block(block) => {
                    result.push(block);
                    boundaries.push(result.len());
                    chosen = fallthrough_member(cx, a, block, &pending, &heads, &greedy_prev);
                }
                Mem::Loop(l) => {
                    result.extend_from_slice(&orders[&l]);
                    boundaries.push(result.len());
                    let tail = *result.last().expect("a member");
                    let mut best_frequency = -1.0;
                    for index in 0..cx.block(tail).outgoing().len() {
                        let target = a.target(cx, tail, index);
                        let candidate = heads.get(&target).copied();
                        let frequency = a.edge_frequency(tail, index);
                        let previous = greedy_prev.get(&target).copied();
                        if let Some(candidate) = candidate
                            && pending.contains(&candidate)
                            && can_fall_through(cx, tail, index)
                            && frequency > best_frequency
                            // The block greedy placement put in front of the target keeps
                            // falling into it where it does so more often.
                            && (previous == Some(tail)
                                || fall_frequency(cx, a, previous, target) <= frequency)
                        {
                            chosen = Some(candidate);
                            best_frequency = frequency;
                        }
                    }
                }
            }
        }
        // A loop around a call of the function itself is entered once per call: its entries are
        // as frequent as its iterations, whatever the estimates say, and it keeps the greedy
        // cut, which enters it and leaves it by falling through.
        if a.parent(scope).is_some()
            && !result.contains(&placed[0])
            && result.iter().all(|b| !recursive.contains(b))
        {
            close_ring(a, &mut result, &mut boundaries, &fallthrough_in, scope);
            // Compaction can put an outlined arm after the selected exit. Prefer the cut that
            // restores the greedy fall-through exit at the end where the costs are equal.
            let inside: HashSet<BlockId> = result.iter().copied().collect();
            let mut cut = result.len();
            let mut best_frequency = -1.0;
            for &boundary in &boundaries {
                let tail = result[boundary - 1];
                let Some(&following) = greedy_next.get(&tail) else {
                    continue;
                };
                if inside.contains(&following) {
                    continue;
                }
                for index in 0..cx.block(tail).outgoing().len() {
                    let frequency = a.edge_frequency(tail, index);
                    if a.target(cx, tail, index) == following
                        && can_fall_through(cx, tail, index)
                        && frequency > best_frequency
                    {
                        cut = boundary;
                        best_frequency = frequency;
                    }
                }
            }
            result = rotate_loop(
                cx,
                a,
                &result,
                &boundaries,
                cut,
                &fallthrough_in,
                &greedy_next,
            );
        }
        orders.insert(scope, result);
    }
    let root = a.loops.root;
    if cold.is_empty() {
        return orders.remove(&root).expect("the root order");
    }
    let mut cold_loops: OrderedMap<LoopId, Vec<BlockId>> = OrderedMap::new();
    for &block in &cold {
        cold_loops
            .get_or_insert_with(a.loop_of(block), Vec::new)
            .push(block);
    }
    let mut last: HashMap<LoopId, BlockId> = HashMap::default();
    for &block in &orders[&root] {
        let mut scope = a.loop_of(block);
        while a.parent(scope).is_some() {
            if cold_loops.contains_key(&scope) {
                last.insert(scope, block);
            }
            scope = a.parent(scope).unwrap();
        }
    }
    let mut after: HashMap<BlockId, Vec<BlockId>> = HashMap::default();
    let mut cold_scopes: Vec<LoopId> = cold_loops.keys().collect();
    cold_scopes.sort_by_key(|&l| std::cmp::Reverse(a.depth(l)));
    for scope in cold_scopes {
        after
            .entry(last[&scope])
            .or_default()
            .extend_from_slice(&cold_loops[&scope]);
    }
    let mut result = Vec::new();
    for &block in &orders[&root] {
        result.push(block);
        if let Some(blocks) = after.get(&block) {
            result.extend_from_slice(blocks);
        }
    }
    result
}

// ---- rewriting

fn keep_forwarded_probes(
    cx: &mut Context,
    function: &MIFunction,
    forward: &HashMap<BlockId, BlockId>,
) {
    // Visit in the order in which forwarding_blocks collected the jumps.
    for i in 0..function.blocks(cx).len() {
        let block = function.blocks(cx)[i];
        if cx.block(block).properties.pseudo_probes.0.is_empty() || !forward.contains_key(&block) {
            continue;
        }
        let mut target = block;
        while forward.contains_key(&target) {
            let dest = cx.edge(cx.block(target).outgoing()[0]).dest;
            if cx.block(dest).incoming().len() != 1 {
                break;
            }
            target = dest;
        }
        if forward.contains_key(&target) {
            target = block;
            while forward.contains_key(&target) && cx.block(target).incoming().len() == 1 {
                let source = cx.edge(cx.block(target).incoming()[0]).source;
                if cx.block(source).outgoing().len() != 1 {
                    break;
                }
                target = source;
            }
        }
        if !forward.contains_key(&target) {
            crate::mir::pseudo_probe::append_block_probes(cx, target, block);
        }
    }
}

fn rewrite_forwarded_edges(
    cx: &mut Context,
    function: &MIFunction,
    forward: &HashMap<BlockId, BlockId>,
) {
    // Resolve argument substitutions once per jump block, from the end of each chain backwards.
    // Each list expresses the final target's inputs in terms of this block's arguments or
    // definitions that dominate it.
    let mut values: HashMap<BlockId, Vec<ValueId>> = HashMap::default();
    let mut starts: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|b| forward.contains_key(b))
        .collect();
    starts.dedup();
    for start in starts {
        let mut path = Vec::new();
        let mut block = start;
        while forward.contains_key(&block) && !values.contains_key(&block) {
            path.push(block);
            block = cx.edge(cx.block(block).outgoing()[0]).dest;
        }
        for &block in path.iter().rev() {
            let outgoing = cx.block(block).outgoing()[0];
            let dest = cx.edge(outgoing).dest;
            let mut arguments: Vec<ValueId> = cx
                .edge(outgoing)
                .operands()
                .iter()
                .map(|&operand| forwarded_value(cx, value_of_operand(cx, operand), block))
                .collect();
            if let Some(known) = values.get(&dest) {
                arguments = known
                    .iter()
                    .map(|&value| match cx.value(value).owner {
                        ValueProducer::Block(owner) if owner == dest => {
                            arguments[cx.value(value).number]
                        }
                        _ => value,
                    })
                    .collect();
            }
            values.insert(block, arguments);
        }
    }
    for block in function.blocks(cx).to_vec() {
        if forward.contains_key(&block) {
            continue;
        }
        for edge in cx.block(block).outgoing().to_vec() {
            let dest = cx.edge(edge).dest;
            if !forward.contains_key(&dest) {
                continue;
            }
            let arguments: Vec<ValueId> = values[&dest]
                .iter()
                .map(|&value| match cx.value(value).owner {
                    ValueProducer::Block(owner) if owner == dest => {
                        value_of_operand(cx, cx.edge(edge).operands()[cx.value(value).number])
                    }
                    _ => value,
                })
                .collect();
            cx.set_edge_destination(edge, forward[&dest], Some(&arguments));
        }
    }
}

fn remove_blocks(cx: &mut Context, blocks: &[BlockId]) -> Result<(), String> {
    // Disconnect all uses first, including cycles among unreachable blocks.
    for &block in blocks {
        for edge in cx.block(block).outgoing().to_vec() {
            cx.remove_edge(edge);
        }
        for &operation in cx.block(block).operations().to_vec().iter() {
            for operand in cx.operation(operation).operands().to_vec() {
                cx.set_operand(operand, None);
            }
        }
    }
    // By region, out of each with one pass over its blocks.
    let mut regions: HashMap<crate::ir::RegionId, HashSet<BlockId>> = HashMap::default();
    for &block in blocks {
        if !cx.block(block).incoming().is_empty() {
            return Err("layout_blocks: a removed block is still entered".into());
        }
        for operation in cx.block(block).operations().to_vec() {
            cx.invalidate_operation(operation);
        }
        regions
            .entry(cx.block(block).parent)
            .or_default()
            .insert(block);
    }
    for (region, blocks) in regions {
        cx.remove_blocks(region, &blocks);
    }
    Ok(())
}

/// Whether `block` emits nothing but its branch and what decides it.
fn only_tests(cx: &Context, block: BlockId) -> bool {
    let emitted = cx
        .block(block)
        .operations()
        .iter()
        .filter(|&&op| !shape_of(cx, op).is_some_and(|shape| shape.no_code))
        .count();
    emitted == 2
}

/// The register whose bits `block`'s conditional branch tests with a mask (`TEST reg, imm`), for
/// the test chains of `LayoutTies::Ladders`; None otherwise (Python `x86_tested_value`).
fn tested_value(cx: &Context, block: BlockId) -> Option<ValueId> {
    let terminator = cx.block(block).terminator()?;
    if opcode_of(cx, terminator) != Some(JCC_1) {
        return None;
    }
    let producer = owner_of(cx, operand_value(cx, terminator, 0))?;
    match opcode_of(cx, producer) {
        Some(TEST8ri | TEST16ri | TEST32ri | TEST64ri32) => Some(operand_value(cx, producer, 0)),
        _ => None,
    }
}

/// Whether `operation` is a direct call of the function `name`.
fn calls_itself(cx: &Context, name: &[u8], operation: OperationId) -> bool {
    match opcode_of(cx, operation) {
        Some(opcode) if opcode == CALL64pcrel32 || opcode == CALL64pcrel32_INVOKE => {}
        _ => return false,
    }
    matches!(
        property(cx, operation, "dst"),
        Some(PropValue::Address(address))
            if matches!(&address.target, AddressTarget::Symbol(symbol) if *symbol == name)
    )
}

struct Item(f64, usize, BlockId);

impl PartialEq for Item {
    fn eq(&self, other: &Self) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}
impl Eq for Item {}
impl PartialOrd for Item {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for Item {
    /// Reversed: the heap pops the least `(weight, found)` first.
    fn cmp(&self, other: &Self) -> Ordering {
        cmp_f64(other.0, self.0).then(other.1.cmp(&self.1))
    }
}

/// Rewrite forwarding edges and put blocks in emission order in place. `policy.loop_alignment` is
/// the target's preferred alignment in bytes for the blocks of hot loops that are mostly entered
/// by a jump; 1 aligns nothing. Loops around calls of the function itself are not rotated.
pub fn layout_blocks(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
) -> Result<(), String> {
    if !function.properties.contains(&FunctionProperty::Scheduled)
        || !function
            .properties
            .contains(&FunctionProperty::RegistersAssigned)
    {
        return Err("layout_blocks needs a scheduled function with registers assigned".into());
    }
    if function
        .properties
        .contains(&FunctionProperty::BlocksLayouted)
    {
        return Ok(());
    }
    let entry = function.entry(cx).expect("an entry block");
    let exit_block = function.exit(cx).expect("an exit block");
    let forward = forwarding_blocks(cx, function);

    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    estimate_zero_back_edges(cx, function, &loops, &forward);
    let branches = mir_branch_probabilities(cx, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &branches);
    let a = Analysis {
        loops,
        branches,
        frequencies,
        forward,
    };

    let mut order = postorder([entry], |b| cx.successors_iter(b));
    order.reverse();
    let position: HashMap<BlockId, usize> =
        order.iter().enumerate().map(|(i, &b)| (b, i)).collect();
    let blocks: Vec<BlockId> = order
        .iter()
        .copied()
        .filter(|&b| b != exit_block && !a.forward.contains_key(&b))
        .collect();

    let successors = |block: BlockId, fallthrough_only: bool| -> Vec<BlockId> {
        let mut result = Vec::new();
        for index in 0..cx.block(block).outgoing().len() {
            if fallthrough_only && !can_fall_through(cx, block, index) {
                continue;
            }
            let target = a.target(cx, block, index);
            if target != exit_block {
                result.push(target);
            }
        }
        result
    };

    // Step 2: the edges between placed blocks, with frequencies and penalties.
    let mut edges: Vec<Edge> = Vec::new();
    for &block in &blocks {
        for index in 0..cx.block(block).outgoing().len() {
            if !can_fall_through(cx, block, index) {
                continue;
            }
            let target = a.target(cx, block, index);
            // A self loop can never fall through; the entry has no predecessors, but a
            // forwarded edge must not make one either.
            if target == exit_block || target == block || target == entry {
                continue;
            }
            let frequency = a.edge_weight(block, index);
            let mut exit_penalty = 0.0;
            if a.depth(a.loop_of(block)) > a.depth(a.loop_of(target)) {
                exit_penalty = -(a.scaled_weight(block) - frequency);
            }
            edges.push(Edge {
                source: block,
                target,
                index,
                frequency,
                exit_penalty,
                hottest_in: false,
            });
        }
    }

    let mut hottest: HashMap<BlockId, usize> = HashMap::default();
    for (i, edge) in edges.iter().enumerate() {
        // Build loop chains before attaching their preheaders. An entry edge must not steal a
        // header's fall-through from its own latch, even when many heuristic loop exits make
        // the latch look colder.
        if a.depth(a.loop_of(edge.source)) < a.depth(a.loop_of(edge.target)) {
            continue;
        }
        // Python's `not a > b`, which a NaN frequency passes.
        #[allow(clippy::neg_cmp_op_on_partial_ord)]
        match hottest.get(&edge.target) {
            Some(&best) if !(edge.frequency > edges[best].frequency) => {}
            _ => {
                hottest.insert(edge.target, i);
            }
        }
    }
    for &i in hottest.values() {
        edges[i].hottest_in = true;
    }

    let mut incoming: HashMap<BlockId, Vec<usize>> = HashMap::default();
    let mut outgoing: HashMap<BlockId, Vec<usize>> = HashMap::default();
    for (i, edge) in edges.iter().enumerate() {
        incoming.entry(edge.target).or_default().push(i);
        outgoing.entry(edge.source).or_default().push(i);
    }
    let odds = join_odds(cx, function, &blocks, &a, &|block| successors(block, false));
    let (preferred, rejected) =
        diamond_constraints(cx, &edges, &incoming, &a, &odds, policy.layout_ties);
    let mut active: Vec<usize> = Vec::new();
    for (i, edge) in edges.iter().enumerate() {
        let pair = (edge.source, edge.target);
        if !rejected.contains(&pair)
            && (preferred.contains(&pair)
                || preserves_join_order(cx, i, &edges, &incoming, &outgoing, &position, &a, &odds))
        {
            active.push(i);
        }
    }

    // Most frequent first. On a tie, the edge from the earlier block, and of a conditional
    // branch the later edge, which is the one not taken: a branch keeps the sense it was
    // selected with unless frequencies say otherwise. With `LayoutTies::Taken` the earlier edge,
    // the IR branch's true target, as LLVM's selectBestSuccessor() keeps the first successor.
    // With `LayoutTies::Ladders` an edge to a block that only tests the value the source's branch
    // tests, the next step of an else-if ladder, first.
    let ties = policy.layout_ties;
    let sense: i64 = if matches!(ties, LayoutTies::Taken | LayoutTies::TakenDiamonds) {
        1
    } else {
        -1
    };
    let mut chained: HashSet<(BlockId, usize)> = HashSet::default();
    if ties == LayoutTies::Ladders {
        let tested: HashMap<BlockId, Option<ValueId>> = blocks
            .iter()
            .map(|&block| (block, tested_value(cx, block)))
            .collect();
        for &i in &active {
            let edge = &edges[i];
            if let Some(Some(value)) = tested.get(&edge.source)
                && tested.get(&edge.target) == Some(&Some(*value))
                && only_tests(cx, edge.target)
            {
                chained.insert((edge.source, edge.index));
            }
        }
    }
    let by_frequency = |x: &Edge, y: &Edge| {
        cmp_f64(-x.frequency, -y.frequency)
            .then(position[&x.source].cmp(&position[&y.source]))
            .then(
                (!chained.contains(&(x.source, x.index)))
                    .cmp(&!chained.contains(&(y.source, y.index))),
            )
            .then((sense * x.index as i64).cmp(&(sense * y.index as i64)))
    };
    active.sort_by(|&x, &y| by_frequency(&edges[x], &edges[y]));

    // Step 3: link.
    let mut next_block: HashMap<BlockId, BlockId> = HashMap::default();
    let mut prev_block: HashMap<BlockId, BlockId> = HashMap::default();
    fn is_free(
        edge: &Edge,
        next: &HashMap<BlockId, BlockId>,
        prev: &HashMap<BlockId, BlockId>,
    ) -> bool {
        !next.contains_key(&edge.source) && !prev.contains_key(&edge.target)
    }

    // Run 1: jumps, each block's most frequent incoming edge.
    for &i in &active {
        let edge = &edges[i];
        if edge.hottest_in
            && cx.block(edge.source).outgoing().len() == 1
            && is_free(edge, &next_block, &prev_block)
        {
            next_block.insert(edge.source, edge.target);
            prev_block.insert(edge.target, edge.source);
        }
    }

    // Run 2: loop exits, hottest loop first, one per loop.
    let mut has_exit: HashSet<LoopId> = HashSet::default();
    // Loops around a call of the function itself keep the greedy cut (step 6), which needs the
    // latch's exit.
    let mut called: HashSet<LoopId> = HashSet::default();
    for &block in &blocks {
        if cx
            .block(block)
            .operations()
            .iter()
            .any(|&o| calls_itself(cx, &function.name, o))
        {
            called.extend(a.ancestors(Some(a.loop_of(block))));
        }
    }
    let all_successors = |block: BlockId| successors(block, false);
    let mut exits: Vec<usize> = active
        .iter()
        .copied()
        .filter(|&i| edges[i].exit_penalty < 0.0)
        .collect();
    exits.sort_by(|&x, &y| {
        cmp_f64(edges[x].exit_penalty, edges[y].exit_penalty)
            .then(by_frequency(&edges[x], &edges[y]))
    });
    for i in exits {
        let edge = &edges[i];
        if !is_free(edge, &next_block, &prev_block) {
            continue;
        }
        let source_loop = a.loop_of(edge.source);
        if has_exit.contains(&source_loop) {
            continue;
        }
        // A latch the header branches to keeps its slot for the back edge: rotation lets the loop
        // fall out of the latch anyway, by cutting the ring in front of the header, and if the
        // header's other successor is the better fall-through, the latch belongs above the
        // header. Loops that are not rotated keep the exit.
        if !called.contains(&source_loop)
            && latch_wants_top(&a, edge.source, source_loop, &all_successors)
        {
            continue;
        }
        next_block.insert(edge.source, edge.target);
        prev_block.insert(edge.target, edge.source);
        // Every loop the edge leaves has its exit now.
        let staying: HashSet<LoopId> = a
            .ancestors(Some(a.loop_of(edge.target)))
            .into_iter()
            .collect();
        for l in a.ancestors(Some(source_loop)) {
            if staying.contains(&l) {
                break;
            }
            has_exit.insert(l);
        }
    }

    // Run 3: everything else. A header's edge that would close its loop into a ring waits while
    // the header has another successor in the loop (`header_waits()`).
    let mut waiting: Vec<usize> = Vec::new();
    for &i in &active {
        let edge = &edges[i];
        if !is_free(edge, &next_block, &prev_block) {
            continue;
        }
        if header_waits(&a, edge, &next_block, &all_successors) {
            waiting.push(i);
        } else {
            next_block.insert(edge.source, edge.target);
            prev_block.insert(edge.target, edge.source);
        }
    }
    for i in waiting {
        let edge = &edges[i];
        if is_free(edge, &next_block, &prev_block) {
            next_block.insert(edge.source, edge.target);
            prev_block.insert(edge.target, edge.source);
        }
    }

    // Step 4: place, following the links from the entry.
    let mut placed: Vec<BlockId> = Vec::new();
    let mut visited: HashSet<BlockId> = HashSet::default();
    // Chains some placed block branches to, hottest head first, then in the order they were
    // found.
    let mut worklist: BinaryHeap<Item> = BinaryHeap::new();
    let mut found = 0usize;
    let mut chain_heads: HashMap<BlockId, BlockId> = HashMap::default();
    let mut current = Some(entry);
    while let Some(block) = current {
        if !visited.insert(block) {
            return Err("layout_blocks: a block was placed twice".into());
        }
        placed.push(block);

        // Remember the chain every successor belongs to, by its first block.
        for successor in successors(block, false) {
            if visited.contains(&successor) {
                continue;
            }
            let mut head = successor;
            let mut path: Vec<BlockId> = Vec::new();
            while prev_block.contains_key(&head)
                && !visited.contains(&head)
                && !chain_heads.contains_key(&head)
            {
                path.push(head);
                let before = prev_block[&head];
                if before == successor {
                    // A ring: cut it in front of where the walk entered it.
                    next_block.remove(&before);
                    prev_block.remove(&head);
                    break;
                }
                head = before;
            }
            head = chain_heads.get(&head).copied().unwrap_or(head);
            // Once a ring is cut its head stays fixed. The only later links attach a head to a
            // placed block and immediately visit that head, so a cached head then simply tells
            // us the chain is being placed.
            for &member in &path {
                chain_heads.insert(member, head);
            }
            chain_heads.insert(successor, head);
            if !visited.contains(&head) {
                found += 1;
                worklist.push(Item(-a.scaled_weight(head), found, head));
            }
        }

        if let Some(&following) = next_block.get(&block) {
            current = Some(following);
            continue;
        }

        // End of a chain: the most frequent successor that starts one, or a loop header behind
        // its own latch (`latch_yields()`).
        let mut best: Option<BlockId> = None;
        let mut best_frequency = -1.0;
        for successor in successors(block, true) {
            if visited.contains(&successor) {
                continue;
            }
            if prev_block.contains_key(&successor)
                && !latch_yields(
                    cx,
                    &a,
                    block,
                    successor,
                    &prev_block,
                    &next_block,
                    &visited,
                    &called,
                )
            {
                continue;
            }
            let frequency = a.scaled_weight(successor);
            if frequency > best_frequency {
                best = Some(successor);
                best_frequency = frequency;
            }
        }
        if let Some(best) = best {
            if let Some(latch) = prev_block.get(&best).copied() {
                next_block.remove(&latch);
            }
            next_block.insert(block, best);
            prev_block.insert(best, block);
            current = Some(best);
            continue;
        }

        current = None;
        while let Some(Item(_, _, candidate)) = worklist.pop() {
            if !visited.contains(&candidate) {
                current = Some(candidate);
                break;
            }
        }
    }

    if placed.len() != blocks.len() {
        return Err("layout_blocks: placement missed a block".into());
    }
    let name = function.name.clone();
    let recursive: HashSet<BlockId> = placed
        .iter()
        .copied()
        .filter(|&block| {
            cx.block(block)
                .operations()
                .iter()
                .any(|&o| calls_itself(cx, &name, o))
        })
        .collect();
    let placed = compact_loops(cx, &a, placed, &recursive);
    keep_forwarded_probes(cx, function, &a.forward);
    rewrite_forwarded_edges(cx, function, &a.forward);
    // Each edge that took over a forwarded block's edge reads `arbitrary` bits of its own.
    crate::x86::regalloc::support::localize_unallocated_arbitrary(cx, function);
    let retained: HashSet<BlockId> = placed.iter().copied().chain([exit_block]).collect();
    let removed: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|b| !retained.contains(b))
        .collect();
    remove_blocks(cx, &removed)?;
    let mut final_order = placed.clone();
    final_order.push(exit_block);
    cx.reorder_blocks(function.body, final_order);
    align_loop_blocks(
        cx,
        function,
        &placed,
        &a,
        policy.loop_alignment,
        policy.small_loop_alignment,
        policy.line_runs,
        policy.line_run_rounds,
    );
    function.properties.insert(FunctionProperty::BlocksLayouted);
    Ok(())
}
