#!/usr/bin/env python3
"""Compare tested-invariant reuse with actual pinned Python expansion helpers."""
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
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_expand example")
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
    from isel.lsr_expand import Expander, node_of
    from isel.strength_reduction import _Instance, dominator_tree

    cases = [
        ("guarded", "preheader", True, True),
        ("guarded", "guard", False, False),
        ("guarded", "bypass", False, False),
        ("same_block", "entry", False, False),
        # Python hoists to a unique outside predecessor even with multiple
        # successors. Native requires a canonical preheader, so this request
        # stays below the branch and may reuse the tested value.
        ("same_block", "loop", False, True),
        ("frozen_guard", "preheader", False, False),
        ("unconsumed", "preheader", False, False),
        ("bypass_guard", "preheader", False, False),
    ]
    fixture = ROOT / "tests/fixtures/lsr_tested_invariants.ll"
    matches = 0
    for name, anchor, python_expected, native_expected in cases:
        module = parse(StringIO(fixture.read_text()))
        function = module.symbols[name]
        (loop,) = function_loops(function)
        manager = LoopRecurrences(function_loops(function))
        recurrences = manager.of(loop.header)
        dominators = dominator_tree(function)
        expander = Expander(manager, dominators, Namer(function))
        scope = SimpleNamespace(loop=loop, blocks=loop.blocks, recurrences=recurrences,
                                dominators=dominators, expander=expander)
        _Instance._remember_tested_invariants(scope)
        source = next(i for b in function for i in b if i.name == "twice")
        before = next(b for b in function if b.name == anchor).terminator()
        node = node_of(recurrences.describe(source), loop.header, manager)
        assert (expander.expand(node, before) is source) == python_expected, (name, anchor)
        result = subprocess.run(
            [str(args.rust_binary.resolve()), str(fixture), name, "loop", "twice", f"--before={anchor}"],
            capture_output=True, text=True, timeout=60,
        )
        assert result.returncode == 0, result.stderr
        assert f"reused source: {str(native_expected).lower()}" in result.stderr, (name, anchor, result.stderr)
        matches += python_expected == native_expected
    assert matches == 7
    print(f"Tested-invariant reuse agrees with actual Python in {matches}/{len(cases)} guard/anchor cases; reference {revision}")
    print("Native keeps one expansion below a conditional entering block lacking a canonical preheader, enabling additional safe reuse.")


if __name__ == "__main__":
    main()
