"""Codegen pass controls preserve verification and cost reporting at endpoints."""

from __future__ import annotations

import subprocess
import sys
from io import StringIO
from pathlib import Path

import pytest

import cg_test
from analysis.function_cost import FunctionCost
from cg_test import CGContext, cg_function
from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.run import PassRunContext, pass_name

SOURCE = "define i32 @f(i32 %x) { %y = add i32 %x, 7 ret i32 %y }"


def _function() -> Function:
    module = parse(StringIO(SOURCE))
    assert module is not None
    return module.functions[0]


@pytest.mark.parametrize("before", [False, True])
def test_regalloc_endpoint_reports_costs_only_after_execution(before: bool) -> None:
    output, report = StringIO(), StringIO()
    costs: dict[str, tuple[FunctionCost, FunctionCost]] = {}
    ctx = CGContext(
        output,
        {},
        pass_context=PassRunContext(
            stop_before=pass_name(cg_test.x86_allocate_registers) if before else None,
            stop_after=None if before else pass_name(cg_test.x86_allocate_registers),
        ),
        regalloc_costs=costs,
        regalloc_cost_out=report,
    )
    cg_function(ctx, _function(), 0)
    assert output.getvalue().startswith("mi_function f scheduled")
    assert ".globl" not in output.getvalue()
    if before:
        assert costs == {}
        assert report.getvalue() == ""
        assert "registers_assigned" not in output.getvalue()
    else:
        assert "f" in costs
        assert "Register allocation cost for f" in report.getvalue()
        assert "registers_assigned" in output.getvalue()


def test_stop_after_does_not_bypass_verification(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def x86_combine(function: MIFunction) -> None:
        function.entry().operations.clear()

    monkeypatch.setattr(cg_test, "x86_combine", x86_combine)
    output = StringIO()
    with pytest.raises(SystemExit) as error:
        cg_function(
            CGContext(
                output,
                {},
                pass_context=PassRunContext(stop_after=pass_name(cg_test.x86_combine)),
            ),
            _function(),
            0,
        )
    assert error.value.code == 1
    assert output.getvalue() == ""


def test_codegen_reuses_pass_hooks_across_functions() -> None:
    module = parse(StringIO(SOURCE + "\ndefine void @g() { ret void }"))
    assert module is not None
    events: list[tuple[int, str, str]] = []
    run_ctx = PassRunContext(stop_after=pass_name(cg_test.x86_allocate_registers))

    def record_pass(hook_ctx: PassRunContext, pass_name: str, value: object) -> None:
        assert isinstance(value, MIFunction)
        assert hook_ctx is run_ctx
        events.append((hook_ctx.pass_index, pass_name, value.name))

    run_ctx.hooks_after.append(record_pass)
    costs: dict[str, tuple[FunctionCost, FunctionCost]] = {}
    report = StringIO()
    ctx = CGContext(
        StringIO(),
        {},
        pass_context=run_ctx,
        regalloc_costs=costs,
        regalloc_cost_out=report,
    )
    before_hooks = list(run_ctx.hooks_before)
    after_hooks = list(run_ctx.hooks_after)
    for index, function in enumerate(module.functions):
        cg_function(ctx, function, index)

    assert run_ctx.hooks_before == before_hooks
    assert run_ctx.hooks_after == after_hooks
    expected_passes = [
        pass_name(function)
        for function in (
            cg_test.x86_select_instructions,
            cg_test.x86_combine,
            cg_test.x86_place_operations,
            cg_test.x86_schedule,
            cg_test.x86_split_critical_edges,
            cg_test.x86_allocate_registers,
        )
    ]
    assert events == [
        (index * len(expected_passes) + pass_index, pass_name, function.name)
        for index, function in enumerate(module.functions)
        for pass_index, pass_name in enumerate(expected_passes)
    ]
    assert set(costs) == {"f", "g"}
    assert costs["f"][0] is not costs["g"][0]
    for name in costs:
        assert report.getvalue().count(f"Register allocation cost for {name}") == 1


def test_cli_stop_before_selection_prints_llvm_for_each_function(
    tmp_path: Path,
) -> None:
    source = tmp_path / "input.ll"
    source.write_text(
        "@global = global i32 7\n" + SOURCE + "\ndefine void @g() { ret void }\n"
    )
    result = subprocess.run(
        [
            sys.executable,
            "cg_test.py",
            "--stop-before=x86.isel.x86_select_instructions",
            "--print-before=x86.isel.x86_select_instructions",
            str(source),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert "define i32 @f" in result.stdout
    assert "define void @g" in result.stdout
    assert "mi_function" not in result.stdout
    assert "@global =" not in result.stdout
    assert ".globl" not in result.stdout
    assert [line for line in result.stderr.splitlines() if line.startswith("#")] == [
        "# 0 Before x86.isel.x86_select_instructions",
        "# 1 Before x86.isel.x86_select_instructions",
    ]


def test_cli_selective_printing_keeps_assembly_separate(tmp_path: Path) -> None:
    source = tmp_path / "input.ll"
    source.write_text(SOURCE)
    result = subprocess.run(
        [
            sys.executable,
            "cg_test.py",
            "--print-before=x86.combine.x86_combine",
            "--print-after=x86.combine.x86_combine",
            "--print-after=x86.frame.x86_layout_frame",
            str(source),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert ".globl\tf" in result.stdout
    assert "mi_function" not in result.stdout
    assert [line for line in result.stderr.splitlines() if line.startswith("#")] == [
        "# 1 Before x86.combine.x86_combine",
        "# 1 After x86.combine.x86_combine",
        "# 7 After x86.frame.x86_layout_frame",
    ]


@pytest.mark.parametrize("before", [False, True])
def test_cli_indexes_span_functions_and_mix_with_names(
    tmp_path: Path, before: bool
) -> None:
    source = tmp_path / "input.ll"
    source.write_text(SOURCE + "\ndefine void @g() { ret void }\n")
    boundary = "before" if before else "after"
    result = subprocess.run(
        [
            sys.executable,
            "cg_test.py",
            f"--stop-{boundary}=10",
            "--print-before=0010",
            "--print-after=10",
            "--print-after=1",
            "--print-after=x86.combine.x86_combine",
            str(source),
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    assert ".globl\tf" in result.stdout
    assert ".globl\tg" not in result.stdout
    if before:
        assert "define void @g" in result.stdout
        assert "mi_function g" not in result.stdout
    else:
        assert "mi_function g" in result.stdout
    expected = [
        "# 1 After x86.combine.x86_combine",
        "# 10 Before x86.isel.x86_select_instructions",
    ]
    if not before:
        expected.append("# 10 After x86.isel.x86_select_instructions")
    assert [
        line for line in result.stderr.splitlines() if line.startswith("#")
    ] == expected
