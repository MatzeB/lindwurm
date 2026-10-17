#!/usr/bin/env python3
"""Check Rust verification against LLVM's convergence success/failure fixtures.

Only the Rust roundtrip binary runs; no LLVM executable or external checkout is
modified. Negative functions are checked independently, with the declarations
from convergencectrl-invalid.ll. A syntax error or crash is not a valid rejection.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import tempfile
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--llvm-root", type=Path, default=Path.home() / "dev/llvm-project/llvm")
    options.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_roundtrip"))
    options.add_argument("--timeout", type=float, default=30)
    options.add_argument("--report", type=Path, required=True)
    args = options.parse_args()
    if args.timeout <= 0:
        options.error("timeout must be positive")
    binary = args.rust_binary.resolve(strict=True)
    root = args.llvm_root / "test"
    negative = root / "Verifier/convergencectrl-invalid.ll"
    source = negative.read_text()
    # This fixture uses one-line declarations and closing braces at column 0.
    # Keep the extraction intentionally specific to this LLVM fixture format.
    declarations = "\n".join(re.findall(r"^declare.*$", source, re.M)) + "\n"
    definitions = re.findall(r"^define\b.*?^}", source, re.M | re.S)
    if not definitions or not declarations.strip():
        options.error("negative fixture format changed: no definitions/declarations extracted")
    results = []

    def check(path: Path, case: str, expect_rejection: bool, origin: Path):
        try:
            run = subprocess.run([str(binary), str(path)], capture_output=True, text=True, timeout=args.timeout)
            if expect_rejection:
                ok = run.returncode == 1 and re.search(
                    r'message: "(?:InvalidConvergence|InvalidCall)"', run.stderr
                ) is not None
            else:
                ok = run.returncode == 0
            row = dict(case=case, path=str(origin), expect_rejection=expect_rejection,
                       ok=ok, returncode=run.returncode, error=run.stderr.strip())
        except (OSError, subprocess.TimeoutExpired) as error:
            row = dict(case=case, path=str(origin), expect_rejection=expect_rejection,
                       ok=False, error=str(error))
        results.append(row)
        if not row["ok"]:
            print(f"FAIL {case}: {row['error']}")

    with tempfile.TemporaryDirectory(prefix="llparse-convergence-") as directory:
        for index, definition in enumerate(definitions):
            name = re.search(r"@([^ (]+)", definition)[1]
            path = Path(directory) / f"negative-{index}.ll"
            path.write_text(declarations + definition + "\n")
            check(path, name, True, negative)
        for relative in ["Assembler/convergence-control.ll", "Bitcode/convergence-control.ll",
                         "CodeGen/AMDGPU/convergence-tokens.ll"]:
            check(root / relative, relative, False, root / relative)
    passed = sum(row["ok"] for row in results)
    args.report.write_text(json.dumps(dict(binary=str(binary), passed=passed,
                                          total=len(results), results=results), indent=2) + "\n")
    print(f"convergence fixture checks: {passed}/{len(results)}")
    print(f"report: {args.report}")
    return int(passed != len(results))


if __name__ == "__main__":
    raise SystemExit(main())
