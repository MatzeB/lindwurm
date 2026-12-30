"""Lower frame setup and teardown to allocated x86 instructions.

Run after frame layout and register allocation, before block layout/emission.
The frame is set up where it is needed (shrink-wrapping, `save_point()` in
x86/frame.py): in the nearest block that dominates everything using it and
runs less often than the entry, outside any loop, or else at the entry. It is
torn down before every return or tail call the setup reaches, and on the edges
leaving the blocks it dominates towards blocks that are also reached without a
frame; such a block gets the stack pointer as a block argument.

With a frame pointer, setup first pushes RBP and copies RSP into RBP,
wherever the frame is set up; outside the blocks the setup dominates, RBP
holds the caller's value, or the value its teardown pops. A function with
dynamic stack allocations sets its frame up at the entry.
It then pushes the callee-saved registers frame layout chose and subtracts
whatever else the frame needs; tearing down adds that back and pops
them in reverse, the pops defining the values the returns and edges hand on.
The spills and reloads the pushes and pops replace go (regalloc/callee_saves.py).
PUSH/POP and SUB/ADD expose their RSP and EFLAGS results to ordinary MIR
verification; state operands/results preserve the frame-readiness dependency.
Symbolic frame addresses become numeric displacements with explicit RSP/RBP
bases. No scheduling or register allocation is needed afterwards.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import replace

from ir.ir import (
    INVALID_BLOCK,
    Block,
    BlockEdgeOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from mir import analyses
from mir.mifunction import (
    DYNAMIC_STACK,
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
from mir.registers import Register
from mir.stack_model import StackContentsType, StackModel
from mir.traits import UNSCHEDULED
from mir.verify_registers import assigned_register
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.callee_saves import (
    CalleeSave,
    callee_saves,
    overlaps,
    remove_spills,
    remove_unused,
    saved_value,
)
from regalloc.liveness import compute_liveness

from .callee_saves import X86_CALLEE_SAVE_HOOKS
from .combine import operand_value
from .combine import result as result_value
from .frame import (
    PUSH_SIZE,
    dominated,
    flags_live_into,
    may_shrink_wrap,
    save_point,
    setup_stores,
    spill_slots,
    stack_addresses,
    stored_slot,
)
from .gen.instructions import (
    I_ADD64ri32,
    I_LEA64r,
    I_MOV64mi32,
    I_MOV64mr,
    I_MOV64rr,
    I_POP64r,
    I_PUSH64r,
    I_SUB64ri32,
)
from .gen.registers import CLS_GR64, R_EFLAGS, R_R11, R_RBP, R_RSP
from .inline_asm import InlineAsmProperties
from .lifetime import discard_lifetimes
from .mutate import insert_before
from .operands import (
    ConstantAddress,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_op,
    add_state_res,
)
from .policy import X86Policy, function_policy
from .stack_probe import I_STACK_PROBE_FIXED, StackProbeProperties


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
        resolved = replace(properties, address=ConstantAddress(offset), base=base)
        if isinstance(operation.properties, InlineAsmProperties):
            asm = operation.properties.asm
            asm.entries = tuple(
                replace(entry, address=resolved, index=-1)
                if entry.address is properties
                else entry
                for entry in asm.entries
            )
        else:
            setattr(operation.properties, name, resolved)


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


def _adjust_stack_pointer(
    before: Operation, stack_pointer: Value, state: Value, size: int, keep_flags: bool
) -> tuple[Value, Value]:
    """Move the stack pointer by `size` bytes in front of `before`: with an
    ADD or SUB, or where flags are live there, `keep_flags`, with a LEA, as
    LLVM's emitSPUpdate does. Returns the new stack pointer and state."""
    if not keep_flags:
        opcode = I_ADD64ri32 if size > 0 else I_SUB64ri32
        stack_pointer, _, state = _adjust_stack(
            before, opcode, stack_pointer, state, abs(size)
        ).results
        return stack_pointer, state
    operation = Operation(I_LEA64r, INVALID_BLOCK, I_LEA64r.properties_type())
    add_address_op(
        operation, I_LEA64r.OP_src, ConstantAddress(size), stack_pointer, None, 0
    )
    result = add_reg_res(operation, I_LEA64r.RES_dst)
    assert isinstance(result.type, RegisterClassResult)
    result.type._register = R_RSP
    add_mi_operand(operation, type_state, state)
    state = operation.add_result(type_state)
    insert_before(before, operation)
    return result, state


