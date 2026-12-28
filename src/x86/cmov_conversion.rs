//! Turn cmov groups in innermost loops into branches where that pays (Python
//! `x86/cmov_conversion.py` and `x86/latency.py`): a port of LLVM's X86CmovConversion to SSA x86
//! MIR with block arguments.
//!
//! A group is every CMOV of a block that reads one EFLAGS value, all with the same condition or
//! its negation, when nothing else reads those flags. The group becomes a branch on that
//! condition, through an empty block on either side, to a new block whose arguments replace the
//! CMOV results. Everything in the block that depends on a CMOV result moves behind the branch.

use crate::bytes::{ByteStrExt, ByteString};
use crate::graph::loops::{LoopId, LoopInfo, Member};
use crate::hash::{HashMap, HashSet};
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId, ValueProducer};
use crate::mir::state::{is_arbitrary, join_states};
use crate::mir::{BlockProperties, Context, MIFunction, OperationProperties, Type};
use crate::x86::access::{operand_value, owner_of};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::gen_tables::folds::{instruction_latency as table_latency, is_latency_scalar_move};
use crate::x86::instructions::*;
use crate::x86::operands::{CondCode, PropValue};
use crate::x86::registers::{R_EFLAGS, sub_32bit};

const MISPREDICTION_PENALTY: i32 = 14;
const LOAD_LATENCY: i32 = 5;
/// LLVM's x86-cmov-converter-threshold: the least gain, in cycles, over two iterations.
const GAIN_CYCLE_THRESHOLD: i32 = 4;
/// Iterations of the loop whose critical path is estimated.
const ITERATIONS: usize = 2;
/// What a load whose address a CMOV of the loop chose adds to the critical path while the CMOV
/// stays: an L2 hit instead of an L1 one.
const CHASED_LOAD_LATENCY: i32 = 9;

// Approximate instruction latencies (Python `x86/latency.py`), from the opcode-keyed tables
// Python generates (`x86/llvmtables/instruction_groups.py`).

/// Cycles from the operation's inputs to its results.
pub(crate) fn instruction_latency(cx: &Context, operation: OperationId) -> i32 {
    let Some(opcode) = opcode_of(cx, operation) else {
        return 0;
    };
    if cx.has_trait(operation, &Trait::NoCode) {
        return 0;
    }
    let loads = opcode.info().has_trait(traits::MAY_LOAD);
    if is_latency_scalar_move(opcode) && loads {
        // A plain load, or a load with extension.
        return LOAD_LATENCY;
    }
    // The hand-defined guarded DIV pseudos keep the native DIV estimate.
    let latency = if GUARDED_DIVISIONS.contains(&opcode) {
        25
    } else {
        table_latency(opcode).unwrap_or(1)
    };
    latency + if loads { LOAD_LATENCY } else { 0 }
}

// The operand positions of a CMOV.

struct Positions {
    flags: usize,
    false_value: usize,
    true_value: usize,
}

fn positions() -> Positions {
    let mut positions = Positions {
        flags: 0,
        false_value: 0,
        true_value: 0,
    };
    for spec in CMOV64rr.info().operands() {
        if let OperandSpec::ReadRegister {
            name,
            operand,
            constraint,
        } = *spec
        {
            match name {
                "src1" => positions.false_value = usize::from(operand),
                "src2" => positions.true_value = usize::from(operand),
                _ if matches!(constraint, Constraint::Register(r) if r == R_EFLAGS) => {
                    positions.flags = usize::from(operand)
                }
                _ => {}
            }
        }
    }
    positions
}

fn is_cmov(opcode: Option<Opcode>) -> bool {
    matches!(opcode, Some(CMOV16rr | CMOV32rr | CMOV64rr))
}

fn condition(cx: &Context, cmov: OperationId) -> CondCode {
    match property(cx, cmov, "cond") {
        Some(PropValue::Cond(cond)) => *cond,
        _ => CondCode::OVERFLOW,
    }
}

fn negated(condition: CondCode) -> CondCode {
    CondCode(condition.0 ^ CondCode::NEGATED)
}

fn is_state(cx: &Context, value: ValueId) -> bool {
    matches!(cx.value(value).ty, Type::State | Type::AntiDependency)
}

struct Group {
    block: BlockId,
    flags: ValueId,
    /// In an order where a CMOV comes after the CMOVs of the group it reads.
    cmovs: Vec<OperationId>,
    /// The share of executions in which the branch on the first member's condition is taken,
    /// from the select's own `!prof` weights; none without them.
    taken: Option<f64>,
}

