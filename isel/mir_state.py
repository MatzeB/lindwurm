"""Read selection dependencies from generic MIR's explicit state edges.

No state is inferred from operation order. The previous effect is retained
only as a conservative filter for local folding. Contracting a load checks
both data and state dependencies before excluding its output from a join.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import OpResult, Value
from isel.mir_patterns import BasicBlock, Graph, Instruction
from mir.arbitrary import ARBITRARY, ArbitraryProperties
from mir.mioperation import new_mi_operation
from mir.mistate import type_state
from mir.state_join import STATE_JOIN, join_states

type StateRef = Value


@dataclass(slots=True)
class StatePlan:
    inputs: dict[Instruction, Value] = field(default_factory=dict)
    ends: dict[BasicBlock, Value] = field(default_factory=dict)
    previous: dict[Instruction, Instruction | None] = field(default_factory=dict)


def load_fold_would_cycle(load: Instruction, consumer: Instruction) -> bool:
    """Check other data inputs against a load moved into its consumer.

    Generic MIR is unscheduled: list order cannot exclude a later definition
    which consumes the load's state. Folding across it would close a cycle.
    Consumer state is handled separately by state contraction.
    """
    pending = [
        operand.value
        for operand in consumer.operation.operands
        if operand.value.type is not type_state
        and not (
            isinstance(operand.value, OpResult)
            and operand.value.owner is load.operation
        )
    ]
    seen: set[Value] = set()
    while pending:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        if isinstance(value, OpResult):
            if value.owner is load.operation:
                return True
            pending.extend(operand.value for operand in value.owner.operands)
    return False


def read_states(graph: Graph) -> StatePlan:
    plan = StatePlan()
    arbitrary: Value | None = None
    for block in graph:
        previous = None
        for instruction in block:
            operation = instruction.operation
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
                        ARBITRARY, graph.function.entry(), ArbitraryProperties()
                    )
                    arbitrary = op.add_result(type_state)
                plan.inputs[instruction] = arbitrary
            if any(value.type is type_state for value in operation.results):
                previous = instruction
        terminator = block.terminator()
        if block.block.outs:
            states = [edge.operands[0].value for edge in block.block.outs]
            # Invoke successors both leave with the call's output state.
            assert all(state is states[0] for state in states)
            plan.ends[block] = states[0]
        else:
            plan.ends[block] = plan.inputs[terminator]
    return plan


def contract_load_state(
    plan: StatePlan, load: Instruction, consumer: Instruction
) -> Value | None:
    """The consumer input with a folded load replaced by that load's input."""
    operation = load.operation
    outputs = [value for value in operation.results if value.type is type_state]
    if not outputs:
        return plan.inputs[consumer]
    (output,) = outputs
    incoming = plan.inputs[load]
    reference = plan.inputs[consumer]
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
    return join_states(consumer.operation.block, retained)
