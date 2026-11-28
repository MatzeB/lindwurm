"""Give infinite loops a way out that is never taken (doc/infinite_loops.md).

`llvm2mir()` calls `end_infinite_loops()` before returning, so every transfer
result has it, and so does switch lowering, whose switch on a constant can
leave a loop with no way out:
each part of the CFG from which no return or trap is reachable ends in loops
that cannot be left, and one jump in each such loop becomes LOOP_INFINITE
(mir/infinite_loops.py), whose second edge, never taken, leads to a block
holding an `unreachable` and nothing else. Every block then reaches an end,
and what has to stay alive until the function is left stays alive through
the loop: selection makes that `unreachable` a trap that reads the caller's
values of the callee-saved registers in a function with unwind tables
(doc/x86_unwind.md). A loop whose blocks all end in conditional branches
gets a block of its own on one of its edges for the way out.
"""

from __future__ import annotations

from graph.dfs import postorder
from ir.ir import Block, Operation, predecessor_blocks, successor_blocks
from ir.mutate import invalidate_operation
from isel.generic_ops import BranchProperties
from llvm_ir.types import typ_void
from mir.critical_edges import split_edge
from mir.infinite_loops import LOOP_INFINITE, NEVER_PROBABILITY
from mir.mifunction import (
    MIFunction,
    get_value_name,
    set_successor_probabilities,
    set_value_name,
)
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType, type_state

from . import generic_ops as ops
from .generic_build import build


def end_infinite_loops(function: MIFunction) -> None:
    """Give each loop with no way out one that is never taken."""
    exit_block = function.exit()
    while True:
        ending = _ending_blocks(function)
        stuck = [
            block
            for block in postorder((function.entry(),), successor_blocks)
            if block not in ending and block is not exit_block
        ]
        if not stuck:
            return
        loop = next(
            loop for block in stuck if (loop := _inescapable_loop(block)) is not None
        )
        block = next((block for block in loop if _is_jump(block.operations[-1])), None)
        if block is None:
            edge = next(
                edge for source in loop for edge in source.outs if edge.dest in loop
            )
            block = split_edge(function, edge)
            build(block, ops.I_Br, typ_void, (), BranchProperties())
        _never_taken_exit(function, block)


def _is_jump(operation: Operation) -> bool:
    return operation.name is ops.I_Br and len(operation.block.outs) == 1


def _ending_blocks(function: MIFunction) -> set[Block]:
    """The blocks from which a return or a trap is reachable."""
    exit_block = function.exit()
    worklist = [
        block
        for block in function.blocks
        if (block is not exit_block and block.operations and not block.outs)
        or any(edge.dest is exit_block for edge in block.outs)
    ]
    ending = set(worklist)
    while worklist:
        block = worklist.pop()
        for predecessor in predecessor_blocks(block):
            if predecessor not in ending:
                ending.add(predecessor)
                worklist.append(predecessor)
    return ending


def _inescapable_loop(block: Block) -> list[Block] | None:
    """The blocks `block` reaches, if each of them reaches `block` back: a
    loop with no way out, which `block` is part of; None otherwise."""
    reached = [block]
    seen = {block}
    worklist = [block]
    while worklist:
        for successor in successor_blocks(worklist.pop()):
            if successor not in seen:
                seen.add(successor)
                reached.append(successor)
                worklist.append(successor)
    back = {block}
    worklist.append(block)
    while worklist:
        for predecessor in predecessor_blocks(worklist.pop()):
            if predecessor in seen and predecessor not in back:
                back.add(predecessor)
                worklist.append(predecessor)
    return reached if back == seen else None


def _never_taken_exit(function: MIFunction, block: Block) -> None:
    """Replace the jump ending `block` with a LOOP_INFINITE whose other,
    never-taken edge leads to a new block holding an `unreachable`."""
    (edge,) = block.outs
    state = next(
        operand.value
        for operand in edge.operands
        if isinstance(operand.value.type, StateType)
    )
    invalidate_operation(block.operations[-1])
    branch = Operation(LOOP_INFINITE, block, MIOperationProperties())
    block.operations.append(branch)
    never = Block(parent=function)
    set_value_name(never, f"{get_value_name(block)}.never")
    function.blocks.insert(-1, never)
    never_state = never.add_argument(type_state)
    block.add_successor(never).add_operand(state)
    build(never, ops.I_Unreachable, typ_void, (never_state,), MIOperationProperties())
    set_successor_probabilities(
        block, ((1 << 31) - NEVER_PROBABILITY, NEVER_PROBABILITY)
    )