/// `operations` with each after the ones of the list it reads.
fn block_order(cx: &Context, operations: &[OperationId]) -> Vec<OperationId> {
    let members: HashSet<OperationId> = operations.iter().copied().collect();
    let mut order = Vec::new();
    let mut done: HashSet<OperationId> = HashSet::default();
    for &root in operations {
        if done.contains(&root) {
            continue;
        }
        let mut stack: Vec<(OperationId, bool)> = vec![(root, false)];
        while let Some((operation, expanded)) = stack.pop() {
            if expanded {
                order.push(operation);
                continue;
            }
            if !done.insert(operation) {
                continue;
            }
            stack.push((operation, true));
            for &operand in cx.operation(operation).operands() {
                if let Some(value) = cx.operand(operand).value
                    && let Some(owner) = owner_of(cx, value)
                    && members.contains(&owner)
                    && !done.contains(&owner)
                {
                    stack.push((owner, false));
                }
            }
        }
    }
    order
}

/// Whether a use of 32-bit `value` reads the whole register, relying on the CMOV having
/// zero-extended it.
fn reads_upper_bits(cx: &Context, value: ValueId) -> bool {
    for &use_ in cx.value(value).uses() {
        let OperandOwner::Operation(owner) = cx.operand(use_).owner else {
            return true;
        };
        let number = cx.operand(use_).number();
        let constraint = cx
            .properties::<OperationProperties>(owner)
            .and_then(|p| p.operand_constraints.get(number));
        match constraint {
            Some(Some(Type::Class(class))) if class.subregister.is_none() => return true,
            Some(Some(Type::Register(fixed))) if fixed.subregister.is_none() => return true,
            _ => {}
        }
    }
    false
}

/// Whether `value` was written as a 32-bit register, clearing the rest.
fn zero_extended(cx: &Context, value: ValueId) -> bool {
    owner_of(cx, value).is_some()
        && matches!(&cx.value(value).ty, Type::Class(c) if c.subregister == Some(sub_32bit))
}

fn group_supported(cx: &Context, flags: ValueId, cmovs: &[OperationId], p: &Positions) -> bool {
    if cmovs.iter().any(|&cmov| {
        cx.properties::<OperationProperties>(cmov)
            .is_some_and(|properties| crate::x86::operands::unpredictable(properties.fields()))
    }) {
        // The source said the condition follows no pattern: a branch on it would be
        // mispredicted half the time (LLVM skips these too).
        return false;
    }
    let first = condition(cx, cmovs[0]);
    if cmovs.iter().any(|&c| {
        let cond = condition(cx, c);
        cond != first && cond != negated(first)
    }) {
        return false;
    }
    let members: HashSet<OperationId> = cmovs.iter().copied().collect();
    if cx.value(flags).uses().iter().any(
        |&u| !matches!(cx.operand(u).owner, OperandOwner::Operation(o) if members.contains(&o)),
    ) {
        // Other readers would keep the flags live across the new branch.
        return false;
    }
    for &cmov in cmovs {
        let opcode = opcode_of(cx, cmov);
        if opcode == Some(CMOV16rr) {
            // The upper bits come from the tied first source; a branch would take them from
            // whichever source it picks.
            return false;
        }
        if opcode == Some(CMOV32rr)
            && reads_upper_bits(cx, cx.operation(cmov).results()[0])
            && !(zero_extended(cx, operand_value(cx, cmov, p.false_value))
                && zero_extended(cx, operand_value(cx, cmov, p.true_value)))
        {
            // LLVM declines these too (SUBREG_TO_REG users).
            return false;
        }
    }
    true
}

/// The block's operations that read a CMOV result, directly or not, and its terminator: they move
/// behind the branch.
fn dependent_operations(cx: &Context, group: &Group) -> HashSet<OperationId> {
    let block = group.block;
    let terminator = *cx.block(block).operations().last().expect("a terminator");
    let mut moved: HashSet<OperationId> = [terminator].into_iter().collect();
    let mut pending: Vec<OperationId> = group.cmovs.clone();
    let members: HashSet<OperationId> = group.cmovs.iter().copied().collect();
    while let Some(operation) = pending.pop() {
        for &result in cx.operation(operation).results() {
            for &use_ in cx.value(result).uses() {
                let OperandOwner::Operation(user) = cx.operand(use_).owner else {
                    continue;
                };
                if cx.operation(user).block == Some(block)
                    && !moved.contains(&user)
                    && !members.contains(&user)
                {
                    moved.insert(user);
                    pending.push(user);
                }
            }
        }
    }
    moved
}

