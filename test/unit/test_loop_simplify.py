"""LoopSimplify form and LCSSA phis for one loop
(`llvm_transform/loop_simplify.py`)."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from llvm_analysis.loops import LoopBlocks, function_loops
from llvm_ir.basic_block import BasicBlock
from llvm_ir.function import Function
from llvm_ir.names import Namer
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from llvm_transform.loop_simplify import form_lcssa, remove_trivial_phis, simplify_loop
from llvm_transform.strength_reduction import dominator_tree


def _loop(source: str, header: str) -> tuple[Function, LoopBlocks]:
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    (loop,) = [loop for loop in function_loops(function) if loop.header.name == header]
    return function, loop


def _print(function: Function) -> str:
    output = StringIO()
    module = function.parent
    assert module is not None
    print_module(print_context(output, module), module)
    return output.getvalue()


def _reversed_split_hash(block: BasicBlock) -> int:
    # Make a set visit the right edge before the header, independently of
    # allocator addresses. Equality stays object identity throughout the test.
    return {"loop": 2, "right": 1}.get(block.name, 0)


def test_split_exit_preserves_predecessor_order(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    source = (
        Path(__file__).parents[1] / "x86/loops/loop_split_predecessor_order.ll"
    ).read_text()
    monkeypatch.setattr(BasicBlock, "__hash__", _reversed_split_hash)
    function, loop = _loop(source, "loop")
    assert simplify_loop(loop, Namer(function))
    exit_block = next(
        block for block in function.basic_blocks if block.name == "loop.loopexit"
    )
    assert [block.name for block in exit_block.predecessors()] == ["loop", "right"]
    phis = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert phis is not None and len(phis) == 1
    assert [block.name for block in phis[0].operands[1::2]] == ["loop", "right"]


def test_parallel_edges_get_a_preheader_and_a_latch() -> None:
    source = """
define i32 @f(i1 %condition) {
entry:
  br i1 %condition, label %header, label %header
header:
  %i = phi i32 [0, %entry], [0, %entry], [%next, %latch], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %condition, label %latch, label %exit
latch:
  br i1 %condition, label %header, label %header
exit:
  ret i32 %next
}
"""
    function, loop = _loop(source, "header")
    assert simplify_loop(loop, Namer(function))
    assert len(loop.header.predecessors()) == 2
    phi = loop.header.instructions[0]
    assert [block.name for block in phi.operands[1::2]] == [
        "header.preheader",
        "header.backedge",
    ]
    assert len(loop.header.predecessors()[0].successors()) == 1


def test_declining_leaves_the_function_unchanged() -> None:
    # The preheader and the exit split would be fine, but the edge from the
    # invoke to `exit` cannot move.
    source = """
declare void @callee()
declare i32 @personality(...)
define void @f(i32 %path, i1 %condition) personality ptr @personality {
entry:
  switch i32 %path, label %outside_a [i32 0, label %outside_b
                                      i32 1, label %outside_invoke]
outside_a:
  br label %loop
outside_b:
  br label %loop
outside_invoke:
  invoke void @callee() to label %exit unwind label %unwind
latch:
  br i1 %condition, label %loop, label %exit
loop:
  invoke void @callee() to label %latch unwind label %unwind
exit:
  ret void
unwind:
  %exception = landingpad {ptr, i32} cleanup
  resume {ptr, i32} %exception
}
"""
    function, loop = _loop(source, "loop")
    before = _print(function)
    assert not simplify_loop(loop, Namer(function))
    assert _print(function) == before


def test_lcssa_leaves_tokens_alone() -> None:
    source = """
declare void @throw()
declare i32 @personality(...)
define void @f() personality ptr @personality {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%inc, %latch]
  invoke void @throw() to label %latch unwind label %dispatch
dispatch:
  %switch = catchswitch within none [label %catch, label %catch2] unwind to caller
catch:
  %pad = catchpad within %switch [ptr null, i32 0, ptr null]
  catchret from %pad to label %latch
latch:
  %inc = add i32 %i, 1
  %stop = icmp eq i32 %inc, 12
  br i1 %stop, label %exit, label %loop
catch2:
  %pad2 = catchpad within %switch [ptr null, i32 64, ptr null]
  catchret from %pad2 to label %exit
exit:
  ret void
}
"""
    function, loop = _loop(source, "loop")
    assert loop.blocks >= {loop.header}
    added = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert added == []


def test_lcssa_declines_exits_entered_from_outside() -> None:
    # `a` is entered from `b`, outside the loop: a phi in `a` would read
    # `%next` on that edge, which is still a use outside the loop.
    source = """
define i32 @f(i32 %which) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %next = add i32 %i, 1
  switch i32 %which, label %loop [i32 0, label %a i32 1, label %a i32 2, label %b]
a:
  %early = add i32 %next, 1
  br label %join
b:
  br label %a
join:
  ret i32 %next
}
"""
    function, loop = _loop(source, "loop")
    before = _print(function)
    assert form_lcssa(loop, dominator_tree(function), Namer(function)) is None
    assert _print(function) == before


def test_lcssa_declines_swifterror_storage() -> None:
    source = """
