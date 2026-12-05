//! `x86_insert_vzeroupper` (Python `x86/vzeroupper.py`): `vzeroupper` in front of the calls,
//! returns and tail calls that some path reaches with a dirty YMM register, or on the edges into
//! a loop that writes none; at acyclic clean/dirty joins it can clean only the dirty paths.
use crate::hash::{HashMap, HashSet};

use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::demand_placement::{DemandPlacementIndex, PlacementBudget};
use crate::graph::loops::{LoopId, LoopInfo, compute_loopinfo};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::{Context, FunctionProperty, MIFunction, OperationProperties, Type};
use crate::x86::extension_analysis::{opcode_of, property};
use crate::x86::instructions::{
    AVX_SET0, AVX512_512_SET0, ControlFlow, VZEROALL, VZEROUPPER, VZEROUPPER_INTRINSIC, traits,
};
use crate::x86::operands::PropValue;
use crate::x86::regalloc::support::bounded_weight;
use crate::x86::registers::{CLS_VR256, CLS_VR256X, CLS_VR512, CLS_VR512_0_15};
use crate::x86::schedule::pressure::compute_liveness;

/// The classes of values that may have nonzero bits above the low 128: YMM registers, the 32 of
/// EVEX instructions among them, and ZMM registers.
const WIDE_CLASSES: [crate::x86::registers::RegisterClass; 4] =
    [CLS_VR256, CLS_VR256X, CLS_VR512, CLS_VR512_0_15];

/// Whether `value` may have a nonzero upper half: not a VEX instruction's XMM result serving as
/// a 256-bit value (`sub_xmm`), which zeroes it. An EVEX instruction's result has the class of
/// all 32 YMM registers; a ZMM value dirties the upper halves of the YMM register inside too.
fn is_ymm(cx: &Context, value: ValueId) -> bool {
    match &cx.value(value).ty {
        Type::Class(c) => WIDE_CLASSES.contains(&c.class) && c.subregister.is_none(),
        Type::Register(fixed) => {
            CLS_VR256X.contains(fixed.register) || CLS_VR512.contains(fixed.register)
        }
        _ => false,
    }
}

/// Whether `operation` writes the upper half of a YMM register with anything but zero (the
/// AVX_SET0 and AVX512_512_SET0 idioms zero the whole register).
fn dirties_ymm(cx: &Context, operation: OperationId) -> bool {
    if matches!(opcode_of(cx, operation), Some(AVX_SET0 | AVX512_512_SET0)) {
        return false;
    }
    cx.operation(operation)
        .results()
        .iter()
        .any(|&r| is_ymm(cx, r))
}

/// Calls, returns and tail calls, which want the upper halves clean. A call whose clobbers keep
/// the YMM registers is none.
fn clears_ymm(cx: &Context, operation: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        return false;
    };
    let info = opcode.info();
    if info.control_flow == ControlFlow::Exit {
        return true;
    }
    if !info.has_trait(traits::IS_CALL) {
        return false;
    }
    let Some(PropValue::Clobbers(clobbers)) = property(cx, operation, "clobbers") else {
        return false;
    };
    CLS_VR256.members().all(|r| clobbers.intersects(&r.units()))
}

/// Whether a call, return or tail call hands on a YMM value.
fn passes_ymm(cx: &Context, operation: OperationId) -> bool {
    let mut values: Vec<ValueId> = cx
        .operation(operation)
        .operands()
        .iter()
        .filter_map(|&o| cx.operand(o).value)
        .collect();
    if opcode_of(cx, operation).is_some_and(|o| o.info().control_flow == ControlFlow::Exit) {
        let block = cx.operation(operation).block.expect("a block");
        for &edge in cx.block(block).outgoing() {
            values.extend(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .filter_map(|&o| cx.operand(o).value),
            );
        }
    }
    values.iter().any(|&v| is_ymm(cx, v))
}

fn entry_dirty(cx: &Context, function: &MIFunction) -> bool {
    function
        .entry(cx)
        .is_some_and(|e| cx.block(e).arguments().iter().any(|&a| is_ymm(cx, a)))
}