fn collect_groups(cx: &Context, blocks: &[BlockId], p: &Positions) -> Vec<Group> {
    let mut groups = Vec::new();
    for &block in blocks {
        let mut order: Vec<ValueId> = Vec::new();
        let mut by_flags: HashMap<ValueId, Vec<OperationId>> = HashMap::default();
        for &operation in cx.block(block).operations() {
            if is_cmov(opcode_of(cx, operation)) {
                let flags = operand_value(cx, operation, p.flags);
                by_flags
                    .entry(flags)
                    .or_insert_with(|| {
                        order.push(flags);
                        Vec::new()
                    })
                    .push(operation);
            }
        }
        for flags in order {
            let cmovs = &by_flags[&flags];
            if !group_supported(cx, flags, cmovs, p) {
                continue;
            }
            let mut group = Group {
                block,
                flags,
                cmovs: block_order(cx, cmovs),
                taken: None,
            };
            if let Some((probabilities, true)) = group_probabilities(cx, &group) {
                let (taken, not_taken) = (f64::from(probabilities[0]), f64::from(probabilities[1]));
                group.taken = Some(taken / (taken + not_taken));
            }
            let moved = dependent_operations(cx, &group);
            if group.cmovs.iter().any(|&cmov| {
                [p.false_value, p.true_value].iter().any(|&index| {
                    owner_of(cx, operand_value(cx, cmov, index)).is_some_and(|o| moved.contains(&o))
                })
            }) {
                // Direct CMOV chains resolve to the inputs on each side. An intervening
                // operation instead needs the merged result, so its value cannot be passed into
                // that same merge.
                continue;
            }
            groups.push(group);
        }
    }
    groups
}

/// A converted CMOV's input depth: without a profile, one side predicted 75% of the time, the
/// other 25%, whichever way round gives more; with one, the sides weighed by how often each is
/// taken (`true_share` for the second source, the one moved in).
fn optimized_cmov_depth(true_depth: i32, false_depth: i32, true_share: Option<f64>) -> i32 {
    if let Some(share) = true_share {
        return (share * f64::from(true_depth) + (1.0 - share) * f64::from(false_depth)).ceil()
            as i32;
    }
    let ceil = |x: i32| -((-x).div_euclid(4));
    ceil(true_depth * 3 + false_depth).max(ceil(false_depth * 3 + true_depth))
}

/// How often `cmov` of `group` moves in its second source, by the group's profile; none without
/// one.
fn true_share(cx: &Context, group: &Group, cmov: OperationId) -> Option<f64> {
    let taken = group.taken?;
    Some(if condition(cx, cmov) == condition(cx, group.cmovs[0]) {
        taken
    } else {
        1.0 - taken
    })
}

/// The share of executions the branch is assumed mispredicted: a quarter without a profile, as
/// LLVM assumes; with one, those that go the rarer way, what a predictor that only learned the
/// bias would miss.
fn misprediction_share(group: &Group) -> f64 {
    match group.taken {
        None => 0.25,
        Some(taken) => taken.min(1.0 - taken),
    }
}

/// Critical path depths, as is and with the candidate groups converted.
#[derive(Default)]
struct Depths {
    operations: HashMap<OperationId, (i32, i32)>,
    arguments: HashMap<ValueId, (i32, i32)>,
    /// The values that depend on a candidate CMOV's result, of this iteration or the one before.
    chosen: HashSet<ValueId>,
}

impl Depths {
    fn value(&self, cx: &Context, value: ValueId) -> (i32, i32) {
        if is_state(cx, value) {
            // Memory order is not a latency.
            return (0, 0);
        }
        match cx.value(value).owner {
            ValueProducer::Operation(o) => self.operations.get(&o).copied().unwrap_or((0, 0)),
            ValueProducer::Block(_) => self.arguments.get(&value).copied().unwrap_or((0, 0)),
        }
    }
}

fn loop_blocks(info: &LoopInfo<BlockId>, id: LoopId) -> Vec<BlockId> {
    info.loops[id.0]
        .members
        .iter()
        .filter_map(|m| {
            if let Member::Node(n) = m {
                Some(*n)
            } else {
                None
            }
        })
        .collect()
}

/// The loop's blocks in an order where every edge inside the loop goes forward, but those back to
/// the header; None for an irreducible loop.
fn loop_block_order(cx: &Context, info: &LoopInfo<BlockId>, id: LoopId) -> Option<Vec<BlockId>> {
    let blocks = loop_blocks(info, id);
    let header = blocks[0];
    let members: HashSet<BlockId> = blocks.iter().copied().collect();
    let mut pending: HashMap<BlockId, usize> = blocks
        .iter()
        .map(|&b| {
            let count = cx
                .block(b)
                .incoming()
                .iter()
                .filter(|&&e| members.contains(&cx.edge(e).source) && b != header)
                .count();
            (b, count)
        })
        .collect();
    let mut order = Vec::new();
    let mut ready = vec![header];
    while let Some(block) = ready.pop() {
        order.push(block);
        for &edge in cx.block(block).outgoing() {
            let successor = cx.edge(edge).dest;
            if members.contains(&successor) && successor != header {
                let count = pending.get_mut(&successor).expect("a member");
                *count -= 1;
                if *count == 0 {
                    ready.push(successor);
                }
            }
        }
    }
    (order.len() == blocks.len()).then_some(order)
}

