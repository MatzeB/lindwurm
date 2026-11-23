#!/usr/bin/env python3
"""Compare native increment placement with actual pinned Python cleanup."""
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
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_increment_placement example")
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
    from isel.lsr_expand import Expander
    from isel.strength_reduction import _Instance, dominator_tree

    fixture = ROOT / "tests/fixtures/lsr_increment_placement.ll"
    module = parse(StringIO(fixture.read_text()))

    def rows(function):
        # Compare the full native instruction order, including unchanged
        # instructions around the selected point. Names only label diagnostics.
        return [(b.name, [(type(i).__name__, i.name) for i in b]) for b in function]

    matches = 0
    for function in module.functions:
        (loop,) = function_loops(function)
        blocks = {b.name: b for b in function}
        if function.name == "speculative":
            insertion_block = "loop"
            before_name = None
        else:
            insertion_block = "right" if function.name == "multiple_latches" else "latch"
            before_name = "stop"
        position = (next(i for i in blocks[insertion_block] if i.name == before_name)
                    if before_name else blocks[insertion_block].terminator())
        latches = [b for b in loop.blocks if loop.header in b.successors()]
        dominators = dominator_tree(function)
        scope = SimpleNamespace(
            loop=loop, latch=latches[0] if len(latches) == 1 else None,
            increment_position=position, dominators=dominators,
            expander=Expander(LoopRecurrences(function_loops(function)), dominators, Namer(function)),
        )
        scope._use_dominated = MethodType(_Instance._use_dominated, scope)
        _Instance._move_increments(scope)
        expected = rows(function)
        command = [str(args.rust_binary.resolve()), str(fixture), function.name, "loop", insertion_block]
        if before_name:
            command.append(before_name)
        result = subprocess.run(command, capture_output=True, text=True, timeout=60)
        assert result.returncode == 0, result.stderr
        native = parse(StringIO(result.stdout))
        actual = rows(next(f for f in native.functions if f.name == function.name))
        assert actual == expected, (function.name, expected, actual)
        matches += 1
    assert matches == 10, matches
    print(f"Increment placement matches actual Python instruction order in all {matches} cases; reference {revision}")


if __name__ == "__main__":
    main()
