"""The block checks of llvm_ir/verify.py on IR that transforms could leave."""

from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_ir.instructions import Add, Phi
from llvm_ir.transform import insert_before, set_operand
from llvm_ir.verify import verify_function
from llvm_parse.parser import parse

_SOURCE = """
define i64 @f(i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %j = phi i64 [ 1, %entry ], [ %i, %loop ]
  %i.next = add i64 %i, %j
  %done = icmp ugt i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %i
}
"""


def _function() -> Function:
    module = parse(StringIO(_SOURCE))
    assert module is not None
    return module.functions[0]


def test_valid() -> None:
    verify_function(_function())


def test_instruction_among_phis() -> None:
    function = _function()
    loop = function.basic_blocks[1]
    add = next(i for i in loop.instructions if isinstance(i, Add))
    loop.instructions.remove(add)
    add._parent = None
    insert_before(loop.instructions[1], add)
    with pytest.raises(ValueError, match="phi 'j' after other instructions"):
        verify_function(function)


def test_phi_incoming_blocks() -> None:
    function = _function()
    loop = function.basic_blocks[1]
    phi = loop.instructions[0]
    assert isinstance(phi, Phi)
    set_operand(phi, 3, function.basic_blocks[0])
    with pytest.raises(ValueError, match="does not match the predecessors"):
        verify_function(function)


def test_terminator_last() -> None:
    function = _function()
    entry = function.basic_blocks[0]
    entry.instructions.append(entry.instructions[0])
    with pytest.raises(ValueError, match="terminator"):
        verify_function(function)
