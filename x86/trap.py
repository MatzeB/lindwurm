"""What ends a block that control never leaves.

Selection makes an LLVM `unreachable` one of four terminators without edges:

                              no unwind tables    unwind tables
    emits nothing             `UNREACHABLE`       `UNREACHABLE_KEEP`
    emits `ud2`               `TRAP`              `TRAP_KEEP`

As llc does, it emits nothing unless `llvm.trap` comes before it or
`X86Policy.trap_unreachable` asks for the trap: what precedes an
`unreachable` is nearly always a call that does not return. On Mach-O
anything but such a call gets the trap, also as in llc. See
doc/x86_isel.md, "Unreachable", for what follows the call then.

The two with `_KEEP` keep the caller's values recoverable
(doc/x86_unwind.md). Their block has no edge to the exit,
yet an exception thrown by a noreturn call before it unwinds through the
function and has to find the caller's values of the callee-saved registers
there, and a debugger or profiler stopping anywhere on the way reads them
from the rows too. The terminator reads them, so they stay alive up to it,
as a prologue's saves keep them for LLVM; it needs none of them back in its
register, since it never runs.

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

from ir.ir import INVALID_BLOCK, Operation
from ir.mutate import invalidate_operation
from mir.arbitrary import new_arbitrary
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
from mir.traits import NO_CODE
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

I_UNREACHABLE_KEEP = mioperation_name(
    "UNREACHABLE_KEEP",
    None,
    TrapProperties,
    (*I_TRAP.traits, NO_CODE),
    namespace="x86",
    text_name="UNREACHABLE_KEEP",
    control_flow=ControlFlowShape.NORETURN,
    **_specs(),
)

I_UNREACHABLE = mioperation_name(
    "UNREACHABLE",
    None,
    MIOperationProperties,
    (*I_TRAP.traits, NO_CODE),
    namespace="x86",
    text_name="UNREACHABLE",
    control_flow=ControlFlowShape.NORETURN,
    OP_state=ReadState(None, 0),
    RES_state=WriteState(None, 0),
)

# Those that read the caller's values of the callee-saved registers.
KEEPING = frozenset((I_TRAP_KEEP, I_UNREACHABLE_KEEP))


def fold_trap(
    operation: Operation, index: int, slot: StackObject
) -> tuple[MIOperation, dict[int, int]]:
    """The terminator reading `slot` in place of operand `index`, for the
    allocator's reload folding; every operand stays where it is."""
    assert operation.name in KEEPING
    properties = operation.props(TrapProperties)
    function = operation.block.parent
    assert isinstance(function, MIFunction)
    replacement: MIOperation = Operation(
        name=operation.name,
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
            new_arbitrary(operation.block, CLS_GR64, before=operation)
            if position == index
            else operand.value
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
    if original not in KEEPING:
        return []
    properties = operation.props(TrapProperties)
    mapping: list[OperandSource] = list(range(len(operation.operands)))
    for position, slot in zip(properties.folded, properties.slots, strict=True):
        mapping[position] = SlotRead(slot)
    return [tuple(mapping)]
