#!/usr/bin/env python3
"""Compare congruent-IV retirement and placement with actual Python helpers."""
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
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_congruent_ivs example")
    args = parser.parse_args()
    revision = subprocess.check_output(
        ["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True
    ).strip()
    assert revision == REFERENCE, revision
    manifest = json.loads((ROOT / "tests/fixtures/python_lsr_candidates.json").read_text())
    assert manifest["python_revision"] == revision
    for name, expected in manifest["inputs"].items():
        assert hashlib.sha256((args.python_root / name).read_bytes()).hexdigest() == expected, name
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.names import Namer
    from llvm_ir.data_layout import DataLayout
    from isel.preparation import lower_geps
    from isel.lsr_expand import Expander
    from isel.lsr_formula import Registers
    from isel.strength_reduction import _Instance, dominator_tree
    from x86.emit_data import DEFAULT_DATA_LAYOUT

    fixture = ROOT / "tests/fixtures/lsr_congruent_ivs.ll"
    module = parse(StringIO(fixture.read_text()))

    def rows(function):
        named = {i.name: i for b in function for i in b}
        used = tuple(bool(named[n].uses) for n in ["a", "b", "a.next", "b.next"])
        # Compare relative update placement, independent of unrelated syntax.
        order = tuple((b.name, tuple(i.name for i in b if i.name in ["a.next", "b.next"]))
                      for b in function if any(i.name in ["a.next", "b.next"] for i in b))
        return used, order

    matches = []
    differences = []
    for function in module.functions:
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        (loop,) = function_loops(function)
        manager = LoopRecurrences(function_loops(function))
        recurrences = manager.of(loop.header)
        scope = SimpleNamespace(
            loop=loop,
            latch=next(b for b in loop.blocks if loop.header in b.successors()),
            recurrences=recurrences,
            registers=Registers(recurrences),
            expander=Expander(manager, dominator_tree(function), Namer(function)),
        )
        scope._replace_congruent_increment = MethodType(_Instance._replace_congruent_increment, scope)
        _Instance._replace_congruent_phis(scope)
        expected = rows(function)
        result = subprocess.run(
            [str(args.rust_binary.resolve()), str(fixture), function.name, loop.header.name],
            capture_output=True, text=True, timeout=60,
        )
        assert result.returncode == 0, result.stderr
        native = parse(StringIO(result.stdout))
        native_function = next(f for f in native.functions if f.name == function.name)
        lower_geps(native_function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        actual = rows(native_function)
        if actual == expected:
            matches.append(function.name)
        else:
            differences.append(function.name)
            assert function.name in ["weaker_source", "canceled_initial", "different_poison"], (
                function.name, expected, actual
            )
            assert actual[0] == ((True, True, True, True) if function.name == "different_poison"
                                 else (False, True, False, True)), (function.name, actual)
    assert len(matches) == 10 and differences == ["weaker_source", "canceled_initial", "different_poison"], (
        matches, differences
    )
    print(f"Congruent-IV retirement/placement agrees with actual Python in 10/13 cases; reference {revision}")
    print("Native chooses weaker sources or declines merges with different poison dependencies (PY-024).")


if __name__ == "__main__":
    main()
