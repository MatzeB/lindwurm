"""Read selection dependencies from generic MIR's explicit state edges.

No state is inferred from operation order. The previous effect is retained
only as a conservative filter for local folding: ordinary sibling loads may
be crossed when their explicit input states match. Contracting a load checks
both data and state dependencies before excluding its output from a join.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from isel import generic_ops
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mistate import type_state
from mir.state_join import STATE_JOIN, join_states


def input_state(operation: Operation) -> Value | None:
    """Read the explicit state operand, if the operation has one."""
    inputs = [
        operand.value
        for operand in operation.operands
        if operand.value.type is type_state
    ]
    if not inputs:
        return None
    (state,) = inputs
    return state


def load_fold_crosses_barrier(
    previous_effect: dict[Operation, Operation | None],
    load: Operation,
    consumer: Operation,
) -> bool:
    """Allow only pure operations and ordinary sibling reads before a user.

    Equal input states prove that intervening reads belong to the same
    parallel group. Serial loads, calls, stores and unknown effects remain
    barriers. This does not replace the data/state dependency cycle check:
    MIR operation order is not a schedule.
    """
    if consumer.block is not load.block:
        return True
    incoming = input_state(load)
    assert incoming is not None
    previous = previous_effect.get(consumer)
    while previous is not load:
        if (
            previous is None
            or previous.name is not generic_ops.I_Load
            or previous.props(generic_ops.MemoryAccessProperties).ordering is not None
            or previous.props(generic_ops.MemoryAccessProperties).volatile
            or input_state(previous) is not incoming
        ):
            return True
        previous = previous_effect.get(previous)
    return False


def load_fold_would_cycle(
    load: Operation,
    consumer: Operation,
    *,
    data_inputs: tuple[Value, ...] | None = None,
) -> bool:
    """Check other data inputs against a load moved into its consumer.

    Generic MIR is unscheduled: list order cannot exclude a later definition
    which consumes the load's state. Folding across it would close a cycle.
    Consumer state is handled separately by state contraction.

    A selector absorbing intermediate pure operations can supply the exact
    replacement inputs. For example, a signed FMA reads the input of FNeg,
    not its result; that direct loaded operand is the one being folded.
    """
    if data_inputs is None:
        data_inputs = tuple(operand.value for operand in consumer.operands)
    pending = [
        value
        for value in data_inputs
        if value.type is not type_state and value.owner is not load
    ]
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            if value.owner is load:
                return True
            pending.extend(operand.value for operand in value.owner.operands)
    return False


def previous_effects(graph: MIFunction) -> dict[Operation, Operation | None]:
    """Index preceding effects for conservative matching, not state wiring."""
    result: dict[Operation, Operation | None] = {}
    for block in graph.blocks[:-1]:
        previous = None
        for operation in block.operations:
            if operation.name in (ARBITRARY, STATE_JOIN):
                continue
            result[operation] = previous
            if any(value.type is type_state for value in operation.results):
                previous = operation
    return result


def contract_load_state(load: Operation, consumer: Operation) -> Value | None:
    """The consumer input with a folded load replaced by that load's input."""
    reference = input_state(consumer)
    assert reference is not None
    outputs = [value for value in load.results if value.type is type_state]
    if not outputs:
        return reference
    (output,) = outputs
    incoming = input_state(load)
    assert incoming is not None
    pending = [reference]
    retained: list[Value] = []
    while pending:
        value = pending.pop()
        if value is output:
            retained.append(incoming)
        elif isinstance(value.owner, Operation) and value.owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in value.owner.operands)
        else:
            retained.append(value)
    # Retained dependencies must not transitively consume the load's data or
    # state output: otherwise folding would introduce a dependency cycle.
    pending = list(retained)
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value.owner, Operation):
            if value.owner is load:
                return None
            pending.extend(operand.value for operand in value.owner.operands)
    return join_states(consumer.block, retained)
