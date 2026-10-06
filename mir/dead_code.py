"""Remove operations and block arguments whose values nothing needs.

A mark-and-sweep over MIR, scheduled or not, before or after register
allocation (MIR stays SSA either way). What has an effect is live, and so is
everything it reads, transitively, through operands and through the edge
operands feeding a live block argument. Everything else goes, including
cycles of block arguments that only feed each other around a loop.

An operation has an effect, and stays, if it is a terminator, `KEEP` or
`UNSCHEDULED`, clobbers registers (`MI_CLOBBERS`), has no results, or takes
part in the state chain: a state operand other than ARBITRARY or the
frame-ready state of frame setup, a state result someone reads, or only
state results, which is what a store has -- a spill store reads nothing but
the frame-ready state. So a reload, a load from the constant pool or the
address of a stack slot goes when nothing reads it, an ordinary load does
not. That is close to what code placement pins (ir_opt/placement.py), less
the reads of unspillable registers, which order nothing once nobody needs
the result. Entry and exit arguments
are the function's interface and state arguments order blocks; they stay.
"""

from __future__ import annotations

from ir.ir import KEEP, TERMINATOR, Block, Operation, Value
from ir.mutate import invalidate_operation, remove_block_argument
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS
from mir.mistack import is_frame_ready
from mir.mistate import AntiDependencyType, StateType
from mir.traits import UNSCHEDULED


def _ordering(value: Value) -> bool:
    return isinstance(value.type, (StateType, AntiDependencyType))


def has_effect(operation: Operation) -> bool:
    if (
        not operation.results
        or operation.has_trait(TERMINATOR)
        or operation.has_trait(KEEP)
        or operation.has_trait(UNSCHEDULED)
        or operation.has_trait(MI_CLOBBERS)
    ):
        return True
    for operand in operation.operands:
        value = operand.value
        if _ordering(value) and not is_arbitrary(value) and not is_frame_ready(value):
            return True
    ordering = [result for result in operation.results if _ordering(result)]
    # Only state out is a store, to a stack slot if it reads nothing but the
    # frame-ready state: a spill.
    return any(result.uses for result in ordering) or len(ordering) == len(
        operation.results
    )


def remove_dead_code(function: MIFunction) -> bool:
    """Remove what nothing with an effect needs; return whether MIR changed."""
    entry, exit_block = function.entry(), function.exit()
    live_operations: set[Operation] = set()
    live_arguments: set[Value] = set()
    pending: list[Value] = []

    def mark_operation(operation: Operation) -> None:
        if operation in live_operations:
            return
        live_operations.add(operation)
        pending.extend(operand.value for operand in operation.operands)

    for block in function.blocks:
        for argument in block.arguments:
            if block is entry or block is exit_block or _ordering(argument):
                pending.append(argument)
        for operation in block.operations:
            if has_effect(operation):
                mark_operation(operation)
    while pending:
        value = pending.pop()
        if isinstance(value.owner, Operation):
            mark_operation(value.owner)
        elif isinstance(value.owner, Block) and value not in live_arguments:
            live_arguments.add(value)
            pending.extend(
                edge.operands[value.number].value for edge in value.owner.ins
            )

    dead_arguments = [
        argument
        for block in function.blocks
        for argument in block.arguments
        if argument not in live_arguments
    ]
    dead_operations = [
        operation
        for block in function.blocks
        for operation in block.operations
        if operation not in live_operations
    ]
    # Highest index first: removing an argument renumbers those after it.
    for argument in sorted(dead_arguments, key=lambda a: -a.number):
        remove_block_argument(argument)
        function.value_names.pop(id(argument), None)
        function.defined_values.discard(argument)
    # Their users are dead too; let go of every operand before any goes.
    for operation in dead_operations:
        for operand in operation.operands:
            operand.clear()
    for operation in dead_operations:
        for result in operation.results:
            function.value_names.pop(id(result), None)
            function.defined_values.discard(result)
        invalidate_operation(operation)
    return bool(dead_arguments or dead_operations)
