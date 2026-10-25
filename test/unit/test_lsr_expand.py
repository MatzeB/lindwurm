from __future__ import annotations

from io import StringIO
from pathlib import Path

from graph.dominance import compute_dominator_tree
from llvm_analysis.recurrence import LoopRecurrences
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.function import Function
from llvm_ir.names import Namer
from llvm_parse.parser import parse
from llvm_transform.lsr_expand import Expander, MulNode, UnknownNode
from test.unit.test_strength_reduction import _reduced

_FIXTURE = Path(__file__).parents[1] / "x86/loops/lsr_tested_remainder.ll"


def test_reuse_tested_remainder() -> None:
    text = _reduced(_FIXTURE.read_text()).split("define i32 @main")[0]
    assert "[%count, %loop.preheader]" in text
    assert "trunc i64" not in text
    assert "ret i64 %result" in text


def test_tested_value_reuse_requires_consuming_branch_dominance() -> None:
    with _FIXTURE.open() as stream:
        module = parse(stream)
    assert module is not None
    function = module.symbols["guarded"]
    assert isinstance(function, Function)
    entry, guard, yes, _no, bypass = function.basic_blocks
    dominators = compute_dominator_tree(
        entry, BasicBlock.predecessors, BasicBlock.successors
    )
    expander = Expander(LoopRecurrences([]), dominators, Namer(function))
    twice = guard.instructions[0]
    node = MulNode(
        twice.type, 2, UnknownNode(function.arguments[0].type, function.arguments[0])
    )
    expander.remember_tested(node, twice, guard)
    assert expander.expand(node, yes.terminator()) is twice
    for block in (guard, bypass):
        result = expander.expand(node, block.terminator())
        assert isinstance(result, Instruction)
        assert result is not twice
        assert result.flags == 0


def test_cast_reuse_requires_no_flags() -> None:
    # A truncation just before is reused, but not one that promises its
    # value fits: that one is poison where the expansion is not.
    source = """
define i32 @f(i64 %x, i64 %y) {
entry:
  %plain = trunc i64 %x to i32
  %fits = trunc nuw i64 %y to i32
  ret i32 0
}
"""
    module = parse(StringIO(source))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    (entry,) = function.basic_blocks
    dominators = compute_dominator_tree(
        entry, BasicBlock.predecessors, BasicBlock.successors
    )
    expander = Expander(LoopRecurrences([]), dominators, Namer(function))
    plain, fits, ret = entry.instructions
    x, y = function.arguments
    assert expander.convert(x, plain.type, ret) is plain
    result = expander.convert(y, fits.type, ret)
    assert result is not fits
    assert isinstance(result, Instruction)
    assert result.flags == 0
