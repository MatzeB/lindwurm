"""`TRAP_KEEP`: `ud2` keeping the caller's values recoverable, and
`LOOP_INFINITE`, an infinite loop's never-taken way out to one.

In a function with unwind tables, selection makes `unreachable` this trap
rather than `TRAP` (doc/x86_unwind.md). Its block has no edge to the exit,
yet an exception thrown by a noreturn call before it unwinds through the
function and has to find the caller's values of the callee-saved registers
there, and a debugger or profiler stopping anywhere on the way reads them
from the rows too. The trap reads them, so they stay alive up to it, as a
prologue's saves keep them for LLVM; it needs none of them back in its
register, since `ud2` never runs.

Its operands are one GR64 operand per callee-saved register, in PUSH_ORDER's
order: a value in some register satisfies one as it is. A value the
allocator has spilled is not reloaded for it: the allocator folds the
operand, as it folds a reload into a memory form (`fold_trap()`). The folded
trap reads the slot in that operand's place, which then reads ARBITRARY, and
its properties name the slot by the operand's position, which
`--check-regalloc` follows; stack contents reconstruction (x86/stack_ssa.py)
has the trap read each slot, so that nothing reuses a slot before the call.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import INVALID_BLOCK, TERMINATOR, Operation
from ir.mutate import invalidate_operation
from mir.arbitrary import arbitrary_value
from mir.mifunction import MIFunction
from mir.mioperation import (
    ControlFlowShape,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    ReadState,
    WriteState,
    add_mi_operand,
    mioperation_name,
    operand_constraints,
)
from mir.mistack import StackObject
from regalloc.check import OperandSource, SlotRead

from .callee_saves import PUSH_ORDER
from .gen.instructions import I_TRAP
from .gen.registers import CLS_GR64
from .mutate import insert_before


@dataclass(slots=True, unsafe_hash=True)
class TrapProperties(MIOperationProperties):
    # The operands folded into slots and the slot each now reads instead.
    folded: tuple[int, ...] = ()
    slots: tuple[StackObject, ...] = ()


def _specs() -> dict[str, MIOperandSpec]:
    specs: dict[str, MIOperandSpec] = {"OP_state": ReadState(None, 0)}
    for index, register in enumerate(PUSH_ORDER):
        name = register.name.lower()
        specs[f"OP_{name}"] = ReadRegister(name, index + 1, CLS_GR64)
    specs["RES_state"] = WriteState(None, 0)
    return specs


I_TRAP_KEEP = mioperation_name(
    "TRAP_KEEP",
    "ud2",
    TrapProperties,
    tuple(I_TRAP.traits),
    namespace="x86",
    text_name="TRAP_KEEP",
    control_flow=ControlFlowShape.NORETURN,
    **_specs(),
)


def fold_trap(
    operation: Operation, index: int, slot: StackObject
) -> tuple[MIOperation, dict[int, int]]:
    """The trap reading `slot` in place of operand `index`, for the
    allocator's reload folding; every operand stays where it is."""
    assert operation.name is I_TRAP_KEEP
    properties = operation.properties
    assert isinstance(properties, TrapProperties)
    function = operation.block.parent
    assert isinstance(function, MIFunction)
    replacement: MIOperation = Operation(
        name=I_TRAP_KEEP,
        block=INVALID_BLOCK,
        properties=TrapProperties(
            folded=(*properties.folded, index), slots=(*properties.slots, slot)
        ),
    )
    constraints = operand_constraints(operation)
    for position, operand in enumerate(operation.operands):
        constraint = constraints[position]
        assert constraint is not None
        value = (
            arbitrary_value(function, CLS_GR64) if position == index else operand.value
        )
        add_mi_operand(replacement, constraint, value)
    for result in operation.results:
        result.owner = replacement
        result.number = len(replacement.results)
        replacement.results.append(result)
    insert_before(operation, replacement)
    operation.results.clear()
    invalidate_operation(operation)
    return replacement, {
        position: position
        for position in range(len(replacement.operands))
        if position != index
    }


def trap_operands(
    original: MIOperationName, operation: Operation
) -> list[tuple[OperandSource, ...]]:
    """Where the folded trap reads each operand of the trap as selected, for
    regalloc/check.py."""
    if original is not I_TRAP_KEEP:
        return []
    properties = operation.properties
    assert isinstance(properties, TrapProperties)
    mapping: list[OperandSource] = list(range(len(operation.operands)))
    for position, slot in zip(properties.folded, properties.slots, strict=True):
        mapping[position] = SlotRead(slot)
    return [tuple(mapping)]


# A way out of an infinite loop that is never taken: `outs[0]` continues the
# loop, `outs[1]` leads to a TRAP_KEEP, which keeps the caller's values alive
# while the loop runs, as a return or a trap does on paths that end
# (doc/x86_unwind.md). It emits nothing but the jump onwards.
I_LOOP_INFINITE = mioperation_name(
    "LOOP_INFINITE",
    "",
    MIOperationProperties,
    (TERMINATOR,),
    namespace="x86",
    text_name="LOOP_INFINITE",
    control_flow=ControlFlowShape.ALWAYS,
)

# The iterations per entry that block frequencies give an infinite loop:
# hot, but not so hot that the body outweighs the rest of the program, as a
# probability near 0 would make it (doc/infinite_loops.md).
INFINITE_LOOP_SCALE = 4096
# What the never-taken edge gets, as a numerator over 2^31 like every
# successor probability: 1 in INFINITE_LOOP_SCALE.
NEVER_PROBABILITY = (1 << 31) // INFINITE_LOOP_SCALE
