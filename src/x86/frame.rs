//! `x86_layout_frame` (Python `x86/frame.py`, with `regalloc/stack_coloring.py` and
//! `regalloc/stack_lifetimes.py`; here `x86/stack_coloring.rs`).
//!
//! The shape of the stack frame: where each stack object goes, how large the frame is, which
//! callee-saved registers the prologue pushes, and in which block the frame is set up.
//! `x86_layout_frame` decides the offsets and the pushes; prologue/epilogue lowering emits the
//! instructions, setting the frame up in the block [`save_point`] chooses.

use crate::hash::{HashMap, HashSet};

use crate::graph::dominance::DominatorTree;
use crate::ir::{BlockId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::generic::GenericOp;
use crate::mir::{Context, FunctionProperty, MIFunction, StackModel, Type};
use crate::x86::access::{block_of, value_of_operand};
use crate::x86::callee_saves::{CalleeSave, SpillSlot, callee_saves, overlaps, saved_value};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::instructions::{
    ControlFlow, LEA32r, LEA64_32r, LEA64r, LIFETIME_END, LIFETIME_START, MOV64mr, MOV64rm, traits,
};
use crate::x86::policy::{FramePointerKind, X86Policy};
use crate::x86::regalloc::ordered::OrderedMap;
use crate::x86::regalloc::support::{assigned_register, bounded_weight, frame_setup};
use crate::x86::registers::{R_EFLAGS, R_RBP, R_RSP};
use crate::x86::schedule::pressure::compute_liveness;
use crate::x86::stack_coloring::{
    Coloring, LifetimeEvent, StackColor, color_lifetime_regions, color_stack_objects,
};
use crate::x86::stack_ssa::{StackReference, operation_stack_addresses, stack_addresses};

/// SysV requires rsp % 16 == 0 at a `call`. The call that entered us pushed the return address,
/// so on entry rsp % 16 == 8. A nonempty frame subtracts a size congruent to 8 modulo 16,
/// aligning rsp throughout the body.
pub const STACK_ALIGNMENT: i64 = 16;
const ENTRY_MISALIGNMENT: i64 = 8;
pub const PUSH_SIZE: i64 = 8;

/// Ordinary selected calls; tail jumps do not require a caller's frame, nor does inline assembly,
/// which only clobbers registers.
pub fn has_calls(cx: &Context, function: &MIFunction) -> bool {
    function.blocks(cx).iter().any(|&block| {
        cx.block(block).operations().iter().any(|&o| {
            opcode_of(cx, o).is_some_and(|opcode| opcode.info().has_trait(traits::IS_CALL))
        })
    })
}

/// The slots nothing but spills and reloads of whole general purpose registers access, in
/// first-use order (keys are indices into `stack_objects`).
pub(crate) fn spill_slots(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
) -> OrderedMap<usize, SpillSlot> {
    let mut slots: OrderedMap<usize, SpillSlot> = OrderedMap::new();
    let mut other: HashSet<usize> = HashSet::default();
    for reference in references {
        let address = reference
            .properties
            .address
            .as_ref()
            .expect("a stack address");
        let slot = reference.slot;
        let opcode = opcode_of(cx, reference.operation);
        let is_store = opcode == Some(MOV64mr) && reference.field == "dst";
        let is_load = opcode == Some(MOV64rm) && reference.field == "src";
        let object = &function.stack_objects[slot];
        if !(is_store || is_load)
            || object.size_bytes != 8
            || object.incoming_offset.is_some()
            || object.outgoing_offset.is_some()
            || address.offset != 0
            || reference.properties.index >= 0
        {
            other.insert(slot);
            continue;
        }
        let spill = slots.get_or_insert_with(slot, SpillSlot::default);
        if is_store {
            spill.stores.push(reference.operation);
        } else {
            spill.loads.push(reference.operation);
        }
    }
    slots
        .iter()
        .filter(|(slot, _)| !other.contains(slot))
        .map(|(&slot, spill)| (slot, spill.clone()))
        .collect()
}

/// The blocks that need the frame: those taking the frame-readiness state of FrameSetup, which
/// stack accesses and calls do, or addressing a stack object. None when something else holds on
/// to it.
fn frame_users(
    cx: &Context,
    references: &[StackReference],
    setup: OperationId,
) -> Option<Vec<BlockId>> {
    let mut blocks = Vec::new();
    for &use_ in cx.value(cx.operation(setup).results()[0]).uses() {
        match cx.operand(use_).owner {
            OperandOwner::Operation(owner) => blocks.push(block_of(cx, owner)),
            OperandOwner::Edge(_) => return None,
        }
    }
    blocks.extend(references.iter().map(|r| block_of(cx, r.operation)));
    Some(blocks)
}

/// The blocks flags live into, from the block that branched on them (doc/scheduling.md, "Flags
/// across an edge"). A frame set up at the top of one, or torn down in front of a jump to one,
/// adjusts the stack pointer with a LEA.
pub fn flags_live_into(cx: &Context, function: &MIFunction) -> HashSet<BlockId> {
    let liveness = compute_liveness(cx, function);
    function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&block| {
            cx.block(block)
                .arguments()
                .iter()
                .copied()
                .chain(liveness[&block].live_in.iter())
                .any(|value| assigned_register(cx, value) == Some(R_EFLAGS))
        })
        .collect()
}

