"""Lower frame setup and teardown to allocated x86 instructions.

Run after frame layout and register allocation, before block layout/emission.
The current policy establishes the frame at entry and restores it before every
return or tail call. SUB/ADD expose their RSP and EFLAGS results to ordinary MIR
verification; state operands/results preserve the frame-readiness dependency.
Symbolic frame addresses become numeric displacements with explicit RSP/RBP bases.
No scheduling or register allocation is needed afterwards. Push/pop selection
and shrink-wrapping are future optimizations.
"""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import (
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
)
from mir.mioperation import (
    ControlFlowShape,
    FixedRegisterResult,
    MIOperationName,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
)
from mir.mistack import FRAME_SETUP, StackObject
from mir.mistate import StateType, type_state
from mir.traits import UNSCHEDULED
from mir.verify_registers import assigned_register

from .encoding import ConstantAddress
from .frame import stack_addresses
from .gen.instructions import I_ADD64ri32, I_LEA64r, I_MOV64mr, I_MOV64rm, I_SUB64ri32
from .gen.registers import CLS_GR64, R_RBP, R_RSP
from .isel import add_address_op, add_reg_op, add_reg_res, add_state_op, add_state_res
from .mutate import insert_before
from .policy import DEFAULT_POLICY, X86Policy, has_frame_pointer


def _resolve_frame_addresses(
    function: MIFunction, stack_pointer: Value, frame_pointer: Value | None = None
) -> None:
    for operation, name, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject) and slot.offset is not None
        assert properties.base < 0, "Symbolic frame address already has a base"
        base_value = stack_pointer
        offset = address.offset + slot.offset
        if frame_pointer is not None and slot.outgoing_offset is None:
            base_value = frame_pointer
            offset -= function.frame_size - 8
        if not -(1 << 31) <= offset < 1 << 31:
            raise ValueError("Stack address exceeds the signed 32-bit displacement")
        # Operations can share address properties after rematerialization.
        base = add_mi_operand(
            operation, RegisterClassOperand(CLS_GR64), base_value
        ).number
        setattr(
            operation.properties,
            name,
            replace(
                properties,
                address=ConstantAddress(offset),
                base=base,
            ),
        )


