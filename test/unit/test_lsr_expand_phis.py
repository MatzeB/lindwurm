"""Reusing header phis in the expander of strength reduction."""

from __future__ import annotations

from io import StringIO

from isel.preparation import lower_geps
from llvm_analysis.loops import function_loops
from llvm_analysis.recurrence import LoopRecurrences
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.function import Function
from llvm_ir.instructions import FLAG_NNEG, FLAG_NSW, Phi
from llvm_ir.names import Namer
from llvm_parse.parser import parse
from llvm_transform.lsr_expand import AddRecNode, ConstantNode, Expander, node_of
from llvm_transform.strength_reduction import dominator_tree


def _function(source: str) -> Function:
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    lower_geps(function, scalar_only=True)
    return function


def _block(function: Function, name: str) -> BasicBlock:
    return next(block for block in function.basic_blocks if block.name == name)


def _instruction(block: BasicBlock, name: str) -> Instruction:
    return next(i for i in block.instructions if i.name == name)


def test_a_reused_counter_loses_its_wrap_flags() -> None:
    # A counter from 127 by 1 wraps in the second iteration; with `nsw` on
    # the reused update, the phi would read poison there.
    function = _function("""
define i8 @f() {
entry:
  br label %loop
loop:
  %iv = phi i8 [ 127, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index.next, %loop ]
  %next = add nsw i8 %iv, 1
  %index.next = add i8 %index, 1
  %again = icmp ult i8 %index.next, 2
  br i1 %again, label %loop, label %exit
exit:
  ret i8 -128
}
""")
    header = _block(function, "loop")
    iv = _instruction(header, "iv")
    update = _instruction(header, "next")
    assert update.flags & FLAG_NSW
    manager = LoopRecurrences(function_loops(function))
    expander = Expander(manager, dominator_tree(function), Namer(function))
    node = AddRecNode(
        iv.type, header, ConstantNode(iv.type, 127), ConstantNode(iv.type, 1)
    )
    exit_return = _block(function, "exit").instructions[-1]
    assert expander.expand(node, exit_return) is iv
    assert not update.flags & FLAG_NSW


def test_no_reuse_where_the_start_reads_an_outer_counter_incremented() -> None:
    # Read after the outer increment, %q's start is %p + 16, not %p.
    function = _function("""
define ptr @f(ptr %base, i8 %n, i8 %m) {
entry:
  br label %outer
outer:
  %p = phi ptr [ %base, %entry ], [ %p.next, %latch ]
  %outer.index = phi i8 [ 0, %entry ], [ %outer.next, %latch ]
  br label %inner
inner:
  %q = phi ptr [ %p, %outer ], [ %q.next, %inner ]
  %inner.index = phi i8 [ 0, %outer ], [ %inner.next, %inner ]
  %q.next = getelementptr i8, ptr %q, i64 8
  %inner.next = add i8 %inner.index, 1
  %inner.again = icmp ult i8 %inner.next, %m
  br i1 %inner.again, label %inner, label %latch
latch:
  %p.next = getelementptr i8, ptr %p, i64 16
  %outer.next = add i8 %outer.index, 1
  %outer.again = icmp ult i8 %outer.next, %n
  br i1 %outer.again, label %outer, label %exit
exit:
  ret ptr %q
}
""")
    outer = _block(function, "outer")
    inner = _block(function, "inner")
    q = _instruction(inner, "q")
    exit_return = _block(function, "exit").instructions[-1]
    manager = LoopRecurrences(function_loops(function))
    described = manager.of(inner).describe(q)
    assert described is not None
    node = node_of(described, inner, manager)

    plain = Expander(manager, dominator_tree(function), Namer(function))
    assert plain.expand(node, exit_return) is q

    expander = Expander(manager, dominator_tree(function), Namer(function))
    expander.post_increment.add(outer)
    replacement = expander.expand(node, exit_return)
    assert isinstance(replacement, Phi)
    assert replacement is not q
    start = replacement.operands[replacement.operands.index(outer) - 1]
    assert isinstance(start, Instruction)
    assert start.parent is outer
    assert start.operands[0] is _instruction(outer, "p")


def test_a_reused_counter_start_loses_its_flags() -> None:
    # %start is described as zext i32 %n to i64, but `nneg` makes it poison
    # where %n is negative, which the expansion is not; reusing %iv clears
    # the flag.
    function = _function("""
define i64 @f(i32 %n) {
entry:
  %start = zext nneg i32 %n to i64
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %loop ]
  %index = phi i8 [ 0, %entry ], [ %index.next, %loop ]
  %next = add i64 %iv, 1
  %index.next = add i8 %index, 1
  %again = icmp ult i8 %index.next, 2
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %iv
}
""")
    header = _block(function, "loop")
    iv = _instruction(header, "iv")
    start = _instruction(_block(function, "entry"), "start")
    assert start.flags & FLAG_NNEG
    manager = LoopRecurrences(function_loops(function))
    expander = Expander(manager, dominator_tree(function), Namer(function))
    described = manager.of(header).describe(iv)
    assert described is not None
    exit_return = _block(function, "exit").instructions[-1]
    assert expander.expand(node_of(described, header, manager), exit_return) is iv
    assert not start.flags & FLAG_NNEG
