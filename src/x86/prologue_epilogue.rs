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
use crate::hash::{HashMap, HashSet};

use crate::ir::{BlockId, OperandId, OperandOwner, OperationId, Trait, ValueId};
use crate::mir::generic::GenericOp;
use crate::mir::{
    ClassConstraint, Context, FixedRegister, FunctionProperty, MIFunction, OperationProperties,
    StackModel, Type, add_mi_operand,
};
use crate::x86::access::{block_of, operand_value, value_of_operand};
use crate::x86::builder::{Address, Built, Input, MachineBuilder};
use crate::x86::callee_saves::{
    CalleeSave, SpillSlot, callee_saves, overlaps, register_operand, remove_spills, remove_unused,
    saved_value,
};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::frame::{PUSH_SIZE, dominated, flags_live_into};
use crate::x86::instructions::{
    ADD64ri32, ControlFlow, LEA64r, MOV64mi32, MOV64mr, MOV64rr, Opcode, OperandSpec, POP64r,
    PUSH64r, PropKind, STACK_PROBE_FIXED, SUB64ri32,
};
use crate::x86::operands::{AddressProps, ConstantAddress, PropValue};
use crate::x86::policy::{FramePointerKind, X86Policy};
use crate::x86::regalloc::ordered::OrderedMap;
use crate::x86::regalloc::support::assigned_register;
use crate::x86::registers::{CLS_GR64, R_EFLAGS, R_R11, R_RBP, R_RSP, Register};
use crate::x86::schedule::pressure::compute_liveness;
use crate::x86::stack_ssa::stack_addresses;

type Result<T> = std::result::Result<T, String>;

// ---------------------------------------------------------------------------------------------
// Queries of `x86/frame.py` (in `x86::frame`), with the errors this pass reports.

/// The slots nothing but spills and reloads of whole general purpose registers access.
fn spill_slots(cx: &Context, function: &MIFunction) -> Result<OrderedMap<usize, SpillSlot>> {
    Ok(crate::x86::frame::spill_slots(
        cx,
        function,
        &stack_addresses(cx, function)?,
    ))
}

