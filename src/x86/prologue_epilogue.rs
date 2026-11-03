//! `x86_prologue_epilogue` (Python `x86/prologue_epilogue.py`, with `save_point` and the queries
//! of `x86/frame.py` it uses, and `x86/callee_saves.py`).
//!
//! Lower frame setup and teardown to allocated x86 instructions. Run after frame layout and
//! register allocation, before block layout/emission. The frame is set up where it is needed
//! (shrink-wrapping, [`save_point`]): in the nearest block that dominates everything using it and
//! runs less often than the entry, outside any loop, or else at the entry. It is torn down before
//! every return or tail call the setup reaches, and on the edges leaving the blocks it dominates
//! towards blocks that are also reached without a frame; such a block gets the stack pointer as a
//! block argument.
//!
//! Setting up pushes the callee-saved registers frame layout chose, then subtracts whatever else
//! the frame needs; tearing down adds that back and pops them in reverse, the pops defining the
//! values the returns and edges hand on. The spills and reloads the pushes and pops replace go.
//! Symbolic frame addresses become numeric displacements with explicit RSP/RBP bases.
use std::collections::{HashMap, HashSet};

use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::dominance::{DominatorTree, compute_dominator_tree};
use crate::graph::loops::compute_loopinfo;
use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::generic::GenericOp;
use crate::mir::{
    ClassConstraint, Context, FixedRegister, FunctionProperty, MIFunction, OperationProperties, StackModel, Type,
    add_mi_operand,
};
use crate::x86::access::{block_of, operand_value, value_of_operand};
use crate::x86::builder::{Address, Built, Input, MachineBuilder};
use crate::x86::callee_saves::{CalleeSave, SpillSlot, callee_saves, overlaps, remove_spills, remove_unused, saved_value};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{
    ADD64ri32, ControlFlow, LEA64r, MOV64mr, MOV64rm, OperandSpec, Opcode, POP64r, PUSH64r, PropKind,
    SUB64ri32,
};
use crate::x86::operands::{AddressProps, ConstantAddress, PropValue};
use crate::x86::policy::{FramePointerKind, X86Policy};
use crate::x86::regalloc::ordered::OrderedMap;
use crate::x86::regalloc::support::{assigned_register, bounded_weight};
use crate::x86::registers::{CLS_GR64, R_EFLAGS, R_RBP, R_RSP, Register};
use crate::x86::schedule::pressure::compute_liveness;
use crate::x86::stack_ssa::stack_addresses;

type Result<T> = std::result::Result<T, String>;

const PUSH_SIZE: i64 = 8;

// ---------------------------------------------------------------------------------------------
// Queries of `x86/frame.py`.

/// The slots nothing but spills and reloads of whole general purpose registers access, in
/// first-use order.
pub(crate) fn spill_slots(cx: &Context, function: &MIFunction) -> Result<OrderedMap<usize, SpillSlot>> {
    let mut slots: OrderedMap<usize, SpillSlot> = OrderedMap::new();
    let mut other: HashSet<usize> = HashSet::new();
    for reference in stack_addresses(cx, function)? {
        let address = reference.properties.address.as_ref().expect("a stack address");
        let slot = &function.stack_objects[reference.slot];
        let opcode = opcode_of(cx, reference.operation);
        let is_store = opcode == Some(MOV64mr) && reference.field == "dst";
        let is_load = opcode == Some(MOV64rm) && reference.field == "src";
        if !(is_store || is_load)
            || slot.size_bytes != 8
            || slot.incoming_offset.is_some()
            || slot.outgoing_offset.is_some()
            || address.offset != 0
            || reference.properties.index >= 0
        {
            other.insert(reference.slot);
            continue;
        }
        let spill = slots.get_or_insert_with(reference.slot, SpillSlot::default);
        if is_store {
            spill.stores.push(reference.operation);
        } else {
            spill.loads.push(reference.operation);
        }
    }
    Ok(slots.iter().filter(|(slot, _)| !other.contains(slot)).map(|(&slot, spill)| (slot, spill.clone())).collect())
}

/// The blocks that need the frame: those taking the frame-readiness state of FrameSetup, which
/// stack accesses and calls do, or addressing a stack object. None when something else holds on
/// to it.
fn frame_users(cx: &Context, function: &MIFunction, setup: OperationId) -> Result<Option<Vec<BlockId>>> {
    let mut blocks = Vec::new();
    for &use_ in cx.value(cx.operation(setup).results()[0]).uses() {
        match cx.operand(use_).owner {
            OperandOwner::Operation(owner) => blocks.push(block_of(cx, owner)),
            OperandOwner::Edge(_) => return Ok(None),
        }
    }
    blocks.extend(stack_addresses(cx, function)?.iter().map(|r| block_of(cx, r.operation)));
    Ok(Some(blocks))
}

