#!/usr/bin/env python3
"""Group saved formula differences; account only for checked graph projections.

No pass is rerun. Open families are investigation leads, not inferred bugs or
equivalence claims. The existing ledger is never overwritten by this script.
"""
import argparse
from collections import Counter
from dataclasses import fields
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_cleanup_review import collapse_empty_forwarders, delete_unused_pure, pure, share_dominating_integer_casts, share_stable_pure  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402


def effect_inventory(module, selected):
    from llvm_ir.function import Function
    from llvm_ir.instructions import CallBase

    function = next(f for f in module.functions if f.name == selected)
    effects, intrinsics = Counter(), Counter()
    memory = {"Load", "Store", "AtomicRMW", "CmpXchg", "Fence", "VAArg"}
    properties = {"volatile", "ordering", "sync_scope", "alignment", "weak", "operation",
                  "atomic_ordering", "success_ordering", "failure_ordering"}
    for block in function:
        for inst in block:
            kind = type(inst).__name__
            if isinstance(inst, CallBase):
                target = inst.operands[0]
                name = target.name if isinstance(target, Function) else "<indirect>"
                if pure(inst):
                    intrinsics[name] += 1
                else:
                    effects[json.dumps([kind, name, repr(inst.function_type), inst.flags, repr(inst.tail_kind)])] += 1
            elif kind in memory:
                data = [(field.name, repr(getattr(inst, field.name))) for field in fields(inst) if field.name in properties]
                effects[json.dumps([kind, data])] += 1
    return effects, intrinsics


def delta(left, right):
    return {key: right.get(key, 0) - left.get(key, 0) for key in sorted(left.keys() | right.keys())
            if right.get(key, 0) != left.get(key, 0)}


def matches(left, right):
    # The matcher consumes its graphs, so each attempt gets a private copy.
    a, b = printed(left), printed(right)
    return (equal_under_pure_placement(parse_module(a), parse_module(b))
            or equal_under_pure_placement(parse_module(a), parse_module(b), allow_layout=True))


def inspect_case(case, directory, artifacts=None, opt=None):
    python, rust = (directory / "python.ll").read_bytes(), (directory / "rust.ll").read_bytes()
    for version, source in (("python", python), ("rust", rust)):
        if hashlib.sha256(source).hexdigest() != case[f"{version}_sha256"]:
            raise ValueError(f"stale ledger: {case['directory']} {version}")
    selected = case["function"]
    left, right = parse_module(python.decode()), parse_module(rust.decode())
    left_effects, left_intrinsics = effect_inventory(left, selected)
    right_effects, right_intrinsics = effect_inventory(right, selected)
    effects = delta(left_effects, right_effects)
    intrinsics = delta(left_intrinsics, right_intrinsics)
    stages = {"python": {}, "rust": {}}
    for version, module in (("python", left), ("rust", right)):
        stages[version]["dead"] = delete_unused_pure(module, selected)
    if matches(left, right):
        group, review = "dead_pure_accounted", "accounted_with_graph_projection"
    else:
        for version, module in (("python", left), ("rust", right)):
            stages[version]["shared"] = share_stable_pure(module, selected)
            stages[version]["dead_after_sharing"] = delete_unused_pure(module, selected)
        if matches(left, right):
            group, review = "stable_pure_reuse_accounted", "accounted_with_graph_projection"
        else:
            for version, module in (("python", left), ("rust", right)):
                stages[version]["dominating_casts"] = share_dominating_integer_casts(module, selected)
            for version, module in (("python", left), ("rust", right)):
                stages[version]["forwarders"] = collapse_empty_forwarders(module, selected)
            if matches(left, right):
                group = ("dominating_cast_reuse_accounted" if any(stages[v]["dominating_casts"] for v in stages)
                         else "empty_forwarding_accounted")
                review = "accounted_with_graph_projection"
            else:
                review = "open"
                changed = set(case["opcode_delta"])
                if effects:
                    group = "observable_inventory_review"
                elif case["python"]["blocks"] != case["rust"]["blocks"]:
                    group = "cfg_preparation_review"
                elif intrinsics:
                    group = "intrinsic_bound_formula_review"
                elif changed == {"Sub"} and case["opcode_delta"]["Sub"] > 0:
                    group = "counter_negation_review"
                elif changed <= {"Add", "Sub", "ICmp"}:
                    group = "integer_phase_or_exit_review"
                elif changed <= {"Trunc", "SExt", "ZExt"}:
                    group = "cast_width_or_reuse_review"
                elif "GetElementPtr" in changed and changed <= {"GetElementPtr", "Add", "Sub"}:
                    group = "pointer_phase_or_sharing_review"
                elif "GetElementPtr" in changed:
                    group = "address_scale_or_width_review"
                else:
                    group = "scale_or_mask_review"
    witnesses = {}
    if artifacts is not None and review != "open":
        target = artifacts / case["directory"]
        target.mkdir()
        for version, module in (("python", left), ("rust", right)):
            path = target / f"{version}-projected.ll"
            path.write_text(printed(module))
            witnesses[version] = hashlib.sha256(path.read_bytes()).hexdigest()
            if opt is not None:
                result = subprocess.run([str(opt), "-passes=verify", "-disable-output", str(path)],
                                        capture_output=True, timeout=30, check=False)
                (target / f"{version}-verify.stderr").write_bytes(result.stderr)
                if result.returncode:
                    raise ValueError(f"projected module does not LLVM-verify: {path}")
    return {"directory": case["directory"], "function": selected,
            "python_sha256": case["python_sha256"], "rust_sha256": case["rust_sha256"],
            "group": group, "review": review, "projections": stages,
            "observable_inventory_delta": effects, "pure_intrinsic_delta": intrinsics,
            "projection_sha256": witnesses, "llvm_verified": opt is not None and review != "open"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--comparison-dir", type=Path, required=True)
    parser.add_argument("--ledger", type=Path, default=Path(__file__).resolve().parent.parent / "doc/strength_reduction_cases.json")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--output-dir", type=Path, help="Fresh directory for accounted-case graph witnesses")
    parser.add_argument("--llvm-opt", type=Path, help="Verify graph witnesses; requires --output-dir")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    reference = json.loads((args.comparison_dir / "report.json").read_text())
    if ledger["python_revision"] != reference["python_revision"]:
        parser.error("Python reference revision changed")
    if args.llvm_opt and not args.output_dir:
        parser.error("--llvm-opt requires --output-dir")
    if args.output_dir:
        args.output_dir.mkdir(parents=True, exist_ok=False)
    selected = [case for case in ledger["cases"] if case["group"] == "formula_or_cleanup_review"
                or case.get("triage_group") == "formula_or_cleanup_review"]
    cases = []
    for case in selected:
        result = inspect_case(case, args.comparison_dir / case["directory"], args.output_dir, args.llvm_opt)
        cases.append(result)
        print(case["directory"], case["function"], result["group"], flush=True)
    report = {"python_revision": ledger["python_revision"], "considered": len(cases),
              "groups": dict(sorted(Counter(case["group"] for case in cases).items())),
              "review_counts": dict(Counter(case["review"] for case in cases)), "cases": cases}
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({"groups": report["groups"], "review_counts": report["review_counts"]}, indent=2))


if __name__ == "__main__":
    main()
