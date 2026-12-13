"""LoopSimplify form and LCSSA phis for one loop
(`llvm_transform/loop_simplify.py`)."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from llvm_analysis.loops import LoopBlocks, function_loops
from llvm_ir.basic_block import BasicBlock
from llvm_ir.function import Function
from llvm_ir.instructions import Phi
from llvm_ir.names import Namer
from llvm_parse.parser import parse
from llvm_print.print import print_context, print_module
from llvm_transform.loop_simplify import form_lcssa, simplify_loop
from llvm_transform.strength_reduction import dominator_tree


def _loop(source: str, header: str) -> tuple[Function, LoopBlocks]:
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    (loop,) = [loop for loop in function_loops(function) if loop.header.name == header]
    return function, loop


def _form_lcssa(function: Function, loop: LoopBlocks) -> list[Phi] | None:
    ordered = [block for block in function.basic_blocks if block in loop.blocks]
    return form_lcssa(loop, dominator_tree(function), Namer(function), ordered)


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
    phis = _form_lcssa(function, loop)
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
    added = _form_lcssa(function, loop)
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
    assert _form_lcssa(function, loop) is None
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
    assert _form_lcssa(function, loop) is None
    assert _print(function) == before