/// The blocks flags live into, from the block that branched on them. A frame set up at the top of
/// one, or torn down in front of a jump to one, adjusts the stack pointer with a LEA.
fn flags_live_into(cx: &Context, function: &MIFunction) -> HashSet<BlockId> {
    let liveness = compute_liveness(cx, function);
    function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|block| {
            let arguments = cx.block(*block).arguments().iter().copied();
            arguments.chain(liveness[block].live_in.iter()).any(|value| assigned_register(cx, value) == Some(R_EFLAGS))
        })
        .collect()
}

fn dominated(cx: &Context, function: &MIFunction, dominators: &DominatorTree<BlockId>, block: BlockId) -> Vec<BlockId> {
    function
        .blocks(cx)
        .iter()
        .copied()
        .filter(|&other| dominators.is_reachable(other) && dominators.dominates(block, other))
        .collect()
}

fn dominator_tree(cx: &Context, entry: BlockId) -> DominatorTree<BlockId> {
    compute_dominator_tree(entry, |b| cx.predecessors(b), |b| cx.successors(b))
}

/// Where to set the frame up instead of the entry, or None for the entry.
///
/// The nearest block dominating every user of the frame, moved out of any loop it is in, if it
/// runs less often than the entry: a path that needs no frame, such as the base case of a
/// recursion, then does without. Every edge leaving the blocks it dominates towards another block
/// has to be a plain jump, which critical edge splitting provides, to take the teardown. The
/// block also has to be one where the `pushes` fit.
fn save_point(cx: &Context, function: &MIFunction, setup: OperationId, pushes: &[CalleeSave]) -> Result<Option<BlockId>> {
    let Some(users) = frame_users(cx, function, setup)? else { return Ok(None) };
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    if users.is_empty() {
        return Ok(None);
    }
    let dominators = dominator_tree(cx, entry);
    if !users.iter().all(|&block| dominators.is_reachable(block)) {
        return Ok(None);
    }
    let mut save = users[0];
    for &block in &users[1..] {
        save = dominators.nearest_common_dominator(save, block);
    }
    let loops = compute_loopinfo(entry, |b| cx.predecessors(b), |b| cx.successors(b));
    let mut current = loops.node_to_loop[&save];
    while loops.loops[current.0].parent.is_some() {
        let header = loops.header(current);
        let Some(dominator) = dominators.immediate_dominator(header) else { return Ok(None) };
        save = dominator;
        current = loops.node_to_loop[&save];
    }
    if save == entry {
        return Ok(None);
    }
    let probabilities = mir_branch_probabilities(cx, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &probabilities);
    if bounded_weight(&frequencies, save) >= bounded_weight(&frequencies, entry) {
        return Ok(None);
    }
    let exit = function.exit(cx).ok_or("a function without blocks")?;
    let region = dominated(cx, function, &dominators, save);
    for &block in &region {
        for &edge in cx.block(block).outgoing() {
            let dest = cx.edge(edge).dest;
            if dest == exit || dominators.dominates(save, dest) {
                continue;
            }
            let terminator = cx.block(block).terminator().ok_or("a block without a terminator")?;
            let opcode = opcode_of(cx, terminator).ok_or("a terminator that is no machine instruction")?;
            let carries_state = cx.edge(edge).operands().iter().any(|&o| cx.value(value_of_operand(cx, o)).ty == Type::State);
            if cx.block(block).outgoing().len() != 1 || opcode.info().control_flow != ControlFlow::Jump || !carries_state {
                return Ok(None);
            }
        }
    }
    if !pushes.is_empty() && !pushes_fit(cx, function, save, &region, pushes) {
        return Ok(None);
    }
    Ok(Some(save))
}

/// Whether each register still holds its caller's value at the top of `save`, where it is pushed,
/// and whether popping it where control leaves the blocks `save` dominates overwrites nothing but
/// that value, which the successor must receive as an edge operand for the pop to replace.
fn pushes_fit(cx: &Context, function: &MIFunction, save: BlockId, region: &[BlockId], pushes: &[CalleeSave]) -> bool {
    let liveness = compute_liveness(cx, function);
    let within: HashSet<BlockId> = region.iter().copied().collect();
    let exit = function.exit(cx).expect("an exit block");
    let at_top: Vec<ValueId> =
        cx.block(save).arguments().iter().copied().chain(liveness[&save].live_in.iter()).collect();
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
                    if overlaps(cx, value, push.register) && (!push.values.contains(&value) || arriving.contains(value)) {
                        return false;
                    }
                }
            }
        }
    }
    true
}

// ---------------------------------------------------------------------------------------------
// Building the instructions.

fn fixed(register: Register) -> Type {
    Type::Register(FixedRegister { register, subregister: None })
}

/// Give the result `value` of a class the register register allocation would have.
fn assign(cx: &mut Context, value: ValueId, register: Register) {
    let Type::Class(class) = cx.value(value).ty.clone() else { panic!("a result in a register class") };
    cx.set_value_type(value, Type::Class(ClassConstraint { assigned: Some(register), ..class }));
}

fn plain_address(offset: i64, base: ValueId) -> Address {
    Address { constant: Some(ConstantAddress::offset(offset)), base: Some(Input::Now(base)), ..Address::default() }
}

