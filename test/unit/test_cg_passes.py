"""The transitional codegen command runs and verifies each generic MIR phase."""

from __future__ import annotations

import subprocess
import sys
from collections.abc import Callable
from dataclasses import replace
from io import StringIO
from pathlib import Path
from typing import Any

import pytest

import passes.driver
import passes.stages
import x86.passes as x86_passes
from isel.aggregates import split_aggregates
from isel.cse import cse_constants
from isel.debug_records import detach_debug_records
from isel.generic_build import build_iconst
from isel.legalize import legalize_scalar_operations, legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.tail_returns import duplicate_returns_for_tail_calls
from isel.unread_loads import remove_unread_loads
from isel.vector_constants import expand_vector_constants
from isel.wide_integers import lower_wide_integers
from llvm_ir.function import Function
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.driver import cg_function, cg_mir
from passes.pipeline import Stage
from passes.run import PassRunContext, pass_name
from x86.driver import context as x86_context
from x86.isel.abi_phases import materialize_x86_abi, plan_x86_abi
from x86.isel.boundary_values import legalize_boundary_values
from x86.isel.branch_conditions import split_x86_conditions
from x86.isel.call_rewrites import x86_rewrite_libcalls, x86_rewrite_memory_calls
from x86.isel.lower_generic import lower_x86_mir
from x86.isel.lower_selects import lower_x86_selects
from x86.isel.lower_switch import lower_x86_switches
from x86.isel.vector_legalize import legalize_x86_vectors
from x86.parse import parse_mir
from x86.passes import StageContext
from x86.policy import X86Policy, function_policy
from x86.stack_protector import x86_protect_stack
from x86.strength_reduction import x86_strength_reduce

SOURCE = "define i32 @f(i32 %x) { %y = add i32 %x, 7 ret i32 %y }"


def _function() -> Function:
    module = parse(StringIO(SOURCE))
    assert module is not None
    return module.functions[0]


def _replace_pipeline_pass(
    monkeypatch: pytest.MonkeyPatch, name: str, function: Callable[..., object]
) -> None:
    # The stages every target has call their passes from passes/stages.py.
    module = x86_passes if hasattr(x86_passes, name) else passes.stages
    original = getattr(module, name)
    monkeypatch.setattr(module, name, function)
    monkeypatch.setattr(
        x86_passes,
        "_PIPELINE",
        tuple(
            replace(stage, function=function) if stage.function is original else stage
            for stage in x86_passes.pipeline_stages()
        ),
    )


def test_default_pipeline_options_preserve_function_policy() -> None:
    policy = X86Policy(
        select_diamonds=False,
        cmov_conversion=False,
        tls_descriptors=True,
        early_tail_duplication=9,
        tail_duplication=4,
        early_tail_duplication_frame_frequency=0.5,
    )
    assert (
        x86_passes.configured_policy(x86_passes.X86PipelineOptions(), policy) is policy
    )