def _adjust_stack(
    before: Operation,
    opcode: MIOperationName,
    stack_pointer: Value,
    state: Value,
    size: int,
) -> Operation:
    operation = Operation(opcode, before.block, opcode.properties_type(src2=size))
    add_reg_op(operation, opcode.OP_src1, stack_pointer)
    result = add_reg_res(operation, opcode.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = R_RSP
    add_reg_res(operation, opcode.RES_EFLAGS)
    add_mi_operand(operation, type_state, state)
    operation.add_result(type_state)
    operations = before.block.operations
    operations.insert(operations.index(before), operation)
    return operation


def _setup_frame_pointer(
    before: Operation, stack_pointer: Value, state: Value, frame_size: int
) -> tuple[Value, Value]:
    function = before.block.parent
    assert isinstance(function, MIFunction)
    caller_rbp = next(
        (arg for arg in function.entry().arguments if assigned_register(arg) is R_RBP),
        None,
    )
    if caller_rbp is None:
        caller_rbp = function.entry().add_argument(FixedRegisterResult(R_RBP))
    old_uses = list(caller_rbp.uses)
    save = Operation(I_MOV64mr, None, I_MOV64mr.properties_type())
    add_state_op(save, I_MOV64mr.OP_state, state)
    add_reg_op(save, I_MOV64mr.OP_src, caller_rbp)
    add_address_op(
        save, I_MOV64mr.OP_dst, ConstantAddress(frame_size - 8), stack_pointer, None, 0
    )
    state = add_state_res(save, I_MOV64mr.RES_state)
    insert_before(before, save)

    setup = Operation(I_LEA64r, None, I_LEA64r.properties_type())
    add_address_op(
        setup, I_LEA64r.OP_src, ConstantAddress(frame_size - 8), stack_pointer, None, 0
    )
    frame_pointer = add_reg_res(setup, I_LEA64r.RES_dst)
    assert isinstance(frame_pointer.type, RegisterClassResult)
    frame_pointer.type._register = R_RBP
    add_mi_operand(setup, type_state, state)
    state = setup.add_result(type_state)
    insert_before(before, setup)
    for use in old_uses:
        use.set(frame_pointer)
    return frame_pointer, state


def _restore_frame_pointer(
    before: Operation, frame_pointer: Value, state: Value
) -> tuple[Value, Value]:
    restore = Operation(I_MOV64rm, None, I_MOV64rm.properties_type())
    add_state_op(restore, I_MOV64rm.OP_state, state)
    add_address_op(
        restore, I_MOV64rm.OP_src, ConstantAddress(0), frame_pointer, None, 0
    )
    state = add_state_res(restore, I_MOV64rm.RES_state)
    caller_rbp = add_reg_res(restore, I_MOV64rm.RES_dst)
    assert isinstance(caller_rbp.type, RegisterClassResult)
    caller_rbp.type._register = R_RBP
    insert_before(before, restore)
    return caller_rbp, state


def _insert_epilogues(
    function: MIFunction,
    stack_pointer: Value,
    state: Value,
    frame_pointer: Value | None,
) -> None:
    exit_block = function.exit()
    rsp_argument = next(
        (arg for arg in exit_block.arguments if assigned_register(arg) is R_RSP), None
    )
    # Hand-written MIR may omit the ABI's stack-pointer argument. Keep the
    # restored value live through the exit in that case too.
    if rsp_argument is None and exit_block.ins:
        rsp_argument = exit_block.add_argument(FixedRegisterResult(R_RSP))
    rbp_argument = None
    if frame_pointer is not None:
        rbp_argument = next(
            (arg for arg in exit_block.arguments if assigned_register(arg) is R_RBP),
            None,
        )
        if rbp_argument is None and exit_block.ins:
            rbp_argument = exit_block.add_argument(FixedRegisterResult(R_RBP))
    for edge in exit_block.ins:
        terminator = edge.source.terminator()
        name = terminator.name
        assert isinstance(name, MIOperationName)
        assert name.control_flow is ControlFlowShape.EXIT
        assert rsp_argument is not None
        rsp_index = rsp_argument.index
        incoming_rsp = (
            edge.operands[rsp_index].value
            if rsp_index < len(edge.operands)
            else stack_pointer
        )
        # Tail calls consume state and define the exit edge's state themselves;
        # an epilogue before the call must consume the call's input, not its result.
        state_input = next(
            (
                terminator.operands[spec.operand_index]
                for spec in name.operands_results
                if isinstance(spec, ReadState)
            ),
            None,
        )
        state_output = next(
            (
                operand
                for operand in edge.operands
                if isinstance(operand.value.type, StateType)
            ),
            None,
        )
        incoming_state = (
            state_input.value
            if state_input is not None
            else state_output.value
            if state_output is not None
            else state
        )
        if rbp_argument is not None:
            assert frame_pointer is not None
            rbp_index = rbp_argument.index
            incoming_rbp = (
                edge.operands[rbp_index].value
                if rbp_index < len(edge.operands)
                else frame_pointer
            )
            restored_rbp, incoming_state = _restore_frame_pointer(
                terminator, incoming_rbp, incoming_state
            )
            if rbp_index < len(edge.operands):
                edge.operands[rbp_index].set(restored_rbp)
        epilogue = _adjust_stack(
            terminator, I_ADD64ri32, incoming_rsp, incoming_state, function.frame_size
        )
        restored_rsp, _, restored_state = epilogue.results
        if rsp_index < len(edge.operands):
            edge.operands[rsp_index].set(restored_rsp)
        else:
            edge.add_operand(restored_rsp)
        if rbp_argument is not None and rbp_argument.index == len(edge.operands):
            edge.add_operand(restored_rbp)
        if state_input is not None:
            state_input.set(restored_state)
        else:
            add_mi_operand(terminator, type_state, restored_state)
            if state_output is not None:
                state_output.set(restored_state)


def x86_prologue_epilogue(
    function: MIFunction, policy: X86Policy = DEFAULT_POLICY
) -> None:
    """Replace FrameSetup and insert epilogues, preserving allocated SSA.

    Requires SCHEDULED, REGISTERS_ASSIGNED and FRAME_LAYOUTED; sets FRAME_LOWERED.
    A zero-sized frame forwards its setup state without emitting adjustments.
    """
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(FRAME_LAYOUTED)
    assert not function.has_property(FRAME_LOWERED), "Frame is already lowered"
    use_frame_pointer = has_frame_pointer(function, policy)
    assert not use_frame_pointer or function.frame_size >= 8
    setups = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is FRAME_SETUP
    ]
    assert len(setups) <= 1
    assert setups or not function.frame_size, "Nonempty frame requires FrameSetup"
    entry = function.entry()
    body_rsp = None
    if function.frame_size or stack_addresses(function):
        body_rsp = next(
            (arg for arg in entry.arguments if assigned_register(arg) is R_RSP), None
        )
        if body_rsp is None:
            body_rsp = entry.add_argument(FixedRegisterResult(R_RSP))
    if setups:
        (setup,) = setups
        state = setup.operands[0].value
        if function.frame_size:
            assert body_rsp is not None
            # Unscheduled FrameSetup has no execution position. Establish the
            # frame before the first scheduled instruction, including flag defs.
            before = next(
                op for op in entry.operations if not op.has_trait(UNSCHEDULED)
            )
            old_uses = list(body_rsp.uses)
            prologue = _adjust_stack(
                before, I_SUB64ri32, body_rsp, state, function.frame_size
            )
            body_rsp, _, state = prologue.results
            for use in old_uses:
                use.set(body_rsp)
            body_rbp = None
            if use_frame_pointer:
                body_rbp, state = _setup_frame_pointer(
                    before, body_rsp, state, function.frame_size
                )
            replace_uses_with(setup.results[0], state)
            _resolve_frame_addresses(function, body_rsp, body_rbp)
            _insert_epilogues(function, body_rsp, state, body_rbp)
        else:
            replace_uses_with(setup.results[0], state)
        invalidate_operation(setup)
    if not function.frame_size and body_rsp is not None:
        _resolve_frame_addresses(function, body_rsp)
    function._frame_setup = None
    function.add_property(FRAME_LOWERED)
