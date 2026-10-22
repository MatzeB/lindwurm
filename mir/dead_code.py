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
not. That is close to what code placement pins (ir_transform/placement.py), less
the reads of unspillable registers, which order nothing once nobody needs
the result. Entry and exit arguments
are the function's interface and state arguments order blocks; they stay.

A caller that knows which loads order nothing by themselves -- in LLVM
terms neither volatile nor atomic -- passes `unordered`. Such a load is no
root: it lives only if its data is needed, and where only its state result
is, that state stands for the load's state input instead. A load that goes
hands its state users that input, as LLVM's DAGCombiner deletes a load
whose value is unused (visitLOAD); a state join that then has an input
twice, or one that another input's producer reads, drops it. The loads
must have one state operand and one state result. isel/unread_loads.py
removes so the unread pieces of a legalized wide load.
"""

from __future__ import annotations

from collections.abc import Callable

from ir.ir import KEEP, TERMINATOR, Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import MI_CLOBBERS, remove_mi_operands
from mir.mistack import is_frame_ready
from mir.mistate import AntiDependencyType, StateType
from mir.state_join import STATE_JOIN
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


def _state_input(operation: Operation) -> Value:
    """The one state operand of a load that has one state result."""
    states = [
        operand.value
        for operand in operation.operands
        if isinstance(operand.value.type, StateType)
    ]
    results = [result for result in operation.results if _ordering(result)]
    assert len(states) == 1 and len(results) == 1, "unordered load needs one state"
    return states[0]


def _merge_join_inputs(join: Operation) -> None:
    """Drop the inputs of a state join that repeat or that another input's
    producer reads; one left replaces the join."""
    implied: set[Value] = set()
    for operand in join.operands:
        owner = operand.value.owner
        if isinstance(owner, Operation):
            implied.update(
                read.value for read in owner.operands if _ordering(read.value)
            )
    seen: set[Value] = set()
    index = 0
    while index < len(join.operands):
        value = join.operands[index].value
        if value in seen or value in implied:
            remove_mi_operands(join, index, 1)
        else:
            seen.add(value)
            index += 1
    if len(join.operands) == 1:
        replace_uses_with(join.results[0], join.operands[0].value)
        join.operands[0].clear()
        invalidate_operation(join)


def remove_dead_code(
    function: MIFunction,
    *,
    unordered: Callable[[Operation], bool] | None = None,
) -> bool:
    """Remove what nothing with an effect needs; return whether MIR changed.

    `unordered` says which loads may go when their data is unread.
    """
    entry, exit_block = function.entry(), function.exit()
    live_operations: set[Operation] = set()
    live_arguments: set[Value] = set()
    pending: list[Value] = []
    # The loads that `unordered` accepts, and their state inputs.
    forwarded: dict[Operation, Value] = {}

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
            if unordered is not None and unordered(operation):
                forwarded[operation] = _state_input(operation)
            elif has_effect(operation):
                mark_operation(operation)
    while pending:
        value = pending.pop()
        if isinstance(value.owner, Operation):
            state_input = forwarded.get(value.owner)
            if state_input is not None and isinstance(value.type, StateType):
                pending.append(state_input)
            else:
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
        function.value_names.pop(argument, None)
    # A dead load's state users that live take its state input instead,
    # which a join may now have twice.
    joins: dict[Operation, None] = {}
    for operation in dead_operations:
        if operation in forwarded:
            state_result = next(r for r in operation.results if _ordering(r))
            for use in state_result.uses:
                if (
                    isinstance(use, OpOperand)
                    and use.owner.name is STATE_JOIN
                    and use.owner in live_operations
                ):
                    joins[use.owner] = None
            replace_uses_with(state_result, _state_input(operation))
    # Their users are dead too; let go of every operand before any goes.
    for operation in dead_operations:
        for operand in operation.operands:
            operand.clear()
    for operation in dead_operations:
        for result in operation.results:
            function.value_names.pop(result, None)
        invalidate_operation(operation)
    for join in joins:
        _merge_join_inputs(join)
    return bool(dead_arguments or dead_operations)
