"""Select allocas that move the stack pointer, for x86/isel/__init__.py.

An alloca outside the entry block, or of a size only known at run time, is
dynamic: every execution takes new memory below the stack pointer, as a C
variable-length array does. `lower_dynamic_allocas()` first rewrites each
into an `alloca i8` of its size in bytes, rounded up to the 16 bytes that keep
the stack pointer aligned for calls. `select_dynamic_alloca()` subtracts it
from a copy of RSP, or from the previous alloca's pointer in the block, which
equals RSP then, copies the difference into RSP and the new RSP out as the
pointer, so that whatever uses the pointer, a call too, follows the write.
`llvm.stacksave` is a copy of RSP, or the block's previous alloca pointer,
and `llvm.stackrestore` a copy into RSP, selected in the same walk
(`select_dynamic_allocas()`). The write of RSP and the copies out of it take
the state of their alloca or call (`thread_stack_state()`), so that a
restore follows the loads, stores and calls that may still use the memory
it releases, and every read of an RSP value precedes the next write.

RSP is one register holding a new value after every such copy, so
`thread_stack_pointer()` gives it SSA form once selection has built the whole
CFG: a block's copy of RSP reads the value current at its position, each
copy into it makes the next, the exit edges read the one current at the
returns, with block arguments where paths meet (`ir/ssa_construction.py`).
The allocas are selected in program order up front, which orders those of
one block. Within a block, every reader of an RSP value precedes the next
write, in the state chain or as its input, so the scheduler never has two
RSP values live at once, which it could not repair, RSP being unspillable.
A second subtraction reading RSP too broke oggenc's two variable-length
arrays; it subtracts from the first pointer instead.

The function gets the DYNAMIC_STACK property, as does one with a restore:
stack objects are then addressed through the frame pointer, and the
epilogue restores RSP from it.
The pointer is the new RSP itself, where the outgoing argument area of a
fixed frame would be, so a call with stack arguments allocates an area of
its own below the arrays (`select_call_area()`, `release_call_area()`),
whose RSP writes are threaded like the allocas'. An invoke cannot release
its area behind it, being a terminator, and the unwinder enters its landing
pad with RSP as it was at the call: `save_stack_around_invokes()` saves RSP
before each invoke with stack arguments and restores it at the start of
both successors, as `llvm.stacksave` and `llvm.stackrestore`.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from dataclasses import replace

from ir.ir import Block, Operation, Value
from ir.mutate import remove_block_argument, replace_uses_with
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_predecessors,
    ssa_values,
    ssa_write,
)
from isel import generic_ops
from isel import matchers as g
from isel.call_signature import call_argument_attributes
from isel.calling_convention import CallingConvention, StackBlock
from isel.generic_build import (
    build,
    build_iconst,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ops import (
    AllocaProperties,
    BinOpProperties,
    BranchProperties,
    BuiltinCallProperties,
    CastProperties,
)
from isel.isel import Forward, isel_map_value, isel_parent
from isel.returns_twice import returns_twice
from isel.rewrite_utils import set_operand
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from mir.critical_edges import split_edge
from mir.mifunction import DYNAMIC_STACK, MIFunction
from mir.mioperation import (
    FixedRegisterResult,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import state_operand, state_result, type_state
from mir.returns_twice import is_dispatch

from .. import isel
from ..calling_convention import decide_calling_conv, memory_arguments
from ..gen import instructions as insn
from ..gen.registers import R_RSP
from ..operands import (
    ConstantAddress,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_reg_res_direct,
)
from ..stack_probe import I_STACK_PROBE_DYNAMIC, StackProbeProperties
from .isel_context import X86ISel

STACK_ALIGNMENT = 16
_I64 = IntegerType(64)


def is_dynamic_alloca(alloca: Operation, function: MIFunction) -> bool:
    """Whether `alloca` moves the stack pointer: outside the entry block, of
    a size known only at run time, or aligned beyond the stack's 16 bytes,
    which `lower_dynamic_allocas()` has marked."""
    return (
        alloca.block is not function.entry()
        or g.int_constant(alloca.operands[0].value) is None
        or alloca.props(AllocaProperties).dynamic_size_lowered
    )


def _alignment(alloca: Operation, layout: DataLayout) -> int:
    return alloca.props(AllocaProperties).align or layout.abi_alignment(
        alloca.props(AllocaProperties).allocated_type
    )


def lower_dynamic_allocas(function: MIFunction) -> bool:
    """Rewrite each dynamic alloca, and each aligned beyond 16 bytes, into an
    `alloca i8` of its size in bytes, a multiple of 16, keeping an alignment
    above 16; whether there was one."""
    layout = function.data_layout
    allocas = [
        instruction
        for block in function
        for instruction in block
        if instruction.name is generic_ops.I_Alloca
        and (
            is_dynamic_alloca(instruction, function)
            or _alignment(instruction, layout) > STACK_ALIGNMENT
        )
        and not instruction.props(AllocaProperties).dynamic_size_lowered
    ]
    if not allocas:
        return False
    for alloca in allocas:
        if (
            alloca.props(AllocaProperties).inalloca
            or alloca.props(AllocaProperties).swifterror
        ):
            raise ValueError("inalloca and swifterror allocations are not supported")
        alignment = _alignment(alloca, layout)
        element_size = layout.alloc_size(alloca.props(AllocaProperties).allocated_type)
        count = alloca.operands[0].value
        size: Value
        if g.int_constant(count) is not None:
            count_type = g.value_type(count)
            assert isinstance(count_type, IntegerType)
            # Unsigned, like any alloca count.
            elements = (
                g.operation(count).props(generic_ops.IConstProperties).value
                & (1 << count_type.bits) - 1
            )
            total = element_size * elements
            total = (total + STACK_ALIGNMENT - 1) & -STACK_ALIGNMENT
            if total >= 1 << 31:
                raise ValueError("Alloca size exceeds a signed 32-bit immediate")
            size = build_iconst(function_of(alloca), _I64, total)
        else:
            count_type = g.value_type(count)
            assert isinstance(count_type, IntegerType)
            if count_type.bits < 64:
                count = build_value(
                    alloca.block, generic_ops.I_ZExt, _I64, (count,), CastProperties()
                )
            elif count_type.bits > 64:
                count = build_value(
                    alloca.block, generic_ops.I_Trunc, _I64, (count,), CastProperties()
                )
            if element_size != 1:
                count = build_value(
                    alloca.block,
                    generic_ops.I_Mul,
                    _I64,
                    (
                        count,
                        build_iconst(function_of(alloca), _I64, element_size),
                    ),
                    BinOpProperties(),
                )
            rounded = build_value(
                alloca.block,
                generic_ops.I_Add,
                _I64,
                (
                    count,
                    build_iconst(function_of(alloca), _I64, STACK_ALIGNMENT - 1),
                ),
                BinOpProperties(),
            )
            size = build_value(
                alloca.block,
                generic_ops.I_And,
                _I64,
                (
                    rounded,
                    build_iconst(function_of(alloca), _I64, -STACK_ALIGNMENT),
                ),
                BinOpProperties(),
            )
        set_operand(alloca, 0, size)
        alloca.properties = replace(
            alloca.props(AllocaProperties),
            allocated_type=IntegerType(8),
            align=max(alignment, STACK_ALIGNMENT),
            dynamic_size_lowered=True,
        )
    return True


# An operation that reads RSP or writes it, in program order: True for a
# read of its first operand, which threading sets, False for a write of its
# first result.
type StackAccess = tuple[Operation, bool]


def select_dynamic_alloca(
    ctx: X86ISel, alloca: Operation, base: Value | None
) -> tuple[Value, list[StackAccess]]:
    """Subtract the alloca's bytes from `base` and copy the difference into
    RSP; the pointer is a copy of the new RSP, so that what uses it follows
    the write, calls included, which read no RSP. `base` is a value equal to
    RSP, the previous pointer or saved stack pointer in the block, or None
    for a copy of RSP, which reads the entry's RSP until
    `thread_stack_pointer()`. The write and the pointer take the alloca's
    state. The pointer and the operations of RSP, with whether they read
    it."""
    ctx.function.add_property(DYNAMIC_STACK)
    block = isel_parent(ctx, alloca)
    accesses: list[StackAccess] = []
    if base is None:
        base = _copy_stack_pointer(ctx, block)
        assert isinstance(base.owner, Operation)
        accesses.append((base.owner, True))
    size = alloca.operands[0].value
    if g.int_constant(size) is not None:
        op = insn.I_SUB64ri32
        operation = new_mi_operation(
            op,
            block,
            op.properties_type(
                src2=g.operation(size).props(generic_ops.IConstProperties).value
            ),
        )
        add_reg_op(operation, op.OP_src1, base)
    else:
        op = insn.I_SUB64rr
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_src1, base)
        isel._isel_reg_op(ctx, operation, op.OP_src2, size)
    difference = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    alignment = alloca.props(AllocaProperties).align or STACK_ALIGNMENT
    if alignment > STACK_ALIGNMENT:
        op = insn.I_AND64ri32
        operation = new_mi_operation(op, block, op.properties_type(src2=-alignment))
        add_reg_op(operation, op.OP_src1, difference)
        difference = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
    step = ctx.policy.stack_probe_size
    if step is not None and (g.int_constant(size) != 0 or alignment > STACK_ALIGNMENT):
        move = _probe_dynamic_target(block, _entry_stack_pointer(ctx), difference, step)
        stack_pointer = move.results[0]
        accesses.append((move, True))
    else:
        move = new_mi_operation(insn.I_MOV64rr, block)
        add_reg_op(move, insn.I_MOV64rr.OP_src, difference)
        stack_pointer = add_reg_res_direct(move, FixedRegisterResult(R_RSP))
    accesses.append((move, False))
    pointer = isel._register_move(ctx, block, insn.I_MOV64rr, stack_pointer)
    assert isinstance(pointer.owner, Operation)
    ctx.stack_state_chains[alloca] = [move, pointer.owner]
    isel_map_value(ctx, alloca, pointer)
    return pointer, accesses


def _copy_stack_pointer(ctx: X86ISel, block: Block) -> Value:
    return isel._register_move(ctx, block, insn.I_MOV64rr, _entry_stack_pointer(ctx))


_PTR = PointerType(0)


def call_area_alignment(convention: CallingConvention) -> int:
    """Required RSP alignment before the call pushes its return address."""
    return max(
        STACK_ALIGNMENT,
        max(
            (
                location.align
                for location in convention.argument_locations
                if isinstance(location, StackBlock)
            ),
            default=0,
        ),
    )


def has_overaligned_call(function: MIFunction) -> bool:
    """Whether an outgoing byval area may need to realign RSP."""
    for block in function:
        for call in block.operations:
            if call.name not in (generic_ops.I_Call, generic_ops.I_Invoke):
                continue
            for index in range(g.call_properties(call).num_arguments):
                attributes = call_argument_attributes(call, index)
                if not any(
                    attr.name == "byval" and not attr.is_string for attr in attributes
                ):
                    continue
                (memory,) = memory_arguments((attributes,), function.data_layout)
                assert memory is not None
                if memory.align > STACK_ALIGNMENT:
                    return True
    return False


def save_stack_around_invokes(function: MIFunction, vector_bits: int) -> bool:
    """In a function with a dynamic stack, call `llvm.stacksave` before each
    invoke that passes arguments on the stack and `llvm.stackrestore` of
    what it saved at the start of its landing pad and of a new block on its
    normal edge, which release the invoke's argument area on either path;
    whether there was one. An edge into the dispatch block of abnormal
    edges gets none: the `longjmp` taking it restores the stack pointer.
    `vector_bits` is the widest vector register the calling convention
    passes in."""
    if not any(
        (
            instruction.name is generic_ops.I_Alloca
            and is_dynamic_alloca(instruction, function)
        )
        or stack_intrinsic(instruction) == "stackrestore"
        for block in function
        for instruction in block
    ) and not has_overaligned_call(function):
        return False
    invokes = [
        block.terminator()
        for block in function.blocks
        if block.operations
        and block.terminator().name is generic_ops.I_Invoke
        and _stack_argument_bytes(block.terminator(), function, vector_bits)
    ]
    for invoke in invokes:
        if returns_twice(invoke):
            # Its normal edge enters its arrival, which the dispatch block
            # enters too; no block may come between (`arrival_call()`).
            raise ValueError(
                "A returns-twice call with stack arguments in a function "
                "with a dynamic stack"
            )
        block = invoke.block
        incoming = state_operand(invoke)
        saved, saved_state = build_values(
            block,
            generic_ops.I_BuiltinCall,
            (_PTR, type_state),
            (incoming.value,),
            BuiltinCallProperties(
                callee_name="llvm.stacksave.p0",
                function_type=FunctionType(_PTR, (), False),
                num_arguments=0,
            ),
        )
        incoming.set(saved_state)
        after = state_result(invoke)
        normal = split_edge(function, block.outs[0])
        restored = _restore_stack(normal, saved, after)
        for operand in normal.outs[0].operands:
            if operand.value is after:
                operand.set(restored)
        build(normal, generic_ops.I_Br, (), BranchProperties())
        # The landing pad, where there is one; the edge into the dispatch
        # block takes the jump of a `longjmp`, which sets the stack pointer
        # of its destination itself (doc/returns_twice.md).
        for edge in block.outs[1:]:
            pad = edge.dest
            if is_dispatch(pad):
                continue
            entry_state = pad.arguments[0]
            restored = _restore_stack(pad, saved, entry_state)
            replace_uses_with(entry_state, restored)
            restore = restored.owner
            assert isinstance(restore, Operation)
            state_operand(restore).set(entry_state)
    return bool(invokes)


def _restore_stack(block: Block, saved: Value, state: Value) -> Value:
    """`llvm.stackrestore` of `saved` in `block`, taking `state`; its state."""
    (restored,) = build_values(
        block,
        generic_ops.I_BuiltinCall,
        (type_state,),
        (saved, state),
        BuiltinCallProperties(
            callee_name="llvm.stackrestore.p0",
            function_type=FunctionType(typ_void, (_PTR,), False),
            num_arguments=1,
        ),
    )
    return restored


def _stack_argument_bytes(
    call: Operation, function: MIFunction, vector_bits: int
) -> int:
    """The bytes of stack arguments `call` passes, as selection's
    `_call_convention()` decides them for a call without an ABI plan."""
    arguments = g.call_arguments(call)
    attributes = [
        call_argument_attributes(call, index) for index in range(len(arguments))
    ]
    return decide_calling_conv(
        g.call_properties(call).function_type,
        for_call=True,
        argument_types=[g.value_type(argument) for argument in arguments],
        byval=memory_arguments(attributes, function.data_layout),
        vector_bits=vector_bits,
        convention=g.call_properties(call).calling_convention,
    ).stack_end()


def saves_stack_before(invoke: Operation) -> bool:
    """Whether `save_stack_around_invokes()` saved RSP before `invoke`."""
    state = state_operand(invoke).value
    return isinstance(state.owner, Operation) and stack_intrinsic(state.owner) == (
        "stacksave"
    )


def stack_intrinsic(instruction: Operation) -> str | None:
    """ "stacksave" or "stackrestore" for a call of that intrinsic."""
    if instruction.name is not generic_ops.I_BuiltinCall:
        return None
    name = instruction.props(BuiltinCallProperties).callee_name
    for intrinsic in ("stacksave", "stackrestore"):
        if name in (f"llvm.{intrinsic}", f"llvm.{intrinsic}.p0"):
            return intrinsic
    return None


def select_stack_save(
    ctx: X86ISel, call: Operation, base: Value | None
) -> tuple[Value, list[StackAccess]]:
    """`llvm.stacksave`: `base` if a value equal to RSP is at hand, else a
    copy of RSP, which takes the call's state so that the next write of RSP
    comes after it. The saved value and the operations reading RSP."""
    if base is not None:
        ctx.stack_state_chains[call] = []
        isel_map_value(ctx, call, base)
        return base, []
    saved = _copy_stack_pointer(ctx, isel_parent(ctx, call))
    assert isinstance(saved.owner, Operation)
    ctx.stack_state_chains[call] = [saved.owner]
    isel_map_value(ctx, call, saved)
    return saved, [(saved.owner, True)]


def select_stack_restore(ctx: X86ISel, call: Operation) -> list[StackAccess]:
    """`llvm.stackrestore`: copy the saved value into RSP. The copy takes the
    call's state, so that it follows whatever may still use the memory it
    releases: the loads, stores and calls before it."""
    ctx.function.add_property(DYNAMIC_STACK)
    block = isel_parent(ctx, call)
    move = new_mi_operation(insn.I_MOV64rr, block)
    isel._isel_reg_op(ctx, move, insn.I_MOV64rr.OP_src, g.call_arguments(call)[0])
    add_reg_res_direct(move, FixedRegisterResult(R_RSP))
    ctx.stack_state_chains[call] = [move]
    return [(move, False)]


def select_dynamic_allocas(ctx: X86ISel) -> None:
    """Select every dynamic alloca, stacksave and stackrestore in program
    order, recording the operations that read and write RSP."""
    function = ctx.source
    accesses = ctx.stack_accesses
    for block in function:
        # A selected value equal to RSP at this point of the block.
        base: Value | None = None
        saved = False
        for instruction in block:
            if instruction.name is generic_ops.I_Alloca and is_dynamic_alloca(
                instruction, function
            ):
                if (
                    saved
                    and block is function.entry()
                    and g.int_constant(instruction.operands[0].value) is not None
                ):
                    # An over-aligned static alloca has to outlive any
                    # restore, as if it were in the frame.
                    raise ValueError(
                        "An alloca aligned beyond 16 bytes after llvm.stacksave"
                    )
                base, accesses[instruction] = select_dynamic_alloca(
                    ctx, instruction, base
                )
            elif (intrinsic := stack_intrinsic(instruction)) == "stacksave":
                saved = True
                base, accesses[instruction] = select_stack_save(ctx, instruction, base)
            elif intrinsic == "stackrestore":
                accesses[instruction] = select_stack_restore(ctx, instruction)
                # The next reader copies RSP again, which orders it after
                # the restore.
                base = None


def select_call_area(
    ctx: X86ISel, call: Operation, size: int, alignment: int, state: Value
) -> tuple[Value, Value, Value | None]:
    """Allocate `size` bytes for the stack arguments of `call` in a function
    with a dynamic stack, where the arrays start at RSP: a LEA of RSP minus
    them into RSP, taking `state`. With stricter alignment save the old RSP
    and round down the new one before writing it. Return the new RSP,
    the resulting state, and the original RSP when it was saved.
    `release_call_area()` restores the original stack pointer."""
    rsp = _entry_stack_pointer(ctx)
    step = ctx.policy.stack_probe_size
    saved = None
    if alignment > STACK_ALIGNMENT:
        block = isel_parent(ctx, call)
        saved = _copy_stack_pointer(ctx, block)
        assert isinstance(saved.owner, Operation)
        lea = new_mi_operation(insn.I_LEA64r, block)
        add_address_op(
            lea, insn.I_LEA64r.OP_src, ConstantAddress(-size), saved, None, 0
        )
        unaligned = add_reg_res(lea, insn.I_LEA64r.RES_dst)
        op = insn.I_AND64ri32
        align = new_mi_operation(op, block, op.properties_type(src2=-alignment))
        add_reg_op(align, op.OP_src1, unaligned)
        target = add_reg_res(align, op.RES_dst)
        add_reg_res(align, op.RES_EFLAGS)
        accesses = [(saved.owner, True)]
        if step is None:
            operation = _write_call_rsp(ctx, call, target, state)
        else:
            operation = _probe_dynamic_target(block, rsp, target, step)
            accesses.append((operation, True))
            _append_call_area_state(ctx, operation, state)
        accesses.append((operation, False))
        ctx.stack_accesses[call] = accesses
    elif step is None:
        operation = _adjust_stack_pointer(ctx, call, rsp, -size, state)
        ctx.stack_accesses[call] = [(operation, True), (operation, False)]
    else:
        block = isel_parent(ctx, call)
        assert size > 0
        target = new_mi_operation(insn.I_LEA64r, block)
        add_address_op(
            target, insn.I_LEA64r.OP_src, ConstantAddress(-size), rsp, None, 0
        )
        operation = _probe_dynamic_target(
            block, rsp, add_reg_res(target, insn.I_LEA64r.RES_dst), step
        )
        _append_call_area_state(ctx, operation, state)
        ctx.stack_accesses[call] = [
            (target, True),
            (operation, True),
            (operation, False),
        ]
    return operation.results[0], operation.results[-1], saved


def _probe_dynamic_target(
    block: Block, rsp: Value, target: Value, step: int
) -> Operation:
    opcode = I_STACK_PROBE_DYNAMIC
    operation = new_mi_operation(opcode, block, StackProbeProperties(step=step))
    add_reg_op(operation, opcode.OP_RSP, rsp)
    add_reg_op(operation, opcode.OP_target, target)
    add_reg_res(operation, opcode.RES_RSP)
    add_reg_res(operation, opcode.RES_scratch)
    add_reg_res(operation, opcode.RES_EFLAGS)
    return operation


def release_call_area(
    ctx: X86ISel,
    call: Operation,
    stack_pointer: Value,
    size: int,
    state: Value,
    saved: Value | None,
) -> Value:
    """Release the outgoing area, restoring the saved pointer if aligned."""
    operation = (
        _adjust_stack_pointer(ctx, call, stack_pointer, size, state)
        if saved is None
        else _write_call_rsp(ctx, call, saved, state)
    )
    ctx.stack_accesses[call].append((operation, False))
    return operation.results[1]


def _write_call_rsp(
    ctx: X86ISel, call: Operation, pointer: Value, state: Value
) -> Operation:
    op = insn.I_MOV64rr
    operation = new_mi_operation(op, isel_parent(ctx, call))
    add_reg_op(operation, op.OP_src, pointer)
    add_reg_res_direct(operation, FixedRegisterResult(R_RSP))
    _append_call_area_state(ctx, operation, state)
    return operation


def _append_call_area_state(ctx: X86ISel, operation: Operation, state: Value) -> None:
    if g.is_selected(state, ctx.function):
        add_mi_operand(operation, type_state, state)
    else:
        isel._set_or_enqueue_state(ctx, add_mi_operand(operation, type_state), state)
    operation.add_result(type_state)


def _adjust_stack_pointer(
    ctx: X86ISel, call: Operation, stack_pointer: Value, offset: int, state: Value
) -> Operation:
    op = insn.I_LEA64r
    operation = new_mi_operation(op, isel_parent(ctx, call))
    add_address_op(
        operation, op.OP_src, ConstantAddress(offset), stack_pointer, None, 0
    )
    assert operation.operands[0].value is stack_pointer
    add_reg_res_direct(operation, FixedRegisterResult(R_RSP))
    _append_call_area_state(ctx, operation, state)
    return operation


def thread_stack_state(ctx: X86ISel, instruction: Operation) -> Value | Forward | None:
    """Thread the state of a dynamic alloca, stacksave or stackrestore
    through the operations selected for it; None if it has none."""
    chain = ctx.stack_state_chains.get(instruction)
    if chain is None:
        return None
    if not chain:
        return isel._isel_builtin_state(ctx, instruction)
    first, *rest = chain
    isel._set_or_enqueue_state(
        ctx, add_mi_operand(first, type_state), isel._state_input(ctx, instruction)
    )
    state = first.add_result(type_state)
    for operation in rest:
        add_mi_operand(operation, type_state, state)
        state = operation.add_result(type_state)
    return state


def _entry_stack_pointer(ctx: X86ISel) -> Value:
    for callee_saved in ctx.callee_saves:
        constraint = callee_saved.entry.type
        if isinstance(constraint, FixedRegisterResult) and constraint.register is R_RSP:
            return callee_saved.entry
    raise AssertionError("The entry block has no RSP argument")


def thread_stack_pointer(ctx: X86ISel) -> None:
    """Give RSP SSA form over the finished CFG: each copy of RSP reads the
    value current at its position, each copy into it makes a new one, the
    exit edges read the one at the returns."""
    if not ctx.stack_accesses:
        return
    function = ctx.function
    entry = function.entry()
    entry_rsp = _entry_stack_pointer(ctx)
    exit_block = function.exit()
    (exit_rsp,) = (
        callee_saved.exit
        for callee_saved in ctx.callee_saves
        if callee_saved.entry is entry_rsp
    )
    # In program order: calls are selected in the order of the worklist.
    by_block: dict[Block, list[StackAccess]] = {}
    for source_block in ctx.source:
        for instruction in source_block:
            for access in ctx.stack_accesses.get(instruction, ()):
                by_block.setdefault(access[0].block, []).append(access)

    # The value each block leaves behind is known before any is read.
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, entry_rsp)
    for block, accesses in by_block.items():
        writes = [operation for operation, reads in accesses if not reads]
        if writes:
            ssa_write(ssa_values(construct, block), 0, writes[-1].results[0])
    blocks = [block for block in function.blocks if block is not exit_block]
    for block in blocks:
        ssa_seal_predecessors(ssa_values(construct, block))

    def at_end(block: Block) -> Value:
        return ssa_read(ssa_values(construct, block), 0, FixedRegisterResult(R_RSP))

    for block, accesses in by_block.items():
        # What the first copy of a block reads comes from its predecessors:
        # an argument where they pass different values.
        current: Value
        if block is entry:
            current = entry_rsp
        elif len(block.ins) == 1:
            current = at_end(block.ins[0].source)
        else:
            argument = block.add_argument(FixedRegisterResult(R_RSP))
            for edge in block.ins:
                edge.add_operand(at_end(edge.source))
            incoming = {edge.operands[argument.number].value for edge in block.ins}
            current = argument
            if len(incoming) == 1:
                (current,) = incoming
                remove_block_argument(argument)
        for operation, reads in accesses:
            if reads:
                operation.operands[0].set(current)
            else:
                current = operation.results[0]
    for edge in exit_block.ins:
        edge.operands[exit_rsp.number].set(at_end(edge.source))
    # SSA construction shares the supplied type while discovering arguments.
    for block in blocks:
        for argument in block.arguments:
            if isinstance(argument.type, FixedRegisterResult):
                argument.type = FixedRegisterResult(argument.type.register)
