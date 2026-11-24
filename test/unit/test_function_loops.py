"""The natural loops of `llvm_analysis/loops.py`: LLVM's LoopInfo, where a
cycle not entered at one header is no loop but the natural loops in it are."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

from llvm_analysis.loops import function_loops
from llvm_ir.function import Function
from llvm_parse.parser import parse

_IRREDUCIBLE = Path(__file__).parents[1] / "x86/loops/lsr_irreducible.ll"


def _loops(source: str, name: str) -> list[tuple[str | None, set[str | None], bool]]:
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols[name]
    assert isinstance(function, Function)
    return [
        (loop.header.name, {block.name for block in loop.blocks}, loop.innermost)
        for loop in function_loops(function)
    ]


def test_irreducible_cycle_is_no_loop() -> None:
    assert _loops(_IRREDUCIBLE.read_text(), "cycle") == []


def test_natural_loop_inside_irreducible_cycle() -> None:
    assert _loops(_IRREDUCIBLE.read_text(), "nested") == [("inner", {"inner"}, True)]


def test_natural_loop_sharing_the_cycle_entry() -> None:
    # A depth-first walk enters the cycle at %head, which is the header of
    # the natural loop of %head and %body but does not dominate %side.
    assert _loops(_IRREDUCIBLE.read_text(), "shared_header") == [
        ("head", {"head", "body"}, True)
    ]


_NESTED = """
define void @f(i1 %c, i1 %d, i1 %e) {
entry:
  br label %outer
outer:
  br i1 %c, label %left, label %right
left:
  br i1 %d, label %right, label %latch
right:
  br i1 %d, label %left, label %latch
latch:
  br i1 %e, label %outer, label %inner
inner:
  br i1 %c, label %inner, label %back
back:
  br i1 %d, label %outer, label %exit
exit:
  ret void
}
"""


def test_irreducible_cycle_inside_natural_loop() -> None:
    # The cycle of %left and %right, entered at both from %outer, belongs to
    # the loop of %outer and makes no loop of its own; %inner, a self loop
    # after the latch, does. Two back edges to %outer make one loop.
    assert _loops(_NESTED, "f") == [
        (
            "outer",
            {"outer", "left", "right", "latch", "inner", "back"},
            False,
        ),
        ("inner", {"inner"}, True),
    ]


_UNREACHABLE = """
define void @f(i1 %c) {
entry:
  ret void
dead:
  br i1 %c, label %dead, label %other
other:
  br label %dead
}
"""


def test_unreachable_cycle_is_no_loop() -> None:
    assert _loops(_UNREACHABLE, "f") == []
