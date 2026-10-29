"""Experimental spill-first, preference-assignment-second allocation.

Requires scheduled MIR and target hooks for register/stack moves and jumps.
The current allocator remains the default. See doc/regalloc_two_phase.md for
libfirm's algorithm, this adaptation's boundaries, and its deliberate limits.
"""

from __future__ import annotations

from collections.abc import Callable
from sys import stderr

from ir.ir import Block, BlockEdgeOperand, Operation
from mir.critical_edges import split_edge
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import ControlFlowShape, MIOperationName, RegisterClassResult

from .belady import SpillStatistics, reduce_pressure
from .preference import allocate_preferences
from .regalloc import RegAllocContext

DEBUG = False


def check_two_phase_support(function: MIFunction) -> None:
    """Refuse a function that two-phase allocation cannot handle yet, before
    a target prepares it for allocation."""
    for block in function.blocks:
        for operation in block.operations:
            name = operation.name
            if (
                isinstance(name, MIOperationName)
                and name.control_flow is ControlFlowShape.INVOKE
            ):
                raise NotImplementedError(
                    "two-phase allocation does not yet support invoke/unwind edges"
                )
            if any(
                isinstance(result.type, RegisterClassResult)
                and result.type.early_clobber
                for result in operation.results
            ):
                raise NotImplementedError(
                    "two-phase allocation does not yet support early-clobber results"
                )


def allocate_two_phase(
    ctx: RegAllocContext,
    function: MIFunction,
    make_jump: Callable[[Block], Operation],
) -> SpillStatistics:
    assert function.has_property(SCHEDULED)
    check_two_phase_support(function)

    def edge_insertion_point(operand: BlockEdgeOperand) -> Operation:
        edge = operand.owner
        if len(edge.source.outs) > 1:
            make_jump(split_edge(function, edge))
        return edge.source.terminator()

    statistics = reduce_pressure(ctx, function, edge_insertion_point)
    allocate_preferences(ctx, function, edge_insertion_point)
    if DEBUG:
        print(f"two-phase {function.name}: {statistics}", file=stderr)
    return statistics