def _push(
    before: Operation, value: Value, stack_pointer: Value, state: Value
) -> tuple[Value, Value]:
    push = Operation(I_PUSH64r, INVALID_BLOCK, I_PUSH64r.properties_type())
    add_state_op(push, I_PUSH64r.OP_state, state)
    add_reg_op(push, I_PUSH64r.OP_RSP, stack_pointer)
    add_reg_op(push, I_PUSH64r.OP_reg, value)
    state = add_state_res(push, I_PUSH64r.RES_state)
    stack_pointer = add_reg_res(push, I_PUSH64r.RES_RSP)
    insert_before(before, push)
    return stack_pointer, state


def _pop(
    before: Operation, register: Register, stack_pointer: Value, state: Value
) -> tuple[Value, Value, Value]:
    pop = Operation(I_POP64r, INVALID_BLOCK, I_POP64r.properties_type())
    add_state_op(pop, I_POP64r.OP_state, state)
    add_reg_op(pop, I_POP64r.OP_RSP, stack_pointer)
    state = add_state_res(pop, I_POP64r.RES_state)
    value = add_reg_res(pop, I_POP64r.RES_reg)
    assert isinstance(value.type, RegisterClassResult)
    value.type._register = register
    stack_pointer = add_reg_res(pop, I_POP64r.RES_RSP)
    insert_before(before, pop)
    return value, stack_pointer, state


def _set_up(
    before: Operation,
    stack_pointer: Value,
    state: Value,
    pushes: Sequence[Value],
    frame_size: int,
    saves: Sequence[CalleeSave] = (),
    keep_flags: bool = False,
    stores: Sequence[Operation] = (),
    probe_size: int | None = None,
) -> tuple[Value, Value]:
    """Push `pushes`, then each of `stores` in its place (`setup_stores()`
    in x86/frame.py), then subtract the rest of the frame after the last
    one, without writing flags if `keep_flags` or a flags value lives
    across that point. Returns the body's stack pointer and the
    frame-ready state."""
    for index, value in enumerate(pushes):
        stack_pointer, state = _push(before, value, stack_pointer, state)
        if saves and saves[index].slot.model is StackModel.CONTENTS_SSA:
            assert isinstance(state.owner, Operation)
            save = saves[index]
            save.contents = state.owner.add_result(StackContentsType(save.slot))
            function = before.block.parent
            assert isinstance(function, MIFunction)
            _replace_saved_contents(function, save)
    for store in stores:
        stack_pointer, state = _push(
            store, operand_value(store, I_MOV64mr.OP_src), stack_pointer, state
        )
        for stored in store.results:
            if isinstance(stored.type, StackContentsType):
                assert isinstance(state.owner, Operation)
                replace_uses_with(
                    stored,
                    state.owner.add_result(StackContentsType(stored.type.stack_object)),
                )
    if stores:
        operations = before.block.operations
        before = operations[operations.index(stores[-1]) + 1]
        keep_flags = keep_flags or _flags_live_across(before)
    rest = frame_size - PUSH_SIZE * (len(pushes) + len(stores))
    if probe_size is not None and rest >= probe_size:
        stack_pointer, state = _probe_frame(
            before, stack_pointer, state, rest, probe_size, keep_flags
        )
    elif rest:
        stack_pointer, state = _adjust_stack_pointer(
            before, stack_pointer, state, -rest, keep_flags
        )
    for store in stores:
        assert not result_value(store, I_MOV64mr.RES_state).uses
        invalidate_operation(store)
    return stack_pointer, state


def _probe_scratch_is_free(before: Operation) -> bool:
    """Check the actual post-allocation liveness at the probe insertion."""
    block = before.block
    function = block.parent
    assert isinstance(function, MIFunction)
    live = set(compute_liveness(set(), function)[block].live_out)
    for operation in reversed(block.operations):
        live.difference_update(operation.results)
        live.update(operand.value for operand in operation.operands)
        if operation is before:
            break
    units = R_R11.register_units | R_EFLAGS.register_units
    return not any(
        register.register_units & units
        for value in live
        if (register := assigned_register(value)) is not None
    )


