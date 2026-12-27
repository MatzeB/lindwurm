"""Stack and binding restrictions on inline assembly reload folds."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

import pytest

from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mistack import StackObject
from mir.verify import MIVerifyContext, check_function
from regalloc.check import check_value_flow, snapshot_value_flow
from test.mir.fixtures import parse_mir_fragment
from x86.inline_asm import InlineAsmProperties
from x86.mutate import fold_reload, folds_reload, spill
from x86.policy import function_policy
from x86.regalloc import VALUE_FLOW_HOOKS


def _input(template: str = "$0", bits: int = 64) -> MIFunction:
    (function,) = parse_mir_fragment(
        StringIO(f"""func @f scheduled {{
    ^entry(%s:state, %x:x.rdi):
      %f:state = g.frame_setup %s:state
      %out:state = x.INLINEASM ["{template}", ("o1:{bits}:m"), 0x0] %s:state, %x:x.gr64
      x.RET64
      > ^exit %out
    ^exit(%s2:state):
    frame {{ slot: size=4, align=4, does_not_escape=true, model=direct }}
}}""")
    )
    return function


def test_narrow_slot() -> None:
    function = _input()
    asm = function.entry().operations[1]
    assert folds_reload(asm, 1)
    assert fold_reload(asm, 1, function.stack_objects[0]) is None


def test_naked() -> None:
    function = _input()
    function.policy = replace(function_policy(function), naked=True)
    function.stack_objects[0].size_bytes = 8
    asm = function.entry().operations[1]
    assert not folds_reload(asm, 1)
    assert fold_reload(asm, 1, function.stack_objects[0]) is None


@pytest.mark.parametrize("template,bits", [("${0:h}", 64), ("${0:b}", 64), ("$0", 32)])
def test_invalid_memory_permission(template: str, bits: int) -> None:
    function = _input(template, bits)
    context = MIVerifyContext()
    check_function(context, function)
    assert any("operand 0 cannot fold a reload" in error for error in context.errors)


def test_checker_reads_the_actual_slot() -> None:
    function = _input()
    function.add_property(REGISTERS_ASSIGNED)
    asm = function.entry().operations[1]
    slot = function.stack_objects[0]
    slot.size_bytes = 8
    slot.alignment = 8
    snapshot = snapshot_value_flow(function, VALUE_FLOW_HOOKS)
    spill(asm, function.entry().arguments[1], slot)
    folded = fold_reload(asm, 1, slot, frozenset({1}))
    assert folded is not None
    result, _ = folded
    assert not check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
    read = result.props(InlineAsmProperties).asm.entries[0]
    assert read.address is not None and read.address.address is not None
    read.address.address.symbol_or_stackaddress = StackObject(8, 8)
    assert check_value_flow(function, snapshot, VALUE_FLOW_HOOKS)