/// Depths of every operation over `ITERATIONS` iterations: each iteration's header arguments
/// arriving over a back edge see the previous iteration's values. Also the loop depth, as is and
/// optimized, after each iteration.
/// The operand indices of `operation`'s memory addresses.
fn address_operands(cx: &Context, operation: OperationId) -> Vec<usize> {
    let Some(properties) = cx.properties::<OperationProperties>(operation) else {
        return Vec::new();
    };
    properties
        .fields()
        .iter()
        .filter_map(|value| match value {
            PropValue::Mem(address) => Some([address.base, address.index]),
            _ => None,
        })
        .flatten()
        .filter_map(|index| usize::try_from(index).ok())
        .collect()
}

/// Whether `operation` loads from an address a CMOV chose.
fn chases(cx: &Context, operation: OperationId, chosen: &HashSet<ValueId>) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::MAY_LOAD))
        && address_operands(cx, operation).into_iter().any(|index| {
            cx.operand(cx.operation(operation).operands()[index])
                .value
                .is_some_and(|value| chosen.contains(&value))
        })
}

/// Depths of every operation over `ITERATIONS` iterations: each iteration's header arguments
/// arriving over a back edge see the previous iteration's values. A paired load also waits
/// for the previous iteration's store. Returns the loop depth, as
/// is and optimized, after each iteration. A load whose address a candidate CMOV chose adds
/// `chased_latency` to the depth as is.
fn compute_depths(
    cx: &Context,
    order: &[BlockId],
    groups: &[Group],
    p: &Positions,
    chased_latency: i32,
    carries: &HashMap<OperationId, OperationId>,
) -> (Vec<Depths>, Vec<(i32, i32)>) {
    let header = order[0];
    let in_loop: HashSet<BlockId> = order.iter().copied().collect();
    let cmovs: HashMap<OperationId, &Group> = groups
        .iter()
        .flat_map(|g| g.cmovs.iter().map(move |&c| (c, g)))
        .collect();
    let mut per_iteration: Vec<Depths> = Vec::new();
    let mut loop_depths = Vec::new();
    for iteration in 0..ITERATIONS {
        let mut depths = Depths::default();
        let mut maximum = (0, 0);
        for &block in order {
            for &argument in cx.block(block).arguments() {
                if is_state(cx, argument) {
                    continue;
                }
                let number = cx
                    .block(block)
                    .arguments()
                    .iter()
                    .position(|&a| a == argument)
                    .expect("an argument");
                let (mut depth, mut optimized) = (0, 0);
                for &edge in cx.block(block).incoming() {
                    if !in_loop.contains(&cx.edge(edge).source) {
                        continue;
                    }
                    let incoming = cx
                        .operand(cx.edge(edge).operands()[number])
                        .value
                        .expect("an edge value");
                    let (source, chosen) = if block == header {
                        if iteration > 0 {
                            let previous = &per_iteration[iteration - 1];
                            (
                                previous.value(cx, incoming),
                                previous.chosen.contains(&incoming),
                            )
                        } else {
                            ((0, 0), false)
                        }
                    } else {
                        (
                            depths.value(cx, incoming),
                            depths.chosen.contains(&incoming),
                        )
                    };
                    depth = depth.max(source.0);
                    optimized = optimized.max(source.1);
                    if chosen {
                        depths.chosen.insert(argument);
                    }
                }
                depths.arguments.insert(argument, (depth, optimized));
            }
            let operations = cx.block(block).operations().to_vec();
            for operation in block_order(cx, &operations) {
                let (mut depth, mut optimized) = (0, 0);
                for &operand in cx.operation(operation).operands() {
                    let source = depths.value(cx, cx.operand(operand).value.expect("a value"));
                    depth = depth.max(source.0);
                    if !cmovs.contains_key(&operation) {
                        optimized = optimized.max(source.1);
                    }
                }
                if let Some(&store) = carries.get(&operation)
                    && let Some(previous) = per_iteration.last()
                {
                    let source = previous.operations.get(&store).copied().unwrap_or_default();
                    depth = depth.max(source.0);
                    optimized = optimized.max(source.1);
                    if cx
                        .operation(store)
                        .results()
                        .iter()
                        .any(|v| previous.chosen.contains(v))
                    {
                        depths
                            .chosen
                            .extend(cx.operation(operation).results().iter().copied());
                    }
                }
                if let Some(&group) = cmovs.get(&operation) {
                    optimized = optimized_cmov_depth(
                        depths
                            .value(cx, operand_value(cx, operation, p.true_value))
                            .1,
                        depths
                            .value(cx, operand_value(cx, operation, p.false_value))
                            .1,
                        true_share(cx, group, operation),
                    );
                }
                let latency = instruction_latency(cx, operation);
                let chased = if chases(cx, operation, &depths.chosen) {
                    chased_latency
                } else {
                    0
                };
                if cmovs.contains_key(&operation)
                    || cx.operation(operation).operands().iter().any(|&operand| {
                        cx.operand(operand).value.is_some_and(|value| {
                            depths.chosen.contains(&value) && !is_state(cx, value)
                        })
                    })
                {
                    depths
                        .chosen
                        .extend(cx.operation(operation).results().iter().copied());
                }
                depths
                    .operations
                    .insert(operation, (depth + latency + chased, optimized + latency));
                maximum = (
                    maximum.0.max(depth + latency + chased),
                    maximum.1.max(optimized + latency),
                );
            }
        }
        per_iteration.push(depths);
        loop_depths.push(maximum);
    }
    (per_iteration, loop_depths)
}

