"""The state type that orders side effects, and queries of an operation's
state edges.

An effectful operation reads one state operand and defines one state result;
pure operations have neither. `state_operand()`, `input_state()` and
`state_result()` require exactly one; `optional_input_state()` also accepts
an operation without state.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, OpOperand, Type, Value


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
