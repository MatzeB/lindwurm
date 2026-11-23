#!/usr/bin/env python3
"""Compare invariant representative users with actual pinned Python helpers."""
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
    parser.add_argument("--rust-binary", type=Path, required=True, help="lsr_select example")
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
    from isel.strength_reduction import _Instance, collect_uses, dominator_tree
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature

    fixture = ROOT / "tests/fixtures/lsr_invariant_fixups.ll"
    module = parse(StringIO(fixture.read_text()))
    expected = set()
    loops_checked = 0
    policy = X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0)))
    for function in module.functions:
        if not function.basic_blocks:
            continue
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        loops = function_loops(function)
        for loop in loops:
            loops_checked += 1
            preheader = next(b for b in loop.header.predecessors() if b not in loop.blocks)
            latch = next(b for b in loop.header.predecessors() if b in loop.blocks)
            manager = LoopRecurrences(loops)
            instance = _Instance(loop, preheader, latch, dominator_tree(function), policy, Namer(function), manager)
            instance.counter_uses = collect_uses(instance.recurrences, set())
            instance._collect_fixups_and_initial_formulae()
            original = {id(f) for u in instance.uses for f in u.fixups}
            instance._collect_loop_invariant_fixups_and_formulae()
            for use in instance.uses:
                for fixup in use.fixups:
                    if id(fixup) in original:
                        continue
                    user = fixup.user
                    expected.add((function.name, loop.header.name, fixup.operand.name,
                                  user.parent.name, str(user.parent.instructions.index(user))))
    result = subprocess.run(
        [str(args.rust_binary.resolve()), str(fixture), "--invariant-fixups"],
        capture_output=True, text=True, timeout=90,
    )
    assert result.returncode == 0, result.stderr
    actual = set()
    slots = 0
    for line in result.stdout.splitlines():
        row = line.split("\t")
        if row[2] == "invariant_fixup":
            slots += 1
            actual.add(tuple(row[:2] + row[3:6]))
    assert actual == expected, (sorted(expected - actual), sorted(actual - expected))
    assert loops_checked == 12 and len(actual) == 9 and slots == 16, (loops_checked, actual, slots)
    print(f"Invariant representative users match actual Python: {len(actual)} pairs across {loops_checked} loops; reference {revision}")
    print(f"Native retains {slots} distinct operand slots, including repeated uses and only header-dominated PHI edges.")


if __name__ == "__main__":
    main()