/// The calls, returns, tail calls and `sites` that some path reaches dirty.
fn dirty_points(
    cx: &Context,
    function: &MIFunction,
    blocks: &[BlockId],
    sites: &HashSet<OperationId>,
) -> Vec<OperationId> {
    let mut dirty_out: HashMap<BlockId, bool> = blocks.iter().map(|&b| (b, false)).collect();
    let entry = function.entry(cx);
    let dirty_entry = entry_dirty(cx, function);
    let mut points: Vec<OperationId> = Vec::new();
    let mut changed = true;
    while changed {
        changed = false;
        points.clear();
        for &block in blocks {
            let mut dirty = (Some(block) == entry && dirty_entry)
                || cx
                    .block(block)
                    .incoming()
                    .iter()
                    .any(|&e| dirty_out.get(&cx.edge(e).source).copied().unwrap_or(false));
            for &operation in cx.block(block).operations() {
                if cleans_ymm(cx, operation) {
                    dirty = false;
                } else if sites.contains(&operation) || clears_ymm(cx, operation) {
                    if !sites.contains(&operation) && passes_ymm(cx, operation) {
                        dirty = dirties_ymm(cx, operation);
                        continue;
                    }
                    if dirty {
                        points.push(operation);
                    }
                    dirty = false;
                } else if dirties_ymm(cx, operation) {
                    dirty = true;
                }
            }
            if dirty && !dirty_out[&block] {
                dirty_out.insert(block, true);
                changed = true;
            }
        }
    }
    points
}

const CLEAN: u8 = 1;
const DIRTY: u8 = 2;

/// May-clean/may-dirty path facts, including planned cleanup sites.
fn dirty_states(
    cx: &Context,
    function: &MIFunction,
    blocks: &[BlockId],
    sites: &HashSet<OperationId>,
) -> HashMap<BlockId, u8> {
    let mut outgoing: HashMap<BlockId, u8> = blocks.iter().map(|&b| (b, 0)).collect();
    if blocks.is_empty() {
        return outgoing;
    }
    let entry = function.entry(cx);
    let initial = if entry_dirty(cx, function) {
        DIRTY
    } else {
        CLEAN
    };
    let mut changed = true;
    while changed {
        changed = false;
        for &block in blocks {
            let mut state = if Some(block) == entry { initial } else { 0 };
            for &e in cx.block(block).incoming() {
                state |= outgoing.get(&cx.edge(e).source).copied().unwrap_or(0);
            }
            if state == 0 {
                continue;
            }
            for &operation in cx.block(block).operations() {
                if cleans_ymm(cx, operation) || sites.contains(&operation) {
                    state = CLEAN;
                } else if clears_ymm(cx, operation) {
                    state = if passes_ymm(cx, operation) && dirties_ymm(cx, operation) {
                        DIRTY
                    } else {
                        CLEAN
                    };
                } else if dirties_ymm(cx, operation) {
                    state = DIRTY;
                }
            }
            let merged = outgoing[&block] | state;
            if merged != outgoing[&block] {
                outgoing.insert(block, merged);
                changed = true;
            }
        }
    }
    outgoing
}

fn block_frequencies(
    cx: &Context,
    function: &MIFunction,
    loops: &LoopInfo<BlockId>,
) -> crate::graph::block_frequency::BlockFrequencyInfo<BlockId> {
    compute_block_frequencies(loops, &mir_branch_probabilities(cx, function, loops))
}

fn loops_of(cx: &Context, function: &MIFunction) -> LoopInfo<BlockId> {
    let entry = function.entry(cx).expect("an entry block");
    compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    )
}

/// The operation `vzeroupper` goes in front of for a site: the start of a block inside the loop,
/// or the end of one leaving towards it. None where a YMM value is live there.
fn site(
    cx: &Context,
    block: BlockId,
    inside: bool,
    liveness: &crate::x86::schedule::pressure::Liveness,
) -> Option<OperationId> {
    let operations = cx.block(block).operations();
    if operations.is_empty() {
        return None;
    }
    let mut live: Vec<ValueId> = Vec::new();
    let operation;
    if inside {
        live.extend(cx.block(block).arguments().iter().copied());
        live.extend(liveness[&block].live_in.iter());
        operation = operations[0];
    } else {
        operation = *operations.last().unwrap();
        live.extend(liveness[&block].live_out.iter());
        live.extend(
            cx.operation(operation)
                .operands()
                .iter()
                .filter_map(|&o| cx.operand(o).value),
        );
        for &edge in cx.block(block).outgoing() {
            live.extend(
                cx.edge(edge)
                    .operands()
                    .iter()
                    .filter_map(|&o| cx.operand(o).value),
            );
        }
    }
    if live.iter().any(|&v| is_ymm(cx, v)) {
        None
    } else {
        Some(operation)
    }
}

