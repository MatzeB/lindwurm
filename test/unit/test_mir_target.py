"""Complete MIR files require one explicit target shared by their functions."""

from __future__ import annotations

import subprocess
import sys
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.parse import ParseError
from mir.print import print_file
from mir.target import MIRTarget
from passes.run import PassRunContext
from x86.parse import parse_mir
from x86.print import print_context
from x86.target_info import effective_target


@pytest.mark.parametrize(
    "header,error",
    [
        ("", "missing required target triple"),
        (
            'target triple = "x86_64-unknown-linux-gnu"\n',
            "missing required target datalayout",
        ),
        ('target datalayout = "e"\n', "missing required target triple"),
        ('target triple = ""\n', "target triple must be non-empty"),
        ('target triple = "   "\n', "target triple must be non-empty"),
        ('target datalayout = ""\n', "target datalayout must be non-empty"),
        ("target triple = bare\n", "target triple must be a quoted string"),
        ('target triple = "x"\ntarget triple = "y"\n', "duplicate target triple"),
    ],
)
def test_target_declarations_are_mandatory(header: str, error: str) -> None:
    with pytest.raises(ParseError) as exc:
        parse_mir(StringIO(header + "func @f {\n}\n"))
    assert "line " in str(exc.value)
    assert error in str(exc.value)


def test_multiple_functions_share_one_target_pair() -> None:
    text = (
        'target triple = "x86_64-apple-darwin"\n'
        'target datalayout = "e-p:64:64"\nfunc @one {\n}\nfunc @two {\n}\n'
    )
    module = parse_mir(StringIO(text))
    target = MIRTarget("x86_64-apple-darwin", "e-p:64:64")
    assert module.target == target
    assert all(f.target == target for f in module.functions)
    out = StringIO()
    print_file(print_context(out), module)
    assert out.getvalue() == text


@pytest.mark.parametrize("explicit", [False, True])
def test_capture_records_effective_nonempty_target(explicit: bool) -> None:
    target = (
        MIRTarget("x86_64-apple-darwin", "e-p:64:64")
        if explicit
        else effective_target()
    )
    header = (
        f'target triple = "{target.triple}"\n'
        f'target datalayout = "{target.data_layout}"\n'
        if explicit
        else ""
    )
    module = parse(StringIO(header + "define i32 @f(i32 %x) { ret i32 %x }"))
    assert module is not None
    out = StringIO()
    cg_function(
        CGContext(
            out,
            {},
            capture=True,
            pass_context=PassRunContext(stop_before="x86.isel.x86_select_instructions"),
        ),
        module.functions[0],
        0,
    )
    (function,) = parse_mir(StringIO(out.getvalue())).functions
    assert function.target == target
    assert "target_triple" not in function.capture_metadata
    assert "data_layout" not in function.capture_metadata


def test_driver_distinguishes_llvm_target_declarations(tmp_path: Path) -> None:
    source = tmp_path / "input.ll"
    source.write_text(
        'target triple = "x86_64-unknown-linux-gnu"\ndefine void @f() { ret void }\n'
    )
    result = subprocess.run(
        [sys.executable, "cg_test.py", "--stop-after=llvm2mir", str(source)],
        capture_output=True,
        text=True,
        check=True,
    )
    assert len(parse_mir(StringIO(result.stdout)).functions) == 1
    mir = tmp_path / "no_extension"
    mir.write_text(result.stdout)
    reprint = subprocess.run(
        [sys.executable, "cg_test.py", "--run-pass=", str(mir)],
        capture_output=True,
        text=True,
        check=True,
    )
    assert reprint.stdout == result.stdout


def test_driver_module_holds_functions_in_flight() -> None:
    module = parse(
        StringIO(
            'target triple = "x86_64-apple-darwin"\n'
            "define i32 @f(i32 %x) { ret i32 %x }\n"
            "define i32 @g(i32 %x) { ret i32 %x }\n"
        )
    )
    assert module is not None
    seen = []

    def record(_ctx: PassRunContext, _name: str, function: object) -> None:
        if isinstance(function, MIFunction) and function.module is not None:
            seen.append((function.name, function.module.target.triple))
            assert function.module.functions == [function]

    context = CGContext(
        StringIO(), {}, pass_context=PassRunContext(hooks_after=[record])
    )
    for number, function in enumerate(module.functions):
        cg_function(context, function, number)
    assert {name for name, _ in seen} == {"f", "g"}
    assert {triple for _, triple in seen} == {"x86_64-apple-darwin"}
    assert context.mir_module is not None and not context.mir_module.functions
