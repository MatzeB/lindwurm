#!/usr/bin/env python3
"""Audit promise-only cases against retained native source identities.

The native diagnostic snapshots inputs before the pass. This report accounts
for preservation of those promises, not equivalence of arbitrary poisoned
inputs or correctness of every other strength-reduction transformation.
"""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from compare_x86_strength_reduce import normalize_operand_order  # noqa: E402


def unnamed(source: str) -> str:
    module = parse_module(source)
    for function in module.functions:
        for value in [*function.arguments, *function, *(inst for block in function for inst in block)]:
            value.name = None
    return printed(module)


def promise(inst):
    from llvm_ir.instructions import GetElementPtr

    return (inst.flags, (inst.inbounds, inst.nusw, inst.nuw) if isinstance(inst, GetElementPtr) else None)


def changed_promises(expected: str, actual: str, selected: str):
    from classify_lsr_differences import without_promises

    left, right = parse_module(expected), parse_module(actual)
    normalize_operand_order(left)
    normalize_operand_order(right)
    for x, y in zip(left.functions, right.functions, strict=True):
        if x.name != selected:
            if any(promise(p) != promise(q) for a, b in zip(x, y, strict=True)
                   for p, q in zip(a, b, strict=True)):
                raise ValueError("promise difference outside the selected function")
    # Diagnostic removal must explain the entire difference, not just the
    # subset of flags for which the native audit reports provenance.
    differences = []
    a = next(f for f in left.functions if f.name == selected)
    b = next(f for f in right.functions if f.name == selected)
    for block, (x, y) in enumerate(zip(a, b, strict=True)):
        for position, (p, q) in enumerate(zip(x, y, strict=True)):
            if promise(p) != promise(q):
                differences.append({"block": block, "position": position,
                                    "opcode": type(p).__name__,
                                    "python_flags": promise(p), "rust_flags": promise(q)})
    without_promises(left)
    without_promises(right)
    if printed(left) != printed(right) or not differences:
        raise ValueError("not a promise-only graph difference")
    return differences


def placed_changed_promises(expected: str, actual: str, selected: str):
    """Pair promises through the independently checked placement bijection."""
    from classify_lsr_differences import instructions, without_promises
    from lsr_graph_order import equal_under_pure_placement

    left, right = parse_module(expected), parse_module(actual)
    original = {inst: promise(inst) for module in (left, right) for inst in instructions(module)}
    positions = {inst: (block, position) for function in right.functions
                 for block, body in enumerate(function) for position, inst in enumerate(body)}
    without_promises(left)
    without_promises(right)
    if not equal_under_pure_placement(left, right, allow_layout=True):
        raise ValueError("not a promise/placement graph difference")
    differences = []
    for a, b in zip(left.functions, right.functions, strict=True):
        paired = {inst.name: inst for block in a for inst in block}
        for block in b:
            for actual_inst in block:
                expected_inst = paired[actual_inst.name]
                if original[expected_inst] == original[actual_inst]:
                    continue
                if a.name != selected:
                    raise ValueError("promise difference outside the selected function")
                before_block, before_position = positions[actual_inst]
                differences.append({"block": before_block, "position": before_position,
                                    "opcode": type(actual_inst).__name__,
                                    "python_flags": original[expected_inst],
                                    "rust_flags": original[actual_inst]})
    if not differences:
        raise ValueError("no promise differences")
    return differences


def pair_projected_graphs(left, right, selected, projector):
    """Pair projected private graphs; report promises at raw Rust positions.

    Keep executable witnesses before stripping promises for pairing. The
    caller must separately audit every difference against native provenance.
    """
    from classify_lsr_differences import instructions, without_promises
    from check_lsr_cleanup_review import links
    from lsr_graph_order import equal_under_pure_placement

    positions = {inst: (block, position) for function in right.functions if function.name == selected
                 for block, body in enumerate(function) for position, inst in enumerate(body)}
    raw_promises = {inst: promise(inst) for inst in positions}
    projections = {}
    for version, module in (("python", left), ("rust", right)):
        links(module)
        projections[version] = projector(module, selected)
        links(module)
    originals = {inst: promise(inst) for module in (left, right) for inst in instructions(module)}
    witnesses = {version: unnamed(printed(module)) for version, module in (("python", left), ("rust", right))}
    without_promises(left)
    without_promises(right)
    if not equal_under_pure_placement(left, right, allow_layout=True):
        raise ValueError("projection does not explain the complete graph apart from promises")
    changes = []
    for a, b in zip(left.functions, right.functions, strict=True):
        paired = {inst.name: inst for block in a for inst in block}
        for block in b:
            for actual in block:
                expected = paired[actual.name]
                if originals[expected] == originals[actual]:
                    continue
                if (a.name != selected or actual not in positions
                        or originals[actual] != raw_promises[actual]):
                    raise ValueError("promise change outside an unchanged original selected promise")
                raw_block, raw_position = positions[actual]
                changes.append({"block": raw_block, "position": raw_position,
                                "opcode": type(actual).__name__, "python_flags": originals[expected],
                                "rust_flags": originals[actual]})
    return projections, witnesses, changes


