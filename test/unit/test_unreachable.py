from __future__ import annotations

from io import StringIO

from llvm_ir.function import Function
from llvm_ir.instructions import Unreachable
from llvm_parse.parser import parse


def test_unreachable_ends_a_block_without_successors() -> None:
    module = parse(
        StringIO("""
        declare void @abort()
        define i32 @f(i1 %c) {
        entry:
          br i1 %c, label %dead, label %live
        dead:
          call void @abort()
          unreachable
        live:
          ret i32 1
        }
    """)
    )
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    entry, dead, live = function.basic_blocks
    terminator = dead.terminator()
    assert isinstance(terminator, Unreachable)
    assert terminator.is_terminator and not terminator.operands
    assert dead.successors() == []
    assert entry.successors() == [dead, live]
    assert dead.predecessors() == [entry]
