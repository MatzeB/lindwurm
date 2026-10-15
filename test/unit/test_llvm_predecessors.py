from __future__ import annotations

from io import StringIO

from graph.loops import compute_loopinfo
from llvm_ir.basic_block import BasicBlock
from llvm_ir.function import Function
from llvm_parse.parser import parse


def _function(text: str) -> Function:
    module = parse(StringIO(text))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    return function


def test_phi_incoming_blocks_are_not_predecessors() -> None:
    function = _function("""
        define i64 @f(i64 %n) {
        entry:
          br label %loop
        loop:
          %i = phi i64 [ %n, %entry ], [ %next, %loop ]
          %next = add i64 %i, -1
          %done = icmp eq i64 %next, 0
          br i1 %done, label %exit, label %loop
        exit:
          %r = phi i64 [ %next, %loop ]
          ret i64 %r
        }
    """)
    entry, loop, exit_block = function.basic_blocks
    # Each phi names the block it comes from; before, that made the phi's own
    # block a predecessor of the named one, and the entry had predecessors.
    assert entry.predecessors() == []
    # id-ok: Only orders two live predecessor lists for comparison.
    assert sorted(loop.predecessors(), key=id) == sorted([entry, loop], key=id)
    assert exit_block.predecessors() == [loop]


def test_one_predecessor_per_edge() -> None:
    function = _function("""
        define void @f(i32 %x) {
        entry:
          switch i32 %x, label %out [
            i32 1, label %out
            i32 2, label %out
          ]
        out:
          ret void
        }
    """)
    entry, out = function.basic_blocks
    assert out.predecessors() == [entry, entry, entry]


def test_loop_analysis_runs_on_llvm_blocks() -> None:
    function = _function("""
        define i64 @f(i64 %n) {
        entry:
          br label %loop
        loop:
          %i = phi i64 [ %n, %entry ], [ %next, %loop ]
          %next = add i64 %i, -1
          %done = icmp eq i64 %next, 0
          br i1 %done, label %exit, label %loop
        exit:
          ret i64 %i
        }
    """)
    entry, loop, exit_block = function.basic_blocks

    def predecessors(block: BasicBlock) -> list[BasicBlock]:
        return block.predecessors()

    def successors(block: BasicBlock) -> list[BasicBlock]:
        return block.successors()

    loops = compute_loopinfo(entry, predecessors, successors)
    assert loops.node2loop[loop].depth == 1
    assert loops.node2loop[loop].members[0] is loop
    assert loops.node2loop[entry].depth == 0
    assert loops.node2loop[exit_block].depth == 0
