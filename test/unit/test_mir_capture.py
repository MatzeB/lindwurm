"""Captured pass inputs must preserve source-free selection and ABI planning."""

from __future__ import annotations

from io import StringIO

import pytest

from cg_test import CGContext, cg_function, cg_mir
from llvm_parse.parser import parse
from mir.print import print_function
from passes.run import PassRunContext
from x86.parse import parse_mir
from x86.policy import function_policy
from x86.print import print_context

ISEL = "x86.isel.x86_select_instructions"
SOURCES = (
    """define i32 @abs(i32 %x) {
      %neg = sub i32 0, %x
      %lt = icmp slt i32 %x, 0
      %r = select i1 %lt, i32 %neg, i32 %x
      ret i32 %r
    }""",
    """define i32 @load(ptr %p, i64 %i) "target-cpu"="core2" {
      %a = getelementptr i32, ptr %p, i64 %i
      %v = load i32, ptr %a, align 4
      ret i32 %v
    }""",
    """%Pair = type { i32, i32 }
    define i32 @field(ptr %p, i64 %i) {
      %a = getelementptr %Pair, ptr %p, i64 %i, i32 1
      %v = load i32, ptr %a, align 4
      ret i32 %v
    }""",
    """target triple = "x86_64-apple-darwin"
    declare signext i8 @callee(i8 signext)
    define signext i8 @caller(i8 signext %x) "frame-pointer"="all" {
      %r = call i8 @callee(i8 %x)
      %s = add i8 %r, %x
      ret i8 %s
    }""",
)


def _dump(source: str, stop: str, *, capture: bool, before: bool) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    context = CGContext(
        output,
        {},
        capture=capture,
        pass_context=PassRunContext(
            stop_before=stop if before else None,
            stop_after=None if before else stop,
        ),
    )
    cg_function(context, next(f for f in module.functions if f), 0)
    return output.getvalue()


@pytest.mark.parametrize("source", SOURCES)
@pytest.mark.parametrize(
    "boundary",
    (
        "isel.lower_memops.lower_memory_intrinsics",
        "x86.isel.abi_phases.plan_x86_abi",
        "x86.isel.abi_phases.materialize_x86_abi",
        ISEL,
    ),
)
def test_capture_roundtrip_and_resume(source: str, boundary: str) -> None:
    text = _dump(source, boundary, capture=True, before=True)
    function = parse_mir(StringIO(text))[0]
    output = StringIO()
    print_function(print_context(output), function)
    assert output.getvalue() == text
    expected = _dump(source, ISEL, capture=False, before=False)
    output = StringIO()
    cg_mir(
        CGContext(output, {}, pass_context=PassRunContext(stop_after=ISEL)), function
    )
    assert output.getvalue() == expected
    if boundary == ISEL:
        output = StringIO()
        cg_mir(CGContext(output, {}, run_passes=(ISEL,)), parse_mir(StringIO(text))[0])
        assert output.getvalue() == expected


def test_selected_capture_preserves_policy() -> None:
    text = _dump(SOURCES[-1], ISEL, capture=True, before=False)
    function = parse_mir(StringIO(text))[0]
    assert function_policy(function).has_frame_pointer
    output = StringIO()
    print_function(print_context(output), function)
    assert output.getvalue() == text
