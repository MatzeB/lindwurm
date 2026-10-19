#!/usr/bin/env python3
"""Review saved negated countdowns with complete graph and promise checks."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import instructions, parse_module, printed, without_promises  # noqa: E402
from lsr_counter_negation import discharge_nonnegative_extensions, rebase_countdowns  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402
from review_lsr_promises import promise, unnamed  # noqa: E402


def pair_graphs(left, right, selected):
    """Consume private graphs and return every residual promise difference."""
    positions = {inst: (block, position) for function in right.functions if function.name == selected
                 for block, body in enumerate(function) for position, inst in enumerate(body)}
    projections = {}
    for version, module in (("python", left), ("rust", right)):
        projections[version] = {"counters": rebase_countdowns(module, selected),
                                "nonnegative_extensions": discharge_nonnegative_extensions(module, selected)}
    originals = {inst: promise(inst) for module in (left, right) for inst in instructions(module)}
    witnesses = {version: unnamed(printed(module)) for version, module in (("python", left), ("rust", right))}
    # Flag removal is private to pairing. Every changed promise must then pass
    # a separate provenance check; unchanged flags remain part of the argument.
    without_promises(left)
    without_promises(right)
    if not equal_under_pure_placement(left, right, allow_layout=True):
        raise ValueError("counter projection does not explain the full graph")
    changes = []
    for a, b in zip(left.functions, right.functions, strict=True):
        paired = {inst.name: inst for block in a for inst in block}
        for block in b:
            for actual in block:
                expected = paired[actual.name]
                if originals[expected] == originals[actual]:
                    continue
                if a.name != selected or actual not in positions:
                    raise ValueError("promise change outside an original selected instruction")
                original_block, original_position = positions[actual]
                changes.append({"block": original_block, "position": original_position,
                                "opcode": type(actual).__name__, "python_flags": originals[expected],
                                "rust_flags": originals[actual]})
    return projections, witnesses, changes


def retained(change, provenance):
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW

    flags, gep = change["rust_flags"]
    return (change["opcode"] in ("Add", "Sub", "Mul") and change["python_flags"] == (0, None)
            and gep is None and flags != 0 and flags & ~(FLAG_NSW | FLAG_NUW) == 0
            and all(provenance.get(field, False) for field in (
                "original_instruction", "properties_unchanged", "inputs_unchanged",
                "uses_equivalent", "dependencies_unchanged")))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", required=True, type=Path)
    parser.add_argument("--ledger", type=Path, default=Path(__file__).resolve().parent.parent / "doc/strength_reduction_cases.json")
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    parser.add_argument("--provenance-binary", required=True, type=Path)
    parser.add_argument("--llvm-opt", required=True, type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    reference = json.loads((args.comparison_dir / "report.json").read_text())
    if ledger["python_revision"] != reference["python_revision"]:
        parser.error("Python revision changed")
    args.output_dir.mkdir(parents=True, exist_ok=False)
    results = []
    for case in ledger["cases"]:
        if case["group"] not in ("counter_negation_review", "counter_negation_accounted"):
            continue
        saved = args.comparison_dir / case["directory"]
        target = args.output_dir / case["directory"]
        target.mkdir()
        sources = {version: (saved / f"{version}.ll").read_text() for version in ("python", "rust")}
        for version, source in sources.items():
            if hashlib.sha256(source.encode()).hexdigest() != case[f"{version}_sha256"]:
                raise ValueError(f"stale saved output: {case['directory']} {version}")
        projections, witnesses, changes = pair_graphs(*(parse_module(sources[v]) for v in ("python", "rust")), case["function"])
        if not projections["python"]["counters"] or projections["rust"]["counters"]:
            raise ValueError("unexpected projection direction")
        if changes:
            native = target / "rust-output.ll"
            result = subprocess.run([str(args.provenance_binary.resolve()), str(saved / "input.ll"),
                                     case["function"], str(native)], capture_output=True, text=True, timeout=120, check=True)
            (target / "provenance.json").write_text(result.stdout)
            (target / "rust.stderr").write_text(result.stderr)
            if unnamed(native.read_text()) != sources["rust"]:
                raise ValueError("fresh native output differs from saved baseline")
            provenance = {(r["block"], r["position"]): r for r in json.loads(result.stdout)["instructions"]}
            for change in changes:
                source = provenance.get((change["block"], change["position"]), {})
                if not retained(change, source):
                    raise ValueError("unaccounted promise change")
                change["provenance"] = source
        hashes = {}
        for version, source in witnesses.items():
            path = target / f"{version}-projected.ll"
            path.write_text(source)
            result = subprocess.run([str(args.llvm_opt), "-passes=verify", "-disable-output", str(path)],
                                    capture_output=True, timeout=30, check=True)
            (target / f"{version}-verify.stderr").write_bytes(result.stderr)
            hashes[version] = hashlib.sha256(path.read_bytes()).hexdigest()
        row = {"directory": case["directory"], "function": case["function"],
               "input_sha256": hashlib.sha256((saved / "input.ll").read_bytes()).hexdigest(),
               "python_sha256": case["python_sha256"], "rust_sha256": case["rust_sha256"],
               "projections": projections, "retained_promises": changes,
               "projection_sha256": hashes, "llvm_verified": True,
               "review": "accounted_with_graph_and_provenance"}
        results.append(row)
        print(case["directory"], len(projections["python"]["counters"]), "countdowns;", len(changes), "retained promises", flush=True)
    report = {"python_revision": ledger["python_revision"],
              "provenance_binary_sha256": hashlib.sha256(args.provenance_binary.read_bytes()).hexdigest(),
              "cases": results}
    (args.output_dir / "report.json").write_text(json.dumps(report, indent=2) + "\n")


if __name__ == "__main__":
    main()
