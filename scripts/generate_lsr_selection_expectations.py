#!/usr/bin/env python3
"""Run actual pinned Python _solve over its frozen candidates with provisional costs.

Only _rate_formula is replaced. This compares the search engine, not the full
Python cost model or final strength-reduction pipeline. No Rust output generates
reference choices or costs.
"""
from __future__ import annotations
import argparse
import difflib
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from types import MethodType, SimpleNamespace
sys.dont_write_bytecode = True
from compare_lsr_expansion import ROOT, REFERENCE
FIELDS = ["insns", "num_regs", "addrec_cost", "num_iv_muls", "num_base_adds", "imm_cost", "setup_cost", "scale_cost"]


class Formula:
    def __init__(self, row, kind):
        self.regs = row[13].split("|") if row[13] != "-" else []
        scale, unfolded = int(row[8]), int(row[11])
        # These frozen formulas are legal under the small/PIC x86 policy.
        # Address scales and ICMP_ZERO -1 fold; non-address unit scales need
        # the base-sum fallback. Other legal non-address modes have scale 0.
        folded = kind == "address" or scale == 0 or (kind in ("icmp_zero", "special") and scale == -1)
        adds = max(0, len(self.regs) - (1 + int(bool(scale) and folded))) + int(bool(unfolded))
        multiply = int(scale not in (0, 1) and not folded)
        self.local = dict(insns=adds + multiply, num_base_adds=adds, scale_cost=multiply,
                          num_iv_muls=multiply if scale and self.regs and progression(self.regs[-1]) else 0)

    def num_regs(self):
        return len(self.regs)

    def references(self, register):
        return register in self.regs

    def registers(self):
        return self.regs


def progression(register):
    _, constant, terms = register.split("~")[3].split(":", 2)
    return bool(int(constant) or terms)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--rust-binary", type=Path)
    args = parser.parse_args()
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    assert revision == REFERENCE, revision
    source_manifest = json.loads((ROOT / "tests/fixtures/python_lsr_candidates.json").read_text())
    for name, expected in source_manifest["inputs"].items():
        assert hashlib.sha256((args.python_root / name).read_bytes()).hexdigest() == expected, name
    assert hashlib.sha256((ROOT / "tests/fixtures/python_lsr_candidates.tsv").read_bytes()).hexdigest() == source_manifest["output_sha256"]
    for name, expected in source_manifest["fixtures"].items():
        assert hashlib.sha256((ROOT / "tests/fixtures" / name).read_bytes()).hexdigest() == expected, name
    sys.path.insert(0, str(args.python_root))
    from isel.strength_reduction import _Instance
    from isel.lsr_formula import Cost
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    cases = {}
    kinds = {}
    for line in (ROOT / "tests/fixtures/python_lsr_candidates.tsv").read_text().splitlines():
        row = line.split("\t")
        prefix = tuple(row[:3])
        cases.setdefault(prefix, {})
        if row[3:5] == ["candidates", "cross_use_offset"]:
            kinds[prefix, int(row[5])] = row[6]
        if row[3:5] == ["candidate", "cross_use_offset"]:
            index, position = int(row[5]), int(row[6])
            formulas = cases[prefix].setdefault(index, [])
            assert len(formulas) == position
            formulas.append(Formula(row, kinds[prefix, index]))
    policy = X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0)))

    def rate(self, cost, formula, regs, visited, use):
        if any(reg in visited for reg in formula.regs):
            cost.lose()
            return
        for reg in formula.regs:
            if reg not in regs:
                regs[reg] = None
                cost.num_regs += 1
                if progression(reg):
                    cost.addrec_cost += 1
                    cost.insns += 1
        for name, value in formula.local.items():
            setattr(cost, name, getattr(cost, name) + value)

    rows = []
    for prefix, groups in cases.items():
        uses = [SimpleNamespace(formulae=formulas, regs=dict.fromkeys(reg for formula in formulas for reg in formula.regs)) for index, formulas in sorted(groups.items())]
        scope = SimpleNamespace(uses=uses, policy=policy, _new_cost=Cost)
        scope._rate_formula = MethodType(rate, scope)
        result = _Instance._solve(scope) if uses else ([], Cost())
        if result is None:
            row = [*prefix, "none", "-", "-", "Complete"]
        else:
            formulas, cost = result
            indices = [use.formulae.index(formula) for use, formula in zip(uses, formulas, strict=True)]
            row = [*prefix, "selection", ",".join(map(str, indices)) or "-", ",".join(str(getattr(cost, name)) for name in FIELDS), "Complete"]
        rows.append("\t".join(row))
    text = "\n".join(rows) + "\n"
    manifest = dict(python_revision=revision, phase="Actual _solve with provisional shared-register/update/local-add cost callback; detailed target costs deferred",
                    candidates_sha256=hashlib.sha256((ROOT / "tests/fixtures/python_lsr_candidates.tsv").read_bytes()).hexdigest(),
                    fixtures=source_manifest["fixtures"], inputs=source_manifest["inputs"], loops=len(cases),
                    selected=sum("\tselection\t" in row for row in rows), output_sha256=hashlib.sha256(text.encode()).hexdigest())
    for suffix, contents in [("tsv", text), ("json", json.dumps(manifest, indent=2) + "\n")]:
        path = ROOT / f"tests/fixtures/python_lsr_selection.{suffix}"
        if args.check:
            assert path.read_text() == contents, f"out of date: {path}"
        else:
            path.write_text(contents)
    if args.rust_binary:
        for fixture in dict.fromkeys(prefix[0] for prefix in cases):
            expected = "\n".join("\t".join(row.split("\t")[1:]) for row in rows if row.split("\t")[0] == fixture) + "\n"
            result = subprocess.run([str(args.rust_binary.resolve()), str(ROOT / "tests/fixtures" / fixture), "--unlimited", "--no-compare-scales"], text=True, capture_output=True, timeout=60)
            if result.returncode or result.stderr or result.stdout != expected:
                diff = "".join(difflib.unified_diff(expected.splitlines(True), result.stdout.splitlines(True), fromfile="Python", tofile="Rust"))
                raise SystemExit(f"selection mismatch: {fixture}\n{result.stderr}\n{diff}")
        print(f"live Rust search matches actual Python _solve choices/costs for {len(cases)} loops with the provisional rater")
    print("selection expectations are current" if args.check else "generated selection expectations")


if __name__ == "__main__":
    main()
