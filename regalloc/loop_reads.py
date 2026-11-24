"""Weighted reads of the values a loop reads, for spill-cost heuristics.

`loop_read_weights(members, weight)` maps every value read inside the blocks
`members` to the summed `weight` of the blocks reading it. A read is what a
reload would serve if the value were kept in memory throughout the loop: each
operation reading the value counts once, however many of its operands name it
(an address's base and index, `xor %x, %x`), and so does each edge passing it
to block arguments, however many. A back edge passing a header argument to
itself is no read, as a carried value's back edges do, and state operands
never are. Works on the SSA before allocation changes it; the allocator
records it for every loop as `RegAllocContext.loop_read_weights`. Pass
`members` in a fixed order: the sums are floating-point.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable

from ir.ir import Block, Value
from mir.mistate import StateType


def loop_read_weights(
    members: Iterable[Block], weight: Callable[[Block], float]
) -> dict[Value, float]:
    weights: dict[Value, float] = {}
    for block in members:
        block_weight = weight(block)
        for operation in block.operations:
            read = dict.fromkeys(
                operand.value
                for operand in operation.operands
                if not isinstance(operand.value.type, StateType)
            )
            for value in read:
                weights[value] = weights.get(value, 0.0) + block_weight
        for edge in block.outs:
            passed = dict.fromkeys(
                operand.value
                for operand in edge.operands
                if operand.value is not edge.dest.arguments[operand.number]
                and not isinstance(operand.value.type, StateType)
            )
            for value in passed:
                weights[value] = weights.get(value, 0.0) + block_weight
    return weights