fn built(result: std::result::Result<Built, String>) -> Built {
    result.expect("a frame instruction")
}

/// `ADD`/`SUB` of `size` to the stack pointer in front of `before`.
fn adjust_stack(cx: &mut Context, before: OperationId, opcode: Opcode, sp: ValueId, state: ValueId, size: i64) -> (ValueId, ValueId) {
    let block = block_of(cx, before);
    let add = built(
        MachineBuilder::new(opcode, block)
            .before(before)
            .reg("src1", sp)
            .imm("src2", size as i128)
            .extra_operand(Type::State, state)
            .extra_result("state", Type::State)
            .build(cx),
    );
    let sp = add.result("dst");
    assign(cx, sp, R_RSP);
    (sp, add.state().expect("a state result"))
}

/// Move the stack pointer by `size` bytes in front of `before`: with an ADD or SUB, or where
/// flags are live there, `keep_flags`, with a LEA, as LLVM's emitSPUpdate does. Returns the new
/// stack pointer and state.
fn adjust_stack_pointer(cx: &mut Context, before: OperationId, sp: ValueId, state: ValueId, size: i64, keep_flags: bool) -> (ValueId, ValueId) {
    if !keep_flags {
        let opcode = if size > 0 { ADD64ri32 } else { SUB64ri32 };
        return adjust_stack(cx, before, opcode, sp, state, size.abs());
    }
    let block = block_of(cx, before);
    let lea = built(
        MachineBuilder::new(LEA64r, block)
            .before(before)
            .address("src", plain_address(size, sp))
            .extra_operand(Type::State, state)
            .extra_result("state", Type::State)
            .build(cx),
    );
    let sp = lea.result("dst");
    assign(cx, sp, R_RSP);
    (sp, lea.state().expect("a state result"))
}

fn push(cx: &mut Context, before: OperationId, value: ValueId, sp: ValueId, state: ValueId) -> (Built, ValueId, ValueId) {
    let block = block_of(cx, before);
    let push = built(
        MachineBuilder::new(PUSH64r, block).before(before).state(state).reg("rsp", sp).reg("reg", value).build(cx),
    );
    let sp = push.result("rsp");
    let state = push.state().expect("a state result");
    (push, sp, state)
}

/// Pop into `register`. Returns the value, the stack pointer and the state.
fn pop(cx: &mut Context, before: OperationId, register: Register, sp: ValueId, state: ValueId) -> (Built, ValueId, ValueId, ValueId) {
    let block = block_of(cx, before);
    let pop = built(MachineBuilder::new(POP64r, block).before(before).state(state).reg("rsp", sp).build(cx));
    let value = pop.result("reg");
    assign(cx, value, register);
    let sp = pop.result("rsp");
    let state = pop.state().expect("a state result");
    (pop, value, sp, state)
}

/// Push `pushes`, then subtract the rest of the frame, without writing flags if `keep_flags`.
/// Returns the body's stack pointer and the frame-ready state.
#[allow(clippy::too_many_arguments)]
fn set_up(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    mut sp: ValueId,
    mut state: ValueId,
    pushes: &[ValueId],
    frame_size: i64,
    saves: &mut [CalleeSave],
    keep_flags: bool,
) -> (ValueId, ValueId) {
    for (index, &value) in pushes.iter().enumerate() {
        let (operation, new_sp, new_state) = push(cx, before, value, sp, state);
        sp = new_sp;
        state = new_state;
        if !saves.is_empty() && function.stack_objects[saves[index].slot].model == StackModel::ContentsSSA {
            let name = function.stack_objects[saves[index].slot].name.clone();
            let contents = cx.add_result(operation.op, Type::StackContents(name));
            saves[index].contents = Some(contents);
            replace_saved_contents(cx, function, contents);
        }
    }
    let rest = frame_size - PUSH_SIZE * pushes.len() as i64;
    if rest != 0 {
        (sp, state) = adjust_stack_pointer(cx, before, sp, state, -rest, keep_flags);
    }
    (sp, state)
}

/// The push replaces every store of this one immutable caller value.
fn replace_saved_contents(cx: &mut Context, function: &MIFunction, contents: ValueId) {
    let ty = cx.value(contents).ty.clone();
    for &block in function.blocks(cx).to_vec().iter() {
        for operation in cx.block(block).operations().to_vec() {
            for result in cx.operation(operation).results().to_vec() {
                if result != contents && cx.value(result).ty == ty {
                    cx.replace_uses_with(result, Some(contents));
                }
            }
        }
        for argument in cx.block(block).arguments().to_vec().into_iter().rev() {
            if cx.value(argument).ty == ty {
                cx.replace_uses_with(argument, Some(contents));
                cx.remove_block_argument(argument);
            }
        }
    }
}

