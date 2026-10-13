"""What the x86 CSE policy merges of subtractions and comparisons."""

from __future__ import annotations

from io import StringIO

from ir_opt.cse import cse_function
from mir.mifunction import MIFunction
from scheduler.schedule import schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.cse import X86CSE
from x86.flags import recompute_flags
from x86.gen.instructions import I_CMP32rr, I_SUB32rr
from x86.regalloc import UNSPILLABLE_REGISTERS


def _function(body: str) -> MIFunction:
    return parse_mir_fragment(StringIO(body))[0]


def _opcodes(function: MIFunction) -> list[str]:
    return [
        operation.name.name
        for block in function.blocks
        for operation in block.operations
    ]


def test_opposite_subtractions_both_stay() -> None:
    function = _function(
        """
        func @f {
          entry(%s:state, %a:$RDI, %b:$RSI) {
        %x:GR64:sub_32bit, %xf:$EFLAGS = SUB32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
        %y:GR64:sub_32bit, %yf:$EFLAGS = SUB32rr %b:GR64:sub_32bit, %a:GR64:sub_32bit
        %z:GR64:sub_32bit, %zf:$EFLAGS = ADD32rr %x:GR64:sub_32bit, %y:GR64:sub_32bit
            RET64
          > exit %s, %z
          }
          exit(%end:state, %result:$RAX) {
          }
        }
        """
    )
    cse_function(function, X86CSE())
    assert _opcodes(function).count("SUB32rr") == 2


def test_comparison_takes_the_flags_of_a_swapped_subtraction() -> None:
    function = _function(
        """
        func @f {
          entry(%s:state, %a:$RDI, %b:$RSI) {
        %x:GR64:sub_32bit, %xf:$EFLAGS = SUB32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
            %f:$EFLAGS = CMP32rr %b:GR64:sub_32bit, %a:GR64:sub_32bit
            JCC_1 $CC.LESS | %f:$EFLAGS
          > yes %s
          > no %s
          }
          yes(%s1:state) {
            RET64
          > exit %s1, %x
          }
          no(%s2:state) {
            RET64
          > exit %s2, %a
          }
          exit(%end:state, %result:$RAX) {
          }
        }
        """
    )
    cse_function(function, X86CSE())
    entry = function.entry()
    assert [operation.name for operation in entry.operations] == [
        I_SUB32rr,
        entry.operations[-1].name,
    ]
    branch = entry.operations[-1]
    # b < a is a > b, tested on the flags of a - b.
    assert branch.properties.cond.name == "GREATER"
    assert branch.operands[0].value is entry.operations[0].results[1]


def test_subtraction_does_not_absorb_a_comparison_of_another_block() -> None:
    function = _function(
        """
        func @f {
          entry(%s:state, %a:$RDI, %b:$RSI) {
            %f:$EFLAGS = CMP32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
            JCC_1 $CC.LESS | %f:$EFLAGS
          > yes %s
          > no %s
          }
          yes(%s1:state) {
        %x:GR64:sub_32bit, %xf:$EFLAGS = SUB32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
            RET64
          > exit %s1, %x
          }
          no(%s2:state) {
            RET64
          > exit %s2, %a
          }
          exit(%end:state, %result:$RAX) {
          }
        }
        """
    )
    cse_function(function, X86CSE())
    names = _opcodes(function)
    assert I_CMP32rr.name in names and I_SUB32rr.name in names


def test_scheduler_recomputes_flags_with_a_comparison() -> None:
    function = _function(
        """
        func @f {
          entry(%s:state, %a:$RDI, %b:$RSI) {
        %x:GR64:sub_32bit, %xf:$EFLAGS = SUB32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
            JMP_1
          > mid %s
          }
          mid(%s0:state) {
            JCC_1 $CC.LESS | %xf:$EFLAGS
          > yes %s0
          > no %s0
          }
          yes(%s1:state) {
            RET64
          > exit %s1, %x
          }
          no(%s2:state) {
            RET64
          > exit %s2, %a
          }
          exit(%end:state, %result:$RAX) {
          }
        }
        """
    )
    schedule_function(function, UNSPILLABLE_REGISTERS, recompute_flags)
    mid = function.blocks[1]
    comparison, branch = mid.operations
    assert comparison.name is I_CMP32rr
    assert branch.operands[0].value is comparison.results[0]
    entry = function.entry()
    assert not entry.operations[0].results[1].uses


def test_scheduler_recomputes_flags_of_an_addition_with_a_test() -> None:
    function = _function(
        """
        func @f {
          entry(%s:state, %a:$RDI, %b:$RSI) {
        %x:GR64:sub_32bit, %xf:$EFLAGS = ADD32rr %a:GR64:sub_32bit, %b:GR64:sub_32bit
            JMP_1
          > mid %s
          }
          mid(%s0:state) {
            JCC_1 $CC.NOT_EQUAL | %xf:$EFLAGS
          > yes %s0
          > no %s0
          }
          yes(%s1:state) {
            RET64
          > exit %s1, %x
          }
          no(%s2:state) {
            RET64
          > exit %s2, %a
          }
          exit(%end:state, %result:$RAX) {
          }
        }
        """
    )
    schedule_function(function, UNSPILLABLE_REGISTERS, recompute_flags)
    mid = function.blocks[1]
    test, branch = mid.operations
    assert test.name.name == "TEST32rr"
    total = function.entry().operations[0].results[0]
    assert [operand.value for operand in test.operands] == [total, total]
    assert branch.operands[0].value is test.results[0]
