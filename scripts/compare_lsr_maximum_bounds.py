#!/usr/bin/env python3
"""Compare native maximum-bound rewrites with actual pinned Python helpers."""
from __future__ import annotations
import argparse
import hashlib
from io import StringIO
import json
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
sys.dont_write_bytecode = True
from compare_lsr_expansion import ROOT, REFERENCE


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_exit_conditions example")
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
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.names import Namer
    from llvm_ir.instructions import ICmp
    from isel.strength_reduction import _Instance, collect_uses
    fixture = ROOT / "tests/fixtures/lsr_maximum_bounds.ll"
    module = parse(StringIO(fixture.read_text()))
    checked = 0
    for function in module.functions:
        if function.name != "commuted" and not function.name.startswith(("sgt_", "sge_", "slt_", "sle_", "ugt_", "uge_", "ult_", "ule_")):
            continue
        (loop,) = function_loops(function)
        recurrences = LoopRecurrences(function_loops(function)).of(loop.header)
        uses = collect_uses(recurrences, set())
        condition = next(i for b in function for i in b if i.name == "stop")
        use = next(use for use in uses if use.user is condition)
        scope = SimpleNamespace(recurrences=recurrences, counter_uses=uses, fresh_name=Namer(function))
        replacement, _ = _Instance._optimize_max(scope, condition, use)
        assert replacement is not condition
        result = subprocess.run([str(args.rust_binary.resolve()), str(fixture), function.name, loop.header.name], capture_output=True, text=True, timeout=60)
        assert result.returncode == 0, result.stderr
        native = parse(StringIO(result.stdout))
        native_function = next(f for f in native.functions if f.name == function.name)
        native_condition = next(i for b in native_function for i in b if i.name == "stop")
        assert isinstance(native_condition, ICmp)
        describe = lambda i: (i.pred, tuple(v.name for v in i.operands))
        assert describe(native_condition) == describe(replacement), (function.name, describe(native_condition), describe(replacement))
        checked += 1
    assert checked == 17, checked
    print(f"maximum-bound predicates and operands match actual Python OptimizeMax on {checked} loops; reference {revision}")
    print("Additional native cases cover signed offset bounds, commuted equality, and missing control-flow/overflow guards.")


if __name__ == "__main__":
    main()