/// Add back what `set_up` subtracted and pop the pushed registers. Returns the caller's stack
/// pointer, the state after it, and the value each pop restores.
fn tear_down(
    cx: &mut Context,
    before: OperationId,
    mut sp: ValueId,
    mut state: ValueId,
    pushes: &[CalleeSave],
    frame_size: i64,
    keep_flags: bool,
) -> (ValueId, ValueId, Vec<(Register, ValueId)>) {
    let rest = frame_size - PUSH_SIZE * pushes.len() as i64;
    if rest != 0 {
        (sp, state) = adjust_stack_pointer(cx, before, sp, state, rest, keep_flags);
    }
    let mut restored: Vec<(Register, ValueId)> = Vec::new();
    for push in pushes.iter().rev() {
        let (operation, value, new_sp, new_state) = pop(cx, before, push.register, sp, state);
        sp = new_sp;
        state = new_state;
        if let Some(contents) = push.contents {
            let ty = cx.value(contents).ty.clone();
            add_mi_operand(cx, operation.op, Some(contents), Some(ty));
        }
        match restored.iter_mut().find(|(r, _)| *r == push.register) {
            Some(entry) => entry.1 = value,
            None => restored.push((push.register, value)),
        }
    }
    (sp, state, restored)
}

fn setup_frame_pointer(cx: &mut Context, function: &MIFunction, before: OperationId, sp: ValueId, state: ValueId, frame_size: i64) -> (ValueId, ValueId) {
    let entry = function.entry(cx).expect("an entry block");
    let existing = cx.block(entry).arguments().iter().copied().find(|&a| assigned_register(cx, a) == Some(R_RBP));
    let caller_rbp = existing.unwrap_or_else(|| cx.add_argument(entry, fixed(R_RBP)));
    let old_uses: Vec<OperandId> = cx.value(caller_rbp).uses().to_vec();
    let block = block_of(cx, before);
    let save = built(
        MachineBuilder::new(MOV64mr, block)
            .before(before)
            .state(state)
            .reg("src", caller_rbp)
            .address("dst", plain_address(frame_size - 8, sp))
            .build(cx),
    );
    let state = save.state().expect("a state result");
    let setup = built(
        MachineBuilder::new(LEA64r, block)
            .before(before)
            .address("src", plain_address(frame_size - 8, sp))
            .extra_operand(Type::State, state)
            .extra_result("state", Type::State)
            .build(cx),
    );
    let frame_pointer = setup.result("dst");
    assign(cx, frame_pointer, R_RBP);
    let state = setup.state().expect("a state result");
    for use_ in old_uses {
        cx.set_operand(use_, Some(frame_pointer));
    }
    (frame_pointer, state)
}

fn restore_frame_pointer(cx: &mut Context, before: OperationId, frame_pointer: ValueId, state: ValueId) -> (ValueId, ValueId) {
    let block = block_of(cx, before);
    let restore = built(
        MachineBuilder::new(MOV64rm, block).before(before).state(state).address("src", plain_address(0, frame_pointer)).build(cx),
    );
    let caller_rbp = restore.result("dst");
    assign(cx, caller_rbp, R_RBP);
    (caller_rbp, restore.state().expect("a state result"))
}

fn stack_pointer_from_frame_pointer(cx: &mut Context, before: OperationId, frame_pointer: ValueId, frame_size: i64) -> ValueId {
    let block = block_of(cx, before);
    let lea = built(
        MachineBuilder::new(LEA64r, block).before(before).address("src", plain_address(-(frame_size - 8), frame_pointer)).build(cx),
    );
    let sp = lea.result("dst");
    assign(cx, sp, R_RSP);
    sp
}

/// Symbolic frame addresses become numeric displacements from the stack pointer, or from the
/// frame pointer for everything but the outgoing arguments.
fn resolve_frame_addresses(cx: &mut Context, function: &MIFunction, stack_pointer: ValueId, frame_pointer: Option<ValueId>) -> Result<()> {
    for reference in stack_addresses(cx, function)? {
        let address = reference.properties.address.as_ref().expect("a stack address");
        let slot = &function.stack_objects[reference.slot];
        let slot_offset = slot.offset.ok_or("a frame slot without an offset")?;
        assert!(reference.properties.base < 0, "Symbolic frame address already has a base");
        let mut base_value = stack_pointer;
        let mut offset = address.offset + slot_offset;
        if let Some(frame_pointer) = frame_pointer
            && slot.outgoing_offset.is_none()
        {
            base_value = frame_pointer;
            offset -= function.frame_size as i64 - 8;
        }
        if !(-(1i64 << 31)..(1i64 << 31)).contains(&offset) {
            return Err("Stack address exceeds the signed 32-bit displacement".into());
        }
        let base = cx.operation(reference.operation).operands().len() as i32;
        add_mi_operand(cx, reference.operation, Some(base_value), Some(Type::Class(ClassConstraint::new(CLS_GR64))));
        let opcode = opcode_of(cx, reference.operation).expect("an x86 instruction");
        let position = opcode
            .info()
            .properties()
            .iter()
            .position(|f| f.name == reference.field && matches!(f.kind, PropKind::Address(_)))
            .expect("an address property");
        let replaced = AddressProps { address: Some(ConstantAddress::offset(offset)), base, ..reference.properties.clone() };
        cx.properties_mut::<OperationProperties>(reference.operation).expect("MIR properties").machine[position] =
            PropValue::Mem(replaced);
    }
    Ok(())
}

