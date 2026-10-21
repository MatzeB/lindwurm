"""The loop read counting that spill-cost heuristics share."""

from __future__ import annotations

from io import StringIO

from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.mifunction import get_value_name
from regalloc.loop_reads import loop_read_weights
from test.mir.fixtures import parse_mir_fragment

LOOP = """func @reads scheduled {
  ^entry(%s:state, %p:x.rdi, %n:x.rsi):
    %z:x.gr64 = x.MOV64ri32 [0]
    x.JMP_1
    > ^loop %s, %z, %p, %z
  ^loop(%ls:state, %i:x.gr64, %q:x.gr64, %r:x.gr64):
    %a:x.gr64 = x.LEA64r [(#0,#1)] %p:x.gr64, %p:x.gr64
    %c:x.gr64 = x.LEA64r [1(#0)] %i:x.gr64
    %f:x.eflags = x.CMP64rr %c:x.gr64, %n:x.gr64
    x.JCC_1 [$x.below] %f:x.eflags
    > ^loop_loop
    > ^exit
  ^loop_loop:
    %st:state = x.MOV64mr [(#2)] %ls:state, %c:x.gr64, %p:x.gr64
    x.JMP_1
    > ^loop %st, %c, %q, %c
  ^exit:
    x.RET64
    > ^return %ls, %a
  ^return(%es:state, %result:x.rax):
}
"""


def _weight(block: Block) -> float:
    return 2.0 if get_value_name(block) == "loop_loop" else 1.0


def test_one_read_per_operation_and_edge() -> None:
    (function,) = parse_mir_fragment(StringIO(LOOP))
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    header = function.blocks[1]
    loop = loops.node2loop[header]
    members = [header, function.blocks[2]]
    assert loop.members == members
    weights = {
        get_value_name(value): weight
        for value, weight in loop_read_weights(members, _weight).items()
    }
    # %p is base and index of one address, one read, and stored through in
    # the latch, another. %c is compared in the header, stored in the latch
    # and passed to two arguments on the back edge: three reads, of weights
    # 1, 2 and 2. The back edge passes %q to itself, which is no read. A
    # state is never one, neither as an operand nor passed on an edge to
    # another argument, as %st is. The flags count like any value, though
    # nothing ever spills them.
    assert weights == {"p": 3.0, "i": 1.0, "c": 5.0, "n": 1.0, "f": 1.0}