/// The blocks `block` dominates, in function order.
pub fn dominated(
    cx: &Context,
    function: &MIFunction,
    dominators: &DominatorTree<BlockId>,
    block: BlockId,
) -> Vec<BlockId> {
    function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&other| dominators.is_reachable(other) && dominators.dominates(block, other))
        .collect()
}

/// Where to set the frame up instead of the entry, or None for the entry.
///
/// The nearest block dominating every user of the frame, moved out of any loop it is in, if it
/// runs less often than the entry: a path that needs no frame, such as the base case of a
/// recursion, then does without. Every edge leaving the blocks it dominates towards another block
/// has to be a plain jump, which critical edge splitting provides, to take the teardown. The block
/// also has to be one where the `pushes` fit.
pub fn save_point(
    cx: &Context,
    function: &MIFunction,
    setup: OperationId,
    pushes: &[CalleeSave],
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Option<BlockId> {
    let references = stack_addresses(cx, function).expect("stack addresses");
    let users = frame_users(cx, &references, setup)?;
    let entry = function.entry(cx).expect("an entry block");
    if users.is_empty() {
        return None;
    }
    let dominators = analysis.get_analysis((cx, function), crate::mir::analyses::dominators);
    if !users.iter().all(|&block| dominators.is_reachable(block)) {
        return None;
    }
    let mut save = users[0];
    for &block in &users[1..] {
        save = dominators.nearest_common_dominator(save, block);
    }
    let loops = analysis.get_analysis((cx, function), crate::mir::analyses::loops);
    let mut loop_id = loops.node_to_loop[&save];
    while loops.loops[loop_id.0].parent.is_some() {
        let header = loops.header(loop_id);
        save = dominators.immediate_dominator(header)?;
        loop_id = loops.node_to_loop[&save];
    }
    if save == entry {
        return None;
    }
    let frequencies = analysis.get_analysis((cx, function), crate::mir::analyses::frequencies);
    if bounded_weight(&frequencies, save) >= bounded_weight(&frequencies, entry) {
        return None;
    }
    let exit = function.exit(cx).expect("an exit block");
    let region = dominated(cx, function, &dominators, save);
    for &block in &region {
        for &edge in cx.block(block).outgoing() {
            let dest = cx.edge(edge).dest;
            if dest == exit || dominators.dominates(save, dest) {
                continue;
            }
            let terminator = cx.block(block).terminator().expect("a terminator");
            let is_jump = opcode_of(cx, terminator)
                .is_some_and(|opcode| opcode.info().control_flow == ControlFlow::Jump);
            let carries_state = cx
                .edge(edge)
                .operands()
                .iter()
                .any(|&o| cx.value(value_of_operand(cx, o)).ty == Type::State);
            if cx.block(block).outgoing().len() != 1 || !is_jump || !carries_state {
                return None;
            }
        }
    }
    if !pushes.is_empty() && !pushes_fit(cx, function, save, &region, pushes) {
        return None;
    }
    Some(save)
}

/// Whether each register still holds its caller's value at the top of `save`, where it is pushed,
/// and whether popping it where control leaves the blocks `save` dominates overwrites nothing but
/// that value, which the successor must receive as an edge operand for the pop to replace.
fn pushes_fit(
    cx: &Context,
    function: &MIFunction,
    save: BlockId,
    region: &[BlockId],
    pushes: &[CalleeSave],
) -> bool {
    let liveness = compute_liveness(cx, function);
    let within: HashSet<BlockId> = region.iter().copied().collect();
    let exit = function.exit(cx).expect("an exit block");
    let at_top: Vec<_> = cx
        .block(save)
        .arguments()
        .iter()
        .copied()
        .chain(liveness[&save].live_in.iter())
        .collect();
    for push in pushes {
        if saved_value(cx, push, at_top.iter().copied()).is_none() {
            return false;
        }
        for &block in region {
            for &edge in cx.block(block).outgoing() {
                let dest = cx.edge(edge).dest;
                if within.contains(&dest) || dest == exit {
                    continue;
                }
                let arriving = &liveness[&dest].live_in;
                for value in liveness[&block].live_out.iter() {
                    if overlaps(cx, value, push.register)
                        && (!push.values.contains(&value) || arriving.contains(value))
                    {
                        return false;
                    }
                }
            }
        }
    }
    true
}

/// The callee-saved registers the prologue pushes, in push order.
///
/// Those whose slot only ever holds the caller's value, as long as the allocator's stores run at
/// least as often as frame setup. A push costs about what the store it replaces costs: smaller
/// encodings alone do not justify executing saves on additional paths for speed. For size,
/// charge only short paths that return around the stores (see [`unsaved_returns`]).
fn pushes(
    cx: &mut Context,
    function: &MIFunction,
    policy: &X86Policy,
    references: &[StackReference],
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Vec<CalleeSave> {
    let frame_pointer = policy.decide_frame_pointer(cx, function) == FramePointerKind::All;
    let slots = spill_slots(cx, function, references);
    let saves: Vec<CalleeSave> = callee_saves(cx, function, &slots)
        .into_iter()
        .filter(|save| !(frame_pointer && save.register == R_RBP))
        .collect();
    if saves.is_empty() {
        return Vec::new();
    }
    let setup_state = frame_setup(cx, function);
    let setup = crate::x86::access::owner_of(cx, setup_state).expect("an operation result");
    let at = setup_block(cx, function, policy, setup, &saves, analysis);
    if policy.size_push_share.is_some_and(|share| share >= 1.0) {
        return saves;
    }
    let frequencies = analysis.get_analysis((cx, function), crate::mir::analyses::frequencies);
    let setup_weight = bounded_weight(&frequencies, at);
    if let Some(share) = policy.size_push_share {
        let loops = analysis.get_analysis((cx, function), crate::mir::analyses::loops);
        let branches =
            analysis.get_analysis((cx, function), crate::mir::analyses::branch_probabilities);
        let exit = function.exit(cx).expect("an exit block");
        return saves
            .into_iter()
            .filter(|save| {
                let stored = slots[&save.slot]
                    .stores
                    .iter()
                    .map(|&store| block_of(cx, store))
                    .collect();
                unsaved_returns(cx, exit, at, stored, &frequencies, &branches, &loops)
                    <= share * setup_weight
            })
            .collect();
    }
    saves
        .into_iter()
        .filter(|save| {
            crate::graph::block_frequency::py_sum(
                slots[&save.slot]
                    .stores
                    .iter()
                    .map(|&store| bounded_weight(&frequencies, block_of(cx, store))),
            ) >= setup_weight
        })
        .collect()
}

/// Flow from setup to the exit without a store or a loop entered along the way.
/// A shared return counts only the incoming weight that bypassed the stores.
/// Test the innermost loop at each block, including non-header entries into
/// irreducible loops. Loops already around setup do not stop the walk.
fn unsaved_returns(
    cx: &Context,
    exit: BlockId,
    setup: BlockId,
    mut stops: HashSet<BlockId>,
    frequencies: &crate::graph::block_frequency::BlockFrequencyInfo<BlockId>,
    branches: &crate::graph::block_frequency::BranchProbabilityInfo<BlockId>,
    loops: &crate::graph::loops::LoopInfo<BlockId>,
) -> f64 {
    let mut around = HashSet::default();
    let mut current = Some(loops.node_to_loop[&setup]);
    while let Some(id) = current {
        around.insert(id);
        current = loops.loops[id.0].parent;
    }
    let mut order = Vec::new();
    let mut seen = HashSet::default();
    seen.insert(setup);
    let mut stack = vec![(setup, 0)];
    while let Some((block, index)) = stack.pop() {
        let outs = cx.block(block).outgoing();
        if index < outs.len() && !stops.contains(&block) {
            stack.push((block, index + 1));
            let successor = cx.edge(outs[index]).dest;
            if successor != exit && seen.insert(successor) {
                if !around.contains(&loops.node_to_loop[&successor]) {
                    stops.insert(successor);
                }
                stack.push((successor, 0));
            }
        } else {
            order.push(block);
        }
    }
    let mut flow = HashMap::default();
    flow.insert(setup, bounded_weight(frequencies, setup));
    let mut total = 0.0;
    for block in order.into_iter().rev() {
        if stops.contains(&block) {
            continue;
        }
        let inflow = flow
            .get(&block)
            .copied()
            .unwrap_or(0.0)
            .min(bounded_weight(frequencies, block));
        if inflow <= 0.0 {
            continue;
        }
        for (index, &edge) in cx.block(block).outgoing().iter().enumerate() {
            let probability = branches.probabilities[&block][index];
            if probability == 0.0 {
                continue;
            }
            let share = inflow * probability;
            let dest = cx.edge(edge).dest;
            if dest == exit {
                total += share;
            } else {
                *flow.entry(dest).or_default() += share;
            }
        }
    }
    total
}

fn align_up(value: i64, alignment: i64) -> i64 {
    (value + alignment - 1) & !(alignment - 1)
}

fn lifetime_events(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
    objects: &[usize],
    pushed: &HashSet<usize>,
) -> HashMap<usize, HashMap<OperationId, LifetimeEvent>> {
    let mut events: HashMap<usize, HashMap<OperationId, LifetimeEvent>> = objects
        .iter()
        .copied()
        .filter(|&slot| {
            let object = &function.stack_objects[slot];
            object.lifetime_scoped
                && object.model == StackModel::Opaque
                && !pushed.contains(&slot)
                && object.pushed.is_none()
                && object.incoming_offset.is_none()
                && object.outgoing_offset.is_none()
                && object.size_bytes > 0
        })
        .map(|slot| (slot, HashMap::default()))
        .collect();
    if events.len() < 2 {
        return HashMap::default();
    }
    for reference in references {
        let properties = &reference.properties;
        let address = properties.address.as_ref().expect("a stack address");
        let slot = reference.slot;
        if !events.contains_key(&slot) {
            continue;
        }
        let opcode = opcode_of(cx, reference.operation).expect("an x86 instruction");
        let mut event = LifetimeEvent::Access;
        if opcode == LIFETIME_START || opcode == LIFETIME_END {
            if address.offset != 0
                || properties.base != -1
                || properties.index != -1
                || properties.segment.is_some()
            {
                events.remove(&slot);
                continue;
            }
            event = if opcode == LIFETIME_START {
                LifetimeEvent::Start
            } else {
                LifetimeEvent::End
            };
        } else if matches!(opcode, LEA64r | LEA32r | LEA64_32r) {
            // Computing the address does not access the storage. Selection checked explicit
            // accesses against the ordered source markers.
            continue;
        }
        events
            .get_mut(&slot)
            .expect("a candidate")
            .insert(reference.operation, event);
    }
    events
}

/// The lowest offset in `holes` that fits `size` bytes at `alignment`, taken out of them, or None.
fn take_hole(holes: &mut Vec<(i64, i64)>, size: i64, alignment: i64) -> Option<i64> {
    for index in 0..holes.len() {
        let (start, end) = holes[index];
        let offset = align_up(start, alignment);
        if offset + size > end {
            continue;
        }
        let rest: Vec<(i64, i64)> = [(start, offset), (offset + size, end)]
            .into_iter()
            .filter(|hole| hole.0 < hole.1)
            .collect();
        holes.splice(index..index + 1, rest);
        return Some(offset);
    }
    None
}

/// What gets an offset of its own: a stack color, shared by its members, or an uncolored object.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
enum Unit {
    Color(usize),
    Object(usize),
}

/// `units` in allocation order, starting at the bottom of the frame: the most frequently accessed
/// bytes first, nearest the stack pointer, so that their accesses get 8-bit displacements, or
/// last, nearest the frame pointer, when `from_top` says that stack objects are addressed from it.
/// Accesses count with the frequency of their block. Ties keep the order of `units`, first
/// reference first.
fn by_density(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
    units: Vec<Unit>,
    colors: &Coloring,
    from_top: bool,
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Vec<Unit> {
    if units.len() < 2 {
        return units;
    }
    let frequencies = analysis.get_analysis((cx, function), crate::mir::analyses::frequencies);
    let position: HashMap<Unit, usize> = units.iter().enumerate().map(|(i, &u)| (u, i)).collect();
    let mut weights = vec![0.0f64; units.len()];
    for reference in references {
        let unit = match colors.of.get(&reference.slot) {
            Some(&color) => Unit::Color(color),
            None => Unit::Object(reference.slot),
        };
        if let Some(&i) = position.get(&unit) {
            weights[i] += bounded_weight(&frequencies, block_of(cx, reference.operation));
        }
    }
    let sign = if from_top { 1.0 } else { -1.0 };
    let size = |unit: Unit| match unit {
        Unit::Color(c) => colors.colors[c].size_bytes,
        Unit::Object(o) => function.stack_objects[o].size_bytes,
    };
    let keys: Vec<f64> = units
        .iter()
        .enumerate()
        .map(|(i, &u)| sign * weights[i] / (size(u).max(1) as f64))
        .collect();
    let mut order: Vec<usize> = (0..units.len()).collect();
    order.sort_by(|&a, &b| {
        keys[a]
            .partial_cmp(&keys[b])
            .expect("finite weights")
            .then(a.cmp(&b))
    });
    order.into_iter().map(|i| units[i]).collect()
}

/// Assign rsp-relative offsets to all stack objects.
///
/// Record each object's body-rsp-relative offset and the frame size, then set FRAME_LAYOUTED. The
/// slots of pushed callee-saved registers go at the top, in push order, just below the return
/// address, and below them the stack protector's slot (`protector`). Prologue/epilogue lowering
/// resolves the symbolic addresses. Objects go in order of
/// access density, weighted by block frequency, the densest nearest the register that addresses
/// them. By default, private contents-SSA objects with disjoint lifetimes share offsets. Opaque
/// objects with proven scoped uses can share separate region colors.
/// `stack_coloring == false` disables both.
pub fn x86_layout_frame(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    stack_coloring: bool,
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Result<(), String> {
    if function
        .properties
        .contains(&FunctionProperty::FrameLayouted)
    {
        return Err("Frame is already laid out".into());
    }
    let references = stack_addresses(cx, function)?;
    let pushes = pushes(cx, function, policy, &references, analysis);
    let mut spill_pushes = spill_pushes(cx, function, policy, &pushes, analysis)?;

    // Collect objects in first-use order, which breaks ties of density.
    let mut stack_objects: Vec<usize> = Vec::new();
    let mut seen: HashSet<usize> = HashSet::default();
    for reference in &references {
        if seen.insert(reference.slot) {
            stack_objects.push(reference.slot);
        }
    }

    let objects = &function.stack_objects;
    if function
        .properties
        .contains(&FunctionProperty::DynamicStack)
        && stack_objects
            .iter()
            .any(|&o| objects[o].outgoing_offset.is_some())
    {
        // A dynamic alloca's memory starts at the stack pointer, where the outgoing arguments
        // would go: selection gives each call an area of its own instead.
        return Err("Outgoing argument slots with a dynamic stack".into());
    }
    // Pushed slots and the stack protector's slot share no offset.
    let mut saved: HashSet<usize> = pushes.iter().map(|push| push.slot).collect();
    saved.extend(
        stack_objects
            .iter()
            .copied()
            .filter(|&o| objects[o].protector),
    );
    let colors = colors(
        cx,
        function,
        &references,
        &stack_objects,
        &saved,
        stack_coloring,
    )?;
    let mut layout = Layout {
        references: &references,
        stack_objects: &stack_objects,
        pushes: &pushes,
        analysis,
    };
    let (mut offsets, mut frame_size) = layout.offsets(cx, function, policy, &colors, &[])?;
    if !spill_pushes.is_empty() {
        let compact = policy.compact_frame;
        // A pushed slot keeps its color where the push can be the color's slot
        // (`pushed_colors`); with a compact frame, the others stay stores
        // (`profitable_spill_pushes`), without one they leave it.
        let mut pushed_colors = self::pushed_colors(
            cx,
            function,
            &references,
            &stack_objects,
            &saved,
            &spill_pushes,
            stack_coloring,
            compact,
        )?;
        let kept = layout.profitable_spill_pushes(
            cx,
            function,
            policy,
            &pushed_colors,
            &spill_pushes,
            &offsets,
        )?;
        if !kept.is_empty() && kept.len() < spill_pushes.len() {
            pushed_colors = self::pushed_colors(
                cx,
                function,
                &references,
                &stack_objects,
                &saved,
                &kept,
                stack_coloring,
                compact,
            )?;
        }
        spill_pushes = Vec::new();
        if !kept.is_empty() {
            let (pushed_offsets, pushed_size) =
                layout.offsets(cx, function, policy, &pushed_colors, &kept)?;
            // Alignment padding could still make a compact frame larger.
            if !compact || pushed_size <= frame_size {
                offsets = pushed_offsets;
                frame_size = pushed_size;
                spill_pushes = kept;
            }
        }
    }
    if frame_size >= 1 << 31 {
        return Err("Stack frame exceeds the supported signed 32-bit size".into());
    }

    for push in &pushes {
        function.stack_objects[push.slot].pushed = Some(push.register);
    }
    for &slot in &spill_pushes {
        function.stack_objects[slot].pushed_store = true;
    }
    for &slot in &stack_objects {
        let object = &mut function.stack_objects[slot];
        object.offset = Some(match object.incoming_offset {
            Some(incoming) => frame_size + incoming,
            None => offsets[&slot],
        });
    }
    for reference in &references {
        let address = reference
            .properties
            .address
            .as_ref()
            .expect("a stack address");
        let offset = function.stack_objects[reference.slot]
            .offset
            .expect("a laid-out object");
        let total = address.offset + offset;
        if !(-(1i64 << 31)..1i64 << 31).contains(&total) {
            return Err("Stack address exceeds the signed 32-bit displacement".into());
        }
    }

    function.frame_size = frame_size as u64;
    if frame_size != 0 {
        // Also support manually constructed MIR with stack accesses or calls.
        frame_setup(cx, function);
    }
    function.properties.insert(FunctionProperty::FrameLayouted);
    Ok(())
}

/// Whether `operation` needs the frame or the stack pointer: it addresses a stack object, calls,
/// takes the frame-readiness state, or reads or writes RSP.
fn uses_frame(
    cx: &Context,
    function: &MIFunction,
    operation: OperationId,
    ready: ValueId,
) -> Result<bool, String> {
    let op = cx.operation(operation);
    Ok(
        !operation_stack_addresses(cx, function, operation)?.is_empty()
            || opcode_of(cx, operation).is_some_and(|o| o.info().has_trait(traits::IS_CALL))
            || op.operands().iter().any(|&operand| {
                cx.operand(operand).value.is_some_and(|value| {
                    value == ready || assigned_register(cx, value) == Some(R_RSP)
                })
            })
            || op
                .results()
                .iter()
                .any(|&result| assigned_register(cx, result) == Some(R_RSP)),
    )
}

/// The stores that frame setup in `block` can push instead (Python's `setup_stores`).
///
/// Scanning `block` from its top, where the frame is set up, these are the stores of whole
/// registers into 8-byte frame objects of their own, each object's first, until an operation
/// that needs the frame ([`uses_frame`]): only register operations come before each. Pushing them
/// at their places and subtracting the rest of the frame after the last one gives the same frame,
/// with a 1- or 2-byte push for each 4- to 8-byte store; the push writes what the store did, so
/// other accesses to the object, after it, are unaffected. The store's state result must be
/// unused, as the spills' are: the frame-ready state is only defined after the SUB. Stores into
/// `saved`, the slots of the callee-saved registers the prologue pushes, go with those pushes and
/// are passed over.
pub fn setup_stores(
    cx: &Context,
    function: &MIFunction,
    setup: OperationId,
    block: BlockId,
    saved: &HashSet<usize>,
) -> Result<Vec<OperationId>, String> {
    let ready = cx.operation(setup).results()[0];
    let mut stores = Vec::new();
    let mut stored: HashSet<usize> = HashSet::default();
    for &operation in cx.block(block).operations() {
        if cx.has_trait(operation, &Trait::Unscheduled) {
            continue;
        }
        if cx.has_trait(operation, &Trait::Terminator) {
            break;
        }
        let addresses = operation_stack_addresses(cx, function, operation)?;
        if opcode_of(cx, operation) == Some(MOV64mr) && addresses.len() == 1 {
            let reference = &addresses[0];
            let slot = reference.slot;
            if reference.field == "dst" && saved.contains(&slot) {
                continue;
            }
            let object = &function.stack_objects[slot];
            let address = reference
                .properties
                .address
                .as_ref()
                .expect("a stack address");
            let state_unused = cx.operation(operation).results().iter().all(|&result| {
                cx.value(result).ty != Type::State || cx.value(result).uses().is_empty()
            });
            if reference.field == "dst"
                && object.size_bytes == 8
                && object.incoming_offset.is_none()
                && object.outgoing_offset.is_none()
                && address.offset == 0
                && reference.properties.index < 0
                && !stored.contains(&slot)
                && object.pushed.is_none()
                && state_unused
            {
                stores.push(operation);
                stored.insert(slot);
                continue;
            }
        }
        if uses_frame(cx, function, operation, ready)? {
            break;
        }
    }
    Ok(stores)
}

/// The block prologue lowering sets a nonempty frame up in.
pub fn setup_block(
    cx: &Context,
    function: &MIFunction,
    policy: &X86Policy,
    setup: OperationId,
    pushes: &[CalleeSave],
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> BlockId {
    let entry = function.entry(cx).expect("an entry block");
    if !may_shrink_wrap(cx, function, policy) {
        return entry;
    }
    save_point(cx, function, setup, pushes, analysis).unwrap_or(entry)
}

/// Whether the frame may be set up elsewhere than at the entry ([`save_point`]): not with both a
/// frame pointer and dynamic stack allocations, whose teardown starts from RBP.
pub fn may_shrink_wrap(cx: &Context, function: &MIFunction, policy: &X86Policy) -> bool {
    !(policy.decide_frame_pointer(cx, function) == FramePointerKind::All
        && function
            .properties
            .contains(&FunctionProperty::DynamicStack))
}

/// The slots frame setup pushes a store into ([`setup_stores`]), in push order.
fn spill_pushes(
    cx: &Context,
    function: &MIFunction,
    policy: &X86Policy,
    pushes: &[CalleeSave],
    analysis: &mut crate::mir::analyses::Manager<'_>,
) -> Result<Vec<usize>, String> {
    if !policy.prologue_spill_pushes
        || function
            .properties
            .contains(&FunctionProperty::DynamicStack)
    {
        return Ok(Vec::new());
    }
    let Some(setup) = function
        .blocks(cx)
        .iter()
        .flat_map(|&block| cx.block(block).operations().iter().copied())
        .find(|&op| cx.opcode(op) == GenericOp::FrameSetup.id())
    else {
        return Ok(Vec::new());
    };
    let block = setup_block(cx, function, policy, setup, pushes, analysis);
    let saved: HashSet<usize> = pushes.iter().map(|push| push.slot).collect();
    setup_stores(cx, function, setup, block, &saved)?
        .into_iter()
        .map(|store| stored_slot(cx, function, store))
        .collect()
}

/// The stack object a store of [`setup_stores`] writes.
pub fn stored_slot(
    cx: &Context,
    function: &MIFunction,
    store: OperationId,
) -> Result<usize, String> {
    let addresses = operation_stack_addresses(cx, function, store)?;
    match addresses.as_slice() {
        [reference] => Ok(reference.slot),
        _ => Err("a pushed store writes one stack object".into()),
    }
}

/// The first displacement from RSP that takes four bytes instead of one.
const DISP8_LIMIT: i64 = 128;

/// The colors whose members share an offset; pushed slots take none.
fn colors(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
    stack_objects: &[usize],
    excluded: &HashSet<usize>,
    stack_coloring: bool,
) -> Result<Coloring, String> {
    if !stack_coloring {
        return Ok(Coloring::default());
    }
    // A sub-timer of x86_layout_frame, including any recoloring for pushes.
    crate::driver::timing::time("(stack coloring)", || {
        let mut colors = color_stack_objects(cx, function, stack_objects, excluded)?;
        let events = lifetime_events(cx, function, references, stack_objects, excluded);
        let regions = color_lifetime_regions(cx, function, stack_objects, &events)?;
        let base = colors.colors.len();
        colors.colors.extend(regions.colors);
        for (slot, color) in regions.of {
            colors.of.insert(slot, base + color);
        }
        Ok(colors)
    })
}

/// Whether the push of the one member of `color` among `pushed` can be the slot of all its
/// members: they fit its eight bytes, and no other member is pushed, which would give the color
/// two offsets.
fn push_holds(color: &StackColor, pushed: &[usize]) -> bool {
    color.size_bytes as i64 <= PUSH_SIZE
        && color.alignment as i64 <= PUSH_SIZE
        && color
            .objects
            .iter()
            .filter(|member| pushed.contains(member))
            .count()
            <= 1
}

/// The colors of a frame that pushes the stores into `pushed`. A pushed slot can share its color:
/// the push writes the slot where the store did, before anything else uses the frame, so the
/// members' lifetimes, which coloring found disjoint from the store's, stay so (`offsets` gives
/// them the pushed slot's offset). A pushed slot whose color the push cannot hold (`push_holds`)
/// leaves coloring, unless `compact`, where `profitable_spill_pushes` keeps it a store.
// Python's parameters.
#[allow(clippy::too_many_arguments)]
fn pushed_colors(
    cx: &Context,
    function: &MIFunction,
    references: &[StackReference],
    stack_objects: &[usize],
    saved: &HashSet<usize>,
    pushed: &[usize],
    stack_coloring: bool,
    compact: bool,
) -> Result<Coloring, String> {
    let mut excluded = saved.clone();
    loop {
        let colors = self::colors(
            cx,
            function,
            references,
            stack_objects,
            &excluded,
            stack_coloring,
        )?;
        if compact {
            return Ok(colors);
        }
        let leaving: Vec<usize> = pushed
            .iter()
            .copied()
            .filter(|slot| {
                colors
                    .of
                    .get(slot)
                    .is_some_and(|&color| !push_holds(&colors.colors[color], pushed))
            })
            .collect();
        if leaving.is_empty() {
            return Ok(colors);
        }
        excluded.extend(leaving);
    }
}

/// What laying the frame out compares frames of.
struct Layout<'a, 'cache> {
    references: &'a [StackReference],
    stack_objects: &'a [usize],
    pushes: &'a [CalleeSave],
    analysis: &'a mut crate::mir::analyses::Manager<'cache>,
}
impl Layout<'_, '_> {
    /// The `candidates` whose push saves bytes: not one whose reloads would need a 32-bit
    /// displacement at the top of the frame where they have an 8-bit one at the slot's place by
    /// density (`dense`); from RBP, the top is always near. With `policy.compact_frame`, not a
    /// slot either that shares its offset with other objects (stack coloring, `colors`) where the
    /// push cannot hold them all (`push_holds`): pushed, it would leave them a slot of their own,
    /// and the frame would grow. Otherwise the push is worth those bytes of stack.
    ///
    /// The result is a prefix of `candidates`: a store that stays a store needs the frame, so the
    /// pushes end before it. Shortening the prefix moves the pushes it keeps nowhere, so the
    /// displacement test needs one pass.
    fn profitable_spill_pushes(
        &mut self,
        cx: &Context,
        function: &MIFunction,
        policy: &X86Policy,
        colors: &Coloring,
        candidates: &[usize],
        dense: &HashMap<usize, i64>,
    ) -> Result<Vec<usize>, String> {
        let mut candidates = candidates.to_vec();
        if policy.compact_frame
            && let Some(index) = candidates.iter().position(|slot| {
                colors
                    .of
                    .get(slot)
                    .is_some_and(|&color| !push_holds(&colors.colors[color], &candidates))
            })
        {
            candidates.truncate(index);
        }
        if !candidates.is_empty()
            && policy.decide_frame_pointer(cx, function) != FramePointerKind::All
        {
            let (offsets, _) = self.offsets(cx, function, policy, colors, &candidates)?;
            if let Some(index) = candidates
                .iter()
                .position(|slot| dense[slot] < DISP8_LIMIT && DISP8_LIMIT <= offsets[slot])
            {
                candidates.truncate(index);
            }
        }
        Ok(candidates)
    }

    /// The offset of every stack object but the incoming ones, and the frame size, with the
    /// pushes and `spill_pushes` at the top. Changes nothing.
    fn offsets(
        &mut self,
        cx: &Context,
        function: &MIFunction,
        policy: &X86Policy,
        colors: &Coloring,
        spill_pushes: &[usize],
    ) -> Result<(HashMap<usize, i64>, i64), String> {
        let (references, stack_objects, pushes) =
            (self.references, self.stack_objects, self.pushes);
        let pushed: HashSet<usize> = pushes
            .iter()
            .map(|push| push.slot)
            .chain(spill_pushes.iter().copied())
            .collect();
        let objects = &function.stack_objects;
        let mut offsets: HashMap<usize, i64> = HashMap::default();
        // Reserve the maximum outgoing argument area at rsp+0. Locals and spills must never
        // overlap it, even when their first reference precedes a call.
        let mut size: i64 = stack_objects
            .iter()
            .filter_map(|&o| {
                objects[o]
                    .outgoing_offset
                    .map(|offset| offset + objects[o].size_bytes as i64)
            })
            .max()
            .unwrap_or(0);
        let mut units: Vec<Unit> = Vec::new();
        let mut placed: HashSet<usize> = HashSet::default();
        // The stack protector's slot, above the other locals (`protector`).
        let mut protectors: Vec<usize> = Vec::new();
        for &slot in stack_objects {
            let object = &objects[slot];
            let alignment = object.alignment as i64;
            if alignment <= 0
                || alignment & (alignment - 1) != 0
                || (alignment > STACK_ALIGNMENT && object.incoming_offset.is_none())
            {
                return Err("Stack object requires unsupported alignment".into());
            }
            if let Some(incoming) = object.incoming_offset {
                if object.outgoing_offset.is_some() || incoming < 0 {
                    return Err("Invalid incoming stack object".into());
                }
                continue;
            }
            if let Some(outgoing) = object.outgoing_offset {
                if outgoing < 0 {
                    return Err("Invalid outgoing stack object".into());
                }
                offsets.insert(slot, outgoing);
                continue;
            }
            if pushed.contains(&slot) {
                continue;
            }
            if object.protector {
                protectors.push(slot);
                continue;
            }
            if colors.of.get(&slot).is_some_and(|&color| {
                colors.colors[color]
                    .objects
                    .iter()
                    .any(|member| pushed.contains(member))
            }) {
                continue;
            }
            match colors.of.get(&slot) {
                None => units.push(Unit::Object(slot)),
                Some(&color) => {
                    if placed.insert(color) {
                        units.push(Unit::Color(color));
                    }
                }
            }
        }
        let mut unit_offsets: HashMap<Unit, i64> = HashMap::default();
        // Alignment padding left behind, as [start, end) ranges a later, smaller unit can take.
        let mut holes: Vec<(i64, i64)> = Vec::new();
        let from_top = policy.decide_frame_pointer(cx, function) == FramePointerKind::All;
        for unit in by_density(
            cx,
            function,
            references,
            units,
            colors,
            from_top,
            self.analysis,
        ) {
            let (unit_size, unit_alignment) = match unit {
                Unit::Color(c) => (
                    colors.colors[c].size_bytes as i64,
                    colors.colors[c].alignment as i64,
                ),
                Unit::Object(o) => (objects[o].size_bytes as i64, objects[o].alignment as i64),
            };
            let offset = match take_hole(&mut holes, unit_size, unit_alignment) {
                Some(offset) => offset,
                None => {
                    let offset = align_up(size, unit_alignment);
                    if offset > size {
                        holes.push((size, offset));
                    }
                    size = offset + unit_size;
                    offset
                }
            };
            unit_offsets.insert(unit, offset);
        }
        for slot in protectors {
            let offset = align_up(size, objects[slot].alignment as i64);
            unit_offsets.insert(Unit::Object(slot), offset);
            size = offset + objects[slot].size_bytes as i64;
        }
        for &slot in stack_objects {
            let unit = match colors.of.get(&slot) {
                None => Unit::Object(slot),
                Some(&color) => Unit::Color(color),
            };
            if let Some(&offset) = unit_offsets.get(&unit) {
                offsets.insert(slot, offset);
            }
        }

        // The frame record is the first push; other pushed registers follow it, then the pushed
        // stores. Its location does not depend on padding: [rbp] holds the caller's rbp and
        // [rbp+8] the return address.
        size += PUSH_SIZE * (pushes.len() + spill_pushes.len()) as i64;
        if from_top {
            size += 8;
        }
        let frame_size = if size == 0 && !has_calls(cx, function) {
            0
        } else {
            // Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
            align_up(size + ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - ENTRY_MISALIGNMENT
        };
        let top = pushes
            .iter()
            .map(|push| push.slot)
            .chain(spill_pushes.iter().copied());
        for (index, slot) in top.enumerate() {
            offsets.insert(
                slot,
                frame_size - PUSH_SIZE * (index as i64 + 1 + i64::from(from_top)),
            );
        }
        // The members of a pushed slot's color share the pushed slot.
        for slot in spill_pushes {
            if let Some(&color) = colors.of.get(slot) {
                let offset = offsets[slot];
                for &member in &colors.colors[color].objects {
                    offsets.insert(member, offset);
                }
            }
        }
        Ok((offsets, frame_size))
    }
}