// ---------------------------------------------------------------------------------------------
// Epilogues.

#[allow(clippy::too_many_arguments)]
fn insert_epilogues(
    cx: &mut Context,
    function: &MIFunction,
    stack_pointer: ValueId,
    state: ValueId,
    frame_pointer: Option<ValueId>,
    framed: Option<&HashSet<BlockId>>,
    pushes: &[CalleeSave],
) -> Result<()> {
    let exit_block = function.exit(cx).ok_or("a function without blocks")?;
    let arguments = |cx: &Context| cx.block(exit_block).arguments().to_vec();
    let mut rsp_argument = arguments(cx).into_iter().find(|&a| assigned_register(cx, a) == Some(R_RSP));
    let mut exit_indices: HashMap<Option<Register>, usize> = HashMap::new();
    for argument in arguments(cx) {
        exit_indices.insert(assigned_register(cx, argument), cx.value(argument).number);
    }
    // Hand-written MIR may omit the ABI's stack-pointer argument. Keep the restored value live
    // through the exit in that case too.
    if rsp_argument.is_none() && !cx.block(exit_block).incoming().is_empty() {
        rsp_argument = Some(cx.add_argument(exit_block, fixed(R_RSP)));
    }
    let mut rbp_argument = None;
    if frame_pointer.is_some() {
        rbp_argument = arguments(cx).into_iter().find(|&a| assigned_register(cx, a) == Some(R_RBP));
        if rbp_argument.is_none() && !cx.block(exit_block).incoming().is_empty() {
            rbp_argument = Some(cx.add_argument(exit_block, fixed(R_RBP)));
        }
    }
    let frame_size = function.frame_size as i64;
    for edge in cx.block(exit_block).incoming().to_vec() {
        let source = cx.edge(edge).source;
        if framed.is_some_and(|framed| !framed.contains(&source)) {
            continue;
        }
        let terminator = cx.block(source).terminator().ok_or("a block without a terminator")?;
        let opcode = opcode_of(cx, terminator).ok_or("a terminator that is no machine instruction")?;
        if opcode.info().control_flow != ControlFlow::Exit {
            return Err("an edge into the exit that no exit instruction leaves".into());
        }
        let rsp_argument = rsp_argument.ok_or("an exit without a stack pointer argument")?;
        let rsp_index = cx.value(rsp_argument).number;
        let edge_operands = |cx: &Context| cx.edge(edge).operands().to_vec();
        let mut incoming_rsp = match edge_operands(cx).get(rsp_index) {
            Some(&operand) => value_of_operand(cx, operand),
            None => stack_pointer,
        };
        // Tail calls consume state and define the exit edge's state themselves; an epilogue
        // before the call must consume the call's input, not its result.
        let state_input: Option<OperandId> = opcode.info().operands().iter().find_map(|spec| match spec {
            OperandSpec::ReadState { operand } => Some(cx.operation(terminator).operands()[usize::from(*operand)]),
            _ => None,
        });
        let state_output: Option<OperandId> =
            edge_operands(cx).into_iter().find(|&o| cx.value(value_of_operand(cx, o)).ty == Type::State);
        let mut incoming_state = match (state_input, state_output) {
            (Some(input), _) => value_of_operand(cx, input),
            (None, Some(output)) => value_of_operand(cx, output),
            (None, None) => state,
        };
        let mut restored_rbp = None;
        if let Some(rbp_argument) = rbp_argument {
            let frame_pointer = frame_pointer.expect("a frame pointer");
            let rbp_index = cx.value(rbp_argument).number;
            let incoming_rbp = match edge_operands(cx).get(rbp_index) {
                Some(&operand) => value_of_operand(cx, operand),
                None => frame_pointer,
            };
            if function.properties.contains(&FunctionProperty::DynamicStack) {
                // Dynamic allocas moved RSP; the frame pointer knows where the body's RSP was.
                incoming_rsp = stack_pointer_from_frame_pointer(cx, terminator, incoming_rbp, frame_size);
            }
            let (restored, new_state) = restore_frame_pointer(cx, terminator, incoming_rbp, incoming_state);
            incoming_state = new_state;
            restored_rbp = Some(restored);
            if let Some(&operand) = edge_operands(cx).get(rbp_index) {
                cx.set_operand(operand, Some(restored));
            }
        }
        let (restored_rsp, restored_state, popped) = tear_down(cx, terminator, incoming_rsp, incoming_state, pushes, frame_size, false);
        for (register, value) in popped {
            if let Some(&index) = exit_indices.get(&Some(register))
                && let Some(&operand) = edge_operands(cx).get(index)
            {
                cx.set_operand(operand, Some(value));
            }
        }
        match edge_operands(cx).get(rsp_index) {
            Some(&operand) => cx.set_operand(operand, Some(restored_rsp)),
            None => {
                cx.add_operand(OperandOwner::Edge(edge), Some(restored_rsp));
            }
        }
        if let Some(rbp_argument) = rbp_argument
            && cx.value(rbp_argument).number == edge_operands(cx).len()
        {
            cx.add_operand(OperandOwner::Edge(edge), restored_rbp);
        }
        match state_input {
            Some(input) => cx.set_operand(input, Some(restored_state)),
            None => {
                add_mi_operand(cx, terminator, Some(restored_state), Some(Type::State));
                if let Some(output) = state_output {
                    cx.set_operand(output, Some(restored_state));
                }
            }
        }
    }
    Ok(())
}

