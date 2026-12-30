"""Compiling for one target loads nothing of another, and the generic
modules load no target at all. Each check runs in a fresh interpreter: what
an earlier test imported must not hide what an import loads."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import textwrap
from dataclasses import replace
from pathlib import Path

import pytest

from passes.refusal import RefusedInputError

ROOT = Path(__file__).resolve().parents[2]

# The packages that hold no target code, and their x86-only tools.
GENERIC_PACKAGES = (
    "ir",
    "asm_emit",
    "mir",
    "mir_parse",
    "mir_print",
    "isel",
    "passes",
    "regalloc",
    "scheduler",
    "graph",
    "analysis",
    "llvm_ir",
    "llvm_parse",
    "llvm_print",
    "llvm_analysis",
    "llvm_transform",
    "ir_transform",
    "debuginfo",
)
X86_TOOLS = frozenset({"analysis.copy_groups", "analysis.copy_inventory"})

# Fails the import of any module of the packages named first on the command
# line, except the modules named second, and reports the target modules
# loaded at the end.
_GUARD = """
import importlib.abc, json, sys
FORBIDDEN = tuple(sys.argv[1].split(","))
ALLOWED = frozenset(filter(None, sys.argv[2].split(",")))
class Guard(importlib.abc.MetaPathFinder):
    def find_spec(self, name, path, target=None):
        if name.split(".")[0] in FORBIDDEN and name not in ALLOWED:
            raise ImportError(f"forbidden import of {name}")
        return None
sys.meta_path.insert(0, Guard())
def report():
    print(json.dumps(sorted(
        m for m in sys.modules if m.split(".")[0] in ("x86", "aarch64")
    )))