def retained_original_overflow(change, provenance):
    """Retained promises with strict/prepared dependencies or exact value views.

    Prepared dependencies are checked after the driver's scalar-GEP lowering;
    original instruction properties, direct inputs and uses must still agree.
    PHI transport additionally checks new single-use PHI/branch collectors and
    exact original incoming values/edges, preserving the original root block.
    Constant phases require native input equivalence for entirely plain replacement
    constant recurrences, the original block, and no new result use sites.
    """
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW

    flags, gep = change["rust_flags"]
    return (change["opcode"] in ("Add", "Sub", "Mul") and change["python_flags"] == (0, None)
            and gep is None and flags != 0 and flags & ~(FLAG_NSW | FLAG_NUW) == 0
            and all(provenance.get(field, False) for field in ("original_instruction", "properties_unchanged"))
            and (all(provenance.get(field, False) for field in (
                "inputs_unchanged", "uses_equivalent")) and (
                    provenance.get("dependencies_unchanged", False)
                    or provenance.get("dependencies_after_gep_lowering_unchanged", False))
                 or all(provenance.get(field, False) for field in (
                     "inputs_unchanged", "same_block", "uses_equivalent_through_phi_transport",
                     "dependencies_after_gep_and_phi_transport_equivalent"))
                 or all(provenance.get(field, False) for field in (
                     "same_block", "uses_subset", "constant_inputs_equivalent"))))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", required=True, type=Path)
    parser.add_argument("--ledger", type=Path, default=Path(__file__).resolve().parent.parent / "doc/strength_reduction_cases.json")
    parser.add_argument("--provenance-binary", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--case", action="append", default=[], help="Review selected saved case IDs")
    parser.add_argument("--allow-placement", action="store_true", help="Require a full placement bijection before pairing promises")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    if args.case:
        unknown = set(args.case) - {case["directory"] for case in ledger["cases"]}
        if unknown:
            parser.error(f"unknown cases: {sorted(unknown)}")
    selected = [case for case in ledger["cases"] if case["directory"] in args.case] if args.case else [
        case for case in ledger["cases"] if case["group"] in ("promise_only_review", "retained_source_promises")]
    if not selected:
        parser.error("no promise-only review cases")
    args.output_dir.mkdir(parents=True, exist_ok=False)
    results = []
    for case in selected:
        saved = args.comparison_dir / case["directory"]
        output = args.output_dir / case["directory"]
        output.mkdir()
        for version in ("python", "rust"):
            if hashlib.sha256((saved / f"{version}.ll").read_bytes()).hexdigest() != case[f"{version}_sha256"]:
                raise ValueError(f"stale ledger: {case['directory']} {version}")
        native = output / "rust-output.ll"
        result = subprocess.run([str(args.provenance_binary.resolve()), str(saved / "input.ll"),
                                 case["function"], str(native)], capture_output=True, text=True, timeout=120, check=True)
        (output / "provenance.json").write_text(result.stdout)
        (output / "rust.stderr").write_text(result.stderr)
        provenance = json.loads(result.stdout)
        if unnamed(native.read_text()) != (saved / "rust.ll").read_text():
            raise ValueError(f"new native output differs from baseline: {case['directory']}")
        compare = placed_changed_promises if args.allow_placement else changed_promises
        changes = compare((saved / "python.ll").read_text(), (saved / "rust.ll").read_text(), case["function"])
        sources = {(row["block"], row["position"]): row for row in provenance["instructions"]}
        for change in changes:
            source = sources.get((change["block"], change["position"]), {})
            change["provenance"] = source
            # This family is retained original integer overflow promises.
            # Other flags/directions require their own reviewed rule.
            change["accounted"] = (change["opcode"] in ("Add", "Sub", "Mul")
                and change["python_flags"] == (0, None)
                and all(source.get(field, False) for field in (
                    "original_instruction", "properties_unchanged", "inputs_unchanged",
                    "uses_equivalent", "dependencies_unchanged")))
        row = {"directory": case["directory"], "function": case["function"],
               "input_sha256": hashlib.sha256((saved / "input.ll").read_bytes()).hexdigest(),
               "python_sha256": case["python_sha256"], "rust_sha256": case["rust_sha256"],
               "review": "retained_source_promises" if all(c["accounted"] for c in changes) else "open",
               "changes": changes}
        results.append(row)
        print(case["directory"], case["function"], row["review"], len(changes), flush=True)
    summary = {"python_revision": ledger["python_revision"], "allow_placement": args.allow_placement,
               "counts": dict(Counter(row["review"] for row in results)), "cases": results}
    (args.output_dir / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(summary["counts"])
    return int(any(row["review"] == "open" for row in results))


if __name__ == "__main__":
    raise SystemExit(main())