// ---------------------------------------------------------------------------------------------
// Shrink-wrapping.

/// The stack pointer at the ends and entries of blocks, as a variable with SSA construction
/// (Braun et al., simple and efficient SSA construction).
struct StackPointerValues<'a> {
    cx: &'a mut Context,
    entry: BlockId,
    entry_rsp: ValueId,
    body_rsp: ValueId,
    region: &'a HashSet<BlockId>,
    at_end: HashMap<BlockId, ValueId>,
    at_entry: HashMap<BlockId, ValueId>,
}

impl StackPointerValues<'_> {
    fn value_at_end(&mut self, block: BlockId) -> ValueId {
        if let Some(&restored) = self.at_end.get(&block) {
            return restored;
        }
        if self.region.contains(&block) { self.body_rsp } else { self.value_at_entry(block) }
    }

    fn value_at_entry(&mut self, block: BlockId) -> ValueId {
        if let Some(&known) = self.at_entry.get(&block) {
            return known;
        }
        if block == self.entry {
            return self.entry_rsp;
        }
        let ins = self.cx.block(block).incoming().to_vec();
        if ins.len() == 1 {
            let source = self.cx.edge(ins[0]).source;
            let value = self.value_at_end(source);
            self.at_entry.insert(block, value);
            return value;
        }
        let argument = self.cx.add_argument(block, fixed(R_RSP));
        self.at_entry.insert(block, argument);
        let incoming: Vec<ValueId> = ins.iter().map(|&edge| self.value_at_end(self.cx.edge(edge).source)).collect();
        for (&edge, &value) in ins.iter().zip(&incoming) {
            self.cx.add_operand(OperandOwner::Edge(edge), Some(value));
        }
        let mut others = incoming.iter().copied().filter(|&value| value != argument);
        if let Some(value) = others.next()
            && others.all(|other| other == value)
        {
            // The same value on every edge: no argument needed after all.
            self.replace_argument(argument, value);
            return value;
        }
        argument
    }

    fn replace_argument(&mut self, argument: ValueId, value: ValueId) {
        for use_ in self.cx.value(argument).uses().to_vec() {
            self.cx.set_operand(use_, Some(value));
        }
        for known in self.at_entry.values_mut() {
            if *known == argument {
                *known = value;
            }
        }
        self.cx.remove_block_argument(argument);
    }
}

