"""Complete MIR files require one explicit target shared by their functions."""

from __future__ import annotations

import subprocess
import sys
from io import StringIO
from pathlib import Path

import pytest

from llvm_ir.data_layout import DataLayout
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mitarget import MITarget
from mir_parse.parse import ParseError
from mir_print.print import print_file
from passes.driver import cg_function
from passes.run import PassRunContext
from x86.driver import context as x86_context
from x86.parse import parse_mir
from x86.print import print_context
from x86.target_info import effective_target, resolve_module_target, resolve_target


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
    target = MITarget("x86_64-apple-darwin", "e-p:64:64")
    assert module.target == target
    assert all(f.target == target for f in module.functions)
    out = StringIO()
    print_file(print_context(out), module)
    assert out.getvalue() == text


@pytest.mark.parametrize("explicit", [False, True])
def test_capture_records_effective_nonempty_target(explicit: bool) -> None:
    target = (
        MITarget("x86_64-apple-darwin", "e-p:64:64") if explicit else effective_target()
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
        x86_context(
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

    context = x86_context(
        StringIO(), {}, pass_context=PassRunContext(hooks_after=[record])
    )
    for number, function in enumerate(module.functions):
        cg_function(context, function, number)
    assert {name for name, _ in seen} == {"f", "g"}
    assert {triple for _, triple in seen} == {"x86_64-apple-darwin"}
    assert context.mir_module is not None and not context.mir_module.functions


@pytest.mark.parametrize("explicit_triple", [False, True])
@pytest.mark.parametrize("explicit_layout", [False, True])
def test_x86_resolver_only_fills_missing_headers(
    explicit_triple: bool, explicit_layout: bool
) -> None:
    triple = b"x86_64-apple-darwin"
    specification = b"E-p:32:32-P1-G2-A3"
    text = 'target triple = "x86_64-apple-darwin"\n' if explicit_triple else ""
    if explicit_layout:
        text += f'target datalayout = "{specification.decode()}"\n'
    module = parse(StringIO(text), resolve_target=resolve_target)
    assert module is not None
    default = effective_target()
    assert module.target_triple == (
        triple if explicit_triple else default.triple.encode()
    )
    assert module.data_layout.specification_bytes == (
        specification if explicit_layout else default.data_layout.encode()
    )
    layout = module.data_layout
    resolve_module_target(module)
    assert module.data_layout is layout


def test_programmatic_target_resolution_preserves_explicit_layout() -> None:
    module = parse(StringIO('target datalayout = "E-p:32:32"\n'))
    assert module is not None
    layout = module.data_layout
    resolve_module_target(module)
    assert module.data_layout is layout
    assert module.target_triple == effective_target().triple.encode()
    assert not layout.little_endian
    assert layout.pointer_size_bits() == 32


def test_selection_preserves_the_shared_layout() -> None:
    module = parse(
        StringIO("define void @f() { ret void }"), resolve_target=resolve_target
    )
    assert module is not None
    modules = []
    layouts: list[DataLayout] = []

    def record(_ctx: PassRunContext, _name: str, value: object) -> None:
        if isinstance(value, MIFunction):
            modules.append(value.module)
            layouts.append(value.data_layout)

    context = x86_context(
        StringIO(),
        {},
        pass_context=PassRunContext(
            stop_after="x86.isel.x86_select_instructions", hooks_after=[record]
        ),
    )
    cg_function(context, module.functions[0], 0)
    assert modules and all(value is context.mir_module for value in modules)
    assert all(layout is module.data_layout for layout in layouts)
