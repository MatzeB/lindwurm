"""Bounded soft register preferences for two-phase allocation.

Fixed uses, call clobbers and fixed definitions seed a copy-affinity graph.
Eight synchronous message rounds propagate capped transfer costs through phi
edges and dying tied inputs. This is a bounded heuristic, not global coloring;
local matching still enforces every constraint. See doc/regalloc_two_phase.md.
"""

from __future__ import annotations

from collections.abc import Callable
from math import inf

from analysis.block_frequency import BlockFrequencyInfo
from ir.ir import Block, Operation, Value
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    RegisterClassResult,
    clobbered_register_units,
    operand_constraints,
)
from target.registers import Register

from .matching import Costs


def affinity_costs(
    function: MIFunction,
    after: dict[Operation, dict[Value, None]],
    frequencies: BlockFrequencyInfo[Block],
    domains: dict[Value, tuple[Register, ...]],
) -> Costs:
    """Return normalized future-copy costs for each value's definition register."""
    base = {
        value: dict.fromkeys(registers, 0.0) for value, registers in domains.items()
    }
    numbers = {value: i for i, value in enumerate(base)}
    links: dict[tuple[Value, Value], float] = {}

    def penalize(value: Value, cost: float, bad: Callable[[Register], bool]) -> None:
        for reg in base.get(value, {}):
            if bad(reg):
                base[value][reg] += cost

    def link(a: Value, b: Value, weight: float) -> None:
        if a is b or a not in base or b not in base or weight <= 0:
            return
        if numbers[a] > numbers[b]:
            a, b = b, a
        links[a, b] = links.get((a, b), 0.0) + weight

    for block in function.blocks:
        weight = frequencies.bounded_weight(block)
        for operation in block.operations:
            for operand, constraint in zip(
                operation.operands, operand_constraints(operation), strict=True
            ):
                if isinstance(constraint, FixedRegisterOperand):
                    penalize(
                        operand.value,
                        weight,
                        lambda reg, expected=constraint.expected_register: reg
                        is not expected,
                    )
            clobbers = clobbered_register_units(operation)
            if clobbers:
                for value in after[operation]:
                    if value not in operation.results:
                        penalize(
                            value,
                            2 * weight,
                            lambda reg, units=clobbers: bool(
                                reg.register_units & units
                            ),
                        )
            for result in operation.results:
                ty = result.type
                if isinstance(ty, RegisterClassResult) and ty.tied_to is not None:
                    source = operation.operands[ty.tied_to].value
                    if source not in after[operation]:
                        link(source, result, weight)
        probabilities = frequencies.branches.probabilities.get(block, ())
        for edge, probability in zip(block.outs, probabilities, strict=False):
            for argument, operand in zip(
                edge.dest.arguments, edge.operands, strict=True
            ):
                link(operand.value, argument, weight * probability)

    # Each undirected link has two messages. Exclude its reverse message when
    # sending, avoiding immediate feedback from the receiving node's own bias.
    edges = [(a, b, w) for (a, b), w in links.items()]
    messages: dict[tuple[Value, Value], dict[Register, float]] = {}
    beliefs = base
    for _ in range(8):
        updated: dict[tuple[Value, Value], dict[Register, float]] = {}
        for a, b, weight in edges:
            for source, dest in ((a, b), (b, a)):
                reverse = messages.get((dest, source), {})
                costs = {r: c - reverse.get(r, 0.0) for r, c in beliefs[source].items()}
                best = min(costs.values(), default=0.0)
                message = {
                    r: min(weight, max(0.0, costs.get(r, inf) - best))
                    for r in base[dest]
                }
                minimum = min(message.values(), default=0.0)
                updated[source, dest] = {r: c - minimum for r, c in message.items()}
        beliefs = {value: dict(costs) for value, costs in base.items()}
        for (_, dest), message in updated.items():
            for reg, cost in message.items():
                beliefs[dest][reg] += cost
        if updated == messages:
            break
        messages = updated
    return {
        value: {r: c - min(costs.values()) for r, c in costs.items()}
        for value, costs in beliefs.items()
        if costs
    }
