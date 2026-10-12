"""Captured pass inputs must preserve source-free selection and ABI planning."""

from __future__ import annotations

from io import StringIO

import pytest

from cg_test import CGContext, cg_function, cg_mir, pipeline_stages
from llvm_ir.function import Function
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
    """@const.fp.f64.3ff0000000000000 = private global i8 0
    define double @fp(double %x) {
      %a = fadd double %x, 1.0
      %b = fsub double %a, 1.0
      ret double %b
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


def test_capture_resumes_at_second_invocation() -> None:
    stages = pipeline_stages()
    repeated = "x86.passes.x86_duplicate_return_blocks"
    index = max(i for i, stage in enumerate(stages) if stage.name == repeated)
    module = parse(StringIO(SOURCES[0]))
    assert module is not None
    out = StringIO()
    cg_function(
        CGContext(
            out, {}, capture=True, pass_context=PassRunContext(stop_before_index=index)
        ),
        module.functions[0],
        0,
    )
    function = parse_mir(StringIO(out.getvalue()))[0]
    assert function.capture_metadata["start_occurrence"] == "1"
    resumed = StringIO()
    stop = "scheduler.block_layout.layout_blocks"
    cg_mir(
        CGContext(resumed, {}, pass_context=PassRunContext(stop_after=stop)), function
    )
    assert resumed.getvalue() == _dump(SOURCES[0], stop, capture=False, before=False)


def test_capture_preserves_policy_derived_from_module_flags() -> None:
    source = """
    define i32 @f(i32 %x) { ret i32 %x }
    !llvm.module.flags = !{!0}
    !0 = !{i32 7, !"PIC Level", i32 2}
    """
    text = _dump(source, ISEL, capture=True, before=True)
    function = parse_mir(StringIO(text))[0]
    assert function_policy(function).shared_library
    signature = function.source_signature
    assert isinstance(signature, Function)
    assert not signature.parent.metadata_nodes