"""


def _run(
    code: str, forbidden: str, *, allowed: str = "", path: Path | None = None
) -> list[str]:
    """Runs `code` in a fresh interpreter that refuses to import the
    packages in `forbidden`, with `path` searched before the repository."""
    first = [str(path)] if path is not None else []
    script = (
        f"import sys\nsys.path[:0] = {first!r}\n"
        + _GUARD
        + textwrap.dedent(code)
        + "\nreport()\n"
    )
    result = subprocess.run(
        [sys.executable, "-c", script, forbidden, allowed],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=False,
        env={**os.environ, "PYTHONPATH": str(ROOT)},
    )
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout.splitlines()[-1])


def _generic_modules() -> list[str]:
    modules = []
    for package in GENERIC_PACKAGES:
        for file in sorted((ROOT / package).rglob("*.py")):
            parts = file.relative_to(ROOT).with_suffix("").parts
            if "tests" in parts or "gen" in parts:
                continue
            name = ".".join(parts).removesuffix(".__init__")
            if name not in X86_TOOLS:
                modules.append(name)
    return modules


def test_generic_modules_load_no_target() -> None:
    modules = _generic_modules()
    loaded = _run(
        f"""
        import importlib
        for name in {modules!r}:
            importlib.import_module(name)
        """,
        "x86,aarch64",
    )
    assert loaded == []


def test_compiling_for_x86_loads_nothing_of_aarch64(tmp_path: Path) -> None:
    source = tmp_path / "f.ll"
    source.write_text("define i64 @f(i64 %x) {\n  ret i64 %x\n}\n")
    loaded = _run(
        f"""
        import os
        import cg_test
        cg_test.main([{str(source)!r}, "-o", os.devnull])
        cg_test.main([{str(source)!r}, "-o", os.devnull, "--stop-after", "llvm2mir"])
        """,
        "aarch64",
    )
    assert "x86.target" in loaded


_STAND_IN = '''
"""A stand-in AArch64 backend for the import tests: generic MIR only."""
from isel import generic_parse
from llvm_ir.data_layout import DataLayout
from mir.mistate import type_state
from mir.target_dialect import TargetDialect
from mir.targets import Target
from mir_parse.parse import ParseContext

DIALECT = TargetDialect(name="aarch64", alias="a", example_register="x0")
BY_NAME = {
    operation.name: operation for operation in generic_parse.OPERATIONS.values()
}


def _constraint(parse, for_result):
    if (generic_type := generic_parse.parse_value_type(parse)) is not None:
        return generic_type
    if parse.maybe_name("state"):
        return type_state
    return None


def _context():
    return ParseContext(
        lookup_operation_name=BY_NAME.get,
        parse_constraint=_constraint,
        parse_properties=generic_parse.parse_properties,
        parse_data=generic_parse.parse_data,
        parse_llvm=generic_parse.parse_llvm,
        finish_operation=generic_parse.finish_operation,
        dialect=DIALECT,
        dialect_operations={"generic": generic_parse.OPERATIONS, "aarch64": {}},
    )


def _resolve(triple, layout):
    return triple, DataLayout(layout or b"e-m:e-i64:64-i128:128-n32:64-S128")


TARGET = Target(
    name="aarch64",
    dialect=DIALECT,
    parse_context=_context,
    complete_parsed_module=lambda module: None,
    resolve_target=_resolve,
    driver=None,
)
'''


def test_reading_for_aarch64_loads_nothing_of_x86() -> None:
    loaded = _run(
        """
        import io
        from llvm_parse.parser import parse
        from mir.targets import read_mir, resolve_target
        triple = "aarch64-unknown-linux-gnu"
        module = parse(
            io.StringIO(
                f'target triple = "{triple}"\\n'
                "define void @f() {\\n  ret void\\n}\\n"
            ),
            resolve_target=resolve_target,
        )
        assert module is not None and module.target_triple == triple.encode()
        mir = read_mir(io.StringIO(
            f'target triple = "{triple}"\\ntarget datalayout = "e"\\n'
            "g = import generic\\nfunc @f {\\n"
            "^entry(%0:state):\\n  g.unreachable\\n}\\n"
        ))
        assert [function.name for function in mir.functions] == ["f"]
        """,
        "x86",
    )
    assert "aarch64.target" in loaded


def test_the_command_line_loads_only_the_x86_options() -> None:
    """--help and the drivers' modules declare the options of x86 without
    loading its backend."""
    loaded = _run(
        """
        import contextlib, io
        import cg_test, llpc_backend
        with contextlib.redirect_stdout(io.StringIO()):
            try:
                cg_test.main(["--help"])
            except SystemExit as exit:
                assert exit.code == 0
        """,
        "x86,aarch64",
        allowed="x86,x86.options",
    )
    assert loaded == ["x86", "x86.options"]


def test_a_target_without_driver_is_refused(tmp_path: Path) -> None:
    """The stand-in has no driver: its input is refused for LLVM and MIR
    text alike, and nothing of x86 beyond its options is loaded."""
    package = tmp_path / "aarch64"
    package.mkdir()
    (package / "__init__.py").write_text("")
    (package / "target.py").write_text(_STAND_IN)
    triple = "aarch64-unknown-linux-gnu"
    llvm = tmp_path / "f.ll"
    llvm.write_text(
        f'target triple = "{triple}"\ndefine void @f() {{\n  ret void\n}}\n'
    )
    mir = tmp_path / "f.mi"
    mir.write_text(
        f'target triple = "{triple}"\ntarget datalayout = "e"\n'
        "g = import generic\nfunc @f {\n^entry(%0:state):\n  g.unreachable\n}\n"
    )
    loaded = _run(
        f"""
        import contextlib, io
        import cg_test
        for path in ({str(llvm)!r}, {str(mir)!r}):
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors):
                try:
                    cg_test.main([path])
                except SystemExit as exit:
                    assert exit.code == 1, exit.code
            assert errors.getvalue() == (
                f"{{path}}: unsupported target triple '{triple}': the aarch64 "
                "backend cannot compile yet\\n"
            ), errors.getvalue()
        """,
        "x86",
        allowed="x86,x86.options",
        path=tmp_path,
    )
    assert loaded == ["aarch64", "aarch64.target", "x86", "x86.options"]


def _as_another_target(monkeypatch: pytest.MonkeyPatch) -> None:
    """Compile with x86's record under another name, which counts as a
    target other than x86 for the driver's checks of options."""
    import cg_test  # noqa: PLC0415
    from x86.driver import X86_DRIVER  # noqa: PLC0415

    other = replace(X86_DRIVER, name="other")
    monkeypatch.setattr(cg_test, "driver_for_triple", lambda _triple: other)


