"""Flag producers ahead of the work their reader waits for.

`hoist_flag_producers(function, registers, should_schedule_adjacent)` runs
on a scheduled function. The scheduler puts the definition of an
unspillable register right in front of its reader (doc/scheduling.md,
"The algorithm", step 3): the flags then live as briefly as possible. Where
the reader's other operands come out of a chain of long-latency operations
and the flag producer does not depend on that chain, it is computed only
after the chain has been issued: with the chain filling the scheduler of an
out-of-order core, its inputs, often a reload, arrive late, and the reader
waits for them on the chain's critical path.

This moves such a producer up, past the operations its first reader in the
block depends on, to right after the last operation that touches the
registers in `registers`, reads or writes memory, or computes one of the
producer's inputs. The operations right in front of the producer that only
feed it, whose own flags nothing reads, move with it. Only a producer whose
register results are unused moves, so no allocatable value lives longer;
one that reads flags itself
(a link of an `adc` chain), touches memory, or forms a pair with its
reader that `should_schedule_adjacent` asks for (a macro-fused compare and
branch) stays. doc/scheduling.md, "Flag producers ahead of a chain".

Example: FreeBench fourinarow's `value` runs 225 steps of `cvtsi2ss`,
`vfmadd231ss`, `cvttss2si` and `cmov`, each `cmov` selecting by the flags
of an `andn` of a spilled mask; the `andn` moves above its step's
conversions, to right after the previous `cmov`.
"""

from __future__ import annotations

from ir.ir import TERMINATOR, Block, Operation, OpOperand, Value
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS, FixedRegisterResult, clobbered_register_units
from mir.mistate import StateType
from mir.registers import Register
from scheduler.adjacency import ShouldScheduleAdjacent


def _register_units(registers: frozenset[Register]) -> int:
    units = 0
    for register in registers:
        units |= register.register_units
    return units


def _fixed_units(value: Value) -> int:
    """The register units of `value` where its type fixes a register."""
    value_type = value.type
    if isinstance(value_type, FixedRegisterResult):
        return value_type.register.register_units
    return 0


def _touches(operation: Operation, units: int) -> bool:
    """Whether `operation` reads, defines or clobbers one of `units`."""
    if operation.has_trait(MI_CLOBBERS) and clobbered_register_units(operation) & units:
        return True
    if any(_fixed_units(result) & units for result in operation.results):
        return True
    return any(_fixed_units(operand.value) & units for operand in operation.operands)


def _has_state(operation: Operation) -> bool:
    return any(
        isinstance(result.type, StateType) for result in operation.results
    ) or any(
        isinstance(operand.value.type, StateType) for operand in operation.operands
    )


def _movable(operation: Operation, units: int) -> bool:
    """A flag producer that may move: it defines one of `units`, reads none,
    has no other register result in use and does not touch memory."""
    if operation.has_trait(TERMINATOR) or operation.has_trait(MI_CLOBBERS):
        return False
    if _has_state(operation):
        return False
    if any(_fixed_units(operand.value) & units for operand in operation.operands):
        return False
    defines = False
    for result in operation.results:
        if _fixed_units(result) & units:
            defines = True
        elif result.uses:
            return False
    return defines


def _first_reader(index: int, operations: list[Operation], units: int) -> int | None:
    """Where the first operation stands that reads the flags of
    `operations[index]`, all of them operations of one scheduled block."""
    operation = operations[index]
    block = operation.block
    readers = {
        use.owner
        for result in operation.results
        if _fixed_units(result) & units
        for use in result.uses
        if isinstance(use, OpOperand) and use.owner.block is block
    }
    if not readers:
        return None
    return next(
        position
        for position in range(index + 1, len(operations))
        if operations[position] in readers
    )


def _cone(
    reader: Operation, producer: Operation, window: set[Operation]
) -> set[Operation]:
    """The operations of `window`, everything from some place of the block
    to `reader`, that `reader` depends on, other than through `producer`.
    What stands in front of the window depends on nothing in it, so the
    walk need not go there: it would go to the start of the block for
    every producer."""
    cone: set[Operation] = set()
    stack = [reader]
    while stack:
        current = stack.pop()
        for operand in current.operands:
            owner = operand.value.owner
            if (
                isinstance(owner, Operation)
                and owner in window
                and owner is not producer
                and owner not in cone
            ):
                cone.add(owner)
                stack.append(owner)
    return cone


def _feeds_only(operation: Operation, group: list[Operation], units: int) -> bool:
    """Whether `operation` may travel in front of `group`: what it computes
    is read in `group` or nowhere, its flags by nothing, and it reads no
    flags and does not touch memory."""
    if (
        operation.has_trait(TERMINATOR)
        or operation.has_trait(MI_CLOBBERS)
        or _has_state(operation)
        or any(_fixed_units(operand.value) & units for operand in operation.operands)
    ):
        return False
    for result in operation.results:
        for use in result.uses:
            if (
                _fixed_units(result) & units
                or not isinstance(use, OpOperand)
                or use.owner not in group
            ):
                return False
    return True


def _hoist_in_block(
    block: Block, units: int, should_schedule_adjacent: ShouldScheduleAdjacent | None
) -> None:
    operations = block.operations
    index = 0
    while index < len(operations):
        producer = operations[index]
        index += 1
        if not _movable(producer, units):
            continue
        reader_position = _first_reader(index - 1, operations, units)
        if reader_position is None:
            continue
        reader = operations[reader_position]
        if (
            should_schedule_adjacent is not None
            and should_schedule_adjacent(producer, reader)
        ):
            continue
        # The operations right in front of the producer that only feed it,
        # such as the `andn` whose result an `or` producing the flags reads,
        # travel with it.
        start = index - 1
        group = [producer]
        while start > 0 and _feeds_only(operations[start - 1], group, units):
            start -= 1
            group.insert(0, operations[start])
        inputs = {
            operand.value.owner
            for member in group
            for operand in member.operands
            if isinstance(operand.value.owner, Operation)
        }
        passable = start
        while passable > 0:
            before = operations[passable - 1]
            if before in inputs or _touches(before, units) or _has_state(before):
                break
            passable -= 1
        if passable == start:
            continue
        cone = _cone(reader, producer, set(operations[passable:reader_position]))
        position = start
        while position > passable and operations[position - 1] in cone:
            position -= 1
        if position < start:
            operations[position:index] = group + operations[position:start]


def hoist_flag_producers(
    function: MIFunction,
    registers: frozenset[Register],
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None,
) -> None:
    """Move each flag producer of `function` that its reader's chain does
    not feed ahead of that chain; module docstring."""
    units = _register_units(registers)
    for block in function.blocks:
        _hoist_in_block(block, units, should_schedule_adjacent)
