"""Join required state dependencies without emitting an instruction.

`join_states(block, states)` returns their combined state, flattening joins
in the same block and removing duplicate inputs in encounter order. With no
inputs an explicit `fallback` is required; one distinct input needs no node.
New nodes are placed before the terminator, or appended to an unfinished block.
Call before scheduling, or where all inputs already precede that position.

A StateJoin is an ordinary scheduled MIR operation with variadic state
operands and exactly one state result. It has no register or machine effects.
All its inputs are required, unlike a block argument merging control paths.
See doc/state_dag.md for the model and the planned selection integration.
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import TERMINATOR, Block, Operation, Value

from .mioperation import (
    MIOperationProperties,
    WriteState,
    add_mi_operand,
    mioperation_name,
)
from .mistate import StateType, type_state
from .traits import NO_CODE

STATE_JOIN = mioperation_name(
    "StateJoin",
    "",
    MIOperationProperties,
    (NO_CODE,),
    namespace="generic",
    text_name="state_join",
    RES_state=WriteState(None, 0),
)


def join_states(
    block: Block, states: Iterable[Value], *, fallback: Value | None = None
) -> Value:
    """Combine all states; `fallback` is used only when `states` is empty.

    Singleton and repeated inputs are valid in raw MIR too; canonicalization
    here avoids materializing them. Existing joins are left for ordinary dead
    code removal if flattening makes them unused. Never flatten across blocks.
    """
    inputs: dict[Value, None] = {}
    visited: set[Value] = set()
    pending = list(reversed(list(states)))
    while pending:
        value = pending.pop()
        if not isinstance(value.type, StateType):
            raise ValueError("StateJoin requires state inputs")
        if value in visited:
            continue
        visited.add(value)
        owner = value.owner
        if owner.name is STATE_JOIN:
            assert isinstance(owner, Operation)
            if owner.block is block:
                pending.extend(operand.value for operand in reversed(owner.operands))
                continue
        inputs[value] = None
    if not inputs:
        if fallback is None or not isinstance(fallback.type, StateType):
            raise ValueError("An empty state join requires a state fallback")
        return fallback
    if len(inputs) == 1:
        return next(iter(inputs))
    operation = Operation(STATE_JOIN, block, MIOperationProperties())
    for value in inputs:
        add_mi_operand(operation, type_state, value)
    result = operation.add_result(type_state)
    if block.operations and block.operations[-1].has_trait(TERMINATOR):
        block.operations.insert(-1, operation)
    else:
        block.operations.append(operation)
    return result
