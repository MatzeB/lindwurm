"""A conditional move's select hints: they follow its sources when it
commutes, and two moves that differ in them alone are equal."""

from __future__ import annotations

from io import StringIO
from typing import cast

from ir.ir import Operation
from x86.gen.instructions import I_CMOV64rr
from x86.mutate import can_commute
from x86.operands import CCODE, ConditionProperties, select_hints
from x86.parse import parse_mir

TEXT = """\
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
data {
declare i64 @f(i64, i64)
}
x = import x86
func @f {
  ^entry(%0:state, %1:x.rdi, %2:x.rsi, %3:x.rsp):
    %4:x.eflags = x.CMP64rr %1:x.gr64, %2:x.gr64
    %5:x.gr64 = x.CMOV64rr [$x.less, HINTS] %4:x.eflags, %1:x.gr64, %2:x.gr64
    x.RET64
    > ^exit %0, %5, %3
  ^exit(%6:state, %7:x.rax, %8:x.rsp):
}
""".replace("HINTS", "probabilities=(0x60000000, 0x20000000), profiled=true")


def _cmov() -> Operation:
    (function,) = parse_mir(StringIO(TEXT)).functions
    return next(op for op in function.entry().operations if op.name is I_CMOV64rr)


def test_commuting_swaps_the_probabilities() -> None:
    cmov = _cmov()
    (commutation,) = can_commute(cmov)
    commutation.commute(cmov)
    hints = select_hints(cmov.properties)
    assert hints is not None
    assert cast(ConditionProperties, cmov.properties).cond is CCODE.GREATER_EQUAL
    assert hints.probabilities == (0x20000000, 0x60000000)
    assert hints.profiled


def test_hints_do_not_take_part_in_equality() -> None:
    plain = I_CMOV64rr.properties_type(cond=CCODE.LESS)
    hinted = I_CMOV64rr.properties_type(
        cond=CCODE.LESS, probabilities=(0x60000000, 0x20000000), profiled=True
    )
    assert plain == hinted
    assert hash(plain) == hash(hinted)


def test_commuting_keeps_unpredictable() -> None:
    cmov = _cmov()
    hints = select_hints(cmov.properties)
    assert hints is not None
    hints.unpredictable = True
    (commutation,) = can_commute(cmov)
    commutation.commute(cmov)
    assert hints.unpredictable


def test_unpredictable_does_not_take_part_in_equality() -> None:
    plain = I_CMOV64rr.properties_type(cond=CCODE.LESS)
    hinted = I_CMOV64rr.properties_type(cond=CCODE.LESS, unpredictable=True)
    assert plain == hinted
    assert hash(plain) == hash(hinted)
