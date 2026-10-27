#!/usr/bin/env python3
"""Run both profilers and compare every main-image row of identical executables.

    profile_compare.py --out DIR -- BENCH_ARGUMENTS...
    profile_compare.py --out DIR --callgrind-run CG.json --dynamorio-run DR.json

The first form invokes bench.py twice (including its normal correctness checks).
The second reuses existing JSON reports and their retained profile artifacts.
All differences are written to comparison.json; exit 1 means at least one
unexplained difference or a missing/failed program. Known policy differences
are retained, never silently discarded: REP machine instructions versus VEX
iterations, and Callgrind's missing ELF init/fini/PLT attribution. Comparisons
require --skip-plt=no (the bench.py default) on the Callgrind side.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
from collections import Counter
from pathlib import Path
from typing import Any

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
from scripts import asm_summary, bench


def profiles(report: Path, profiler: str) -> dict[tuple[str, str], tuple[Path, Path]]:
    data = json.loads(report.read_text(encoding="utf-8"))
    root = Path(data["work_directory"])
    result = {}
    for item in data["results"]:
        name, config = item["benchmark"], item["config"]
        if item["status"] != "ok":
            raise RuntimeError(
                f"{profiler}: {name} [{config}]: {item['status']} {item['detail']}"
            )
        prefix = name.replace("/", "_")
        directories = [
            p
            for p in (root / config).iterdir()
            if p.name == prefix or p.name.startswith(prefix + "-")
        ]
        found = [
            p for directory in directories for p in directory.glob(f"*.{profiler}")
        ]
        if len(found) != 1:
            raise RuntimeError(
                f"{name} [{config}]: expected one {profiler} profile, got {found}"
            )
        result[name, config] = found[0].with_suffix(""), found[0]
    return result


def compare(exe: Path, callgrind: Path, dynamorio: Path) -> dict[str, Any]:
    cg = bench.instruction_rows(callgrind, exe)
    dr = bench.instruction_rows(dynamorio, exe)
    differences = []
    functions: dict[str, Counter[str]] = {}
    for left, right in zip(cg, dr, strict=True):
        function, address, count, prefixes, mnemonic, operands, _, taken, fall, _ = left
        dc, dt, df = right[2], right[7], right[8]
        values = functions.setdefault(function, Counter())
        values.update(callgrind=count, dynamorio=dc)
        conditional = asm_summary.is_conditional(mnemonic)
        if count == dc and (
            not conditional or (taken or 0, fall or 0) == (dt or 0, df or 0)
        ):
            continue
        policy = "unexplained"
        if any(p.startswith("rep") for p in prefixes.split()):
            policy = "rep-machine-versus-vex-iterations"
        elif (function in ("_init", "_fini") or "@plt" in function) and count == 0:
            policy = "callgrind-unknown-object-attribution"
        differences.append(
            {
                "function": function,
                "address": hex(address),
                "instruction": f"{prefixes} {mnemonic} {operands}".strip(),
                "callgrind": [count, taken, fall],
                "dynamorio": [dc, dt, df],
                "policy": policy,
            }
        )
    return {
        "totals": dict(sum(functions.values(), Counter())),
        "functions": {name: dict(counts) for name, counts in functions.items()},
        "differences": differences,
        "unexplained": sum(row["policy"] == "unexplained" for row in differences),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--callgrind-run", type=Path)
    parser.add_argument("--dynamorio-run", type=Path)
    parser.add_argument("bench_arguments", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    reports = {"callgrind": args.callgrind_run, "dynamorio": args.dynamorio_run}
    if any(reports.values()) and not all(reports.values()):
        parser.error("supply both existing reports, or neither")
    if not any(reports.values()):
        arguments = args.bench_arguments
        if arguments[:1] == ["--"]:
            arguments = arguments[1:]
        for profiler in reports:
            report = args.out.resolve() / f"{profiler}.json"
            command = [
                sys.executable,
                str(bench.ROOT / "scripts/bench.py"),
                *arguments,
                "-e",
                "",
                "--profiler",
                profiler,
                "--profile-summary",
                "--json",
                str(report),
            ]
            subprocess.run(command, check=True)
            reports[profiler] = report
    try:
        cg = profiles(reports["callgrind"], "callgrind")
        dr = profiles(reports["dynamorio"], "dynamorio")
        if cg.keys() != dr.keys():
            raise RuntimeError(f"program sets differ: {cg.keys() ^ dr.keys()}")
        comparisons: list[dict[str, Any]] = []
        for key, (exe, profile) in cg.items():
            dr_exe, dr_profile = dr[key]
            if bench.executable_identity(exe) != bench.executable_identity(dr_exe):
                raise RuntimeError(f"{key}: executable contents differ")
            comparisons.append(
                {
                    "benchmark": key[0],
                    "config": key[1],
                    **compare(exe, profile, dr_profile),
                }
            )
    except (RuntimeError, OSError) as error:
        parser.exit(1, f"profile comparison: {error}\n")
    target = args.out / "comparison.json"
    target.write_text(json.dumps(comparisons, indent=1) + "\n", encoding="utf-8")
    unexplained = sum(row["unexplained"] for row in comparisons)
    print(f"{len(comparisons)} programs; {unexplained} unexplained rows; {target}")
    raise SystemExit(bool(unexplained))


if __name__ == "__main__":
    main()
