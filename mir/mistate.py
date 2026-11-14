"""The state type that orders side effects, queries of an operation's state
edges, and the join of required state dependencies.

An effectful operation reads one state operand and defines one state result;
pure operations have neither. `state_operand()`, `input_state()` and
`state_result()` require exactly one; `optional_input_state()` also accepts
an operation without state.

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
from dataclasses import dataclass

from ir.ir import TERMINATOR, Block, Operation, OpOperand, Type, Value

from .mioperation import (
    MIOperationProperties,
    WriteState,
    add_mi_operand,
    mioperation_name,
)
from .traits import NO_CODE


@dataclass(slots=True)
class StateType(Type):
    pass


@dataclass(slots=True)
class AntiDependencyType(Type):
    pass


type_anti_dependency = AntiDependencyType()
type_state = StateType()


def state_operand(operation: Operation) -> OpOperand:
    """The unique input state operand, including its mutable use."""
    (operand,) = (o for o in operation.operands if isinstance(o.value.type, StateType))
    return operand


def input_state(operation: Operation) -> Value:
    """The state the operation reads; it must have exactly one."""
    return state_operand(operation).value


def optional_input_state(operation: Operation) -> Value | None:
    """The state the operation reads, or None for a pure operation."""
    states = [
        o.value for o in operation.operands if isinstance(o.value.type, StateType)
    ]
    if not states:
        return None
    (state,) = states
    return state


def state_result(operation: Operation) -> Value:
    """The unique state result of an effectful operation."""
    (result,) = (r for r in operation.results if isinstance(r.type, StateType))
    return result


STATE_JOIN = mioperation_name(
    "state_join",
    None,
    MIOperationProperties,
    (NO_CODE,),
    namespace="generic",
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