def _probe_frame(
    before: Operation,
    stack_pointer: Value,
    state: Value,
    size: int,
    step: int,
    keep_flags: bool,
) -> tuple[Value, Value]:
    if size > 8 * step and not keep_flags and _probe_scratch_is_free(before):
        probe = Operation(
            I_STACK_PROBE_FIXED,
            INVALID_BLOCK,
            StackProbeProperties(step=step, size=size),
        )
        add_reg_op(probe, I_STACK_PROBE_FIXED.OP_RSP, stack_pointer)
        add_state_op(probe, I_STACK_PROBE_FIXED.OP_state, state)
        stack_pointer = add_reg_res(probe, I_STACK_PROBE_FIXED.RES_RSP)
        add_reg_res(probe, I_STACK_PROBE_FIXED.RES_scratch)
        add_reg_res(probe, I_STACK_PROBE_FIXED.RES_EFLAGS)
        state = add_state_res(probe, I_STACK_PROBE_FIXED.RES_state)
        insert_before(before, probe)
        return stack_pointer, state
    # Each push has already touched its part of the frame. Walk only the
    # remainder, keeping live flags via LEA and MOV.
    while size >= step:
        stack_pointer, state = _adjust_stack_pointer(
            before, stack_pointer, state, -step, keep_flags
        )
        probe = Operation(
            I_MOV64mi32, INVALID_BLOCK, I_MOV64mi32.properties_type(src=0)
        )
        add_state_op(probe, I_MOV64mi32.OP_state, state)
        add_address_op(
            probe, I_MOV64mi32.OP_dst, ConstantAddress(0), stack_pointer, None, 0
        )
        state = add_state_res(probe, I_MOV64mi32.RES_state)
        insert_before(before, probe)
        size -= step
    if size:
        return _adjust_stack_pointer(before, stack_pointer, state, -size, keep_flags)
    return stack_pointer, state


def _flags_live_across(before: Operation) -> bool:
    """Whether a flags value defined above `before` in its block is read at
    or below it."""
    operations = before.block.operations
    above = operations[: operations.index(before)]
    earlier = set(above)
    return any(
        assigned_register(value) is R_EFLAGS
        and any(
            not isinstance(use, OpOperand) or use.owner not in earlier
            for use in value.uses
        )
        for operation in above
        for value in operation.results
    )


def _replace_saved_contents(function: MIFunction, save: CalleeSave) -> None:
    """The push replaces every store of this one immutable caller value."""
    assert save.contents is not None
    for block in function.blocks:
        for operation in block.operations:
            for result in operation.results:
                if (
                    result is not save.contents
                    and isinstance(result.type, StackContentsType)
                    and result.type.stack_object is save.slot
                ):
                    replace_uses_with(result, save.contents)
        for argument in reversed(block.arguments.copy()):
            if (
                isinstance(argument.type, StackContentsType)
                and argument.type.stack_object is save.slot
            ):
                replace_uses_with(argument, save.contents)
                remove_block_argument(argument)


def _tear_down(
    before: Operation,
    stack_pointer: Value,
    state: Value,
    pushes: Sequence[CalleeSave],
    frame_size: int,
    keep_flags: bool = False,
) -> tuple[Value, Value, dict[Register, Value]]:
    """Add back what `_set_up()` subtracted and pop the pushed registers.
    Returns the stack pointer above those saves, the state after it, and
    the value each pop restores. A frame record, if present, is popped last."""
    rest = frame_size - PUSH_SIZE * len(pushes)
    if rest:
        stack_pointer, state = _adjust_stack_pointer(
            before, stack_pointer, state, rest, keep_flags
        )
    restored: dict[Register, Value] = {}
    for push in reversed(pushes):
        value, stack_pointer, state = _pop(before, push.register, stack_pointer, state)
        if push.contents is not None:
            assert isinstance(value.owner, Operation)
            assert isinstance(push.contents.type, StackContentsType)
            add_mi_operand(value.owner, push.contents.type, push.contents)
        restored[push.register] = value
    return stack_pointer, state, restored


def _setup_frame_pointer(
    before: Operation, stack_pointer: Value, state: Value
) -> tuple[Value, Value, Value]:
    """Push the caller's RBP, then make RBP point to the record, before
    any other pushes or local allocation. Return RSP, RBP and state."""
    function = before.block.parent
    assert isinstance(function, MIFunction)
    caller_rbp = _entry_register(function, R_RBP)
    old_uses = list(caller_rbp.uses)
    stack_pointer, state = _push(before, caller_rbp, stack_pointer, state)
    setup = Operation(I_MOV64rr, INVALID_BLOCK, I_MOV64rr.properties_type())
    add_reg_op(setup, I_MOV64rr.OP_src, stack_pointer)
    frame_pointer = add_reg_res(setup, I_MOV64rr.RES_dst)
    assert isinstance(frame_pointer.type, RegisterClassResult)
    frame_pointer.type._register = R_RBP
    add_mi_operand(setup, type_state, state)
    state = setup.add_result(type_state)
    insert_before(before, setup)
    for use in old_uses:
        use.set(frame_pointer)
    return stack_pointer, frame_pointer, state


