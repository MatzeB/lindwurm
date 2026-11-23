#!/usr/bin/env python3
"""Compare native shadow counters with actual pinned Python preparation."""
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
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_shadow_iv example")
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
    from llvm_ir.instructions import Phi
    from llvm_ir.constants import ConstantFP
    from isel.strength_reduction import _Instance, collect_uses
    fixture = ROOT / "tests/fixtures/lsr_shadow_iv.ll"
    module = parse(StringIO(fixture.read_text()))

    def summary(function):
        shadow = next((i for b in function for i in b if isinstance(i, Phi) and i.name and i.name.startswith("IV.S.")), None)
        if shadow is None:
            return None
        incoming = shadow.operands[::2]
        start = next(v for v in incoming if isinstance(v, ConstantFP))
        update = next(v for v in incoming if not isinstance(v, ConstantFP))
        assert update.operands[0] is shadow
        return shadow.type, start.bits, type(update).__name__, update.operands[1].bits

    matches = 0
    differences = []
    for function in module.functions:
        (loop,) = function_loops(function)
        recurrences = LoopRecurrences(function_loops(function)).of(loop.header)
        preheader = next(b for b in loop.header.predecessors() if b not in loop.blocks)
        scope = SimpleNamespace(recurrences=recurrences, blocks=loop.blocks, preheader=preheader,
                                counter_uses=collect_uses(recurrences, set()), fresh_name=Namer(function))
        scope._exit_count_computable = MethodType(_Instance._exit_count_computable, scope)
        _Instance._optimize_shadow_iv(scope)
        expected = summary(function)
        result = subprocess.run([str(args.rust_binary.resolve()), str(fixture), function.name, loop.header.name], capture_output=True, text=True, timeout=60)
        assert result.returncode == 0, result.stderr
        native = parse(StringIO(result.stdout))
        actual = summary(next(f for f in native.functions if f.name == function.name))
        if actual == expected:
            matches += 1
        else:
            differences.append(function.name)
            if function.name == "unsigned_decrement":
                assert expected is None and actual is not None
            elif function.name == "strict":
                assert expected is not None and actual is None
            else:
                raise AssertionError((function.name, expected, actual))
    assert matches == 15 and differences == ["unsigned_decrement", "strict"], (matches, differences)
    print(f"shadow preparation matches actual Python on {matches}/17 cases, including exact float encodings; reference {revision}")
    print("Two intentional decisions: native proves the unsigned decrement safe and declines strict-FP functions.")


if __name__ == "__main__":
    main()