fn save_point(
    cx: &Context,
    function: &MIFunction,
    setup: OperationId,
    pushes: &[CalleeSave],
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<Option<BlockId>> {
    Ok(crate::x86::frame::save_point(
        cx, function, setup, pushes, am,
    ))
}

// ---------------------------------------------------------------------------------------------
// Building the instructions.

fn fixed(register: Register) -> Type {
    Type::Register(FixedRegister {
        register,
        subregister: None,
        early_clobber: false,
    })
}

/// Give the result `value` of a class the register register allocation would have.
fn assign(cx: &mut Context, value: ValueId, register: Register) {
    let Type::Class(class) = cx.value(value).ty.clone() else {
        panic!("a result in a register class")
    };
    cx.set_value_type(
        value,
        Type::Class(ClassConstraint {
            assigned: Some(register),
            ..class
        }),
    );
}

fn plain_address(offset: i64, base: ValueId) -> Address {
    Address {
        constant: Some(ConstantAddress::offset(offset)),
        base: Some(Input::Now(base)),
        ..Address::default()
    }
}

fn built(result: std::result::Result<Built, String>) -> Built {
    result.expect("a frame instruction")
}

/// `ADD`/`SUB` of `size` to the stack pointer in front of `before`.
fn adjust_stack(
    cx: &mut Context,
    before: OperationId,
    opcode: Opcode,
    sp: ValueId,
    state: ValueId,
    size: i64,
) -> (ValueId, ValueId) {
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
fn adjust_stack_pointer(
    cx: &mut Context,
    before: OperationId,
    sp: ValueId,
    state: ValueId,
    size: i64,
    keep_flags: bool,
) -> (ValueId, ValueId) {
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

fn push(
    cx: &mut Context,
    before: OperationId,
    value: ValueId,
    sp: ValueId,
    state: ValueId,
) -> (Built, ValueId, ValueId) {
    let block = block_of(cx, before);
    let push = built(
        MachineBuilder::new(PUSH64r, block)
            .before(before)
            .state(state)
            .reg("rsp", sp)
            .reg("reg", value)
            .build(cx),
    );
    let sp = push.result("rsp");
    let state = push.state().expect("a state result");
    (push, sp, state)
}

/// Pop into `register`. Returns the value, the stack pointer and the state.
fn pop(
    cx: &mut Context,
    before: OperationId,
    register: Register,
    sp: ValueId,
    state: ValueId,
) -> (Built, ValueId, ValueId, ValueId) {
    let block = block_of(cx, before);
    let pop = built(
        MachineBuilder::new(POP64r, block)
            .before(before)
            .state(state)
            .reg("rsp", sp)
            .build(cx),
    );
    let value = pop.result("reg");
    assign(cx, value, register);
    let sp = pop.result("rsp");
    let state = pop.state().expect("a state result");
    (pop, value, sp, state)
}

/// Push `pushes`, then each of `stores` in its place (`setup_stores` in `x86/frame.rs`), then
/// subtract the rest of the frame after the last one, without writing flags if `keep_flags` or a
/// flags value lives across that point. Returns the body's stack pointer and the frame-ready
/// state.
#[allow(clippy::too_many_arguments)]
fn set_up(
    cx: &mut Context,
    function: &MIFunction,
    mut before: OperationId,
    mut sp: ValueId,
    mut state: ValueId,
    pushes: &[ValueId],
    frame_size: i64,
    saves: &mut [CalleeSave],
    mut keep_flags: bool,
    stores: &[OperationId],
    probe_size: Option<i64>,
) -> (ValueId, ValueId) {
    for (index, &value) in pushes.iter().enumerate() {
        let (operation, new_sp, new_state) = push(cx, before, value, sp, state);
        sp = new_sp;
        state = new_state;
        if !saves.is_empty()
            && function.stack_objects[saves[index].slot].model == StackModel::ContentsSSA
        {
            let name = function.stack_objects[saves[index].slot].name.clone();
            let contents = cx.add_result(operation.op, Type::StackContents(name));
            saves[index].contents = Some(contents);
            replace_saved_contents(cx, function, contents);
        }
    }
    for &store in stores {
        let value = operand_value(cx, store, register_operand(MOV64mr, "src"));
        let (operation, new_sp, new_state) = push(cx, store, value, sp, state);
        sp = new_sp;
        state = new_state;
        for stored in cx.operation(store).results().to_vec() {
            if let Type::StackContents(name) = cx.value(stored).ty.clone() {
                let contents = cx.add_result(operation.op, Type::StackContents(name));
                cx.replace_uses_with(stored, Some(contents));
            }
        }
    }
    if let Some(&last) = stores.last() {
        let block = block_of(cx, last);
        let operations = cx.block(block).operations();
        let index = operations
            .iter()
            .position(|&op| op == last)
            .expect("in its block");
        before = operations[index + 1];
        keep_flags = keep_flags || flags_live_across(cx, before);
    }
    let rest = frame_size - PUSH_SIZE * (pushes.len() + stores.len()) as i64;
    if let Some(step) = probe_size.filter(|&step| rest >= step) {
        (sp, state) = probe_frame(cx, function, before, sp, state, rest, step, keep_flags);
    } else if rest != 0 {
        (sp, state) = adjust_stack_pointer(cx, before, sp, state, -rest, keep_flags);
    }
    for &store in stores {
        assert!(
            cx.operation(store)
                .results()
                .iter()
                .all(|&r| cx.value(r).ty != Type::State || cx.value(r).uses().is_empty()),
            "a pushed store's state is unused"
        );
        cx.invalidate_operation(store);
    }
    (sp, state)
}

/// Whether R11 and the flags are free at `before`, where a probe loop goes: the actual liveness
/// after allocation.
fn probe_scratch_is_free(cx: &Context, function: &MIFunction, before: OperationId) -> bool {
    let block = block_of(cx, before);
    let liveness = compute_liveness(cx, function);
    let mut live: HashSet<ValueId> = liveness[&block].live_out.iter().collect();
    for &operation in cx.block(block).operations().iter().rev() {
        for result in cx.operation(operation).results() {
            live.remove(result);
        }
        for &operand in cx.operation(operation).operands() {
            live.extend(cx.operand(operand).value);
        }
        if operation == before {
            break;
        }
    }
    !live
        .iter()
        .any(|&value| overlaps(cx, value, R_R11) || overlaps(cx, value, R_EFLAGS))
}

/// Subtract `size` bytes, `step` or more, from the stack pointer in front of `before`, touching
/// each `step` of them: a loop of more than 8 steps where R11 and the flags are free, else one by
/// one. Returns the new stack pointer and state.
#[allow(clippy::too_many_arguments)] // Python's `_probe_frame`.
fn probe_frame(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    mut sp: ValueId,
    mut state: ValueId,
    mut size: i64,
    step: i64,
    keep_flags: bool,
) -> (ValueId, ValueId) {
    let block = block_of(cx, before);
    if size > 8 * step && !keep_flags && probe_scratch_is_free(cx, function, before) {
        let probe = built(
            MachineBuilder::new(STACK_PROBE_FIXED, block)
                .before(before)
                .reg("rsp", sp)
                .state(state)
                .imm("step", step.into())
                .imm("size", size.into())
                .build(cx),
        );
        return (probe.result("rsp"), probe.state().expect("a state result"));
    }
    // Each push has already touched its part of the frame. Walk only the remainder, keeping live
    // flags via LEA and MOV.
    while size >= step {
        (sp, state) = adjust_stack_pointer(cx, before, sp, state, -step, keep_flags);
        let probe = built(
            MachineBuilder::new(MOV64mi32, block)
                .before(before)
                .state(state)
                .address("dst", plain_address(0, sp))
                .imm("src", 0)
                .build(cx),
        );
        state = probe.state().expect("a state result");
        size -= step;
    }
    if size != 0 {
        return adjust_stack_pointer(cx, before, sp, state, -size, keep_flags);
    }
    (sp, state)
}

/// Whether a flags value defined above `before` in its block is read at or below it.
fn flags_live_across(cx: &Context, before: OperationId) -> bool {
    let block = block_of(cx, before);
    let operations = cx.block(block).operations();
    let index = operations
        .iter()
        .position(|&op| op == before)
        .expect("in its block");
    let above = &operations[..index];
    let earlier: HashSet<OperationId> = above.iter().copied().collect();
    above.iter().any(|&operation| {
        cx.operation(operation).results().iter().any(|&value| {
            assigned_register(cx, value) == Some(R_EFLAGS)
                && cx
                    .value(value)
                    .uses()
                    .iter()
                    .any(|&use_| match cx.operand(use_).owner {
                        OperandOwner::Operation(owner) => !earlier.contains(&owner),
                        OperandOwner::Edge(_) => true,
                    })
        })
    })
}

/// The stores frame layout decided the setup pushes (`pushed_store`), in push order: the first
/// of those `setup_stores` finds at the top of the setup block.
fn pushed_stores(
    cx: &Context,
    function: &MIFunction,
    setup: OperationId,
    save: Option<BlockId>,
    pushes: &[CalleeSave],
) -> Result<Vec<OperationId>> {
    let marked: HashSet<usize> = stack_addresses(cx, function)?
        .iter()
        .map(|reference| reference.slot)
        .filter(|&slot| function.stack_objects[slot].pushed_store)
        .collect();
    if marked.is_empty() {
        return Ok(Vec::new());
    }
    let block = match save {
        Some(save) => save,
        None => function.entry(cx).ok_or("a function without blocks")?,
    };
    let saved: HashSet<usize> = pushes.iter().map(|push| push.slot).collect();
    let mut stores = crate::x86::frame::setup_stores(cx, function, setup, block, &saved)?;
    stores.truncate(marked.len());
    let slots = stores
        .iter()
        .map(|&store| crate::x86::frame::stored_slot(cx, function, store))
        .collect::<Result<HashSet<usize>>>()?;
    if slots != marked {
        return Err(
            "the slots marked pushed_store are not those of the first stores at the top \
                    of the setup block"
                .into(),
        );
    }
    Ok(stores)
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

/// Push the caller's RBP, then make RBP point to the record, before any other pushes or local
/// allocation. Returns RSP, RBP and the state.
fn setup_frame_pointer(
    cx: &mut Context,
    function: &MIFunction,
    before: OperationId,
    sp: ValueId,
    state: ValueId,
) -> (ValueId, ValueId, ValueId) {
    let caller_rbp = entry_register(cx, function, R_RBP);
    let old_uses: Vec<OperandId> = cx.value(caller_rbp).uses().to_vec();
    let (_, sp, state) = push(cx, before, caller_rbp, sp, state);
    let block = block_of(cx, before);
    let setup = built(
        MachineBuilder::new(MOV64rr, block)
            .before(before)
            .reg("src", sp)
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
    (sp, frame_pointer, state)
}

/// Discard dynamic allocations and locals, stopping below the pushes.
fn stack_pointer_from_frame_pointer(
    cx: &mut Context,
    before: OperationId,
    frame_pointer: ValueId,
    pushed_size: i64,
) -> ValueId {
    let block = block_of(cx, before);
    let lea = built(
        MachineBuilder::new(LEA64r, block)
            .before(before)
            .address("src", plain_address(-pushed_size, frame_pointer))
            .build(cx),
    );
    let sp = lea.result("dst");
    assign(cx, sp, R_RSP);
    sp
}

/// Symbolic frame addresses become numeric displacements from the stack pointer, or from the
/// frame pointer for everything but the outgoing arguments.
fn resolve_frame_addresses(
    cx: &mut Context,
    function: &MIFunction,
    stack_pointer: ValueId,
    frame_pointer: Option<ValueId>,
) -> Result<()> {
    for reference in stack_addresses(cx, function)? {
        let address = reference
            .properties
            .address
            .as_ref()
            .expect("a stack address");
        let slot = &function.stack_objects[reference.slot];
        let slot_offset = slot.offset.ok_or("a frame slot without an offset")?;
        assert!(
            reference.properties.base < 0,
            "Symbolic frame address already has a base"
        );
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
        add_mi_operand(
            cx,
            reference.operation,
            Some(base_value),
            Some(Type::Class(ClassConstraint::new(CLS_GR64))),
        );
        let opcode = opcode_of(cx, reference.operation).expect("an x86 instruction");
        let position = opcode
            .info()
            .properties()
            .iter()
            .position(|f| {
                f.name == reference.field && matches!(f.kind, PropKind::Address(_) | PropKind::Asm)
            })
            .expect("an address property");
        let replaced = AddressProps {
            address: Some(ConstantAddress::offset(offset)),
            base,
            ..reference.properties.clone()
        };
        let field = &mut cx
            .properties_mut::<OperationProperties>(reference.operation)
            .expect("MIR properties")
            .fields_mut()[position];
        if let PropValue::Asm(asm) = field {
            let old = asm.entries[reference.asm_index].address.clone().unwrap();
            let resolved = std::sync::Arc::new(replaced);
            for entry in &mut asm.entries {
                if entry
                    .address
                    .as_ref()
                    .is_some_and(|a| std::sync::Arc::ptr_eq(a, &old))
                {
                    entry.address = Some(resolved.clone());
                    entry.index = -1;
                }
            }
        } else {
            *field = PropValue::Mem(replaced);
        }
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
    let mut rsp_argument = arguments(cx)
        .into_iter()
        .find(|&a| assigned_register(cx, a) == Some(R_RSP));
    let mut exit_indices: HashMap<Option<Register>, usize> = HashMap::default();
    for argument in arguments(cx) {
        exit_indices.insert(assigned_register(cx, argument), cx.value(argument).number());
    }
    // Hand-written MIR may omit the ABI's stack-pointer argument. Keep the restored value live
    // through the exit in that case too.
    if rsp_argument.is_none() && !cx.block(exit_block).incoming().is_empty() {
        rsp_argument = Some(cx.add_argument(exit_block, fixed(R_RSP)));
    }
    let mut rbp_argument = None;
    if frame_pointer.is_some() {
        rbp_argument = arguments(cx)
            .into_iter()
            .find(|&a| assigned_register(cx, a) == Some(R_RBP));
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
        let terminator = cx
            .block(source)
            .terminator()
            .ok_or("a block without a terminator")?;
        let opcode =
            opcode_of(cx, terminator).ok_or("a terminator that is no machine instruction")?;
        if opcode.info().control_flow != ControlFlow::Exit {
            return Err("an edge into the exit that no exit instruction leaves".into());
        }
        let rsp_argument = rsp_argument.ok_or("an exit without a stack pointer argument")?;
        let rsp_index = cx.value(rsp_argument).number();
        let edge_operands = |cx: &Context| cx.edge(edge).operands().to_vec();
        let mut incoming_rsp = match edge_operands(cx).get(rsp_index) {
            Some(&operand) => value_of_operand(cx, operand),
            None => stack_pointer,
        };
        // Tail calls consume state and define the exit edge's state themselves; an epilogue
        // before the call must consume the call's input, not its result.
        let state_input: Option<OperandId> =
            opcode.info().operands().iter().find_map(|spec| match spec {
                OperandSpec::ReadState { operand } => {
                    Some(cx.operation(terminator).operands()[usize::from(*operand)])
                }
                _ => None,
            });
        let state_output: Option<OperandId> = edge_operands(cx)
            .into_iter()
            .find(|&o| cx.value(value_of_operand(cx, o)).ty == Type::State);
        let incoming_state = match (state_input, state_output) {
            (Some(input), _) => value_of_operand(cx, input),
            (None, Some(output)) => value_of_operand(cx, output),
            (None, None) => state,
        };
        let mut restored_rbp = None;
        let mut teardown_size = frame_size;
        if let Some(rbp_argument) = rbp_argument {
            let frame_pointer = frame_pointer.expect("a frame pointer");
            let rbp_index = cx.value(rbp_argument).number();
            let incoming_rbp = match edge_operands(cx).get(rbp_index) {
                Some(&operand) => value_of_operand(cx, operand),
                None => frame_pointer,
            };
            if function
                .properties
                .contains(&FunctionProperty::DynamicStack)
            {
                // Skip dynamic allocations and fixed locals in one step, leaving RSP just below
                // the callee-save pushes.
                teardown_size = PUSH_SIZE * pushes.len() as i64;
                incoming_rsp =
                    stack_pointer_from_frame_pointer(cx, terminator, incoming_rbp, teardown_size);
            } else {
                teardown_size -= PUSH_SIZE;
            }
        }
        let (mut restored_rsp, mut restored_state, popped) = tear_down(
            cx,
            terminator,
            incoming_rsp,
            incoming_state,
            pushes,
            teardown_size,
            false,
        );
        if let Some(rbp_argument) = rbp_argument {
            // The frame record is popped last.
            let (_, restored, new_rsp, new_state) =
                pop(cx, terminator, R_RBP, restored_rsp, restored_state);
            restored_rsp = new_rsp;
            restored_state = new_state;
            restored_rbp = Some(restored);
            if let Some(&operand) = edge_operands(cx).get(cx.value(rbp_argument).number()) {
                cx.set_operand(operand, Some(restored));
            }
        }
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
            && cx.value(rbp_argument).number() == edge_operands(cx).len()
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

/// The entry argument holding `register`, added if missing.
fn entry_register(cx: &mut Context, function: &MIFunction, register: Register) -> ValueId {
    let entry = function.entry(cx).expect("an entry block");
    let existing = cx
        .block(entry)
        .arguments()
        .iter()
        .copied()
        .find(|&a| assigned_register(cx, a) == Some(register));
    existing.unwrap_or_else(|| cx.add_argument(entry, fixed(register)))
}

/// The SSA values of one register around a shrink-wrapped frame: the entry's value, `body` inside
/// `region`, what a teardown leaves at the end of a block (`at_end`), and block arguments where
/// those meet (Braun et al., simple and efficient SSA construction). The predecessors are walked
/// with an explicit stack, so that a deep graph of joins does not exhaust the call stack.
struct RegisterValues<'a> {
    register: Register,
    body: ValueId,
    region: &'a HashSet<BlockId>,
    at_end: HashMap<BlockId, ValueId>,
    at_entry: HashMap<BlockId, ValueId>,
}

impl<'a> RegisterValues<'a> {
    fn new(
        cx: &Context,
        function: &MIFunction,
        region: &'a HashSet<BlockId>,
        entry: ValueId,
        body: ValueId,
    ) -> Self {
        let mut at_entry = HashMap::default();
        at_entry.insert(function.entry(cx).expect("an entry block"), entry);
        Self {
            register: assigned_register(cx, entry).expect("an assigned register"),
            body,
            region,
            at_end: HashMap::default(),
            at_entry,
        }
    }

    /// The value at the end of `block` if it is known without a walk.
    fn known_end(&self, block: BlockId) -> Option<ValueId> {
        if let Some(&restored) = self.at_end.get(&block) {
            return Some(restored);
        }
        if self.region.contains(&block) {
            Some(self.body)
        } else {
            self.at_entry.get(&block).copied()
        }
    }

    fn at_end_of(&mut self, cx: &mut Context, block: BlockId) -> ValueId {
        match self.known_end(block) {
            Some(known) => known,
            None => self.at_entry_of(cx, block),
        }
    }

    fn at_entry_of(&mut self, cx: &mut Context, block: BlockId) -> ValueId {
        if let Some(&known) = self.at_entry.get(&block) {
            return known;
        }
        // Visit predecessors in edge order. A join publishes its argument before the walk
        // follows its edges, so a backedge can read it.
        let mut pending: Vec<(BlockId, Vec<ValueId>)> = vec![(block, Vec::new())];
        while let Some((current, incoming)) = pending.last_mut() {
            let current = *current;
            let edges = cx.block(current).incoming().to_vec();
            if edges.len() != 1 && !self.at_entry.contains_key(&current) {
                let argument = cx.add_argument(current, fixed(self.register));
                self.at_entry.insert(current, argument);
            }
            if incoming.len() < edges.len() {
                let source = cx.edge(edges[incoming.len()]).source;
                match self.known_end(source) {
                    Some(value) => incoming.push(value),
                    None => pending.push((source, Vec::new())),
                }
                continue;
            }
            let (_, incoming) = pending.pop().expect("a pending block");
            if edges.len() == 1 {
                self.at_entry.insert(current, incoming[0]);
                continue;
            }
            let argument = self.at_entry[&current];
            for (&edge, &value) in edges.iter().zip(&incoming) {
                cx.add_operand(OperandOwner::Edge(edge), Some(value));
            }
            let mut others = incoming.iter().copied().filter(|&value| value != argument);
            if let Some(value) = others.next()
                && others.all(|other| other == value)
            {
                // Every non-self edge brings the same value.
                self.replace_argument(cx, argument, value);
            }
        }
        self.at_entry[&block]
    }

    fn replace_argument(&mut self, cx: &mut Context, argument: ValueId, value: ValueId) {
        for use_ in cx.value(argument).uses().to_vec() {
            cx.set_operand(use_, Some(value));
        }
        for known in self.at_entry.values_mut() {
            if *known == argument {
                *known = value;
            }
        }
        cx.remove_block_argument(argument);
    }

    /// Point `uses`, which read the entry's value, to the value where each is.
    fn rename(&mut self, cx: &mut Context, uses: &[OperandId]) {
        for &use_ in uses {
            let value = match cx.operand(use_).owner {
                OperandOwner::Edge(edge) => {
                    let source = cx.edge(edge).source;
                    self.at_end_of(cx, source)
                }
                OperandOwner::Operation(owner) => {
                    let block = block_of(cx, owner);
                    if self.region.contains(&block) {
                        self.body
                    } else {
                        self.at_entry_of(cx, block)
                    }
                }
            };
            cx.set_operand(use_, Some(value));
        }
    }
}

/// Set the frame up at the top of `save`, pushing `saved`, and tear it down where control leaves
/// the blocks `save` dominates.
///
/// Inside those blocks the stack pointer is the one after the pushes and the SUB. Outside, it is
/// the entry's, or where paths with and without a frame meet, a block argument the edges feed. A
/// pop on such an edge hands its value on in place of the one it overwrites, which `save_point`
/// made sure the edge passes as an operand. With `frame_pointer`, the setup starts with the frame
/// record and RBP is a second such variable: the frame pointer inside, the caller's value or its
/// pop outside.
// The parameters of Python's `_shrink_wrapped_frame`.
#[allow(clippy::too_many_arguments)]
fn shrink_wrapped_frame(
    cx: &mut Context,
    function: &MIFunction,
    setup: OperationId,
    save: BlockId,
    entry_rsp: ValueId,
    pushes: &mut [CalleeSave],
    saved: &[ValueId],
    stores: &[OperationId],
    frame_pointer: bool,
    probe_size: Option<i64>,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<()> {
    let size = function.frame_size as i64;
    function.entry(cx).ok_or("a function without blocks")?;
    let dominators = am.get_analysis((cx, function), crate::mir::analyses::dominators);
    let region_blocks = dominated(cx, function, &dominators, save);
    let region: HashSet<BlockId> = region_blocks.iter().copied().collect();
    let exit_block = function.exit(cx).ok_or("a function without blocks")?;
    let old_uses: Vec<OperandId> = cx.value(entry_rsp).uses().to_vec();
    let mut caller_rbp = None;
    let mut old_rbp_uses: Vec<OperandId> = Vec::new();
    if frame_pointer {
        let value = entry_register(cx, function, R_RBP);
        old_rbp_uses = cx.value(value).uses().to_vec();
        caller_rbp = Some(value);
    }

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
    let mut incoming_state = match cx
        .block(save)
        .arguments()
        .iter()
        .copied()
        .find(|&a| cx.value(a).ty == Type::State)
    {
        Some(argument) => argument,
        None => operand_value(cx, setup, 0),
    };
    // Flags the save block reads from its predecessor, or that live across an edge the teardown
    // goes on, survive a LEA.
    let flags_live_in = flags_live_into(cx, function);
    let mut body_rbp = None;
    let mut stack_pointer = entry_rsp;
    let mut allocation_size = size;
    if frame_pointer {
        let (sp, rbp, state) =
            setup_frame_pointer(cx, function, before, stack_pointer, incoming_state);
        stack_pointer = sp;
        body_rbp = Some(rbp);
        incoming_state = state;
        allocation_size -= PUSH_SIZE;
    }
    let (body_rsp, frame_state) = set_up(
        cx,
        function,
        before,
        stack_pointer,
        incoming_state,
        saved,
        allocation_size,
        pushes,
        flags_live_in.contains(&save),
        stores,
        probe_size,
    );
    let setup_result = cx.operation(setup).results()[0];
    cx.replace_uses_with(setup_result, Some(frame_state));
    let known: HashSet<OperandId> = old_uses.iter().copied().collect();
    let setup_uses: Vec<OperandId> = cx
        .value(entry_rsp)
        .uses()
        .iter()
        .copied()
        .filter(|u| !known.contains(u))
        .collect();
    let mut rsp = RegisterValues::new(cx, function, &region, entry_rsp, body_rsp);
    let mut rbp = match (caller_rbp, body_rbp) {
        (Some(caller), Some(body)) => {
            Some(RegisterValues::new(cx, function, &region, caller, body))
        }
        _ => None,
    };

    // Teardown on the edges into blocks that paths without a frame reach too.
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
            let terminator = cx
                .block(block)
                .terminator()
                .ok_or("a block without a terminator")?;
            let state = value_of_operand(cx, state_operand);
            let (mut restored, mut restored_state, mut popped) = tear_down(
                cx,
                terminator,
                body_rsp,
                state,
                pushes,
                allocation_size,
                flags_live_in.contains(&dest),
            );
            if let Some(rbp) = &mut rbp {
                let (_, popped_rbp, sp, state) =
                    pop(cx, terminator, R_RBP, restored, restored_state);
                (restored, restored_state) = (sp, state);
                popped.push((R_RBP, popped_rbp));
                rbp.at_end.insert(block, popped_rbp);
            }
            cx.set_operand(state_operand, Some(restored_state));
            for operand in cx.edge(edge).operands().to_vec() {
                for &(register, value) in &popped {
                    if overlaps(cx, value_of_operand(cx, operand), register) {
                        cx.set_operand(operand, Some(value));
                    }
                }
            }
            rsp.at_end.insert(block, restored);
        }
    }

    rsp.rename(cx, &old_uses);
    // The setup itself is a new use, absent from old_uses. Paths reaching it may already carry
    // RSP through block arguments (including loop phis). Reading the original entry value here
    // would keep two SSA owners of the same physical register live across those arguments.
    for use_ in setup_uses {
        let value = rsp.at_entry_of(cx, save);
        cx.set_operand(use_, Some(value));
    }
    if let (Some(rbp), Some(caller_rbp)) = (&mut rbp, caller_rbp) {
        // setup_frame_pointer() pointed every earlier use to the frame pointer; outside the
        // region they read the caller's value.
        rbp.rename(cx, &old_rbp_uses);
        for use_ in cx.value(caller_rbp).uses().to_vec() {
            if let OperandOwner::Operation(owner) = cx.operand(use_).owner
                && cx.operation(owner).block == Some(save)
            {
                let value = rbp.at_entry_of(cx, save);
                cx.set_operand(use_, Some(value));
            }
        }
    }
    resolve_frame_addresses(cx, function, body_rsp, body_rbp)?;
    insert_epilogues(
        cx,
        function,
        body_rsp,
        frame_state,
        body_rbp,
        Some(&region),
        pushes,
    )
}

/// What each push pushes: the value holding the caller's value in the register itself at the top
/// of `save`, or at the entry, where every callee-saved register holds it, the entry argument.
///
/// Ask before the spills go: a spill may be the last use keeping the value live up to `save`.
fn pushed_values(
    cx: &Context,
    function: &MIFunction,
    save: Option<BlockId>,
    pushes: &[CalleeSave],
) -> Result<Vec<ValueId>> {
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
    let at_top: Vec<ValueId> = cx
        .block(save)
        .arguments()
        .iter()
        .copied()
        .chain(liveness[&save].live_in.iter())
        .collect();
    pushes
        .iter()
        .map(|push| {
            saved_value(cx, push, at_top.iter().copied())
                .ok_or_else(|| "save_point() checked the pushes fit".to_string())
        })
        .collect()
}

/// The callee-saved registers frame layout decided to push, in push order: the one at the top of
/// the frame first.
fn pushes_of(cx: &Context, function: &MIFunction) -> Result<Vec<CalleeSave>> {
    let mut pushed: Vec<usize> = Vec::new();
    for reference in stack_addresses(cx, function)? {
        if function.stack_objects[reference.slot].pushed.is_some()
            && !pushed.contains(&reference.slot)
        {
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
            Some(save) if Some(save.register) == function.stack_objects[slot].pushed => {
                pushes.push(save.clone())
            }
            _ => {
                return Err(format!(
                    "slot {} pushed for {:?} holds another value",
                    function.stack_objects[slot].name.escaped(),
                    function.stack_objects[slot].pushed
                ));
            }
        }
    }
    pushes.sort_by_key(|push| -function.stack_objects[push.slot].offset.unwrap_or(0));
    Ok(pushes)
}

/// Replace FrameSetup and insert epilogues, preserving allocated SSA.
///
/// Requires scheduled, registers_assigned and frame_layouted; sets frame_lowered. A zero-sized
/// frame forwards its setup state without emitting adjustments.
pub fn x86_prologue_epilogue(
    cx: &mut Context,
    function: &mut MIFunction,
    policy: &X86Policy,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<()> {
    lower_frame(cx, function, policy, am)?;
    function.properties.insert(FunctionProperty::FrameLowered);
    Ok(())
}

/// Drop lifetime boundaries after contents reconstruction and coloring (Python
/// `discard_lifetimes`): forward their memory state, keeping any fresh contents versions as a
/// `LIFETIME_CONTENTS` definition, since later accesses and joins may still read them. No
/// boundary then materializes an address or needs a physical frame.
fn discard_lifetimes(cx: &mut Context, function: &MIFunction) {
    use crate::x86::instructions::{LIFETIME_CONTENTS, LIFETIME_END, LIFETIME_START};
    for block in function.blocks(cx).to_vec() {
        for operation in cx.block(block).operations().to_vec() {
            let opcode = crate::x86::extension_analysis::opcode_of(cx, operation);
            if opcode != Some(LIFETIME_START) && opcode != Some(LIFETIME_END) {
                continue;
            }
            let results = cx.operation(operation).results().to_vec();
            if results.len() > 1 {
                let position = cx
                    .block(block)
                    .operations()
                    .iter()
                    .position(|&o| o == operation)
                    .expect("in its block");
                let contents = crate::x86::builder::MachineBuilder::new(LIFETIME_CONTENTS, block)
                    .build(cx)
                    .expect("a contents definition")
                    .op;
                cx.move_operation(contents, block, position);
                for &result in &results[1..] {
                    let ty = cx.value(result).ty.clone();
                    assert!(matches!(ty, Type::StackContents(_)), "stack contents");
                    let new = cx.add_result(contents, ty);
                    cx.replace_uses_with(result, Some(new));
                }
            }
            let state = crate::x86::access::operand_value(cx, operation, 0);
            cx.replace_uses_with(results[0], Some(state));
            cx.invalidate_operation(operation);
        }
    }
}

fn lower_frame(
    cx: &mut Context,
    function: &MIFunction,
    policy: &X86Policy,
    am: &mut crate::mir::analyses::Manager<'_>,
) -> Result<()> {
    let has = |function: &MIFunction, property| function.properties.contains(&property);
    if !has(function, FunctionProperty::Scheduled)
        || !has(function, FunctionProperty::RegistersAssigned)
        || !has(function, FunctionProperty::FrameLayouted)
    {
        return Err(
            "x86_prologue_epilogue needs scheduled, registers_assigned and frame_layouted".into(),
        );
    }
    if has(function, FunctionProperty::FrameLowered) {
        return Err("Frame is already lowered".into());
    }
    discard_lifetimes(cx, function);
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
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    let frame_size = function.frame_size as i64;
    let mut body_rsp: Option<ValueId> = None;
    if frame_size != 0 || !stack_addresses(cx, function)?.is_empty() {
        let existing = cx
            .block(entry)
            .arguments()
            .iter()
            .copied()
            .find(|&a| assigned_register(cx, a) == Some(R_RSP));
        body_rsp = Some(existing.unwrap_or_else(|| cx.add_argument(entry, fixed(R_RSP))));
    }
    if let Some(&setup) = setups.first() {
        let state = operand_value(cx, setup, 0);
        let save = if frame_size != 0 && crate::x86::frame::may_shrink_wrap(cx, function, policy) {
            save_point(cx, function, setup, &pushes, am)?
        } else {
            None
        };
        let saved = pushed_values(cx, function, save, &pushes)?;
        let stores = pushed_stores(cx, function, setup, save, &pushes)?;
        // The pushes fill the slots now; `save_point` counted these stores among the blocks
        // needing the frame.
        let slots = spill_slots(cx, function)?;
        if let Some(save) = save {
            shrink_wrapped_frame(
                cx,
                function,
                setup,
                save,
                body_rsp.ok_or("no stack pointer")?,
                &mut pushes,
                &saved,
                &stores,
                use_frame_pointer,
                policy.stack_probe_size,
                am,
            )?;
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
            let (mut rsp, mut state) = (rsp, state);
            let mut body_rbp = None;
            let mut allocation_size = frame_size;
            if use_frame_pointer {
                let (new_rsp, frame_pointer, new_state) =
                    setup_frame_pointer(cx, function, before, rsp, state);
                rsp = new_rsp;
                body_rbp = Some(frame_pointer);
                state = new_state;
                allocation_size -= PUSH_SIZE;
            }
            let (rsp, state) = set_up(
                cx,
                function,
                before,
                rsp,
                state,
                &saved,
                allocation_size,
                &mut pushes,
                false,
                &stores,
                policy.stack_probe_size,
            );
            for use_ in old_uses {
                cx.set_operand(use_, Some(rsp));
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
            remove_spills(
                cx,
                slots
                    .get(&push.slot)
                    .ok_or("a pushed slot that is no spill slot")?,
            );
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