def _stack_pointer_from_frame_pointer(
    before: Operation, frame_pointer: Value, pushed_size: int
) -> Value:
    """Discard dynamic allocations and locals, stopping below the pushes."""
    operation = Operation(I_LEA64r, INVALID_BLOCK, I_LEA64r.properties_type())
    add_address_op(
        operation,
        I_LEA64r.OP_src,
        ConstantAddress(-pushed_size),
        frame_pointer,
        None,
        0,
    )
    stack_pointer = add_reg_res(operation, I_LEA64r.RES_dst)
    assert isinstance(stack_pointer.type, RegisterClassResult)
    stack_pointer.type._register = R_RSP
    insert_before(before, operation)
    return stack_pointer


def _insert_epilogues(
    function: MIFunction,
    stack_pointer: Value,
    state: Value,
    frame_pointer: Value | None,
    framed: Callable[[Block], bool] | None = None,
    pushes: Sequence[CalleeSave] = (),
) -> None:
    exit_block = function.exit()
    rsp_argument = next(
        (arg for arg in exit_block.arguments if assigned_register(arg) is R_RSP), None
    )
    exit_indices = {
        assigned_register(argument): argument.number
        for argument in exit_block.arguments
    }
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
        if framed is not None and not framed(edge.source):
            continue
        terminator = edge.source.terminator()
        name = terminator.name
        assert isinstance(name, MIOperationName)
        assert name.control_flow is ControlFlowShape.EXIT
        assert rsp_argument is not None
        rsp_index = rsp_argument.number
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
        teardown_size = function.frame_size
        if rbp_argument is not None:
            assert frame_pointer is not None
            rbp_index = rbp_argument.number
            incoming_rbp = (
                edge.operands[rbp_index].value
                if rbp_index < len(edge.operands)
                else frame_pointer
            )
            if function.has_property(DYNAMIC_STACK):
                # Skip dynamic allocations and fixed locals in one step,
                # leaving RSP just below the callee-save pushes.
                teardown_size = PUSH_SIZE * len(pushes)
                incoming_rsp = _stack_pointer_from_frame_pointer(
                    terminator, incoming_rbp, teardown_size
                )
            else:
                teardown_size -= PUSH_SIZE
        restored_rsp, restored_state, popped = _tear_down(
            terminator, incoming_rsp, incoming_state, pushes, teardown_size
        )
        if rbp_argument is not None:
            restored_rbp, restored_rsp, restored_state = _pop(
                terminator, R_RBP, restored_rsp, restored_state
            )
            if rbp_argument.number < len(edge.operands):
                edge.operands[rbp_argument.number].set(restored_rbp)
        for register, value in popped.items():
            index = exit_indices.get(register)
            if index is not None and index < len(edge.operands):
                edge.operands[index].set(value)
        if rsp_index < len(edge.operands):
            edge.operands[rsp_index].set(restored_rsp)
        else:
            edge.add_operand(restored_rsp)
        if rbp_argument is not None and rbp_argument.number == len(edge.operands):
            edge.add_operand(restored_rbp)
        if state_input is not None:
            state_input.set(restored_state)
        else:
            add_mi_operand(terminator, type_state, restored_state)
            if state_output is not None:
                state_output.set(restored_state)


