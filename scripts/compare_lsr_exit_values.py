#!/usr/bin/env python3
"""Compare native exit-PHI expressions with actual pinned Python helpers."""
from __future__ import annotations
import argparse
import hashlib
from io import StringIO
import json
from pathlib import Path
import subprocess
import sys
from types import MethodType, SimpleNamespace
sys.dont_write_bytecode = True
from compare_lsr_expansion import ROOT, REFERENCE


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_exit_values example")
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    assert revision == REFERENCE, revision
    manifest = json.loads((ROOT / "tests/fixtures/python_lsr_candidates.json").read_text())
    assert manifest["python_revision"] == revision
    for name, expected in manifest["inputs"].items():
        assert hashlib.sha256((args.python_root / name).read_bytes()).hexdigest() == expected, name
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences, format_expression
    from llvm_ir.names import Namer
    from llvm_ir.instructions import Phi
    from llvm_ir.data_layout import DataLayout
    from isel.preparation import lower_geps
    from isel.lsr_expand import Expander
    from isel.strength_reduction import _Instance, dominator_tree
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    fixture = ROOT / "tests/fixtures/lsr_exit_values.ll"
    module = parse(StringIO(fixture.read_text()))

    def rows(function):
        (loop,) = function_loops(function)
        manager = LoopRecurrences(function_loops(function))
        recurrences = manager.of(loop.header)
        result = []
        for block in function:
            if block.name != "exit":
                continue
            for phi in block:
                if not isinstance(phi, Phi):
                    continue
                for n in range(0, len(phi.operands), 2):
                    value, predecessor = phi.operands[n:n + 2]
                    expression = recurrences.describe(value)
                    assert expression is not None, (function.name, phi.name)
                    result.append((phi.name, predecessor.name, format_expression(expression, lambda v: v.name or "?")))
        return result

    matches = 0
    differences = []
    for function in module.functions:
        if function.name == "observe":
            continue
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        before = rows(function)
        (loop,) = function_loops(function)
        manager = LoopRecurrences(function_loops(function))
        scope = SimpleNamespace(loop=loop, blocks=loop.blocks,
                                latch=next(b for b in loop.blocks if loop.header in b.successors()),
                                recurrences=manager.of(loop.header), expander=Expander(manager, dominator_tree(function), Namer(function)))
        for name in ["_exact_exit_count", "_only_counts"]:
            setattr(scope, name, MethodType(getattr(_Instance, name), scope))
        _Instance._rewrite_exit_values(scope)
        expected = rows(function)
        result = subprocess.run([str(args.rust_binary.resolve()), str(fixture), function.name, loop.header.name], capture_output=True, text=True, timeout=60)
        assert result.returncode == 0, result.stderr
        native = parse(StringIO(result.stdout))
        native_function = next(f for f in native.functions if f.name == function.name)
        lower_geps(native_function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        actual = rows(native_function)
        if actual == expected:
            matches += 1
        else:
            differences.append(function.name)
            assert function.name in ["commuted", "dead_user", "multiple_phis"], (function.name, expected, actual)
            assert expected == before and actual != before
    assert matches == 13 and differences == ["commuted", "dead_user", "multiple_phis"], (matches, differences)
    print(f"exit-PHI edge expressions match actual Python on {matches}/16 cases; reference {revision}")
    print("Native additionally handles commuted updates, dead arithmetic users, and grouped current/update exit PHIs.")


if __name__ == "__main__":
    main()