/// LLVM's test where the critical path carries over from one iteration to the next: the gain over
/// two iterations reaches the threshold, takes an eighth of the loop's depth and grows by half as
/// much as the depth does. A loop whose gain stays the same from one iteration to the next is left
/// alone, unlike in LLVM: its iterations do not wait for each other, so the processor overlaps
/// them, and a shorter path inside one gains nothing to pay for the mispredictions with.
fn worth_converting_loop(loop_depths: &[(i32, i32)]) -> bool {
    let ((depth0, optimized0), (depth1, optimized1)) = (loop_depths[0], loop_depths[1]);
    let (diff0, diff1) = (depth0 - optimized0, depth1 - optimized1);
    if diff1 < GAIN_CYCLE_THRESHOLD || diff1 <= diff0 {
        return false;
    }
    (diff1 - diff0) * 2 >= depth1 - depth0 && diff1 * 8 >= depth1
}

/// A result only loaded from, as a tree search's next node: LLVM's guard against branches that
/// follow an unpredictable data structure.
fn feeds_load_address(cx: &Context, cmov: OperationId) -> bool {
    let uses = cx.value(cx.operation(cmov).results()[0]).uses();
    uses.len() == 1
        && matches!(cx.operand(uses[0]).owner, OperandOwner::Operation(o)
            if matches!(opcode_of(cx, o), Some(MOV64rm | MOV32rm)))
}

/// Each CMOV must gain what the branch's mispredictions cost, a quarter of the penalty without a
/// profile: its condition must be that much deeper than the value a branch would wait for.
fn worth_converting_group(cx: &Context, group: &Group, depths: &Depths, p: &Positions) -> bool {
    let misses = misprediction_share(group) * f64::from(MISPREDICTION_PENALTY);
    for &cmov in &group.cmovs {
        if feeds_load_address(cx, cmov) {
            return false;
        }
        let condition = depths.value(cx, operand_value(cx, cmov, p.flags)).0;
        let value = optimized_cmov_depth(
            depths.value(cx, operand_value(cx, cmov, p.true_value)).0,
            depths.value(cx, operand_value(cx, cmov, p.false_value)).0,
            true_share(cx, group, cmov),
        );
        if value > condition || f64::from(condition - value) < misses {
            return false;
        }
    }
    true
}

/// Whether `group` can still be converted after earlier conversions: its CMOVs and their flags
/// must be in one block that has not been split already.
fn still_convertible(cx: &Context, group: &mut Group, split: &HashSet<BlockId>) -> bool {
    let Some(block) = cx.operation(group.cmovs[0]).block else {
        return false;
    };
    if split.contains(&block)
        || group
            .cmovs
            .iter()
            .any(|&c| cx.operation(c).block != Some(block))
        || owner_of(cx, group.flags).is_none_or(|o| cx.operation(o).block != Some(block))
    {
        return false;
    }
    group.block = block;
    true
}

/// The labels of a function's blocks, kept up to date as the conversion adds blocks; it removes
/// none.
struct Labels {
    taken: HashSet<ByteString>,
    /// For each label asked for twice, the first number to try behind it: the ones before are
    /// taken.
    next: HashMap<ByteString, usize>,
}

impl Labels {
    fn new(cx: &Context, function: &MIFunction) -> Self {
        Self {
            taken: function
                .blocks(cx)
                .iter()
                .map(|&b| cx.block(b).label.clone())
                .collect(),
            next: HashMap::default(),
        }
    }