def _shrink_wrapped_frame(
    am: AnalysisManager[MIFunction],
    function: MIFunction,
    setup: Operation,
    save: Block,
    entry_rsp: Value,
    pushes: Sequence[CalleeSave],
    saved: Sequence[Value],
    stores: Sequence[Operation] = (),
    frame_pointer: bool = False,
    probe_size: int | None = None,
) -> None:
    """Set the frame up at the top of `save`, pushing `saved` and `stores`,
    and tear it down where control leaves the blocks `save` dominates.

    Inside those blocks the stack pointer is the one after the pushes and the
    SUB. Outside, it is the entry's, or where paths with and without a frame
    meet, a block argument the edges feed: the stack pointer is one register
    holding different values, and SSA names each (Braun et al., simple and
    efficient SSA construction, over the one variable). A pop on such an edge
    hands its value on in place of the one it overwrites, which `save_point()`
    made sure the edge passes as an operand. With `frame_pointer`, the setup
    starts with the frame record and RBP is a second such variable: the
    frame pointer inside, the caller's value or its pop outside.
    """
    size = function.frame_size
    dominators = am.get_analysis(analyses.dominators)
    region = set(dominated(function, dominators, save))
    exit_block = function.exit()
    old_uses = list(entry_rsp.uses)
    caller_rbp: Value | None = None
    old_rbp_uses: list[Operand] = []
    if frame_pointer:
        caller_rbp = _entry_register(function, R_RBP)
        old_rbp_uses = list(caller_rbp.uses)

    before = next(op for op in save.operations if not op.has_trait(UNSCHEDULED))
    # A split edge may forward memory state from its predecessor directly,
    # leaving only register arguments. Frame setup is anchored at this block's
    # top and can retain the original readiness input in that case.
    incoming_state = next(
        (
            argument
            for argument in save.arguments
            if isinstance(argument.type, StateType)
        ),
        setup.operands[0].value,
    )
    # Flags the save block reads from its predecessor, or that live across
    # an edge the teardown goes on, survive a LEA (doc/scheduling.md).
    flags_live_in = flags_live_into(function)
    body_rbp: Value | None = None
    stack_pointer = entry_rsp
    allocation_size = size
    if frame_pointer:
        stack_pointer, body_rbp, incoming_state = _setup_frame_pointer(
            before, stack_pointer, incoming_state
        )
        allocation_size -= PUSH_SIZE
    body_rsp, frame_state = _set_up(
        before,
        stack_pointer,
        incoming_state,
        saved,
        allocation_size,
        pushes,
        save in flags_live_in,
        stores,
        probe_size,
    )
    replace_uses_with(setup.results[0], frame_state)
    known = set(old_uses)
    setup_uses = [use for use in entry_rsp.uses if use not in known]
    rsp = _RegisterValues(function, region, entry_rsp, body_rsp)
    rbp = (
        None
        if caller_rbp is None or body_rbp is None
        else _RegisterValues(function, region, caller_rbp, body_rbp)
    )

    # Teardown on the edges into blocks that paths without a frame reach too.
    for block in function.blocks:
        if block not in region:
            continue
        for edge in block.outs:
            if edge.dest in region or edge.dest is exit_block:
                continue
            state_operand = next(
                operand
                for operand in edge.operands
                if isinstance(operand.value.type, StateType)
            )
            restored, restored_state, popped = _tear_down(
                block.terminator(),
                body_rsp,
                state_operand.value,
                pushes,
                allocation_size,
                edge.dest in flags_live_in,
            )
            if rbp is not None:
                popped_rbp, restored, restored_state = _pop(
                    block.terminator(), R_RBP, restored, restored_state
                )
                popped[R_RBP] = popped_rbp
                rbp.at_end[block] = popped_rbp
            state_operand.set(restored_state)
            for operand in edge.operands:
                for register, value in popped.items():
                    if overlaps(operand.value, register):
                        operand.set(value)
            rsp.at_end[block] = restored

    rsp.rename(old_uses)
    # The setup itself is a new use, absent from old_uses. Paths reaching it
    # may already carry RSP through block arguments (including loop phis).
    # Reading the original entry value here would keep two SSA owners of
    # the same physical register live across those arguments.
    for use in setup_uses:
        use.set(rsp.at_entry_of(save))
    if rbp is not None:
        assert caller_rbp is not None
        # _setup_frame_pointer() pointed every earlier use to the frame
        # pointer; outside the region they read the caller's value.
        rbp.rename(old_rbp_uses)
        for use in list(caller_rbp.uses):
            if isinstance(use, OpOperand) and use.owner.block is save:
                use.set(rbp.at_entry_of(save))
    _resolve_frame_addresses(function, body_rsp, body_rbp)
    _insert_epilogues(
        function, body_rsp, frame_state, body_rbp, region.__contains__, pushes
    )


def _entry_register(function: MIFunction, register: Register) -> Value:
    """The entry argument holding `register`, added if missing."""
    entry = function.entry()
    value = next(
        (arg for arg in entry.arguments if assigned_register(arg) is register), None
    )
    if value is None:
        value = entry.add_argument(FixedRegisterResult(register))
    return value