/// Set the frame up at the top of `save`, pushing `saved`, and tear it down where control leaves
/// the blocks `save` dominates.
///
/// Inside those blocks the stack pointer is the one after the pushes and the SUB. Outside, it is
/// the entry's, or where paths with and without a frame meet, a block argument the edges feed. A
/// pop on such an edge hands its value on in place of the one it overwrites, which `save_point`
/// made sure the edge passes as an operand.
fn shrink_wrapped_frame(
    cx: &mut Context,
    function: &MIFunction,
    setup: OperationId,
    save: BlockId,
    entry_rsp: ValueId,
    pushes: &mut [CalleeSave],
    saved: &[ValueId],
) -> Result<()> {
    let size = function.frame_size as i64;
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    let dominators = dominator_tree(cx, entry);
    let region_blocks = dominated(cx, function, &dominators, save);
    let region: HashSet<BlockId> = region_blocks.iter().copied().collect();
    let exit_block = function.exit(cx).ok_or("a function without blocks")?;
    let old_uses: Vec<OperandId> = cx.value(entry_rsp).uses().to_vec();

    let before = cx
        .block(save)
        .operations()
        .iter()
        .copied()
        .find(|&op| !cx.has_trait(op, &Trait::Unscheduled))
        .ok_or("a save block without scheduled instructions")?;
    // A split edge may forward memory state from its predecessor directly, leaving only register
    // arguments. Frame setup is anchored at this block's top and can retain the original readiness
    // input in that case.
    let incoming_state = match cx.block(save).arguments().iter().copied().find(|&a| cx.value(a).ty == Type::State) {
        Some(argument) => argument,
        None => operand_value(cx, setup, 0),
    };
    // Flags the save block reads from its predecessor, or that live across an edge the teardown
    // goes on, survive a LEA.
    let flags_live_in = flags_live_into(cx, function);
    let (body_rsp, frame_state) =
        set_up(cx, function, before, entry_rsp, incoming_state, saved, size, pushes, flags_live_in.contains(&save));
    let setup_result = cx.operation(setup).results()[0];
    cx.replace_uses_with(setup_result, Some(frame_state));
    let known: HashSet<OperandId> = old_uses.iter().copied().collect();
    let setup_uses: Vec<OperandId> = cx.value(entry_rsp).uses().iter().copied().filter(|u| !known.contains(u)).collect();

    // Teardown on the edges into blocks that paths without a frame reach too.
    let mut at_end: HashMap<BlockId, ValueId> = HashMap::new();
    let blocks = function.blocks(cx).to_vec();
    for &block in &blocks {
        if !region.contains(&block) {
            continue;
        }
        for edge in cx.block(block).outgoing().to_vec() {
            let dest = cx.edge(edge).dest;
            if region.contains(&dest) || dest == exit_block {
                continue;
            }
            let state_operand = cx
                .edge(edge)
                .operands()
                .iter()
                .copied()
                .find(|&o| cx.value(value_of_operand(cx, o)).ty == Type::State)
                .ok_or("an edge out of the frame without a state")?;
            let terminator = cx.block(block).terminator().ok_or("a block without a terminator")?;
            let state = value_of_operand(cx, state_operand);
            let (restored, restored_state, popped) =
                tear_down(cx, terminator, body_rsp, state, pushes, size, flags_live_in.contains(&dest));
            cx.set_operand(state_operand, Some(restored_state));
            for operand in cx.edge(edge).operands().to_vec() {
                for &(register, value) in &popped {
                    if overlaps(cx, value_of_operand(cx, operand), register) {
                        cx.set_operand(operand, Some(value));
                    }
                }
            }
            at_end.insert(block, restored);
        }
    }

    let mut values = StackPointerValues { cx: &mut *cx, entry, entry_rsp, body_rsp, region: &region, at_end, at_entry: HashMap::new() };
    for use_ in old_uses {
        match values.cx.operand(use_).owner {
            OperandOwner::Edge(edge) => {
                let source = values.cx.edge(edge).source;
                let value = values.value_at_end(source);
                values.cx.set_operand(use_, Some(value));
            }
            OperandOwner::Operation(owner) => {
                let block = block_of(values.cx, owner);
                let value = if region.contains(&block) { body_rsp } else { values.value_at_entry(block) };
                values.cx.set_operand(use_, Some(value));
            }
        }
    }

    // The setup itself is a new use, absent from old_uses. Paths reaching it may already carry
    // RSP through block arguments (including loop phis). Reading the original entry value here
    // would keep two SSA owners of the same physical register live across those arguments.
    for use_ in setup_uses {
        let value = values.value_at_entry(save);
        values.cx.set_operand(use_, Some(value));
    }
    resolve_frame_addresses(cx, function, body_rsp, None)?;
    insert_epilogues(cx, function, body_rsp, frame_state, None, Some(&region), pushes)
}

/// What each push pushes: the value holding the caller's value in the register itself at the top
/// of `save`, or at the entry, where every callee-saved register holds it, the entry argument.
///
/// Ask before the spills go: a spill may be the last use keeping the value live up to `save`.
fn pushed_values(cx: &Context, function: &MIFunction, save: Option<BlockId>, pushes: &[CalleeSave]) -> Result<Vec<ValueId>> {
    if pushes.is_empty() {
        return Ok(Vec::new());
    }
    let Some(save) = save else {
        let entry = function.entry(cx).ok_or("a function without blocks")?;
        return pushes
            .iter()
            .map(|push| {
                cx.block(entry)
                    .arguments()
                    .iter()
                    .copied()
                    .find(|&a| assigned_register(cx, a) == Some(push.register))
                    .ok_or_else(|| format!("no entry argument for {}", push.register.name()))
            })
            .collect();
    };
    let liveness = compute_liveness(cx, function);
    let at_top: Vec<ValueId> = cx.block(save).arguments().iter().copied().chain(liveness[&save].live_in.iter()).collect();
    pushes
        .iter()
        .map(|push| saved_value(cx, push, at_top.iter().copied()).ok_or_else(|| "save_point() checked the pushes fit".to_string()))
        .collect()
}

/// The callee-saved registers frame layout decided to push, in push order: the one at the top of
/// the frame first.
fn pushes_of(cx: &Context, function: &MIFunction) -> Result<Vec<CalleeSave>> {
    let mut pushed: Vec<usize> = Vec::new();
    for reference in stack_addresses(cx, function)? {
        if function.stack_objects[reference.slot].pushed.is_some() && !pushed.contains(&reference.slot) {
            pushed.push(reference.slot);
        }
    }
    if pushed.is_empty() {
        return Ok(Vec::new());
    }
    let saves = callee_saves(cx, function, &spill_slots(cx, function)?);
    let mut pushes: Vec<CalleeSave> = Vec::new();
    for slot in pushed {
        let save = saves.iter().find(|save| save.slot == slot);
        match save {
            Some(save) if Some(save.register) == function.stack_objects[slot].pushed => pushes.push(save.clone()),
            _ => return Err(format!("slot {} pushed for {:?} holds another value", function.stack_objects[slot].name, function.stack_objects[slot].pushed)),
        }
    }
    pushes.sort_by_key(|push| -function.stack_objects[push.slot].offset.unwrap_or(0));
    Ok(pushes)
}

