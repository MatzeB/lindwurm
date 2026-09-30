"""The transitional codegen command runs and verifies LLVM-to-MIR transfer."""

from __future__ import annotations

import subprocess
import sys
from io import StringIO
from pathlib import Path

import pytest

import cg_test
from cg_test import CGContext, cg_function
from isel.llvm2mir import llvm2mir
from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from passes.run import PassRunContext, pass_name

SOURCE = "define i32 @f(i32 %x) { %y = add i32 %x, 7 ret i32 %y }"


def _function() -> Function:
    module = parse(StringIO(SOURCE))
    assert module is not None
    return module.functions[0]


def test_transfer_stop_after_prints_verified_mir() -> None:
    output = StringIO()
    ctx = CGContext(
        output, {}, pass_context=PassRunContext(stop_after=pass_name(llvm2mir))
    )
    cg_function(ctx, _function(), 0)
    assert output.getvalue().startswith("mi_function f {")
    assert "I_Add" in output.getvalue()
    assert "scheduled" not in output.getvalue()


def test_stop_after_does_not_bypass_verification(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def broken_transfer(source: Function, **policy: bool) -> MIFunction:
        function = llvm2mir(source, **policy)
        function.entry().operations.clear()
        return function

    monkeypatch.setattr(cg_test, "llvm2mir", broken_transfer)
    output = StringIO()
    with pytest.raises(SystemExit) as error:
        cg_function(
            CGContext(
                output,
                {},
                pass_context=PassRunContext(stop_after=pass_name(broken_transfer)),
            ),
            _function(),
            0,
        )
    assert error.value.code == 1
    assert output.getvalue() == ""


def test_transfer_reuses_pass_hooks_across_functions() -> None:
    module = parse(StringIO(SOURCE + "\ndefine void @g() { ret void }"))
    assert module is not None
    events: list[tuple[int, str, str]] = []
    run_ctx = PassRunContext()

    def record_pass(hook_ctx: PassRunContext, name: str, value: object) -> None:
        assert isinstance(value, MIFunction)
        assert hook_ctx is run_ctx
        events.append((hook_ctx.pass_index, name, value.name))

    run_ctx.hooks_after.append(record_pass)
    ctx = CGContext(StringIO(), {}, pass_context=run_ctx)
    for index, function in enumerate(module.functions):
        cg_function(ctx, function, index)
    assert events == [
        (0, pass_name(llvm2mir), "f"),
        (1, pass_name(llvm2mir), "g"),
    ]


def test_cli_prints_mir_for_each_function(tmp_path: Path) -> None:
    source = tmp_path / "input.ll"
    source.write_text(SOURCE + "\ndefine void @g() { ret void }\n")
    result = subprocess.run(
        [sys.executable, "cg_test.py", str(source)],
        capture_output=True,
        text=True,
        check=True,
    )
    assert "mi_function f" in result.stdout
    assert "mi_function g" in result.stdout
    assert "I_Add" in result.stdout
    assert ".globl" not in result.stdout
