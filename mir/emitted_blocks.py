"""Which blocks of a laid-out function code is emitted for.

`emitted_blocks()` filters the block order by what emission leaves out:

- the trap behind an infinite loop's never-taken exit, which nothing can
  reach (mir/infinite_loops.py);
- the dispatch block of abnormal edges, which no instruction takes
  (mir/returns_twice.py);
- a landing pad that only jumps on. The unwinder can as well land where the
  jump leads, `landing_block()`, with the same registers:

      ^pad(%exception:x.gr64[x.rax], ...) landing_pad(cleanup):
        x.JMP_1
        > ^cleanup %exception

  MIR keeps such a pad, as every invoke has one of its own; in the
  exception table the pads that lead to one cleanup become one.

A pass that asks what comes next in the code uses the filtered order.
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import Block

from .arbitrary import ARBITRARY, ARBITRARY_STATE
from .infinite_loops import never_reached
from .mifunction import is_landing_pad
from .mioperation import ControlFlowShape, MIOperationName
from .returns_twice import is_dispatch
from .traits import NO_CODE, UNSCHEDULED


def _only_jumps(block: Block) -> bool:
    if not block.operations:
        return False
    *body, terminator = block.operations
    name = terminator.name
    return (
        isinstance(name, MIOperationName)
        and name.control_flow is ControlFlowShape.JUMP
        and all(
            operation.name in (ARBITRARY, ARBITRARY_STATE)
            or operation.has_trait(NO_CODE)
            or operation.has_trait(UNSCHEDULED)
            for operation in body
        )
    )


def landing_block(pad: Block) -> Block:
    """Where the unwinder lands for `pad`, a landing pad: the pad, or the
    block it jumps to if it holds nothing else."""
    return pad.outs[0].dest if _only_jumps(pad) else pad


def emitted_blocks(blocks: Iterable[Block]) -> list[Block]:
    """The laid-out blocks that code is emitted for, in their order."""
    return [
        block
        for block in blocks
        if not never_reached(block)
        and not is_dispatch(block)
        and not (is_landing_pad(block) and _only_jumps(block))
    ]