/// Move cleanup of acyclic clean/dirty joins onto pure dirty edges.
fn join_entry_sites(
    cx: &Context,
    function: &MIFunction,
    blocks: &[BlockId],
    points: &[OperationId],
    sites: &HashSet<OperationId>,
) -> Vec<OperationId> {
    let block_of = |op: OperationId| cx.operation(op).block.expect("a block");
    if !points
        .iter()
        .any(|&p| !sites.contains(&p) && (2..=8).contains(&cx.block(block_of(p)).incoming().len()))
    {
        return Vec::new();
    }
    let loops = loops_of(cx, function);
    let frequencies = block_frequencies(cx, function, &loops);
    let states = dirty_states(cx, function, blocks, sites);
    let mut liveness: Option<crate::x86::schedule::pressure::Liveness> = None;
    let mut selected: Vec<OperationId> = Vec::new();
    let in_inner_loop = |b: BlockId| {
        loops
            .node_to_loop
            .get(&b)
            .is_some_and(|&l| loops.loops[l.0].parent.is_some())
    };
    for &point in points {
        let block = block_of(point);
        if sites.contains(&point) || in_inner_loop(block) {
            continue;
        }
        if !(2..=8).contains(&cx.block(block).incoming().len()) {
            continue;
        }
        let mut predecessors: Vec<BlockId> = Vec::new();
        for &e in cx.block(block).incoming() {
            let source = cx.edge(e).source;
            if !predecessors.contains(&source) {
                predecessors.push(source);
            }
        }
        if predecessors
            .iter()
            .any(|p| !matches!(states.get(p).copied().unwrap_or(0), CLEAN | DIRTY))
        {
            continue;
        }
        let dirty: Vec<BlockId> = predecessors
            .iter()
            .copied()
            .filter(|p| states[p] == DIRTY)
            .collect();
        if dirty.is_empty() || dirty.len() == predecessors.len() {
            continue;
        }
        if dirty
            .iter()
            .any(|&p| cx.block(p).outgoing().len() != 1 || in_inner_loop(p))
        {
            continue;
        }
        let operations = cx.block(block).operations();
        let index = operations
            .iter()
            .position(|&o| o == point)
            .expect("the point in its block");
        if operations[..index]
            .iter()
            .any(|&o| dirties_ymm(cx, o) || clears_ymm(cx, o) || sites.contains(&o))
        {
            continue;
        }
        let old_cost = bounded_weight(&frequencies, block);
        let new_cost = crate::graph::block_frequency::py_sum(
            dirty.iter().map(|&p| bounded_weight(&frequencies, p)),
        );
        // Python's `not a < b`, which a NaN cost passes.
        #[allow(clippy::neg_cmp_op_on_partial_ord)]
        if !(new_cost < old_cost * (1.0 - 1e-9)) {
            continue;
        }
        let liveness = liveness.get_or_insert_with(|| compute_liveness(cx, function));
        let placed: Vec<Option<OperationId>> = dirty
            .iter()
            .map(|&p| site(cx, p, false, liveness))
            .collect();
        if placed.iter().all(Option::is_some) {
            selected.extend(placed.into_iter().flatten());
        }
    }
    selected
}

fn scope_index(
    cx: &Context,
    loops: &LoopInfo<BlockId>,
    scope: LoopId,
) -> Option<DemandPlacementIndex<BlockId>> {
    let successors = |b: BlockId| cx.successors(b);
    if loops.loops[scope.0].parent.is_none() {
        return Some(DemandPlacementIndex::build(loops, successors, None));
    }
    let members: HashSet<BlockId> = loops.nodes_in(scope).into_iter().collect();
    let header = loops.header(scope);
    for &block in &members {
        if block != header
            && cx
                .block(block)
                .incoming()
                .iter()
                .any(|&e| !members.contains(&cx.edge(e).source))
        {
            return None;
        }
    }
    Some(DemandPlacementIndex::build(loops, successors, Some(scope)))
}

