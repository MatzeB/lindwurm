"""`LOOP_INFINITE`: an infinite loop's way out that is never taken.

`g.loop_infinite` ends a block of a loop that cannot be left, in place of
its jump, from the first MIR on (isel/infinite_loops.py): its first edge
continues the loop, its second, never taken, leads to a block holding a trap
and nothing else (the shape `ALWAYS`). Every block then reaches an end, a
return or a trap, and what has to stay alive until the function is left,
such as the caller's values of callee-saved registers in a function with
unwind tables (doc/x86_unwind.md), stays alive through the loop as well.
The background is in doc/infinite_loops.md. Being generic, the operation is
the same before and after instruction selection; emission writes the jump
along its first edge, and leaves out the block behind the second
(`emitted_blocks()`).
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import TERMINATOR, Block

from .mioperation import ControlFlowShape, MIOperationProperties, mioperation_name
from .returns_twice import is_dispatch

LOOP_INFINITE = mioperation_name(
    "loop_infinite",
    None,
    MIOperationProperties,
    (TERMINATOR,),
    control_flow=ControlFlowShape.ALWAYS,
    namespace="generic",
)

# The iterations per entry that block frequencies give an infinite loop:
# hot, but not so hot that the body outweighs the rest of the program, as a
# probability near 0 would make it (doc/infinite_loops.md).
INFINITE_LOOP_SCALE = 4096
# What the never-taken edge gets, as a numerator over 2^31 like every
# successor probability: 1 in INFINITE_LOOP_SCALE.
NEVER_PROBABILITY = (1 << 31) // INFINITE_LOOP_SCALE


def never_reached(block: Block) -> bool:
    """Whether only the never-taken edge of a LOOP_INFINITE leads to
    `block`: its trap is not emitted, as nothing can reach it."""
    if len(block.ins) != 1:
        return False
    (edge,) = block.ins
    source = edge.source
    return (
        bool(source.operations)
        and source.operations[-1].name is LOOP_INFINITE
        and source.outs[1] is edge
    )


def emitted_blocks(blocks: Iterable[Block]) -> list[Block]:
    """The laid-out blocks that code is emitted for: not a trap nothing
    reaches, nor the dispatch block of abnormal edges, which no instruction
    takes (mir/returns_twice.py)."""
    return [
        block for block in blocks if not never_reached(block) and not is_dispatch(block)
    ]