@pytest.mark.parametrize("mir_input", [False, True])
def test_pipeline_overrides_and_repeated_pass_arguments(
    monkeypatch: pytest.MonkeyPatch, mir_input: bool
) -> None:
    selection = pass_name(x86_passes.x86_select_instructions)
    captured = StringIO()
    if mir_input:
        cg_function(
            x86_context(
                captured, {}, pass_context=PassRunContext(stop_before=selection)
            ),
            _function(),
            0,
        )
    policies: list[X86Policy] = []
    limits: list[tuple[int, float]] = []
    duplicate_returns = x86_passes.x86_duplicate_return_blocks

    def record_duplication(
        function: MIFunction, limit: int, frame_frequency: float = 0.0
    ) -> None:
        limits.append((limit, frame_frequency))
        duplicate_returns(function, limit, frame_frequency)

    def record_policy(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == selection:
            assert isinstance(value, MIFunction)
            policies.append(function_policy(value))

    _replace_pipeline_pass(
        monkeypatch, "x86_duplicate_return_blocks", record_duplication
    )
    run = PassRunContext(hooks_after=[record_policy])
    ctx = x86_context(
        StringIO(),
        {},
        pass_context=run,
        start_before=selection if mir_input else None,
        x86_isel_am_protect=False,
        x86_isel_am_latency_folds=False,
        select_diamonds=False,
        cmov_conversion=False,
        tls_descriptors=True,
        early_tail_duplication=5,
        tail_duplication=7,
        early_tail_duplication_frame_frequency=0.25,
    )
    if mir_input:
        cg_mir(ctx, parse_mir(StringIO(captured.getvalue())).functions[0])
    else:
        cg_function(ctx, _function(), 0)
    (policy,) = policies
    assert not policy.isel_am_protect
    assert not policy.isel_am_latency_folds
    assert not policy.select_diamonds
    assert not policy.cmov_conversion
    assert policy.tls_descriptors
    assert policy.loop_alignment == 16
    assert limits == [(5, 0.25), (7, 0.0)]


def test_transfer_stop_after_prints_verified_mir() -> None:
    output = StringIO()
    ctx = x86_context(
        output, {}, pass_context=PassRunContext(stop_after=pass_name(llvm2mir))
    )
    cg_function(ctx, _function(), 0)
    assert "func @f {" in output.getvalue()
    assert "g.add" in output.getvalue()
    assert "scheduled" not in output.getvalue()


def test_transfer_capture_already_contains_infinite_loop_normalization() -> None:
    module = parse(
        StringIO("""
        define void @forever() {
        entry:
          br label %loop
        loop:
          br label %loop
        }
    """)
    )
    assert module is not None
    output = StringIO()
    cg_function(
        x86_context(
            output,
            {},
            capture=True,
            pass_context=PassRunContext(stop_after=pass_name(llvm2mir)),
        ),
        module.functions[0],
        0,
    )
    text = output.getvalue()
    assert text.startswith(f"// RUN: --run-pass={pass_name(x86_rewrite_libcalls)}\n")
    assert "g.loop_infinite" in text
    assert "g.unreachable" in text
    assert all(
        stage.name != "isel.infinite_loops.end_infinite_loops"
        for stage in x86_passes.pipeline_stages()
    )
    (function,) = parse_mir(StringIO(text)).functions
    cg_mir(
        x86_context(StringIO(), {}, run_passes=(pass_name(x86_rewrite_libcalls),)),
        function,
    )


def test_rewrite_stop_after_prints_expanded_gep() -> None:
    module = parse(
        StringIO("""
        define ptr @address(ptr %p, i32 %index) {
          %result = getelementptr i32, ptr %p, i32 %index
          ret ptr %result
        }
    """)
    )
    assert module is not None
    output = StringIO()
    ctx = x86_context(
        output,
        {},
        pass_context=PassRunContext(stop_after=pass_name(lower_x86_mir)),
    )
    cg_function(ctx, module.functions[0], 0)
    assert "g.ptr_add" in output.getvalue()
    assert "I_GetElementPtr" not in output.getvalue()


def test_stop_after_does_not_bypass_verification(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def broken_transfer(source: Function, **options: Any) -> MIFunction:
        function = llvm2mir(source, **options)
        function.entry().operations.clear()
        return function

    _replace_pipeline_pass(monkeypatch, "llvm2mir", broken_transfer)
    output = StringIO()
    with pytest.raises(SystemExit) as error:
        cg_function(
            x86_context(
                output,
                {},
                pass_context=PassRunContext(stop_after=pass_name(broken_transfer)),
            ),
            _function(),
            0,
        )
    assert error.value.code == 1
    assert output.getvalue() == ""


def _break_entry(function: MIFunction, *_args: object, **_kwargs: object) -> None:
    function.entry().operations.clear()


def _transfer_index(stages: tuple[Stage[StageContext], ...]) -> int:
    return [stage.function for stage in stages].index(llvm2mir)


def test_light_and_full_points(monkeypatch: pytest.MonkeyPatch) -> None:
    checks: list[tuple[str, bool]] = []

    def record(
        _target: object,
        _function: MIFunction,
        where: str,
        *,
        full: bool = True,
        **_kwargs: object,
    ) -> None:
        checks.append((where, full))

    monkeypatch.setattr(passes.driver, "check_mir", record)
    cg_function(x86_context(StringIO(), {}, verify_each=False), _function(), 0)
    assert checks[:3] == [
        (f"after {pass_name(llvm2mir)}", True),
        (f"after {pass_name(x86_rewrite_libcalls)}", False),
        (f"after {pass_name(expand_vector_constants)}", False),
    ]
    full_points = [
        where.split(", ")[-1].removeprefix("after ").split(".")[-1]
        for where, full in checks
        if full
    ]
    assert full_points == [
        "llvm2mir",
        "x86_select_instructions",
        "x86_convert_cmovs",
        "x86_schedule",
        "x86_allocate_registers",
        "x86_prologue_epilogue",
        "x86_align_hot_entry",
    ]


def _unlegalized_constant(
    function: MIFunction, *_args: object, **_kwargs: object
) -> None:
    build_iconst(function, IntegerType(32), 123)


def test_selection_checks_generic_phase(monkeypatch: pytest.MonkeyPatch) -> None:
    errors = StringIO()
    monkeypatch.setattr("ir.verify.stderr", errors)
    _replace_pipeline_pass(monkeypatch, "simplify_legalized_mir", _unlegalized_constant)
    with pytest.raises(SystemExit):
        cg_function(x86_context(StringIO(), {}, verify_each=False), _function(), 0)
    assert "Generic phase check failed before selection" in errors.getvalue()
    assert "g.iconst in phase SCALAR_CARRIERS" in errors.getvalue()


def test_light_failure_names_its_pass(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    errors = StringIO()
    monkeypatch.setattr("ir.verify.stderr", errors)
    _replace_pipeline_pass(monkeypatch, "expand_vector_constants", _break_entry)
    with pytest.raises(SystemExit) as error:
        cg_function(x86_context(StringIO(), {}, verify_each=False), _function(), 0)
    assert error.value.code == 1
    assert f"after {pass_name(_break_entry)}" in errors.getvalue()


def test_verify_each_checks_every_pass(monkeypatch: pytest.MonkeyPatch) -> None:
    checked: list[str] = []
    monkeypatch.setattr(
        passes.driver,
        "check_mir",
        lambda _t, _f, where, **_kwargs: checked.append(where),
    )
    cg_function(x86_context(StringIO(), {}, verify_each=True), _function(), 0)
    assert checked[:3] == [
        f"after {pass_name(llvm2mir)}",
        f"after {pass_name(x86_rewrite_libcalls)}",
        f"after {pass_name(expand_vector_constants)}",
    ]
    stages = x86_passes.pipeline_stages()
    assert len(checked) == len(stages[_transfer_index(stages) :])


def test_verify_each_names_the_failing_pass(monkeypatch: pytest.MonkeyPatch) -> None:
    errors = StringIO()
    monkeypatch.setattr("ir.verify.stderr", errors)
    _replace_pipeline_pass(
        monkeypatch, "duplicate_returns_for_tail_calls", _break_entry
    )
    with pytest.raises(SystemExit):
        cg_function(x86_context(StringIO(), {}, verify_each=True), _function(), 0)
    assert f"  after {pass_name(_break_entry)}: " in errors.getvalue()


def test_stop_after_light_stage_verifies(monkeypatch: pytest.MonkeyPatch) -> None:
    _replace_pipeline_pass(monkeypatch, "x86_rewrite_libcalls", _break_entry)
    output = StringIO()
    run_ctx = PassRunContext(stop_after=pass_name(_break_entry))
    with pytest.raises(SystemExit) as error:
        cg_function(x86_context(output, {}, pass_context=run_ctx), _function(), 0)
    assert error.value.code == 1
    assert output.getvalue() == ""


def test_transfer_reuses_pass_hooks_across_functions() -> None:
    module = parse(StringIO(SOURCE + "\ndefine void @g() { ret void }"))
    assert module is not None
    events: list[tuple[int, str, str]] = []
    run_ctx = PassRunContext()

    def record_pass(hook_ctx: PassRunContext, name: str, value: object) -> None:
        assert isinstance(value, (Function, MIFunction))
        assert hook_ctx is run_ctx
        events.append((hook_ctx.pass_index, name, value.name))

    run_ctx.hooks_after.append(record_pass)
    ctx = x86_context(StringIO(), {}, pass_context=run_ctx)
    for index, function in enumerate(module.functions):
        cg_function(ctx, function, index)
    phases = [
        detach_debug_records,
        x86_protect_stack,
        x86_strength_reduce,
        llvm2mir,
        x86_rewrite_libcalls,
        expand_vector_constants,
        duplicate_returns_for_tail_calls,
        legalize_boundary_values,
        split_aggregates,
        x86_rewrite_memory_calls,
        legalize_x86_vectors,
        remove_unread_loads,
        cse_constants,
        lower_x86_switches,
        lower_x86_mir,
        lower_wide_integers,
        lower_x86_selects,
        split_x86_conditions,
        plan_x86_abi,
        legalize_scalar_types,
        materialize_x86_abi,
        legalize_scalar_operations,
        x86_passes.sink_guarded_loads,
        x86_passes.simplify_legalized_mir,
        x86_passes.x86_select_instructions,
    ]
    first = [event for event in events if event[2] == "f"]
    second = [event for event in events if event[2] == "g"]
    assert [name for _, name, _ in first[: len(phases)]] == [
        pass_name(phase) for phase in phases
    ]
    assert [name for _, name, _ in second] == [name for _, name, _ in first]
    assert [index for index, _, _ in events] == list(range(len(events)))
    assert second[0][0] == len(first)


def test_cli_emits_assembly_for_each_function(tmp_path: Path) -> None:
    source = tmp_path / "input.ll"
    source.write_text(SOURCE + "\ndefine void @g() { ret void }\n")
    result = subprocess.run(
        [sys.executable, "cg_test.py", str(source)],
        capture_output=True,
        text=True,
        check=True,
    )
    assert ".globl\tf" in result.stdout
    assert ".globl\tg" in result.stdout
    assert "func @" not in result.stdout
    assert "retq" in result.stdout


@pytest.mark.parametrize("stop", [x86_strength_reduce, llvm2mir])
def test_strength_reduction_precedes_mir_transfer(
    stop: Callable[..., object],
) -> None:
    module = parse(
        StringIO("""
        declare void @g(i64)
        define void @f(i64 %n) {
        entry:
          br label %loop
        loop:
          %i = phi i64 [0, %entry], [%next, %loop]
          %distance = sub i64 %n, %i
          call void @g(i64 %distance)
          %next = add i64 %i, 1
          %done = icmp eq i64 %next, %n
          br i1 %done, label %exit, label %loop
        exit:
          ret void
        }
    """)
    )
    assert module is not None
    source = next(f for f in module.functions if f.basic_blocks)
    output = StringIO()
    cg_function(
        x86_context(
            output, {}, pass_context=PassRunContext(stop_after=pass_name(stop))
        ),
        source,
        0,
    )
    assert "lsr.iv" in output.getvalue()
    assert not any(inst.name == "distance" for block in source for inst in block)


@pytest.mark.parametrize(
    "option",
    (
        "--run-pass",
        "--start-before",
        "--start-after",
        "--stop-before",
        "--stop-after",
        "--print-before",
        "--print-after",
    ),
)
def test_cli_rejects_unknown_pass_names(tmp_path: Path, option: str) -> None:
    source = tmp_path / "input.ll"
    source.write_text(SOURCE)
    result = subprocess.run(
        [sys.executable, "cg_test.py", option + "=misspelled", str(source)],
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert result.stdout == ""
    assert "unknown pass 'misspelled'" in result.stderr
