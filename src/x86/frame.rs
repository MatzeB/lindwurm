//! `x86_layout_frame` (Python `x86/frame.py`, with `regalloc/stack_coloring.py`,
//! `regalloc/stack_lifetimes.py` and `regalloc/liveness_query.py`; here `x86/stack_coloring.rs`).
//!
//! The shape of the stack frame: where each stack object goes, how large the frame is, which
//! callee-saved registers the prologue pushes, and in which block the frame is set up.
//! `x86_layout_frame` decides the offsets and the pushes; prologue/epilogue lowering emits the
//! instructions, setting the frame up in the block [`save_point`] chooses.
use crate::hash::{HashMap, HashSet};

use crate::graph::block_frequency::{BlockFrequencyInfo, compute_block_frequencies};
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::graph::loops::compute_loopinfo;
use crate::ir::{BlockId, OperandOwner, OperationId};
use crate::mir::branch_probability::mir_branch_probabilities;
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
use crate::x86::registers::{R_EFLAGS, R_RBP};
use crate::x86::schedule::pressure::compute_liveness;
use crate::x86::stack_coloring::{
    Coloring, LifetimeEvent, color_lifetime_regions, color_stack_objects,
};
use crate::x86::stack_ssa::{StackReference, stack_addresses};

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

fn block_frequencies(cx: &Context, function: &MIFunction) -> BlockFrequencyInfo<BlockId> {
    let entry = function.entry(cx).expect("an entry block");
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let probabilities = mir_branch_probabilities(cx, function, &loops);
    compute_block_frequencies(&loops, &probabilities)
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
) -> Option<BlockId> {
    let references = stack_addresses(cx, function).expect("stack addresses");
    let users = frame_users(cx, &references, setup)?;
    let entry = function.entry(cx).expect("an entry block");
    if users.is_empty() {
        return None;
    }
    let dominators = compute_dominator_tree(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    if !users.iter().all(|&block| dominators.is_reachable(block)) {
        return None;
    }
    let mut save = users[0];
    for &block in &users[1..] {
        save = dominators.nearest_common_dominator(save, block);
    }
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let mut loop_id = loops.node_to_loop[&save];
    while loops.loops[loop_id.0].parent.is_some() {
        let header = loops.header(loop_id);
        save = dominators.immediate_dominator(header)?;
        loop_id = loops.node_to_loop[&save];
    }
    if save == entry {
        return None;
    }
    let frequencies = block_frequencies(cx, function);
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
/// encodings alone do not justify executing saves on additional paths.
fn pushes(
    cx: &mut Context,
    function: &MIFunction,
    policy: &X86Policy,
    references: &[StackReference],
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
    // Frame-pointer functions establish their record at entry, including dynamic-stack functions.
    // Do not price their pushes at a colder save point.
    let at = if frame_pointer {
        function.entry(cx)
    } else {
        save_point(cx, function, setup, &saves).or_else(|| function.entry(cx))
    }
    .expect("an entry block");
    let frequencies = block_frequencies(cx, function);
    let setup_weight = bounded_weight(&frequencies, at);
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
                && object.does_not_escape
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
            // The source proof follows every derived pointer use and rejects address
            // observations/captures. Computing that pointer early is harmless: all its memory
            // uses remain ordered inside the region.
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
) -> Vec<Unit> {
    if units.len() < 2 {
        return units;
    }
    let frequencies = block_frequencies(cx, function);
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
/// address. Prologue/epilogue lowering resolves the symbolic addresses. Objects go in order of
/// access density, weighted by block frequency, the densest nearest the register that addresses
/// them. By default, private contents-SSA objects with disjoint lifetimes share offsets. Opaque
/// objects with proven scoped, nonescaping uses can share separate region colors.
/// `stack_coloring == false` disables both.
pub fn x86_layout_frame(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    stack_coloring: bool,
) -> Result<(), String> {
    if function
        .properties
        .contains(&FunctionProperty::FrameLayouted)
    {
        return Err("Frame is already laid out".into());
    }
    let references = stack_addresses(cx, function)?;
    let pushes = pushes(cx, function, policy, &references);
    let pushed: HashSet<usize> = pushes.iter().map(|push| push.slot).collect();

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
    let mut offsets: HashMap<usize, i64> = HashMap::default();
    let mut colors = Coloring::default();
    if stack_coloring {
        colors = color_stack_objects(cx, function, &stack_objects, &pushed)?;
        let events = lifetime_events(cx, function, &references, &stack_objects, &pushed);
        let regions = color_lifetime_regions(cx, function, &stack_objects, &events)?;
        let base = colors.colors.len();
        colors.colors.extend(regions.colors);
        for (slot, color) in regions.of {
            colors.of.insert(slot, base + color);
        }
    }
    let objects = &function.stack_objects;
    // Reserve the maximum outgoing argument area at rsp+0. Locals and spills must never overlap
    // it, even when their first reference precedes a call.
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
    for &slot in &stack_objects {
        let object = &objects[slot];
        let alignment = object.alignment as i64;
        if alignment <= 0 || alignment & (alignment - 1) != 0 || alignment > STACK_ALIGNMENT {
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
    for unit in by_density(cx, function, &references, units, &colors, from_top) {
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
    for &slot in &stack_objects {
        let unit = match colors.of.get(&slot) {
            None => Unit::Object(slot),
            Some(&color) => Unit::Color(color),
        };
        if let Some(&offset) = unit_offsets.get(&unit) {
            offsets.insert(slot, offset);
        }
    }

    // The frame record is the first push; other pushed registers follow it. Its location does not
    // depend on padding: [rbp] holds the caller's rbp and [rbp+8] the return address.
    size += PUSH_SIZE * pushes.len() as i64;
    if from_top {
        size += 8;
    }
    let frame_size = if size == 0 && !has_calls(cx, function) {
        0
    } else {
        // Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
        align_up(size + ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - ENTRY_MISALIGNMENT
    };
    if frame_size >= 1 << 31 {
        return Err("Stack frame exceeds the supported signed 32-bit size".into());
    }

    for (index, push) in pushes.iter().enumerate() {
        function.stack_objects[push.slot].pushed = Some(push.register);
        offsets.insert(
            push.slot,
            frame_size - PUSH_SIZE * (index as i64 + 1 + i64::from(from_top)),
        );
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