    /// `base`, or the first of `base.0`, `base.1`, ... that no block has.
    fn unique(&mut self, base: ByteString) -> ByteString {
        if self.taken.insert(base.clone()) {
            return base;
        }
        let counter = self.next.entry(base.clone()).or_insert(0);
        loop {
            let label = base.with_suffix(format_args!(".{counter}"));
            *counter += 1;
            if self.taken.insert(label.clone()) {
                return label;
            }
        }
    }
}

/// A new block of the function with the label `base`, made unique among its blocks.
fn new_block(
    cx: &mut Context,
    function: &MIFunction,
    labels: &mut Labels,
    base: ByteString,
    arguments: bool,
) -> BlockId {
    let label = labels.unique(base);
    let block = cx.add_block(function.body, label, BlockProperties::default());
    if arguments {
        cx.add_argument(block, Type::State);
    }
    block
}

fn move_to_end(cx: &mut Context, operation: OperationId, block: BlockId) {
    let index = cx.block(block).operations().len();
    cx.move_operation(operation, block, index);
}

fn move_to_start(cx: &mut Context, operation: OperationId, block: BlockId) {
    cx.move_operation(operation, block, 0);
}

/// Move pure operations that only the moved part reads behind the branch too, such as the
/// comparison of the terminator: its flags would otherwise have to live across the new branch.
fn sink_operands(cx: &mut Context, block: BlockId, merge: BlockId, keep: &HashSet<OperationId>) {
    let mut changed = true;
    while changed {
        changed = false;
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            let results = cx.operation(operation).results().to_vec();
            let values_state = results
                .iter()
                .copied()
                .chain(
                    cx.operation(operation)
                        .operands()
                        .iter()
                        .filter_map(|&o| cx.operand(o).value),
                )
                .any(|v| is_state(cx, v));
            if keep.contains(&operation)
                || cx.has_trait(operation, &Trait::Terminator)
                || results.is_empty()
                || values_state
                || results.iter().any(|&r| {
                    cx.value(r)
                        .uses()
                        .iter()
                        .any(|&u| match cx.operand(u).owner {
                            OperandOwner::Operation(o) => cx.operation(o).block == Some(block),
                            OperandOwner::Edge(e) => cx.edge(e).source == block,
                        })
                })
                || results.iter().all(|&r| cx.value(r).uses().is_empty())
            {
                continue;
            }
            move_to_start(cx, operation, merge);
            changed = true;
        }
    }
}

/// Whether `operation` computes values only, with no terminator and no state, and reads no flags,
/// which would have to live across the branch.
fn sinkable(cx: &Context, operation: OperationId) -> bool {
    let results = cx.operation(operation).results();
    !cx.has_trait(operation, &Trait::Terminator)
        && !results.is_empty()
        && !results
            .iter()
            .copied()
            .chain(
                cx.operation(operation)
                    .operands()
                    .iter()
                    .filter_map(|&o| cx.operand(o).value),
            )
            .any(|v| is_state(cx, v))
        && !cx
            .properties::<OperationProperties>(operation)
            .is_some_and(|p| {
                p.operand_constraints
                    .iter()
                    .any(|c| matches!(c, Some(Type::Register(f)) if f.register == R_EFLAGS))
            })
}

/// Move the pure operations of `block` that only `side` reads, for what it passes on, into
/// `side`: the work of one way of the branch.
fn sink_into_side(cx: &mut Context, block: BlockId, side: BlockId) {
    let mut changed = true;
    while changed {
        changed = false;
        for operation in cx.block(block).operations().to_vec().into_iter().rev() {
            let uses: Vec<_> = cx
                .operation(operation)
                .results()
                .iter()
                .flat_map(|&r| cx.value(r).uses().iter().copied())
                .collect();
            if uses.is_empty() || !sinkable(cx, operation) {
                continue;
            }
            if !uses.iter().all(|&u| match cx.operand(u).owner {
                OperandOwner::Edge(e) => cx.edge(e).source == side,
                OperandOwner::Operation(o) => cx.operation(o).block == Some(side),
            }) {
                continue;
            }
            move_to_start(cx, operation, side);
            changed = true;
        }
    }
}

/// The probabilities of the branch on the group's condition, taken first, from the select hints
/// of its CMOVs: the first member with the select's own weights, else the first with an estimate;
/// whether they are weights; none where no member has either.
fn group_probabilities(cx: &Context, group: &Group) -> Option<(Vec<u32>, bool)> {
    let first = condition(cx, group.cmovs[0]);
    let mut found = None;
    for &cmov in &group.cmovs {
        let Some(properties) = cx.properties::<OperationProperties>(cmov) else {
            continue;
        };
        let Some((Some(probabilities), profiled)) =
            crate::x86::operands::select_hints(properties.fields())
        else {
            continue;
        };
        let mut probabilities = probabilities.clone();
        if condition(cx, cmov) != first {
            probabilities.reverse();
        }
        if profiled {
            return Some((probabilities, true));
        }
        if found.is_none() {
            found = Some((probabilities, false));
        }
    }
    found
}

