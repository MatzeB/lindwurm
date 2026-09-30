"""Read selection dependencies from generic MIR's explicit state edges.

No state is inferred from operation order. The previous effect is retained
only as a conservative filter for local folding. Contracting a load checks
both data and state dependencies before excluding its output from a join.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Block, Operation, OpResult, Value
from isel import generic as g
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mifunction import MIFunction
from mir.mioperation import new_mi_operation
from mir.mistate import type_state
from mir.state_join import STATE_JOIN, join_states

type StateRef = Value


@dataclass(slots=True)
class StatePlan:
    inputs: dict[Operation, Value] = field(default_factory=dict)
    ends: dict[Block, Value] = field(default_factory=dict)
    previous: dict[Operation, Operation | None] = field(default_factory=dict)


def load_fold_would_cycle(load: g.SourceValue, consumer: g.SourceValue) -> bool:
    """Check other data inputs against a load moved into its consumer.

    Generic MIR is unscheduled: list order cannot exclude a later definition
    which consumes the load's state. Folding across it would close a cycle.
    Consumer state is handled separately by state contraction.
    """
    pending = [
        operand.value
        for operand in g.operation(consumer).operands
        if operand.value.type is not type_state
        and (
            not (
                isinstance(operand.value, OpResult)
                and operand.value.owner is g.defining_op(load)
            )
        )
    ]
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value, OpResult):
            if value.owner is g.defining_op(load):
                return True
            pending.extend(operand.value for operand in value.owner.operands)
    return False


def read_states(graph: MIFunction) -> StatePlan:
    plan = StatePlan()
    arbitrary: Value | None = None
    for block in g.source_blocks(graph):
        previous = None
        for instruction in tuple(block.operations):
            if instruction.name in (ARBITRARY, STATE_JOIN):
                continue
            operation = instruction
            plan.previous[instruction] = previous
            inputs = [
                operand.value
                for operand in operation.operands
                if operand.value.type is type_state
            ]
            if inputs:
                assert len(inputs) == 1
                plan.inputs[instruction] = inputs[0]
            else:
                if arbitrary is None:
                    op = new_mi_operation(
                        ARBITRARY, graph.entry(), ArbitraryProperties()
                    )
                    arbitrary = op.add_result(type_state)
                plan.inputs[instruction] = arbitrary
            if any(value.type is type_state for value in operation.results):
                previous = instruction
        terminator = block.terminator()
        if block.outs:
            states = [edge.operands[0].value for edge in block.outs]
            # Invoke successors both leave with the call's output state.
            assert all(state is states[0] for state in states)
            plan.ends[block] = states[0]
        else:
            plan.ends[block] = plan.inputs[terminator]
    return plan


def contract_load_state(
    plan: StatePlan, load: g.SourceValue, consumer: g.SourceValue
) -> Value | None:
    """The consumer input with a folded load replaced by that load's input."""
    operation = g.operation(load)
    outputs = [value for value in operation.results if value.type is type_state]
    if not outputs:
        return plan.inputs[g.operation(consumer)]
    (output,) = outputs
    incoming = plan.inputs[g.operation(load)]
    reference = plan.inputs[g.operation(consumer)]
    pending = [reference]
    retained: list[Value] = []
    while pending:
        value = pending.pop()
        if value is output:
            retained.append(incoming)
        elif isinstance(value, OpResult) and value.owner.name is STATE_JOIN:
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
        if isinstance(value, OpResult):
            if value.owner is operation:
                return None
            pending.extend(operand.value for operand in value.owner.operands)
    return join_states(g.operation(consumer).block, retained)
