"""Apply the shared frequency and x86 cost models to imported functions."""

from __future__ import annotations

from typing import TextIO

from analysis.block_frequency import (
    compute_block_frequencies,
)
from analysis.function_cost import FunctionCost, estimate_function_cost
from graph.loops import compute_loopinfo
from ir.ir import predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import MIFunction
from x86.cost import X86CostModel


def imported_function_cost(function: MIFunction) -> FunctionCost:
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    probabilities = mir_branch_probabilities(loops)
    frequencies = compute_block_frequencies(loops, probabilities)
    return estimate_function_cost(function, frequencies, X86CostModel())


def print_function_cost(function: MIFunction, out: TextIO) -> None:
    cost = imported_function_cost(function)
    out.write(f"Imported function cost for {function.name} (heuristic units):\n")
    out.write(f"  static: {cost.static:.3f}\n")
    out.write(f"  weighted per entry: {cost.weighted:.3f}\n")
    if cost.capped_blocks:
        out.write(f"  frequency cap applied to {cost.capped_blocks} blocks\n")
