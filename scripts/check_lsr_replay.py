#!/usr/bin/env python3
"""Check a refactor against saved Rust outputs without rerunning Python llparse.

Use a compare_x86_strength_reduce.py output directory. This checks byte equality
with that baseline and optionally LLVM verification, not Python parity or
semantic equivalence. Saved input.ll files make replay independent of changes
to the original corpus. A fresh output directory retains diagnostics.
"""

from __future__ import annotations

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import time


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("--rust-binary", required=True, type=Path)
    parser.add_argument("--output-dir", required=True, type=Path)
    parser.add_argument("--llvm-opt", type=Path)
    parser.add_argument("--case", action="append", default=[], help="Select saved case directory; repeatable")
    parser.add_argument("--function", action="append", default=[], help="Select function name; repeatable")
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--timeout", type=float, default=120, help="Seconds per subprocess")
    args = parser.parse_args()
    if args.jobs < 1 or args.timeout <= 0:
        parser.error("--jobs and --timeout must be positive")
    report = json.loads((args.baseline / "report.json").read_text())
    cases = report["cases"]
    for requested, field in ((args.case, "directory"), (args.function, "function")):
        unknown = set(requested) - {case[field] for case in cases}
        if unknown:
            parser.error(f"unknown {field}: {sorted(unknown)}")
    cases = [case for case in cases if (not args.case or case["directory"] in args.case)
             and (not args.function or case["function"] in args.function)]
    if not cases:
        parser.error("selection contains no cases")
    # Preflight before starting any work: comparison reports can contain failed
    # cases with no complete baseline. Never quietly drop those cases.
    for case in cases:
        for filename in ("input.ll", "rust-output.ll"):
            path = args.baseline / case["directory"] / filename
            if not path.is_file():
                parser.error(f"missing baseline artifact: {path}")
    if args.output_dir.exists() and any(args.output_dir.iterdir()):
        parser.error("--output-dir must be empty")
    args.output_dir.mkdir(parents=True, exist_ok=True)
    binary = args.rust_binary.resolve()
    opt = args.llvm_opt.resolve() if args.llvm_opt else None
    started = time.monotonic()

    def check(case: dict) -> dict:
        source = args.baseline / case["directory"]
        destination = args.output_dir / case["directory"]
        destination.mkdir()
        row = {**case, "status": "failed", "verified": False}
        command = [str(binary), *report.get("rust_args", [])]
        if case["function"] is not None:
            command += ["--function", case["function"]]
        command.append(str((source / "input.ll").resolve()))
        try:
            result = subprocess.run(command, capture_output=True, check=False, timeout=args.timeout)
            (destination / "rust-output.ll").write_bytes(result.stdout)
            (destination / "rust.stderr").write_bytes(result.stderr)
            if result.returncode:
                row["error"] = f"Rust exited {result.returncode}"
                return row
            row["status"] = "unchanged" if result.stdout == (source / "rust-output.ll").read_bytes() else "changed"
            if opt:
                verification = subprocess.run(
                    [str(opt), "-passes=verify", "-disable-output", str(destination / "rust-output.ll")],
                    capture_output=True, check=False, timeout=args.timeout,
                )
                (destination / "verify.stderr").write_bytes(verification.stderr)
                if verification.returncode:
                    row.update(status="failed", error=f"LLVM verifier exited {verification.returncode}")
                else:
                    row["verified"] = True
        except (OSError, subprocess.TimeoutExpired) as error:
            row.update(status="failed", error=str(error))
        return row

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(check, cases))
    counts = {status: sum(row["status"] == status for row in results)
              for status in ("unchanged", "changed", "failed")}
    summary = {
        "baseline": str(args.baseline.resolve()), "rust_binary": str(binary),
        "llvm_opt": str(opt) if opt else None,
        "python_revision": report.get("python_revision"), "stage": report.get("stage"),
        "rust_args": report.get("rust_args", []),
        "elapsed_seconds": round(time.monotonic() - started, 3),
        "counts": counts, "cases": results,
    }
    (args.output_dir / "report.json").write_text(json.dumps(summary, indent=2) + "\n")
    for row in results:
        if row["status"] != "unchanged":
            print(f"{row['status'].upper()} {row['directory']} {row['function']}: {row.get('error', 'output differs')}")
    print(f"checked {len(results)} cases in {summary['elapsed_seconds']}s: {counts}")
    return int(counts["changed"] > 0 or counts["failed"] > 0)


if __name__ == "__main__":
    raise SystemExit(main())