def test_another_target_refuses_options_only_x86_reads(
    monkeypatch: pytest.MonkeyPatch,
    tmp_path: Path,
    capsys: pytest.CaptureFixture[str],
) -> None:
    """By spelling, also with the default spelled out, by abbreviation with
    a value other than the default, and for the x86 flag among the
    LLVM-style ones."""
    import cg_test  # noqa: PLC0415

    _as_another_target(monkeypatch)
    source = str(ROOT / "test/x86/emit/assembly_bytes.ll")
    output = str(tmp_path / "out.s")
    for given, named in (
        ("--no-select-diamonds", "--no-select-diamonds"),
        ("--scheduler=current", "--scheduler"),
        # An abbreviation, by a value other than the default.
        ("--sched=current", "--scheduler"),
        ("-x86-asm-syntax=intel", "-x86-asm-syntax"),
    ):
        with pytest.raises(SystemExit) as exit:
            cg_test.main([source, "-o", output, given])
        assert exit.value.code == 2
        assert f"error: {named} is an option of x86, not of target triple" in (
            capsys.readouterr().err
        )


def test_another_target_takes_the_common_options(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    """What the external backend forwards for every target passes, the
    relocation model included."""
    import llpc_backend  # noqa: PLC0415

    _as_another_target(monkeypatch)
    output = tmp_path / "out.s"
    monkeypatch.setattr(
        sys,
        "argv",
        [
            "llpc_backend.py",
            "-mrelocation-model",
            "pic",
            "-function-sections",
            "-o",
            str(output),
            str(ROOT / "test/x86/emit/assembly_bytes.ll"),
        ],
    )
    llpc_backend.main()
    assert b".text" in output.read_bytes()


def test_a_driver_without_debug_target_refuses_debug_info(
    monkeypatch: pytest.MonkeyPatch, tmp_path: Path
) -> None:
    """A target that cannot write debug information compiles input without
    a compile unit to emit and refuses input with one, never dropping it."""
    import cg_test  # noqa: PLC0415
    from x86.driver import X86_DRIVER  # noqa: PLC0415

    plain = replace(X86_DRIVER, debug_target=None)
    monkeypatch.setattr(cg_test, "driver_for_triple", lambda _triple: plain)
    output = tmp_path / "out.s"
    cg_test.main([str(ROOT / "test/x86/emit/assembly_bytes.ll"), "-o", str(output)])
    assert b".text" in output.read_bytes()
    source = ROOT / "test/debuginfo/mixed_md5.ll"
    with pytest.raises(
        RefusedInputError,
        match="the x86 backend cannot write debug information yet",
    ):
        cg_test.main([str(source), "-o", str(output)])


def test_aarch64_leaf_loads_nothing_of_x86() -> None:
    loaded = _run(
        """
        import io
        from aarch64.driver import AARCH64_DRIVER
        from aarch64.passes import AArch64Options
        from llvm_parse.parser import parse
        from mir.targets import resolve_target
        from passes.driver import CGContext, cg_function
        source = io.StringIO(
            'target triple = "aarch64-unknown-linux-gnu"\\n'
            'define i64 @f(i64 %x) {\\n  ret i64 %x\\n}\\n'
        )
        module = parse(source, resolve_target=resolve_target)
        out = io.StringIO()
        ctx = CGContext(out, {}, target=AARCH64_DRIVER, options=AArch64Options())
        cg_function(ctx, module.functions[0], 0)
        assert "\\tret\\n" in out.getvalue()
        """,
        "x86",
    )
    assert "aarch64.target" in loaded
