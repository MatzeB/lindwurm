"""Abnormal edges of returns-twice calls (doc/returns_twice.md).

In a function with a call that returns twice (`setjmp`, `vfork`), each call
that may jump back ends its block as an invoke whose last edge, the second
or the third behind a landing pad, leads to the function's one dispatch
block, which ends in `ABNORMAL_DISPATCH` with
an edge to each *arrival*: the block where a second return lands. Both the
dispatch block and the arrivals are `abnormal_entry`: entered with every
register clobbered. For example

    ^bb1(%s:state):
      %r:llvm<i32>, %s1:state = g.invoke [...] @_setjmp, %buf, %s
      > ^arrival %s1, %r
      > ^dispatch %s1
    ^arrival(%s2:state, %v:llvm<i32>) abnormal_entry:
      ...
    ^dispatch(%s3:state) abnormal_entry:
      g.abnormal_dispatch
      > ^arrival %s3, %arbitrary

Being generic, the operation is the same before and after instruction
selection; emission writes nothing for the dispatch block.
"""

from __future__ import annotations

from ir.ir import TERMINATOR, Block

from .mifunction import MIFunction
from .mioperation import ControlFlowShape, MIOperationProperties, mioperation_name

ABNORMAL_DISPATCH = mioperation_name(
    "abnormal_dispatch",
    None,
    MIOperationProperties,
    (TERMINATOR,),
    control_flow=ControlFlowShape.DISPATCH,
    namespace="generic",
)


def is_dispatch(block: Block) -> bool:
    """Whether `block` is a function's dispatch block of abnormal edges."""
    return bool(block.operations) and block.operations[-1].name is ABNORMAL_DISPATCH


def dispatch_block(function: MIFunction) -> Block | None:
    """The dispatch block of `function`, if it has one."""
    for block in function.blocks:
        if is_dispatch(block):
            return block
    return None


def has_abnormal_edge(block: Block) -> bool:
    """Whether the call ending `block` has an abnormal edge: one into the
    dispatch block."""
    return any(is_dispatch(edge.dest) for edge in block.outs)


def is_abnormal_edge(source: Block, dest: Block) -> bool:
    """Whether the edge from `source` to `dest` is abnormal: into the
    dispatch block or out of it."""
    return is_dispatch(source) or is_dispatch(dest)