fn convert(
    cx: &mut Context,
    function: &MIFunction,
    labels: &mut Labels,
    group: &Group,
    p: &Positions,
) {
    let block = group.block;
    let cmovs = &group.cmovs;
    let condition_code = condition(cx, cmovs[0]);
    let moved = dependent_operations(cx, group);
    let name = cx.block(block).label.clone();
    // Placement split the critical edges already: both sides get a block.
    let true_block = new_block(cx, function, labels, name.with_suffix(".cmov.true"), false);
    let false_block = new_block(cx, function, labels, name.with_suffix(".cmov.false"), false);
    let merge = new_block(cx, function, labels, name.with_suffix(".cmov.end"), true);

    let mut results: Vec<ValueId> = Vec::new();
    for &cmov in cmovs {
        let Type::Class(class) = cx.value(cx.operation(cmov).results()[0]).ty.clone() else {
            panic!("a CMOV result in a register class")
        };
        let argument = cx.add_argument(
            merge,
            Type::Class(crate::mir::ClassConstraint::new(class.class)),
        );
        results.push(argument);
    }
    for operation in cx.block(block).operations().to_vec() {
        if moved.contains(&operation) {
            move_to_end(cx, operation, merge);
        }
    }
    crate::mir::move_successor_probabilities(cx, block, merge);
    for edge in cx.block(block).outgoing().to_vec() {
        cx.set_edge_source(edge, merge);
    }
    if let Some(table) = cx.block_properties_mut(block).take_jump_table() {
        cx.block_properties_mut(merge).jump_table = Some(table);
    }
    let keep: HashSet<OperationId> = cmovs.iter().copied().collect();
    sink_operands(cx, block, merge, &keep);

    // State that crosses the split: what stays in the block happens before the branch, so the
    // moved part continues from all of it. A read of the arbitrary state is ordered after nothing
    // and stays so.
    let mut boundary: Vec<crate::ir::OperandId> = Vec::new();
    for &operation in cx.block(merge).operations() {
        boundary.extend(cx.operation(operation).operands().iter().copied());
    }
    for &edge in cx.block(merge).outgoing() {
        boundary.extend(cx.edge(edge).operands().iter().copied());
    }
    let boundary: Vec<crate::ir::OperandId> = boundary
        .into_iter()
        .filter(|&o| {
            let value = cx.operand(o).value.expect("a value");
            is_state(cx, value)
                && !is_arbitrary(cx, value)
                && !owner_of(cx, value).is_some_and(|owner| moved.contains(&owner))
        })
        .collect();
    let states: Vec<ValueId> = boundary
        .iter()
        .map(|&o| cx.operand(o).value.expect("a value"))
        .collect();
    let fallback = cx.block(block).arguments()[0];
    let state = join_states(cx, block, &states, Some(fallback));
    let merge_state = cx.block(merge).arguments()[0];
    for use_ in boundary {
        cx.set_operand(use_, Some(merge_state));
    }

    // Taking the branch on `condition` picks what a CMOV on `condition` moves in. A CMOV of the
    // group reading another one's result reads that one's input on the same side.
    let mut taken: Vec<ValueId> = Vec::new();
    let mut fallthrough: Vec<ValueId> = Vec::new();
    let mut sides: HashMap<ValueId, (ValueId, ValueId)> = HashMap::default();
    for &cmov in cmovs {
        let mut true_value = operand_value(cx, cmov, p.true_value);
        let mut false_value = operand_value(cx, cmov, p.false_value);
        if condition(cx, cmov) != condition_code {
            std::mem::swap(&mut true_value, &mut false_value);
        }
        true_value = sides.get(&true_value).map_or(true_value, |s| s.0);
        false_value = sides.get(&false_value).map_or(false_value, |s| s.1);
        sides.insert(cx.operation(cmov).results()[0], (true_value, false_value));
        taken.push(true_value);
        fallthrough.push(false_value);
    }

    MachineBuilder::new(JCC_1, block)
        .cond("cond", condition_code)
        .reg("eflags", Input::Now(group.flags))
        .source_probabilities(group_probabilities(cx, group))
        .build(cx)
        .expect("a branch");
    cx.add_successor(block, true_block, &[]);
    cx.add_successor(block, false_block, &[]);
    MachineBuilder::new(JMP_1, true_block)
        .build(cx)
        .expect("a jump");
    let mut values = vec![state];
    values.extend(&taken);
    cx.add_successor(true_block, merge, &values);
    MachineBuilder::new(JMP_1, false_block)
        .build(cx)
        .expect("a jump");
    let mut values = vec![state];
    values.extend(&fallthrough);
    cx.add_successor(false_block, merge, &values);

    for (&cmov, &result) in cmovs.iter().zip(&results) {
        let old = cx.operation(cmov).results()[0];
        cx.replace_uses_with(old, Some(result));
        cx.copy_value_name(old, result);
    }
    for &cmov in cmovs.iter().rev() {
        cx.invalidate_operation(cmov);
    }
    sink_into_side(cx, block, true_block);
    sink_into_side(cx, block, false_block);
    // The new blocks follow the split one.
    let mut order: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|b| ![true_block, false_block, merge].contains(b))
        .collect();
    let position = order.iter().position(|&b| b == block).expect("the block") + 1;
    order.splice(position..position, [true_block, false_block, merge]);
    cx.reorder_blocks(function.body, order);
}

