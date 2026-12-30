"""Lower dynamic alloca sizes and thread the selected stack pointer.

Before legalization, lower_dynamic_allocas marks allocations that move
the stack pointer. A target with per-call stack arguments can then use
save_stack_around_invokes. After selecting the operations in state order,
thread_stack_pointer connects their fixed-register reads and writes.
"""

from __future__ import annotations

from collections.abc import Callable, Mapping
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
from isel import matchers as g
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
    I_Add,
    I_Alloca,
    I_And,
    I_Br,
    I_BuiltinCall,
    I_Invoke,
    I_Mul,
    I_Trunc,
    I_ZExt,
    IConstProperties,
)
from isel.isel import ISelContext
from isel.returns_twice import returns_twice
from isel.rewrite_utils import set_operand
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void
from mir.critical_edges import split_edge
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistate import state_operand, state_result, type_state
from mir.registers import Register
from mir.returns_twice import is_dispatch

_PTR = PointerType(0)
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


def lower_dynamic_allocas(
    function: MIFunction,
    *,
    size_error: str = "Alloca size exceeds a signed 32-bit immediate",
) -> bool:
    """Rewrite each dynamic alloca, and each aligned beyond 16 bytes, into an
    `alloca i8` of its size in bytes, a multiple of 16, keeping an alignment
    above 16; whether there was one."""
    layout = function.data_layout
    allocas = [
        instruction
        for block in function
        for instruction in block
        if instruction.name is I_Alloca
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
                g.operation(count).props(IConstProperties).value
                & (1 << count_type.bits) - 1
            )
            total = element_size * elements
            total = (total + STACK_ALIGNMENT - 1) & -STACK_ALIGNMENT
            if total >= 1 << 31:
                raise ValueError(size_error)
            size = build_iconst(function_of(alloca), _I64, total)
        else:
            count_type = g.value_type(count)
            assert isinstance(count_type, IntegerType)
            if count_type.bits < 64:
                count = build_value(
                    alloca.block, I_ZExt, _I64, (count,), CastProperties()
                )
            elif count_type.bits > 64:
                count = build_value(
                    alloca.block, I_Trunc, _I64, (count,), CastProperties()
                )
            if element_size != 1:
                count = build_value(
                    alloca.block,
                    I_Mul,
                    _I64,
                    (
                        count,
                        build_iconst(function_of(alloca), _I64, element_size),
                    ),
                    BinOpProperties(),
                )
            rounded = build_value(
                alloca.block,
                I_Add,
                _I64,
                (
                    count,
                    build_iconst(function_of(alloca), _I64, STACK_ALIGNMENT - 1),
                ),
                BinOpProperties(),
            )
            size = build_value(
                alloca.block,
                I_And,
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


# An operation that reads SP or writes it, in program order: True for a
# read of its first operand, which threading sets, False for a write of its
# first result.
type StackAccess = tuple[Operation, bool]


def has_dynamic_stack(function: MIFunction) -> bool:
    """Whether an alloca or stack restore can move the stack pointer."""
    return any(
        (instruction.name is I_Alloca and is_dynamic_alloca(instruction, function))
        or stack_intrinsic(instruction) == "stackrestore"
        for block in function
        for instruction in block
    )


def save_stack_around_invokes(
    function: MIFunction,
    stack_argument_bytes: Callable[[Operation], int],
    *,
    explicit_state: bool = False,
) -> bool:
    """In a function with a dynamic stack, call `llvm.stacksave` before each
    invoke that passes arguments on the stack and `llvm.stackrestore` of
    what it saved at the start of its landing pad and of a new block on its
    normal edge, which release the invoke's argument area on either path;
    whether there was one. An edge into the dispatch block of abnormal
    edges gets none: the `longjmp` taking it restores the stack pointer.
    The target supplies the number of outgoing argument bytes and can require a
    state argument even on the single-predecessor normal path."""
    invokes = [
        block.terminator()
        for block in function.blocks
        if block.operations
        and block.terminator().name is I_Invoke
        and stack_argument_bytes(block.terminator())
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
            I_BuiltinCall,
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
        normal_state = after
        if explicit_state:
            block.outs[0].add_operand(after)
            normal_state = normal.add_argument(type_state)
        restored = _restore_stack(normal, saved, normal_state)
        for operand in normal.outs[0].operands:
            if operand.value is after:
                operand.set(restored)
        build(normal, I_Br, (), BranchProperties())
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
        I_BuiltinCall,
        (type_state,),
        (saved, state),
        BuiltinCallProperties(
            callee_name="llvm.stackrestore.p0",
            function_type=FunctionType(typ_void, (_PTR,), False),
            num_arguments=1,
        ),
    )
    return restored


def saves_stack_before(invoke: Operation) -> bool:
    """Whether `save_stack_around_invokes()` saved SP before `invoke`."""
    state = state_operand(invoke).value
    return isinstance(state.owner, Operation) and stack_intrinsic(state.owner) == (
        "stacksave"
    )


def stack_intrinsic(instruction: Operation) -> str | None:
    """ "stacksave" or "stackrestore" for a call of that intrinsic."""
    if instruction.name is not I_BuiltinCall:
        return None
    name = instruction.props(BuiltinCallProperties).callee_name
    for intrinsic in ("stacksave", "stackrestore"):
        if name in (f"llvm.{intrinsic}", f"llvm.{intrinsic}.p0"):
            return intrinsic
    return None


def entry_stack_pointer(ctx: ISelContext, sp: Register) -> Value:
    for callee_saved in ctx.callee_saves:
        constraint = callee_saved.entry.type
        if isinstance(constraint, FixedRegisterResult) and constraint.register is sp:
            return callee_saved.entry
    raise AssertionError("The entry block has no SP argument")


def _at_end(construct: SSAConstruct, sp: Register, block: Block) -> Value:
    return ssa_read(ssa_values(construct, block), 0, FixedRegisterResult(sp))


def thread_stack_pointer(
    ctx: ISelContext,
    stack_accesses: Mapping[Operation, list[StackAccess]],
    sp: Register,
) -> None:
    """Give SP SSA form over the finished CFG: each copy of SP reads the
    value current at its position, each copy into it makes a new one, the
    exit edges read the one at the returns."""
    if not stack_accesses:
        return
    function = ctx.function
    entry = function.entry()
    entry_sp = entry_stack_pointer(ctx, sp)
    exit_block = function.exit()
    (exit_sp,) = (
        callee_saved.exit
        for callee_saved in ctx.callee_saves
        if callee_saved.entry is entry_sp
    )
    # In program order: calls are selected in the order of the worklist.
    by_block: dict[Block, list[StackAccess]] = {}
    for source_block in ctx.source:
        for instruction in source_block:
            for access in stack_accesses.get(instruction, ()):
                by_block.setdefault(access[0].block, []).append(access)

    # The value each block leaves behind is known before any is read.
    construct = SSAConstruct()
    ssa_write(ssa_values(construct, entry), 0, entry_sp)
    for block, accesses in by_block.items():
        writes = [operation for operation, reads in accesses if not reads]
        if writes:
            ssa_write(ssa_values(construct, block), 0, writes[-1].results[0])
    blocks = [block for block in function.blocks if block is not exit_block]
    for block in blocks:
        ssa_seal_predecessors(ssa_values(construct, block))

    for block, accesses in by_block.items():
        # What the first copy of a block reads comes from its predecessors:
        # an argument where they pass different values.
        current: Value
        if block is entry:
            current = entry_sp
        elif len(block.ins) == 1:
            current = _at_end(construct, sp, block.ins[0].source)
        else:
            argument = block.add_argument(FixedRegisterResult(sp))
            for edge in block.ins:
                edge.add_operand(_at_end(construct, sp, edge.source))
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
        edge.operands[exit_sp.number].set(_at_end(construct, sp, edge.source))
    # SSA construction shares the supplied type while discovering arguments.
    for block in blocks:
        for argument in block.arguments:
            if isinstance(argument.type, FixedRegisterResult):
                argument.type = FixedRegisterResult(argument.type.register)