declare void @take(ptr swifterror)
define void @f(i1 %again) {
entry:
  br label %loop
loop:
  %e = alloca swifterror ptr
  br i1 %again, label %loop, label %exit
exit:
  call void @take(ptr %e)
  ret void
}
"""
    function, loop = _loop(source, "loop")
    before = _print(function)
    assert form_lcssa(loop, dominator_tree(function), Namer(function)) is None
    assert _print(function) == before


_TWO_EXITS = """
define i32 @f(i1 %a, i1 %b) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %a, label %first, label %latch
latch:
  br i1 %b, label %second, label %loop
first:
  br label %join
second:
  br label %join
join:
BODY
}
"""


def _block(function: Function, name: str) -> list[str]:
    text = _print(function)
    start = text.index(f"\n{name}:") + 1
    end = text.find("\n\n", start)
    return [line for line in text[start:end].splitlines()[1:] if line != "}"]


def test_lcssa_joins_the_phis_of_several_exits() -> None:
    # SPASS's dfg_lex reads the character `getc` returned behind the join
    # of two exits: each exit gets a phi, the join a phi of the two.
    source = _TWO_EXITS.replace("BODY", "  %r = add i32 %next, 1\n  ret i32 %r")
    function, loop = _loop(source, "loop")
    before = _print(function)
    added = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert added is not None
    assert [phi.name for phi in added] == ["next.lcssa", "next.lcssa1", "next1"]
    assert _block(function, "first") == [
        "  %next.lcssa = phi i32 [%next, %loop]",
        "  br label %join",
    ]
    assert _block(function, "second") == [
        "  %next.lcssa1 = phi i32 [%next, %latch]",
        "  br label %join",
    ]
    assert _block(function, "join") == [
        "  %next1 = phi i32 [%next.lcssa, %first], [%next.lcssa1, %second]",
        "  %r = add i32 %next1, 1",
        "  ret i32 %r",
    ]
    # Folded in that order, the phis leave the function as it was.
    remove_trivial_phis(added)
    assert _print(function) == before


def test_lcssa_join_phis_only_where_exits_meet() -> None:
    # A loop after the join reads the value in its body: the join has the
    # phi, the header of that loop none, since its back edge brings the
    # same value.
    source = _TWO_EXITS.replace(
        "BODY",
        """  br label %after
after:
  %j = phi i32 [0, %join], [%j.next, %after]
  %j.next = add i32 %j, %next
  %again = icmp ult i32 %j.next, 100
  br i1 %again, label %after, label %out
out:
  ret i32 %j.next""",
    )
    function, loop = _loop(source, "loop")
    added = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert added is not None
    assert [phi.name for phi in added] == ["next.lcssa", "next.lcssa1", "next1"]
    assert _block(function, "after") == [
        "  %j = phi i32 [0, %join], [%j.next, %after]",
        "  %j.next = add i32 %j, %next1",
        "  %again = icmp ult i32 %j.next, 100",
        "  br i1 %again, label %after, label %out",
    ]


def test_lcssa_mixes_dominating_exits_and_joins() -> None:
    # A use behind one exit reads that exit's phi, one behind the join the
    # join's phi of both.
    source = _TWO_EXITS.replace(
        "first:\n  br label %join",
        "first:\n  %early = add i32 %next, 2\n  br label %join",
    ).replace("BODY", "  %r = phi i32 [%early, %first], [%next, %second]\n  ret i32 %r")
    function, loop = _loop(source, "loop")
    added = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert added is not None
    assert _block(function, "first") == [
        "  %next.lcssa = phi i32 [%next, %loop]",
        "  %early = add i32 %next.lcssa, 2",
        "  br label %join",
    ]
    # The phi's input from `second` is read at the end of that exit.
    assert _block(function, "join") == [
        "  %r = phi i32 [%early, %first], [%next.lcssa1, %second]",
        "  ret i32 %r",
    ]


def test_lcssa_declines_joins_with_unreachable_predecessors() -> None:
    source = _TWO_EXITS.replace("join:\n", "dead:\n  br label %join\njoin:\n").replace(
        "BODY", "  ret i32 %next"
    )
    function, loop = _loop(source, "loop")
    before = _print(function)
    assert form_lcssa(loop, dominator_tree(function), Namer(function)) is None
    assert _print(function) == before


def test_lcssa_nested_joins_fold_back() -> None:
    # Three exits meet in two joins; the outer join reads the inner one.
    source = """
define i32 @f(i1 %a, i1 %b, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %next = add i32 %i, 1
  br i1 %a, label %first, label %middle
middle:
  br i1 %b, label %second, label %latch
latch:
  br i1 %c, label %third, label %loop
first:
  br label %inner
second:
  br label %inner
inner:
  br label %outer
third:
  br label %outer
outer:
  ret i32 %next
}
"""
    function, loop = _loop(source, "loop")
    before = _print(function)
    added = form_lcssa(loop, dominator_tree(function), Namer(function))
    assert added is not None
    assert len(added) == 5
    assert _block(function, "outer") == [
        "  %next1 = phi i32 [%next2, %inner], [%next.lcssa2, %third]",
        "  ret i32 %next1",
    ]
    remove_trivial_phis(added)
    assert _print(function) == before
