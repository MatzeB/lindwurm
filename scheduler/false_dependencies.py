"""Break false dependencies on registers an instruction only partly writes,
after LLVM's BreakFalseDeps.

`break_false_dependencies(function, clearance, insert_break)` asks the
target's `clearance(operation)` for each operation: None if it writes its
register completely, else the register it writes only in part and the
number of instructions that should lie between the last write of that
register and the operation. Where the last write is closer on some path
reaching the operation, `insert_break(operation, register)` puts an
instruction in front that writes the register without reading it, a
zeroing idiom. The target leaves out an operation that reads the register
anyway, whose dependency is a true one.

The distance counts instructions in the final block order, the smallest
over all paths into the operation: back through its block, then through
each predecessor, around loops too. A call writes what it clobbers. At the
start of the function, a register an entry argument arrives in counts as
written just before the first instruction and any other as long ago, as in
LLVM's ReachingDefAnalysis. Operations without a position of their own
(`UNSCHEDULED`) and dependency-only operations (`NO_CODE`) are not counted.

Requires REGISTERS_ASSIGNED and BLOCKS_LAYOUTED; run it last before
emission, where no instruction moves any more. doc/false_dependencies.md
explains why and what LLVM does beyond this.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import INVALID_BLOCK, Block, Operation
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    REGISTERS_ASSIGNED,
    MIFunction,
    get_value_name,
)
from mir.mioperation import clobbered_register_units
from mir.registers import assigned_register
from mir.traits import NO_CODE, UNSCHEDULED
from target.registers import Register, RegisterUnits

DEBUG = False

type Clearance = Callable[[Operation], tuple[Register, int] | None]
type InsertBreak = Callable[[Operation, Register], None]


def _writes(operation: Operation, units: RegisterUnits) -> bool:
    if clobbered_register_units(operation) & units:
        return True
    for result in operation.results:
        register = assigned_register(result)
        if register is not None and register.register_units & units:
            return True
    return False


def _entry_units(function: MIFunction) -> RegisterUnits:
    units = 0
    for argument in function.entry().arguments:
        register = assigned_register(argument)
        if register is not None:
            units |= register.register_units
    return units


def _instructions(block: Block) -> list[Operation]:
    return [
        op
        for op in block.operations
        if not op.has_trait(UNSCHEDULED) and not op.has_trait(NO_CODE)
    ]


def distance_to_last_write(
    function: MIFunction, operation: Operation, units: RegisterUnits, limit: int
) -> int:
    """Instructions since `units` were last written, on the path into
    `operation` where that is closest; `limit` where it is `limit` or more.
    One for a write by the instruction right in front."""
    block = operation.block
    assert block is not INVALID_BLOCK
    instructions = _instructions(block)
    best = limit
    # (block, instructions to walk back through, and how many lie between
    # them and `operation`): first those in front of it in its own block,
    # then whole predecessors, which may be its own block again.
    pending: list[tuple[Block, list[Operation], int]] = [
        (block, instructions[: instructions.index(operation)], 0)
    ]
    entered: dict[Block, int] = {}
    entry = function.entry()
    entry_units = _entry_units(function)
    while pending:
        current, walk, distance = pending.pop()
        written = False
        for candidate in reversed(walk):
            distance += 1
            if distance >= best:
                written = True
                break
            if _writes(candidate, units):
                best = distance
                written = True
                break
        if written:
            continue
        if current is entry and not current.ins:
            if entry_units & units:
                best = min(best, distance + 1)
            continue
        for edge in current.ins:
            source = edge.source
            known = entered.get(source)
            if known is not None and known <= distance:
                continue
            entered[source] = distance
            pending.append((source, _instructions(source), distance))
    return best


def break_false_dependencies(
    function: MIFunction, clearance: Clearance, insert_break: InsertBreak
) -> int:
    """Insert the breaks, in block order as LLVM does, so that a break counts
    as a write for the operations after it; how many."""
    assert function.has_property(REGISTERS_ASSIGNED)
    assert function.has_property(BLOCKS_LAYOUTED)
    count = 0
    for block in function.blocks:
        for operation in list(block.operations):
            request = clearance(operation)
            if request is None:
                continue
            register, preferred = request
            distance = distance_to_last_write(
                function, operation, register.register_units, preferred
            )
            if distance >= preferred:
                continue
            if DEBUG:
                print(
                    f"Break {register.name} for {operation.name.name} in "
                    f"{get_value_name(block)}: written {distance} instructions before"
                )
            insert_break(operation, register)
            count += 1
    return count
