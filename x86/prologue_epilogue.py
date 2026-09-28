"""Lower frame setup and teardown to allocated x86 instructions.

Run after frame layout and register allocation, before block layout/emission.
The frame is set up where it is needed (shrink-wrapping, `_save_point()`): in
the nearest block that dominates everything using it and runs less often than
the entry, outside any loop, or else at the entry. It is torn down before
every return or tail call the setup reaches, and on the edges leaving the
blocks it dominates towards blocks that are also reached without a frame;
such a block gets the stack pointer as a block argument. SUB/ADD expose their
RSP and EFLAGS results to ordinary MIR verification; state operands/results
preserve the frame-readiness dependency. Symbolic frame addresses become
numeric displacements with explicit RSP/RBP bases. No scheduling or register
allocation is needed afterwards. Push/pop selection is a future optimization.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import replace

from analysis.block_frequency import (
    compute_block_frequencies,
    compute_branch_probabilities,
)
from graph.dominance import DominatorTree, compute_dominator_tree
from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockArgument,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from mir.mifunction import (
    DYNAMIC_STACK,
    FRAME_LAYOUTED,
    FRAME_LOWERED,
    REGISTERS_ASSIGNED,
    SCHEDULED,
    MIFunction,
    edge_target_weight,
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

from .frame import stack_addresses
from .gen.instructions import I_ADD64ri32, I_LEA64r, I_MOV64mr, I_MOV64rm, I_SUB64ri32
from .gen.registers import CLS_GR64, R_EFLAGS, R_RBP, R_RSP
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


def _stack_pointer_from_frame_pointer(
    before: Operation, frame_pointer: Value, frame_size: int
) -> Value:
    operation = Operation(I_LEA64r, None, I_LEA64r.properties_type())
    add_address_op(
        operation,
        I_LEA64r.OP_src,
        ConstantAddress(-(frame_size - 8)),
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
        if framed is not None and not framed(edge.source):
            continue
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
            if function.has_property(DYNAMIC_STACK):
                # Dynamic allocas moved RSP; the frame pointer knows where
                # the body's RSP was.
                incoming_rsp = _stack_pointer_from_frame_pointer(
                    terminator, incoming_rbp, function.frame_size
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


def _frame_users(function: MIFunction, setup: Operation) -> list[Block] | None:
    """The blocks that need the frame: those taking the frame-readiness state
    of FrameSetup, which stack accesses and calls do, or addressing a stack
    object. None when something else holds on to it."""
    blocks: list[Block] = []
    for use in setup.results[0].uses:
        if not isinstance(use, OpOperand):
            return None
        blocks.append(use.owner.block)
    blocks += [operation.block for operation, _, _ in stack_addresses(function)]
    return blocks


def _flags_cross_blocks(function: MIFunction) -> bool:
    """Whether a flags value is read outside the block defining it. The SUB and
    ADD of a frame moved away from the entry and the returns would clobber it."""
    for block in function.blocks:
        values = [*block.arguments, *(r for op in block.operations for r in op.results)]
        for value in values:
            if assigned_register(value) is R_EFLAGS and any(
                not isinstance(use, OpOperand) or use.owner.block is not block
                for use in value.uses
            ):
                return True
    return False


def _save_point(function: MIFunction, setup: Operation) -> Block | None:
    """Where to set the frame up instead of the entry, or None for the entry.

    The nearest block dominating every user of the frame, moved out of any
    loop it is in, if it runs less often than the entry: a path that needs no
    frame, such as the base case of a recursion, then does without. Every
    edge leaving the blocks it dominates towards another block has to be a
    plain jump, which critical edge splitting provides, to take the teardown.
    """
    users = _frame_users(function, setup)
    entry = function.entry()
    if not users or _flags_cross_blocks(function):
        return None
    dominators = compute_dominator_tree(entry, predecessor_blocks, successor_blocks)
    if not all(dominators.is_reachable(block) for block in users):
        return None
    save = users[0]
    for block in users[1:]:
        save = dominators.nearest_common_dominator(save, block)
    loops = compute_loopinfo(entry, predecessor_blocks, successor_blocks)
    loop = loops.node2loop[save]
    while loop.parent is not None:
        header = loop.members[0]
        assert isinstance(header, Block)
        dominator = dominators.immediate_dominator(header)
        if dominator is None:
            return None
        save = dominator
        loop = loops.node2loop[save]
    if save is entry:
        return None
    frequencies = compute_block_frequencies(
        loops,
        compute_branch_probabilities(
            loops, successor_blocks, target_weight=edge_target_weight
        ),
    )
    if frequencies.bounded_weight(save) >= frequencies.bounded_weight(entry):
        return None
    exit_block = function.exit()
    for block in _dominated(function, dominators, save):
        for edge in block.outs:
            dest = edge.dest
            if dest is exit_block or dominators.dominates(save, dest):
                continue
            name = block.terminator().name
            assert isinstance(name, MIOperationName)
            if len(block.outs) != 1 or name.control_flow is not ControlFlowShape.JUMP:
                return None
    if not save.arguments or not isinstance(save.arguments[0].type, StateType):
        return None
    return save


def _dominated(
    function: MIFunction, dominators: DominatorTree[Block], block: Block
) -> list[Block]:
    return [
        other
        for other in function.blocks
        if dominators.is_reachable(other) and dominators.dominates(block, other)
    ]


def _shrink_wrapped_frame(
    function: MIFunction, setup: Operation, save: Block, entry_rsp: Value
) -> None:
    """Set the frame up at the top of `save` and tear it down where control
    leaves the blocks `save` dominates.

    Inside those blocks the stack pointer is the SUB's result. Outside, it is
    the entry's, or where paths with and without a frame meet, a block
    argument the edges feed: the stack pointer is one register holding
    different values, and SSA names each (Braun et al., simple and efficient
    SSA construction, over the one variable).
    """
    size = function.frame_size
    dominators = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    region = set(_dominated(function, dominators, save))
    exit_block = function.exit()
    old_uses = list(entry_rsp.uses)

    before = next(op for op in save.operations if not op.has_trait(UNSCHEDULED))
    prologue = _adjust_stack(before, I_SUB64ri32, entry_rsp, save.arguments[0], size)
    body_rsp, _, frame_state = prologue.results
    replace_uses_with(setup.results[0], frame_state)

    # Teardown on the edges into blocks that paths without a frame reach too.
    at_end: dict[Block, Value] = {}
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
            epilogue = _adjust_stack(
                block.terminator(), I_ADD64ri32, body_rsp, state_operand.value, size
            )
            restored, _, restored_state = epilogue.results
            state_operand.set(restored_state)
            at_end[block] = restored

    at_entry: dict[Block, Value] = {}

    def value_at_end(block: Block) -> Value:
        restored = at_end.get(block)
        if restored is not None:
            return restored
        return body_rsp if block in region else value_at_entry(block)

    def value_at_entry(block: Block) -> Value:
        known = at_entry.get(block)
        if known is not None:
            return known
        if block is function.entry():
            return entry_rsp
        if len(block.ins) == 1:
            value = value_at_end(block.ins[0].source)
            at_entry[block] = value
            return value
        argument = block.add_argument(FixedRegisterResult(R_RSP))
        at_entry[block] = argument
        incoming = [value_at_end(edge.source) for edge in block.ins]
        for edge, value in zip(block.ins, incoming, strict=True):
            edge.add_operand(value)
        others = {value for value in incoming if value is not argument}
        if len(others) == 1:
            # The same value on every edge: no argument needed after all.
            (value,) = others
            _replace_argument(argument, value, at_entry)
            return value
        return argument

    for use in old_uses:
        if isinstance(use, BlockEdgeOperand):
            use.set(value_at_end(use.owner.source))
            continue
        assert isinstance(use, OpOperand)
        if use.owner is prologue:
            continue
        block = use.owner.block
        use.set(body_rsp if block in region else value_at_entry(block))

    _resolve_frame_addresses(function, body_rsp)
    _insert_epilogues(function, body_rsp, frame_state, None, region.__contains__)


def _replace_argument(
    argument: BlockArgument, value: Value, at_entry: dict[Block, Value]
) -> None:
    for use in list(argument.uses):
        use.set(value)
    for block, known in at_entry.items():
        if known is argument:
            at_entry[block] = value
    remove_block_argument(argument)


def x86_prologue_epilogue(
    function: MIFunction, policy: X86Policy | None = None
) -> None:
    """Replace FrameSetup and insert epilogues, preserving allocated SSA.

    Requires SCHEDULED, REGISTERS_ASSIGNED and FRAME_LAYOUTED; sets FRAME_LOWERED.
    A zero-sized frame forwards its setup state without emitting adjustments.
    """
    assert function.has_property(SCHEDULED)
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(FRAME_LAYOUTED)
    assert not function.has_property(FRAME_LOWERED), "Frame is already lowered"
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
            None
            if not function.frame_size or use_frame_pointer
            else _save_point(function, setup)
        )
        if save is not None:
            assert body_rsp is not None
            _shrink_wrapped_frame(function, setup, save, body_rsp)
        elif function.frame_size:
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