/// Replace FrameSetup and insert epilogues, preserving allocated SSA.
///
/// Requires scheduled, registers_assigned and frame_layouted; sets frame_lowered. A zero-sized
/// frame forwards its setup state without emitting adjustments.
pub fn x86_prologue_epilogue(cx: &mut Context, function: &mut MIFunction, policy: &X86Policy) -> Result<()> {
    lower_frame(cx, function, policy)?;
    function.properties.insert(FunctionProperty::FrameLowered);
    Ok(())
}

fn lower_frame(cx: &mut Context, function: &MIFunction, policy: &X86Policy) -> Result<()> {
    let has = |function: &MIFunction, property| function.properties.contains(&property);
    if !has(function, FunctionProperty::Scheduled)
        || !has(function, FunctionProperty::RegistersAssigned)
        || !has(function, FunctionProperty::FrameLayouted)
    {
        return Err("x86_prologue_epilogue needs scheduled, registers_assigned and frame_layouted".into());
    }
    if has(function, FunctionProperty::FrameLowered) {
        return Err("Frame is already lowered".into());
    }
    let use_frame_pointer = policy.decide_frame_pointer(cx, function) == FramePointerKind::All;
    if use_frame_pointer && function.frame_size < 8 {
        return Err("a frame pointer needs a frame".into());
    }
    let setups: Vec<OperationId> = function
        .blocks(cx)
        .iter()
        .flat_map(|&block| cx.block(block).operations().iter().copied())
        .filter(|&op| cx.opcode(op) == GenericOp::FrameSetup.id())
        .collect();
    if setups.len() > 1 {
        return Err("more than one FrameSetup".into());
    }
    if setups.is_empty() && function.frame_size != 0 {
        return Err("Nonempty frame requires FrameSetup".into());
    }
    let mut pushes = pushes_of(cx, function)?;
    if !pushes.is_empty() && use_frame_pointer {
        return Err("pushes with a frame pointer".into());
    }
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    let frame_size = function.frame_size as i64;
    let mut body_rsp: Option<ValueId> = None;
    if frame_size != 0 || !stack_addresses(cx, function)?.is_empty() {
        let existing = cx.block(entry).arguments().iter().copied().find(|&a| assigned_register(cx, a) == Some(R_RSP));
        body_rsp = Some(existing.unwrap_or_else(|| cx.add_argument(entry, fixed(R_RSP))));
    }
    if let Some(&setup) = setups.first() {
        let state = operand_value(cx, setup, 0);
        let save = if frame_size == 0 || use_frame_pointer { None } else { save_point(cx, function, setup, &pushes)? };
        let saved = pushed_values(cx, function, save, &pushes)?;
        // The pushes fill the slots now; `save_point` counted these stores among the blocks
        // needing the frame.
        let slots = spill_slots(cx, function)?;
        if let Some(save) = save {
            shrink_wrapped_frame(cx, function, setup, save, body_rsp.ok_or("no stack pointer")?, &mut pushes, &saved)?;
        } else if frame_size != 0 {
            let rsp = body_rsp.ok_or("no stack pointer")?;
            // Unscheduled FrameSetup has no execution position. Establish the frame before the
            // first scheduled instruction, including flag defs.
            let before = cx
                .block(entry)
                .operations()
                .iter()
                .copied()
                .find(|&op| !cx.has_trait(op, &Trait::Unscheduled))
                .ok_or("an entry without scheduled instructions")?;
            let old_uses: Vec<OperandId> = cx.value(rsp).uses().to_vec();
            let (rsp, state) = set_up(cx, function, before, rsp, state, &saved, frame_size, &mut pushes, false);
            for use_ in old_uses {
                cx.set_operand(use_, Some(rsp));
            }
            let mut state = state;
            let mut body_rbp = None;
            if use_frame_pointer {
                let (frame_pointer, new_state) = setup_frame_pointer(cx, function, before, rsp, state, frame_size);
                body_rbp = Some(frame_pointer);
                state = new_state;
            }
            let setup_result = cx.operation(setup).results()[0];
            cx.replace_uses_with(setup_result, Some(state));
            resolve_frame_addresses(cx, function, rsp, body_rbp)?;
            insert_epilogues(cx, function, rsp, state, body_rbp, None, &pushes)?;
        } else {
            let setup_result = cx.operation(setup).results()[0];
            cx.replace_uses_with(setup_result, Some(state));
        }
        cx.invalidate_operation(setup);
        for push in &pushes {
            remove_spills(cx, slots.get(&push.slot).ok_or("a pushed slot that is no spill slot")?);
            remove_unused(cx, function, &push.values);
        }
    }
    if frame_size == 0
        && let Some(rsp) = body_rsp
    {
        resolve_frame_addresses(cx, function, rsp, None)?;
    }
    Ok(())
}
