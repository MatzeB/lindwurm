# ruff: noqa: E501
"""What the x86 CSE policy merges of subtractions and comparisons."""

from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from ir_transform.cse import cse_function
from mir.mifunction import MIFunction
from scheduler.schedule import schedule_function
from test.mir.fixtures import parse_mir_fragment
from x86.cse import X86CSE
from x86.flags import recompute_flags
from x86.gen.instructions import I_CMP32rr, I_SUB32rr
from x86.operands import ConditionProperties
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
        ^entry(%s:state, %a:x.rdi, %b:x.rsi):
          %x:x.gr64<sub_32bit>, %xf:x.eflags = x.SUB32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
          %y:x.gr64<sub_32bit>, %yf:x.eflags = x.SUB32rr %b:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
          %z:x.gr64<sub_32bit>, %zf:x.eflags = x.ADD32rr %x:x.gr64<sub_32bit>, %y:x.gr64<sub_32bit>
          x.RET64
          > ^exit %s, %z
        ^exit(%end:state, %result:x.rax):
      }
        """
    )
    cse_function(function, X86CSE())
    assert _opcodes(function).count("SUB32rr") == 2


def test_comparison_takes_the_flags_of_a_swapped_subtraction() -> None:
    function = _function(
        """
      func @f {
        ^entry(%s:state, %a:x.rdi, %b:x.rsi):
          %x:x.gr64<sub_32bit>, %xf:x.eflags = x.SUB32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
          %f:x.eflags = x.CMP32rr %b:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
          x.JCC_1 [$x.less] %f:x.eflags
          > ^yes %s
          > ^no %s
        ^yes(%s1:state):
          x.RET64
          > ^exit %s1, %x
        ^no(%s2:state):
          x.RET64
          > ^exit %s2, %a
        ^exit(%end:state, %result:x.rax):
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
    # b < a is a > ^b, tested on the flags of a - b.
    assert cast(ConditionProperties, branch.properties).cond.name == "GREATER"
    assert branch.operands[0].value is entry.operations[0].results[1]


def test_subtraction_does_not_absorb_a_comparison_of_another_block() -> None:
    function = _function(
        """
      func @f {
        ^entry(%s:state, %a:x.rdi, %b:x.rsi):
          %f:x.eflags = x.CMP32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
          x.JCC_1 [$x.less] %f:x.eflags
          > ^yes %s
          > ^no %s
        ^yes(%s1:state):
          %x:x.gr64<sub_32bit>, %xf:x.eflags = x.SUB32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
          x.RET64
          > ^exit %s1, %x
        ^no(%s2:state):
          x.RET64
          > ^exit %s2, %a
        ^exit(%end:state, %result:x.rax):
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
        ^entry(%s:state, %a:x.rdi, %b:x.rsi):
          %x:x.gr64<sub_32bit>, %xf:x.eflags = x.SUB32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
          x.JMP_1
          > ^mid %s
        ^mid(%s0:state):
          x.JCC_1 [$x.less] %xf:x.eflags
          > ^yes %s0
          > ^no %s0
        ^yes(%s1:state):
          x.RET64
          > ^exit %s1, %x
        ^no(%s2:state):
          x.RET64
          > ^exit %s2, %a
        ^exit(%end:state, %result:x.rax):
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


@pytest.mark.parametrize(
    "producer",
    [
        "x.ADD32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>",
        "x.BLSR32rr %a:x.gr64<sub_32bit>",
    ],
)
def test_scheduler_recomputes_result_flags_with_a_test(producer: str) -> None:
    function = _function(
        """
      func @f {
        ^entry(%s:state, %a:x.rdi, %b:x.rsi):
          %x:x.gr64<sub_32bit>, %xf:x.eflags = PRODUCER
          x.JMP_1
          > ^mid %s
        ^mid(%s0:state):
          x.JCC_1 [$x.not_equal] %xf:x.eflags
          > ^yes %s0
          > ^no %s0
        ^yes(%s1:state):
          x.RET64
          > ^exit %s1, %x
        ^no(%s2:state):
          x.RET64
          > ^exit %s2, %a
        ^exit(%end:state, %result:x.rax):
      }
        """.replace("PRODUCER", producer)
    )
    schedule_function(function, UNSPILLABLE_REGISTERS, recompute_flags)
    mid = function.blocks[1]
    test, branch = mid.operations
    assert test.name.name == "TEST32rr"
    total = function.entry().operations[0].results[0]
    assert [operand.value for operand in test.operands] == [total, total]
    assert branch.operands[0].value is test.results[0]


@pytest.mark.parametrize("condition", ["below", "parity"])
def test_blsr_input_or_undefined_flags_cannot_be_recomputed(condition: str) -> None:
    function = _function(
        """
      func @f {
        ^entry(%s:state, %a:x.rdi):
          %x:x.gr64, %xf:x.eflags = x.BLSR64rr %a:x.gr64
          %b:x.gr64<sub_8bit> = x.SETCCr [COND] %xf:x.eflags
          x.RET64
          > ^exit %s, %b
        ^exit(%end:state, %result:x.gr64<sub_8bit>[x.rax]):
      }
        """.replace("COND", "$x." + condition)
    )
    producer, consumer, _ = function.entry().operations
    assert recompute_flags(producer, consumer) is None


"""CSE fixtures for x86 MIR text."""

# The MIR fixtures contain a few long operation lines by design.
# ruff: noqa: E501
