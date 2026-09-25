"""Snapshot the cost of a function using a target-provided instruction model."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from math import fsum, isfinite
from typing import TextIO

from ir.ir import Block, Operation, Region, successor_blocks

from .block_frequency import DEFAULT_MAX_FREQUENCY, BlockFrequencyInfo


@dataclass(slots=True, frozen=True)
class BlockCost:
    static: float
    frequency: float
    weight: float

    @property
    def weighted(self) -> float:
        return self.static * self.weight


@dataclass(slots=True, frozen=True)
class FunctionCost:
    """Numeric snapshots: later IR edits cannot change the recorded costs.

    MIR estimates include unreachable blocks in static cost; their weighted
    contribution is zero. Post-layout snapshots include only retained blocks.
    Frequencies are capped only in the weights, retaining the original estimate
    so callers can tell when a finite comparison uses saturation.
    """

    blocks: dict[Block, BlockCost]

    @property
    def static(self) -> float:
        return fsum(block.static for block in self.blocks.values())

    @property
    def weighted(self) -> float:
        return fsum(block.weighted for block in self.blocks.values())

    @property
    def capped_blocks(self) -> int:
        return sum(block.frequency > block.weight for block in self.blocks.values())


def estimate_function_cost(
    function: Region,
    frequencies: BlockFrequencyInfo[Block],
    instruction_cost: Callable[[Operation], float],
    *,
    maximum_frequency: float = DEFAULT_MAX_FREQUENCY,
) -> FunctionCost:
    """Sum instruction costs, weighted by expected block visits per entry.

    Use the same frequency snapshot and instruction model on both sides of a
    pass. CFG changes invalidate the snapshot; instruction/operand edits do not.
    The callback can return zero for pseudo operations that emit no instruction.
    A finite frequency cap keeps even closed-loop comparisons meaningful.
    """
    if not isfinite(maximum_frequency) or maximum_frequency <= 0:
        raise ValueError("maximum frequency must be finite and positive")
    blocks = set(function.blocks)
    for block, targets in frequencies.branches.successors.items():
        if block not in blocks or tuple(successor_blocks(block)) != targets:
            raise ValueError("CFG changed since block frequency analysis")
    result: dict[Block, BlockCost] = {}
    for block in function.blocks:
        costs = []
        for operation in block.operations:
            cost = instruction_cost(operation)
            if not isfinite(cost) or cost < 0:
                raise ValueError("instruction costs must be finite and nonnegative")
            costs.append(cost)
        result[block] = BlockCost(
            static=fsum(costs),
            frequency=frequencies.frequency(block),
            weight=frequencies.bounded_weight(block, maximum_frequency),
        )
    return FunctionCost(result)


def print_cost_comparison(
    name: str, before: FunctionCost, after: FunctionCost, out: TextIO
) -> None:
    """Report costs in heuristic units, never as predicted machine cycles."""
    out.write(f"Register allocation cost for {name} (heuristic units):\n")
    out.write(
        f"  static: {before.static:.3f} -> {after.static:.3f}"
        f" ({after.static - before.static:+.3f})\n"
    )
    out.write(
        f"  weighted per entry: {before.weighted:.3f} -> {after.weighted:.3f}"
        f" ({after.weighted - before.weighted:+.3f})\n"
    )
    if before.capped_blocks or after.capped_blocks:
        out.write(
            f"  frequency cap applied to {before.capped_blocks} blocks before,"
            f" {after.capped_blocks} after\n"
        )