class _RegisterValues:
    """The SSA values of one register around a shrink-wrapped frame: the
    entry's value, `body` inside `region`, what a teardown leaves at the
    end of a block (`at_end`), and block arguments where those meet."""

    def __init__(
        self, function: MIFunction, region: set[Block], entry: Value, body: Value
    ) -> None:
        self.region = region
        register = assigned_register(entry)
        assert register is not None
        self.register = register
        self.body = body
        self.at_end: dict[Block, Value] = {}
        self.at_entry = {function.entry(): entry}

    def _known_end(self, block: Block) -> Value | None:
        restored = self.at_end.get(block)
        if restored is not None:
            return restored
        return self.body if block in self.region else self.at_entry.get(block)

    def at_end_of(self, block: Block) -> Value:
        known = self._known_end(block)
        return known if known is not None else self.at_entry_of(block)

    def at_entry_of(self, block: Block) -> Value:
        known = self.at_entry.get(block)
        if known is not None:
            return known

        # Visit predecessors in edge order. A join publishes its argument
        # before the walk follows its edges, so a backedge can read it.
        pending: list[tuple[Block, list[Value]]] = [(block, [])]
        while pending:
            current, incoming = pending[-1]
            edges = current.ins
            if len(edges) != 1 and current not in self.at_entry:
                self.at_entry[current] = current.add_argument(
                    FixedRegisterResult(self.register)
                )
            if len(incoming) < len(edges):
                source = edges[len(incoming)].source
                value = self._known_end(source)
                if value is None:
                    pending.append((source, []))
                else:
                    incoming.append(value)
                continue
            pending.pop()
            if len(edges) == 1:
                self.at_entry[current] = incoming[0]
            else:
                argument = self.at_entry[current]
                for edge, value in zip(edges, incoming, strict=True):
                    edge.add_operand(value)
                others = {value for value in incoming if value is not argument}
                if len(others) == 1:
                    # Every non-self edge brings the same value.
                    (value,) = others
                    _replace_argument(argument, value, self.at_entry)
        return self.at_entry[block]

    def rename(self, uses: Sequence[Operand]) -> None:
        """Point `uses`, which read the entry's value, to the value where
        each is."""
        for use in uses:
            if isinstance(use, BlockEdgeOperand):
                use.set(self.at_end_of(use.owner.source))
                continue
            assert isinstance(use, OpOperand)
            block = use.owner.block
            use.set(self.body if block in self.region else self.at_entry_of(block))


def _replace_argument(
    argument: Value, value: Value, at_entry: dict[Block, Value]
) -> None:
    for use in list(argument.uses):
        use.set(value)
    for block, known in at_entry.items():
        if known is argument:
            at_entry[block] = value
    remove_block_argument(argument)


def _pushed_values(
    function: MIFunction, save: Block | None, pushes: Sequence[CalleeSave]
) -> list[Value]:
    """What each push pushes: the value holding the caller's value in the
    register itself at the top of `save`, or at the entry, where every
    callee-saved register holds it, the entry argument.

    Ask before the spills go: a spill may be the last use keeping the value
    live up to `save`.
    """
    if not pushes:
        return []
    if save is None:
        entry = function.entry()
        return [
            next(
                argument
                for argument in entry.arguments
                if assigned_register(argument) is push.register
            )
            for push in pushes
        ]
    liveness = compute_liveness(set(), function)
    at_top = [*save.arguments, *liveness[save].live_in]
    values: list[Value] = []
    for push in pushes:
        value = saved_value(push, at_top)
        assert value is not None, "save_point() checked the pushes fit"
        values.append(value)
    return values


def _pushes(function: MIFunction) -> list[CalleeSave]:
    """The callee-saved registers frame layout decided to push, in push order:
    the one at the top of the frame first."""
    pushed = [
        slot
        for _, _, properties in stack_addresses(function)
        if properties.address is not None
        and isinstance(slot := properties.address.symbol_or_stackaddress, StackObject)
        and slot.pushed is not None
    ]
    if not pushed:
        return []
    saves = {
        save.slot: save
        for save in callee_saves(function, spill_slots(function), X86_CALLEE_SAVE_HOOKS)
    }
    pushes: list[CalleeSave] = []
    for slot in dict.fromkeys(pushed):
        save = saves.get(slot)
        assert save is not None and save.register is slot.pushed, (
            f"slot pushed for {slot.pushed} holds another value"
        )
        pushes.append(save)
    pushes.sort(key=lambda push: -(push.slot.offset or 0))
    return pushes


