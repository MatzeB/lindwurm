#!/usr/bin/env python3
"""Compare native exit-read preparation with actual pinned Python helpers."""
from __future__ import annotations
import argparse
import difflib
import hashlib
import json
from io import StringIO
from pathlib import Path
import subprocess
import sys
from types import MethodType, SimpleNamespace
sys.dont_write_bytecode = True
from compare_lsr_expansion import ROOT, REFERENCE


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, required=True)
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
    from llvm_ir.data_layout import DataLayout
    from isel.preparation import lower_geps
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_ir.instructions import Br
    from llvm_ir.basic_block import Instruction
    from llvm_ir.names import Namer
    from isel.strength_reduction import _Instance, collect_uses, dominator_tree
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    fixture = ROOT / "tests/fixtures/lsr_exit_conditions.ll"
    module = parse(StringIO(fixture.read_text()))
    checked = 0
    for function in module.functions:
        if not function.basic_blocks:
            continue
        lower_geps(function, DataLayout(DEFAULT_DATA_LAYOUT), scalar_only=True)
        (loop,) = function_loops(function)
        manager = LoopRecurrences(function_loops(function))
        recurrences = manager.of(loop.header)
        latch = next(b for b in loop.blocks if loop.header in b.successors())
        scope = SimpleNamespace(loop=loop, blocks=loop.blocks, latch=latch,
                                dominators=dominator_tree(function), recurrences=recurrences,
                                counter_uses=collect_uses(recurrences, set()),
                                policy=X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0))),
                                fresh_name=Namer(function))
        for name in ["_stride", "_may_reuse_before", "_optimize_max", "_nearest_common_dominator"]:
            setattr(scope, name, MethodType(getattr(_Instance, name), scope))
        conditions = {b: b.terminator().operands[0] for b in function
                      if isinstance(b.terminator(), Br) and len(b.terminator().operands) == 3 and isinstance(b.terminator().operands[0], Instruction)}
        positions = {i: (b, b.instructions.index(i)) for i in conditions.values() for b in [i.parent]}
        _Instance._optimize_loop_term_cond(scope)

        def label(instruction):
            for block in function:
                terminator = block.terminator()
                if terminator is instruction:
                    return f"terminator:{block.name}"
                if isinstance(terminator, Br) and len(terminator.operands) == 3 and terminator.operands[0] is instruction:
                    return f"condition:{block.name}"
            return instruction.name or "-"

        rows = [f"position\t{label(scope.increment_position)}"]
        rows += [f"post\t{label(use.user)}\t{use.operand.name}" for use in scope.counter_uses if use.post_increment]
        moved = []
        cloned = []
        for block, original in conditions.items():
            current = block.terminator().operands[0]
            if current is not original:
                cloned.append(f"cloned\t{original.name}\t{label(current)}")
            old_block, old_index = positions[original]
            if original.parent is not old_block or original.parent.instructions.index(original) != old_index:
                row = f"moved\t{original.name}\t{original.parent.name}"
                if row not in moved:
                    moved.append(row)
        # Source use order can differ from exit layout when a compare is cloned.
        # Compare the sets of marked pairs and edits; anchor identity stays exact.
        expected = [rows[0], *sorted(rows[1:]), *sorted(moved), *sorted(cloned)]
        result = subprocess.run([str(args.rust_binary.resolve()), str(fixture), function.name, loop.header.name, "--summary"], capture_output=True, text=True, timeout=60)
        assert result.returncode == 0 and not result.stderr, result.stderr
        actual_rows = result.stdout.splitlines()
        actual = [actual_rows[0], *sorted(r for r in actual_rows[1:] if r.startswith("post\t")), *sorted(r for r in actual_rows[1:] if r.startswith("moved\t")), *sorted(r for r in actual_rows[1:] if r.startswith("cloned\t"))]
        assert actual == expected, function.name + "\n" + "\n".join(difflib.unified_diff(expected, actual, fromfile="Python", tofile="Rust"))
        checked += 1
    print(f"exit preparation matches actual Python helpers on {checked} loops; reference {revision}")


if __name__ == "__main__":
    main()
