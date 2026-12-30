"""Captured pass inputs must preserve source-free selection and ABI planning."""

from __future__ import annotations

import argparse
from io import StringIO

import pytest

from cg_test import _header_options, _pass_name_argument
from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir_parse.parse import ParseError
from mir_print.print import print_file
from passes.driver import cg_function, cg_mir, selected_stages
from passes.run import PassRunContext
from x86.driver import X86_DRIVER
from x86.driver import context as x86_context
from x86.parse import parse_mir
from x86.passes import pipeline_stages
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
    """declare i32 @callee()
    define void @cleanup() personality ptr null {
      invoke i32 @callee() to label %done unwind label %unwind
    done:
      ret void
    unwind:
      %exception = landingpad { ptr, i32 } cleanup
      resume { ptr, i32 } %exception
    }""",
    """declare void @touch(ptr)
    define i64 @stack(i64 %x) {
      %slot = alloca i64, align 8
      store i64 %x, ptr %slot
      call void @touch(ptr %slot)
      %result = load i64, ptr %slot
      ret i64 %result
    }""",
    """define void @never() {
      unreachable
    }""",
    """define void @empty() {
      ret void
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
    context = x86_context(
        output,
        {},
        capture=capture,
        pass_context=PassRunContext(
            stop_before=stop if before else None,
            stop_after=None if before else stop,
        ),
    )
    cg_function(context, next(f for f in module.functions if f.basic_blocks), 0)
    return output.getvalue()


@pytest.mark.parametrize("source", SOURCES)
@pytest.mark.parametrize(
    "boundary",
    (
        "x86.isel.call_rewrites.x86_rewrite_libcalls",
        "x86.isel.abi_phases.plan_x86_abi",
        "x86.isel.abi_phases.materialize_x86_abi",
        ISEL,
    ),
)
def test_capture_roundtrip_and_resume(source: str, boundary: str) -> None:
    text = _dump(source, boundary, capture=True, before=True)
    assert _header_options(text) == [f"--run-pass={boundary}"]
    function = parse_mir(StringIO(text)).functions[0]
    output = StringIO()
    assert function.module is not None
    print_file(print_context(output), function.module)
    assert output.getvalue() == text.split("\n", 1)[1]
    expected = _dump(source, ISEL, capture=False, before=False)
    output = StringIO()
    cg_mir(
        x86_context(
            output,
            {},
            start_before=boundary,
            pass_context=PassRunContext(stop_after=ISEL),
        ),
        function,
    )
    assert output.getvalue() == expected
    if boundary == ISEL:
        output = StringIO()
        cg_mir(
            x86_context(output, {}, run_passes=(ISEL,)),
            parse_mir(StringIO(text)).functions[0],
        )
        assert output.getvalue() == expected


def test_selected_capture_preserves_policy() -> None:
    text = _dump(SOURCES[-1], ISEL, capture=True, before=False)
    function = parse_mir(StringIO(text)).functions[0]
    assert function_policy(function).has_frame_pointer
    output = StringIO()
    assert function.module is not None
    print_file(print_context(output), function.module)
    assert output.getvalue() == text.split("\n", 1)[1]


def test_capture_resumes_at_second_invocation() -> None:
    stages = pipeline_stages()
    repeated = "x86.passes.x86_duplicate_return_blocks"
    index = max(i for i, stage in enumerate(stages) if stage.name == repeated)
    module = parse(StringIO(SOURCES[0]))
    assert module is not None
    out = StringIO()
    cg_function(
        x86_context(
            out, {}, capture=True, pass_context=PassRunContext(stop_before_index=index)
        ),
        module.functions[0],
        0,
    )
    function = parse_mir(StringIO(out.getvalue())).functions[0]
    assert _header_options(out.getvalue()) == [f"--run-pass={repeated}@2"]
    resumed = StringIO()
    stop = "scheduler.block_layout.layout_blocks"
    cg_mir(
        x86_context(
            resumed,
            {},
            start_before=f"{repeated}@2",
            pass_context=PassRunContext(stop_after=stop),
        ),
        function,
    )
    assert resumed.getvalue() == _dump(SOURCES[0], stop, capture=False, before=False)


def test_capture_preserves_policy_derived_from_module_flags() -> None:
    source = """
    define i32 @f(i32 %x) { ret i32 %x }
    !llvm.module.flags = !{!0}
    !0 = !{i32 7, !"PIC Level", i32 2}
    """
    text = _dump(source, ISEL, capture=True, before=True)
    module = parse_mir(StringIO(text))
    function = module.functions[0]
    assert function_policy(function).shared_library
    # The flags travel in the module's data, with the function's declaration.
    assert module.data is not None and module.data.module_flag("PIC Level") == 2
    assert isinstance(function.declaration, Function)
    assert module.data.symbols["f"] is function.declaration


def test_contexts_are_rejected() -> None:
    text = _dump(SOURCES[0], ISEL, capture=True, before=True)
    start = text.index("\nfunc ")
    text = text[:start] + text[start:].replace(
        "{\n", '{\n  context {\n    start_before: "obsolete",\n  }\n', 1
    )
    with pytest.raises(ParseError, match="MIR has no context any more"):
        parse_mir(StringIO(text))


def test_capture_without_run_options_only_reprints() -> None:
    text = _dump(SOURCES[0], ISEL, capture=True, before=True)
    function = parse_mir(StringIO(text)).functions[0]
    out = StringIO()
    cg_mir(x86_context(out, {}), function)
    assert out.getvalue() == text.split("\n", 1)[1]


def test_multi_function_capture_has_one_header() -> None:
    module = parse(StringIO(SOURCES[0] + SOURCES[0].replace("@abs", "@other")))
    assert module is not None
    out = StringIO()
    ctx = x86_context(
        out, {}, capture=True, pass_context=PassRunContext(stop_before=ISEL)
    )
    for i, function in enumerate(module.functions):
        cg_function(ctx, function, i)
    assert _header_options(out.getvalue()) == [f"--run-pass={ISEL}"]
    assert len(parse_mir(StringIO(out.getvalue())).functions) == 2


def test_capture_after_last_mir_stage_resumes_at_emission() -> None:
    *_, last_mir, emission = pipeline_stages()
    text = _dump(SOURCES[0], last_mir.name, capture=True, before=False)
    assert _header_options(text) == [f"--run-pass={emission.name}"]


@pytest.mark.parametrize("suffix", ["0", "3", "-1", "", "late", "2@1"])
def test_invalid_stage_occurrence(suffix: str) -> None:
    with pytest.raises(argparse.ArgumentTypeError, match="invalid occurrence"):
        _pass_name_argument(X86_DRIVER, f"x86_duplicate_return_blocks@{suffix}")


def test_stage_occurrence_selects_exact_entry() -> None:
    stages = pipeline_stages()
    repeated = "x86.passes.x86_duplicate_return_blocks"
    indices = [i for i, stage in enumerate(stages) if stage.name == repeated]
    assert len(indices) == 2
    first, second = (stages[i] for i in indices)
    assert _pass_name_argument(X86_DRIVER, "x86_duplicate_return_blocks@1") == repeated
    assert (
        _pass_name_argument(X86_DRIVER, "x86_duplicate_return_blocks@2")
        == repeated + "@2"
    )
    ctx = x86_context(StringIO(), {}, run_passes=(repeated + "@2", repeated))
    assert selected_stages(ctx, mir=True) == (second, first)
    ctx = x86_context(StringIO(), {}, start_after=repeated + "@2")
    assert selected_stages(ctx, mir=True) == stages[indices[1] + 1 :]
