#!/usr/bin/env python3
"""Sample .ll files and check verified graph parse/print/reparse stability.

Build examples/llvm_roundtrip first. A JSON report records every selected
path and result so subsequent runs can replay exactly the same inputs.
"""

from __future__ import annotations

import argparse
import collections
import json
import random
import re
import subprocess
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="*", type=Path)
    options.add_argument("--replay", type=Path, help="Read selected paths from a previous report")
    options.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    options.add_argument("--max-files", type=int, default=250)
    options.add_argument("--max-bytes", type=int, default=500_000)
    options.add_argument("--seed", type=int, default=42)
    options.add_argument("--unique-name", action="store_true", help="Select at most one file per basename")
    options.add_argument("--llvm-positive", action="store_true", help="Select annotated LLVM success tests; omit negative, split-file, and verification-disabled inputs")
    options.add_argument("--timeout", type=float, default=30)
    options.add_argument("--dce", action="store_true", help="Run graph dead-code elimination before roundtripping")
    options.add_argument("--merge-blocks", action="store_true", help="Contract eligible blocks before roundtripping")
    options.add_argument("--report", type=Path, required=True)
    args = options.parse_args()
    if args.max_files < 1 or args.max_bytes < 1 or args.timeout <= 0:
        options.error("sample size, byte limit, and timeout must be positive")
    if args.replay:
        selected = [Path(row["path"]) for row in json.loads(args.replay.read_text())["results"]]
    else:
        if not args.paths:
            options.error("provide input paths or --replay")
        candidates = sorted({
            file.resolve() for path in args.paths
            for file in (path.rglob("*.ll") if path.is_dir() else [path])
            if 0 < file.stat().st_size < args.max_bytes
        })
        if args.llvm_positive:
            positive = []
            for path in candidates:
                runs = "\n".join(line for line in path.read_text().splitlines() if "; RUN:" in line)
                if runs and not re.search(r"\bnot\b|split-file|disable-verify|allow-incomplete-ir", runs):
                    positive.append(path)
            candidates = positive
        if args.unique_name:
            unique = {}
            for path in candidates:
                unique.setdefault(path.name, path)
            candidates = list(unique.values())
        selected = random.Random(args.seed).sample(candidates, min(args.max_files, len(candidates)))
    binary = args.rust_binary.resolve(strict=True)
    results = []
    for index, path in enumerate(selected, 1):
        try:
            command = [str(binary), *(["--dce"] if args.dce else []),
                       *(["--merge-blocks"] if args.merge_blocks else []), str(path)]
            result = subprocess.run(command, capture_output=True, text=True, timeout=args.timeout)
            row = {"path": str(path), "ok": result.returncode == 0, "error": result.stderr.strip()}
            if args.dce and row["ok"]:
                row["removed"] = int(re.search(r"dce removed=(\d+)", result.stdout)[1])
            if args.merge_blocks and row["ok"]:
                row["merged"] = int(re.search(r"merged=(\d+)", result.stdout)[1])
        except subprocess.TimeoutExpired:
            row = {"path": str(path), "ok": False, "error": "timeout"}
        results.append(row)
        if index % 50 == 0:
            print(f"progress {index}/{len(selected)}", flush=True)
    passed = sum(row["ok"] for row in results)
    report = {"seed": args.seed, "max_bytes": args.max_bytes, "unique_name": args.unique_name,
              "binary": str(binary), "dce": args.dce, "llvm_positive": args.llvm_positive,
              "passed": passed, "total": len(results), "results": results}
    report["merge_blocks"] = args.merge_blocks
    args.report.write_text(json.dumps(report, indent=2) + "\n")
    print(f"verified stable roundtrips: {passed}/{len(results)}")
    if args.dce:
        print(f"instructions removed: {sum(row.get('removed', 0) for row in results)}")
    if args.merge_blocks:
        print(f"blocks merged: {sum(row.get('merged', 0) for row in results)}")
    failures = collections.Counter()
    for row in results:
        if not row["ok"]:
            message = re.search(r'message: (.*) }', row["error"])
            failures[message[1] if message else row["error"]] += 1
    for message, count in failures.most_common(10):
        print(f"{count}: {message}")
    print(f"report: {args.report}")
    return int(passed != len(results))


if __name__ == "__main__":
    raise SystemExit(main())
