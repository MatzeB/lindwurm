#!/usr/bin/env python3
"""Generate native-pass test oracles using the reference Python llparse checkout.

Run with python/.venv/bin/python. Cargo tests consume the committed .ll
files and need neither Python nor an LLVM installation. --check does not write.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path


def sha256(data: str) -> str:
    return hashlib.sha256(data.encode()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    python_root = args.python_root.resolve()
    repo = Path(__file__).resolve().parent.parent
    fixtures = repo / "tests/fixtures"
    destination = fixtures / "python_passes"
    sys.path.insert(0, str(python_root))
    from graph.dominance import compute_dominator_tree
    from llvm_analysis.loops import function_loops
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module
    from llvm_transform.loop_simplify import form_lcssa
    from x86.target_info import DEFAULT_DATA_LAYOUT
    from x86.policy import x86_policy
    from x86.strength_reduction import x86_strength_reduce

    cases = []
    for name in ["countdown", "countdown_i16", "countdown_i32", "two_calls",
                 "two_block_countdown", "branching_countdown", "preheader"]:
        cases.append((name, "strength", f"strength_reduce_{name}.ll", []))
    for bits in [16, 32, 64]:
        for access in ["load", "store"]:
            replacements = [("i32", f"i{bits}")]
            if access == "load":
                replacements.append((f"store i{bits} 0, ptr %a", f"%x = load i{bits}, ptr %a"))
            cases.append((f"scaled_{access}_i{bits}", "strength", "strength_reduce_scaled_address.ll", replacements))
    cases.append(("nonunit_address", "strength", "strength_reduce_lcssa.ll", []))
    cases.extend([
        ("lcssa_one", "lcssa", "strength_reduce_lcssa.ll", []),
        ("lcssa_two", "lcssa", "strength_reduce_lcssa.ll", [("%r = mul i64 %i.next, 7", "%r = add i64 %i.next, %x")]),
    ])
    outputs = {}
    records = []
    for name, stage, fixture, replacements in cases:
        source = (fixtures / fixture).read_text()
        for before, after in replacements:
            source = source.replace(before, after)
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source))
            for function in module.functions:
                if not function.basic_blocks:
                    continue
                if stage == "strength":
                    x86_strength_reduce(function, x86_policy(function))
                else:
                    loop = next(l for l in function_loops(function) if l.header.name == "loop")
                    occupied = {v.name for v in function.arguments}
                    occupied.update(b.name for b in function)
                    occupied.update(i.name for b in function for i in b)
                    def fresh(base):
                        candidate, serial = base, 0
                        while candidate in occupied:
                            serial += 1
                            candidate = f"{base}{serial}"
                        occupied.add(candidate)
                        return candidate
                    tree = compute_dominator_tree(function.basic_blocks[0], lambda b: b.predecessors(), lambda b: b.successors())
                    ordered = [b for b in function if b in loop.blocks]
                    assert form_lcssa(loop, tree, fresh, ordered) is not None
            for function in module.functions:
                for argument in function.arguments:
                    argument.name = None
                for block in function:
                    block.name = None
                    for instruction in block:
                        instruction.name = None
            output = StringIO()
            print_module(print_context(output, module), module)
        result = output.getvalue()
        outputs[f"{name}.ll"] = result
        records.append(dict(name=name, stage=stage, fixture=fixture, replacements=replacements,
                            input_sha256=sha256(source), output_sha256=sha256(result)))
    # Hash imported reference code, including generated/untracked modules. A git
    # revision alone cannot identify the actual Python behavior in that case.
    imported = {}
    for module in list(sys.modules.values()):
        file = getattr(module, "__file__", None)
        if not file:
            continue
        path = Path(file).resolve()
        if path.is_relative_to(python_root) and path.suffix == ".py":
            imported[str(path.relative_to(python_root))] = hashlib.sha256(path.read_bytes()).hexdigest()
    manifest = dict(python_commit=subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
                    imported_source_sha256=dict(sorted(imported.items())), cases=records)
    outputs["manifest.json"] = json.dumps(manifest, indent=2) + "\n"
    if not args.check:
        destination.mkdir(exist_ok=True)
    changed = []
    for name, text in outputs.items():
        path = destination / name
        if args.check:
            # The manifest records provenance at generation time. Check the results.
            if path.suffix == '.json':
                continue
            if not path.exists() or path.read_text() != text:
                changed.append(name)
        else:
            path.write_text(text)
    if changed:
        print("Reference expectations changed: " + ", ".join(changed))
        return 1
    print(f"{'Checked' if args.check else 'Generated'} {len(cases)} Python reference expectations")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