def _pushed_stores(
    function: MIFunction,
    setup: Operation,
    save: Block | None,
    pushes: Sequence[CalleeSave],
) -> list[Operation]:
    """The stores frame layout decided the setup pushes (`pushed_store`), in
    push order: the first of those `setup_stores()` finds at the top of the
    setup block."""
    marked = {
        slot
        for _, _, properties in stack_addresses(function)
        if properties.address is not None
        and isinstance(slot := properties.address.symbol_or_stackaddress, StackObject)
        and slot.pushed_store
    }
    if not marked:
        return []
    block = function.entry() if save is None else save
    found = setup_stores(setup, block, {push.slot for push in pushes})
    stores = found[: len(marked)]
    assert {stored_slot(store) for store in stores} == marked, (
        "the slots marked pushed_store are not those of the first stores at "
        "the top of the setup block"
    )
    return stores


@managed_pass
def x86_prologue_epilogue(
    function: MIFunction,
    policy: X86Policy | None = None,
    *,
    am: AnalysisManager[MIFunction] | None = None,
) -> None:
    """Replace FrameSetup and insert epilogues, preserving allocated SSA.

    Requires SCHEDULED, REGISTERS_ASSIGNED and FRAME_LAYOUTED; sets FRAME_LOWERED.
    A zero-sized frame forwards its setup state without emitting adjustments.
    """
    analyses.preserve_flow(am)
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(FRAME_LAYOUTED)
    assert not function.has_property(FRAME_LOWERED), "Frame is already lowered"
    am = am or AnalysisManager(function)
    discard_lifetimes(function)
    if policy is None:
        policy = function_policy(function)
    use_frame_pointer = policy.has_frame_pointer
    assert not use_frame_pointer or function.frame_size >= 8
    setups = [
        op
        for block in function.blocks
        for op in block.operations
        if op.name is FRAME_SETUP
    ]
    assert len(setups) <= 1
    assert setups or not function.frame_size, "Nonempty frame requires FrameSetup"
    pushes = _pushes(function)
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
        save = (
            save_point(function, setup, pushes, analysis=am)
            if function.frame_size and may_shrink_wrap(function, policy)
            else None
        )
        saved = _pushed_values(function, save, pushes)
        stores = _pushed_stores(function, setup, save, pushes)
        # The pushes fill the slots now; `save_point()` counted these stores
        # among the blocks needing the frame.
        slots = spill_slots(function)
        if save is not None:
            assert body_rsp is not None
            _shrink_wrapped_frame(
                am,
                function,
                setup,
                save,
                body_rsp,
                pushes,
                saved,
                stores,
                use_frame_pointer,
                policy.stack_probe_size,
            )
        elif function.frame_size:
            assert body_rsp is not None
            # Unscheduled FrameSetup has no execution position. Establish the
            # frame before the first scheduled instruction, including flag defs.
            before = next(
                op for op in entry.operations if not op.has_trait(UNSCHEDULED)
            )
            old_uses = list(body_rsp.uses)
            body_rbp = None
            allocation_size = function.frame_size
            if use_frame_pointer:
                body_rsp, body_rbp, state = _setup_frame_pointer(
                    before, body_rsp, state
                )
                allocation_size -= PUSH_SIZE
            body_rsp, state = _set_up(
                before,
                body_rsp,
                state,
                saved,
                allocation_size,
                pushes,
                stores=stores,
                probe_size=policy.stack_probe_size,
            )
            for use in old_uses:
                use.set(body_rsp)
            replace_uses_with(setup.results[0], state)
            _resolve_frame_addresses(function, body_rsp, body_rbp)
            _insert_epilogues(function, body_rsp, state, body_rbp, pushes=pushes)
        else:
            replace_uses_with(setup.results[0], state)
        invalidate_operation(setup)
        for push in pushes:
            remove_spills(slots[push.slot])
            remove_unused(function, push.values, X86_CALLEE_SAVE_HOOKS)
    if not function.frame_size and body_rsp is not None:
        _resolve_frame_addresses(function, body_rsp)
    function._frame_setup = None
    function.add_property(FRAME_LOWERED)