/// Each call reached dirty that is in a loop writing no YMM register is a demand of the
/// outermost such loop; sites go on the edges into the loop when no YMM value is live there and
/// they run less often than the calls.
fn loop_entry_sites(
    cx: &Context,
    function: &MIFunction,
    points: &[OperationId],
) -> Vec<OperationId> {
    let loops = loops_of(cx, function);
    let mut dirtying: HashSet<LoopId> = HashSet::default();
    for &block in function.blocks(cx) {
        if cx
            .block(block)
            .operations()
            .iter()
            .any(|&o| dirties_ymm(cx, o))
        {
            let mut loop_ = loops.node_to_loop.get(&block).copied();
            while let Some(l) = loop_ {
                if !dirtying.insert(l) {
                    break;
                }
                loop_ = loops.loops[l.0].parent;
            }
        }
    }
    let mut groups: Vec<((LoopId, LoopId), Vec<OperationId>)> = Vec::new();
    for &point in points {
        let block = cx.operation(point).block.expect("a block");
        let Some(mut loop_) = loops.node_to_loop.get(&block).copied() else {
            continue;
        };
        let mut inner = None;
        while loops.loops[loop_.0].parent.is_some() && !dirtying.contains(&loop_) {
            inner = Some(loop_);
            loop_ = loops.loops[loop_.0].parent.unwrap();
        }
        if let Some(inner) = inner {
            match groups.iter_mut().find(|(k, _)| *k == (loop_, inner)) {
                Some((_, calls)) => calls.push(point),
                None => groups.push(((loop_, inner), vec![point])),
            }
        }
    }
    if groups.is_empty() {
        return Vec::new();
    }
    let frequencies = block_frequencies(cx, function, &loops);
    let mut liveness: Option<crate::x86::schedule::pressure::Liveness> = None;
    let mut indices: HashMap<LoopId, Option<DemandPlacementIndex<BlockId>>> = HashMap::default();
    let mut budget = PlacementBudget::default();
    let mut sites: Vec<OperationId> = Vec::new();
    for ((scope, _), calls) in &groups {
        let index = indices
            .entry(*scope)
            .or_insert_with(|| scope_index(cx, &loops, *scope));
        let Some(index) = index else { continue };
        let Some(plan) = index.plan(
            calls
                .iter()
                .map(|&c| cx.operation(c).block.expect("a block")),
            &mut budget,
        ) else {
            continue;
        };
        let covered: HashSet<BlockId> = plan.covered.iter().copied().collect();
        let old_cost = crate::graph::block_frequency::py_sum(
            calls
                .iter()
                .map(|&c| bounded_weight(&frequencies, cx.operation(c).block.expect("a block"))),
        );
        let new_cost = crate::graph::block_frequency::py_sum(
            plan.sites.iter().map(|&s| bounded_weight(&frequencies, s)),
        );
        // Python's `not a < b`, which a NaN cost passes.
        #[allow(clippy::neg_cmp_op_on_partial_ord)]
        if !(new_cost < old_cost * (1.0 - 1e-9)) {
            continue;
        }
        let liveness = liveness.get_or_insert_with(|| compute_liveness(cx, function));
        let placed: Vec<Option<OperationId>> = plan
            .sites
            .iter()
            .map(|&s| site(cx, s, covered.contains(&s), liveness))
            .collect();
        if placed.iter().all(Option::is_some) {
            sites.extend(placed.into_iter().flatten());
        }
    }
    sites
}

/// The operations `vzeroupper` goes in front of.
fn vzeroupper_points(cx: &Context, function: &MIFunction) -> Vec<OperationId> {
    let blocks: Vec<BlockId> = function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&b| !cx.block(b).operations().is_empty())
        .collect();
    let mut points = dirty_points(cx, function, &blocks, &HashSet::default());
    if points.is_empty() {
        return points;
    }
    let mut sites: HashSet<OperationId> = loop_entry_sites(cx, function, &points)
        .into_iter()
        .collect();
    if !sites.is_empty() {
        points = dirty_points(cx, function, &blocks, &sites);
    }
    sites.extend(join_entry_sites(cx, function, &blocks, &points, &sites));
    if sites.is_empty() {
        points
    } else {
        dirty_points(cx, function, &blocks, &sites)
    }
}

/// Put a `VZEROUPPER` in front of each operation `vzeroupper_points` names. It goes without the
/// YMM results its description lists: it keeps the low halves, and nothing in a YMM register
/// class is live where it goes.
pub fn x86_insert_vzeroupper(cx: &mut Context, function: &mut MIFunction) -> Result<(), String> {
    if !function
        .properties
        .contains(&FunctionProperty::RegistersAssigned)
        || !function.properties.contains(&FunctionProperty::Scheduled)
    {
        return Err("x86_insert_vzeroupper needs registers_assigned and scheduled".into());
    }
    for point in vzeroupper_points(cx, function) {
        let block = cx.operation(point).block.expect("a block");
        let index = cx
            .block(block)
            .operations()
            .iter()
            .position(|&o| o == point)
            .expect("the point in its block");
        let name = crate::mir::x86_instructions::instruction_op(cx, VZEROUPPER);
        let op = cx.add_operation(block, name, OperationProperties::machine(VZEROUPPER));
        cx.move_operation(op, block, index);
    }
    Ok(())
}

/// Whether `operation` is a `vzeroupper` or `vzeroall`, inserted here or the program's own
/// (`x86/select/cache_state.rs`), whose YMM results are zero in their upper halves.
fn cleans_ymm(cx: &Context, operation: OperationId) -> bool {
    matches!(
        opcode_of(cx, operation),
        Some(VZEROUPPER | VZEROUPPER_INTRINSIC | VZEROALL)
    )
}