/// The groups of a block in the order of their operands: a group that reads another one's
/// results comes after it, so the earlier one's branch moves it behind itself, where it converts
/// in turn.
fn dependence_order(cx: &Context, groups: Vec<Group>) -> Vec<Group> {
    let mut position: HashMap<OperationId, usize> = HashMap::default();
    let mut seen = HashSet::default();
    for group in &groups {
        if seen.insert(group.block) {
            let operations = cx.block(group.block).operations().to_vec();
            for (index, operation) in block_order(cx, &operations).into_iter().enumerate() {
                position.insert(operation, index);
            }
        }
    }
    let mut groups = groups;
    groups.sort_by_key(|g| position[&g.cmovs[0]]);
    groups
}

fn innermost_loops(info: &LoopInfo<BlockId>) -> Vec<LoopId> {
    let mut loops = Vec::new();
    let mut pending = vec![info.root];
    while let Some(id) = pending.pop() {
        let inner: Vec<LoopId> = info.loops[id.0]
            .members
            .iter()
            .filter_map(|m| {
                if let Member::Loop(l) = m {
                    Some(*l)
                } else {
                    None
                }
            })
            .collect();
        if info.loops[id.0].depth > 0 && inner.is_empty() {
            loops.push(id);
        }
        pending.extend(inner);
    }
    loops
}

/// Convert profitable CMOV groups of innermost loops into branches.
pub fn x86_convert_cmovs(
    cx: &mut Context,
    function: &MIFunction,
    enabled: bool,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> bool {
    if !enabled {
        am.mark_all_analyses_preserved();
        return false;
    }
    let p = positions();
    let info = am.get_analysis((cx, function), crate::mir::analyses::loops);
    let mut chosen: Vec<Group> = Vec::new();
    let mut candidates: Vec<(LoopId, Vec<Group>)> = Vec::new();
    for id in innermost_loops(&info) {
        let blocks = loop_blocks(&info, id);
        let groups = collect_groups(cx, &blocks, &p);
        if !groups.is_empty() {
            candidates.push((id, groups));
        }
    }
    // Decide everything before changing the CFG that loop info describes.
    for (id, groups) in candidates {
        let dominators = am.get_analysis((cx, function), crate::mir::analyses::dominators);
        let Some(order) = loop_block_order(cx, &info, id) else {
            continue;
        };
        let carries = super::cmov_memory_carry::memory_carries(cx, &order, &dominators);
        let (_, loop_depths) =
            compute_depths(cx, &order, &groups, &p, CHASED_LOAD_LATENCY, &carries);
        if !worth_converting_loop(&loop_depths) {
            continue;
        }
        // Whether a group pays for its mispredictions is judged on L1 latencies: where the chase
        // decided, the loop test has said so already, and a comparison that goes either way at
        // random should keep its CMOV.
        let (per_iteration, _) = compute_depths(cx, &order, &groups, &p, 0, &carries);
        let last = per_iteration.last().expect("an iteration");
        for group in groups {
            if worth_converting_group(cx, &group, last, &p) {
                chosen.push(group);
            }
        }
    }
    let mut split: HashSet<BlockId> = HashSet::default();
    let mut labels: Option<Labels> = None;
    for mut group in dependence_order(cx, chosen) {
        if still_convertible(cx, &mut group, &split) {
            split.insert(group.block);
            let labels = labels.get_or_insert_with(|| Labels::new(cx, function));
            convert(cx, function, labels, &group, &p);
        }
    }
    if split.is_empty() {
        crate::mir::analyses::preserve_flow(am);
    }
    !split.is_empty()
}
