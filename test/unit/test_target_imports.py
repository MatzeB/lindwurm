"""Compiling for one target loads nothing of another, and the generic
modules load no target at all. Each check runs in a fresh interpreter: what
an earlier test imported must not hide what an import loads."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import textwrap
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# The packages that hold no target code, and their x86-only tools.
GENERIC_PACKAGES = (
    "ir",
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

# Fails the import of any module of the packages named on the command line,
# and reports the target modules loaded at the end.
_GUARD = """
import importlib.abc, json, sys
FORBIDDEN = tuple(sys.argv[1].split(","))
class Guard(importlib.abc.MetaPathFinder):
    def find_spec(self, name, path, target=None):
        if name.split(".")[0] in FORBIDDEN:
            raise ImportError(f"forbidden import of {name}")
        return None
sys.meta_path.insert(0, Guard())
def report():
    print(json.dumps(sorted(
        m for m in sys.modules if m.split(".")[0] in ("x86", "aarch64")
    )))
"""


def _run(code: str, forbidden: str, *, path: Path | None = None) -> list[str]:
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
        [sys.executable, "-c", script, forbidden],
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
)
'''


def test_reading_for_another_target_loads_nothing_of_x86(tmp_path: Path) -> None:
    """The stand-in shadows the aarch64 package until it has a target."""
    package = tmp_path / "aarch64"
    package.mkdir()
    (package / "__init__.py").write_text("")
    (package / "target.py").write_text(_STAND_IN)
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
        path=tmp_path,
    )
    assert loaded == ["aarch64", "aarch64.target"]
