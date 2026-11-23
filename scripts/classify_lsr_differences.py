#!/usr/bin/env python3
"""Inventory saved LSR differences using graph-based, conservative triage.

Only the narrow operand-order group is automatically discharged. Promise-only
graphs and instruction/counter inventories are investigation leads, not proofs
of equivalent behavior. This never runs either strength-reduction pass.
"""

from __future__ import annotations

import argparse
from collections import Counter
import contextlib
import hashlib
from io import StringIO
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from compare_x86_strength_reduce import normalize_operand_order  # noqa: E402


def parse_module(source: str):
    from llvm_parse.parser import parse

    with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
        module = parse(StringIO(source))
    if module is None:
        raise ValueError("Python parser returned no module")
    return module


def printed(module) -> str:
    from llvm_print.print import print_context, print_module

    output = StringIO()
    print_module(print_context(output, module), module)
    return output.getvalue()


def instructions(module):
    return [inst for function in module.functions for block in function for inst in block]


def without_promises(module) -> None:
    """Diagnostic projection only; differences still require semantic review."""
    from llvm_ir.instructions import (
        FLAG_DISJOINT, FLAG_EXACT, FLAG_NNEG, FLAG_NSW, FLAG_NUW, FLAG_SAMESIGN,
        GetElementPtr,
    )

    mask = FLAG_DISJOINT | FLAG_EXACT | FLAG_NNEG | FLAG_NSW | FLAG_NUW | FLAG_SAMESIGN
    for inst in instructions(module):
        inst.flags &= ~mask
        if isinstance(inst, GetElementPtr):
            inst.inbounds = inst.nusw = inst.nuw = False


def inventory(module, selected: str | None) -> dict:
    from llvm_ir.instructions import Phi
    from llvm_ir.types import IntegerType, PointerType

    functions = [f for f in module.functions if selected is None or f.name == selected]
    if not functions:
        raise ValueError(f"selected function absent: {selected}")
    blocks = [block for function in functions for block in function]
    values = [inst for block in blocks for inst in block]
    opcodes = Counter(type(inst).__name__ for inst in values)
    return {
        "blocks": len(blocks), "instructions": len(values),
        "scalar_phis": sum(isinstance(inst, Phi) and isinstance(inst.type, (IntegerType, PointerType)) for inst in values),
        "opcodes": dict(sorted(opcodes.items())),
    }


def classify_pair(python: str, rust: str, selected: str | None) -> dict:
    expected, actual = parse_module(python), parse_module(rust)
    py_inventory, rust_inventory = inventory(expected, selected), inventory(actual, selected)
    delta = {opcode: rust_inventory["opcodes"].get(opcode, 0) - py_inventory["opcodes"].get(opcode, 0)
             for opcode in sorted(py_inventory["opcodes"].keys() | rust_inventory["opcodes"].keys())}
    delta = {opcode: change for opcode, change in delta.items() if change}
    result = {"python": py_inventory, "rust": rust_inventory, "opcode_delta": delta,
              "review": "open", "evidence": []}
    normalize_operand_order(expected)
    normalize_operand_order(actual)
    if printed(expected) == printed(actual):
        result.update(group="operand_order_only", review="structurally_accounted",
                      evidence=["Equal after only PHI-pair and symmetric integer-equality operand ordering."])
        return result
    without_promises(expected)
    without_promises(actual)
    if printed(expected) == printed(actual):
        result.update(group="promise_only_review",
                      evidence=["Equal only after diagnostic removal of integer/GEP promises; preservation/introduction still needs review."])
    elif rust_inventory["scalar_phis"] > py_inventory["scalar_phis"]:
        result["group"] = "counter_excess_review"
    elif rust_inventory["scalar_phis"] < py_inventory["scalar_phis"]:
        result["group"] = "counter_reduction_review"
    elif py_inventory == rust_inventory:
        from lsr_graph_order import equal_under_pure_placement

        if equal_under_pure_placement(parse_module(python), parse_module(rust)):
            result.update(group="pure_placement_only", review="structurally_accounted",
                          evidence=["Full graph bijection after only block-local total pure instruction placement; PHI/anchor order and all properties retained."])
        elif equal_under_pure_placement(parse_module(python), parse_module(rust), allow_layout=True):
            result.update(group="block_or_phi_layout_only", review="structurally_accounted",
                          evidence=["Full graph bijection using entry/ordered CFG edges and typed PHI pairing; data/effect/edge associations and all properties retained."])
        else:
            result["group"] = "same_inventory_review"
    else:
        result["group"] = "formula_or_cleanup_review"
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-revision", help="Git revision of the saved Rust outputs, if known")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    baseline = json.loads((args.comparison_dir / "report.json").read_text())
    cases = []
    for case in baseline["cases"]:
        directory = args.comparison_dir / case["directory"]
        expected, actual = (directory / "python.ll").read_bytes(), (directory / "rust.ll").read_bytes()
        if expected == actual:
            continue
        row = {**case, "python_sha256": hashlib.sha256(expected).hexdigest(),
               "rust_sha256": hashlib.sha256(actual).hexdigest()}
        row.update(classify_pair(expected.decode(), actual.decode(), case["function"]))
        cases.append(row)
    result = {
        "python_revision": baseline["python_revision"],
        "comparison_artifacts": str(args.comparison_dir.resolve()),
        "baseline_rust_revision": args.rust_revision,
        "checked": baseline["checked"], "raw_counts": baseline["counts"],
        "groups": dict(sorted(Counter(row["group"] for row in cases).items())),
        "cases": cases,
    }
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps({"checked": result["checked"], "differences": len(cases), "groups": result["groups"]}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
