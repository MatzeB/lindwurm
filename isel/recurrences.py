"""The length of a value's way around its loop, by floating-point latencies.

`cycles_around_loop(loops, start, end, latencies)` returns the cycles of the
longest chain of operations from the result of `start` to the value `end`
that passes the header of the innermost loop around `start` exactly once, or
None if there is none. With `end` an operand of `start`, that chain and
`start` itself are a recurrence: what `start` takes is added to every
iteration. Like `isel/generic_analysis`, this reads SSA values only: what a
loop carries in memory is not seen.

The walk goes backwards from `end`. An inner loop counts as one pass through
it. After `_LIMIT` values the answer is None, which a caller must treat as
not known rather than as no recurrence if that matters to it.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.loops import Loop, LoopInfo
from ir.ir import Block, BlockEdge, Operation, OperationName, Value
from isel import generic_ops as ops
from isel.generic_ext_ops import I_FMA
from mir.mistate import type_state

_LIMIT = 400


@dataclass(slots=True, frozen=True)
class FloatLatencies:
    """The cycles of an addition, a multiplication and a fused multiply-add."""

    add: int
    multiply: int
    fused: int


# A division or square root, whose exact latency decides nothing here.
_DIVISION = 13


class WalkLimitError(Exception):
    """The walk met more than `_LIMIT` values."""


def in_loop(loops: LoopInfo[Block], block: Block, loop: Loop[Block]) -> bool:
    inner = loops.node2loop.get(block)
    while inner is not None and inner is not loop:
        inner = inner.parent
    return inner is loop


@dataclass(slots=True)
class _Walk:
    loops: LoopInfo[Block]
    loop: Loop[Block]
    start: Operation
    latencies: dict[OperationName, int]
    # By value, and whether the way to `end` has passed the header yet.
    longest: dict[tuple[Value, bool], int | None] = field(default_factory=dict)

    def visit(self, value: Value, passed: bool) -> int | None:
        if value.owner is self.start:
            return 0 if passed else None
        key = value, passed
        if key in self.longest:
            return self.longest[key]
        if len(self.longest) >= _LIMIT:
            raise WalkLimitError
        # Only irreducible loops come back here.
        self.longest[key] = None
        owner = value.owner
        found: list[int] = []
        if isinstance(owner, Block):
            for edge in owner.ins:
                after = self._follow(edge, passed)
                if after is not None:
                    cycles = self.visit(edge.operands[value.number].value, after)
                    if cycles is not None:
                        found.append(cycles)
        elif isinstance(owner, Operation) and in_loop(
            self.loops, owner.block, self.loop
        ):
            for operand in owner.operands:
                if operand.value.type is type_state:
                    continue
                cycles = self.visit(operand.value, passed)
                if cycles is not None:
                    found.append(cycles + self.latencies.get(owner.name, 1))
        self.longest[key] = max(found, default=None)
        return self.longest[key]

    def _follow(self, edge: BlockEdge, passed: bool) -> bool | None:
        """Whether the header has been passed before `edge`, going backwards,
        or None where the walk does not take the edge."""
        if not in_loop(self.loops, edge.source, self.loop):
            return None
        if edge.dest is self.loop.members[0]:
            return None if passed else True
        inner = self.loops.node2loop.get(edge.dest)
        if (
            inner is not None
            and inner.members[0] is edge.dest
            and in_loop(self.loops, edge.source, inner)
        ):
            return None
        return passed


def operation_latencies(latencies: FloatLatencies) -> dict[OperationName, int]:
    """The cycles of the operations that take more than one, but for loads."""
    return {
        ops.I_FAdd: latencies.add,
        ops.I_FSub: latencies.add,
        ops.I_FMul: latencies.multiply,
        I_FMA: latencies.fused,
        ops.I_FDiv: _DIVISION,
        ops.I_FRem: _DIVISION,
    }


def recurrence_cycles(
    loops: LoopInfo[Block], start: Operation, end: Value, latencies: FloatLatencies
) -> int | None:
    """`cycles_around_loop()`, but raising WalkLimitError where the walk is
    given up."""
    loop = loops.node2loop.get(start.block)
    if loop is None or loop.depth == 0:
        return None
    return _Walk(loops, loop, start, operation_latencies(latencies)).visit(end, False)


def cycles_around_loop(
    loops: LoopInfo[Block], start: Operation, end: Value, latencies: FloatLatencies
) -> int | None:
    try:
        return recurrence_cycles(loops, start, end, latencies)
    except WalkLimitError:
        return None
