#!/usr/bin/env python3
"""Run `target/debug/cg_test --check` on every `.mi` test of the Python repo that has a RUN line.

    python/.venv/bin/python scripts/mi_check.py [-j N] [--python-repo DIR] [PATTERN...]

Prints the failing tests and a count; exits 1 if any fails. PATTERNs (substrings of the path)
restrict the run to matching tests. Run `cargo build --bin cg_test` first.

The `--dwarf-dump` tests assemble their output: with `$LLPARSE_AS` (GNU as or `llvm-mc`), or
else with the `llvm-mc` of the Python flake's pinned LLVM (`nix build python#bench-llvm23`).
"""

import argparse
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from llvm2mir_compare import BIN, ROOT, check_binary  # noqa: E402


def pinned_llvm_mc(python_repo: Path) -> str:
    """The `llvm-mc` of the LLVM toolchain the Python flake pins."""
    result = subprocess.run(
        ["nix", "build", "--no-link", "--print-out-paths", f"{python_repo}#bench-llvm23"],
        capture_output=True,
        text=True,
        check=True,
    )
    return str(Path(result.stdout.strip().splitlines()[-1]) / "bin" / "llvm-mc")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("-j", type=int, default=os.cpu_count(), help="parallel jobs")
    parser.add_argument("--python-repo", type=Path, default=ROOT / "python")
    parser.add_argument("patterns", nargs="*", help="only tests whose path contains one of these")
    args = parser.parse_args()
    check_binary()
    tests = [
        path
        for path in sorted((args.python_repo / "test").rglob("*.mi"))
        if not path.is_relative_to(args.python_repo / "test/aarch64")
        and re.search(r"(?m)^// RUN", path.read_text(errors="replace"))
        and (not args.patterns or any(p in str(path) for p in args.patterns))
    ]

    if "LLPARSE_AS" not in os.environ and any(
        "--dwarf-dump" in path.read_text(errors="replace") for path in tests
    ):
        os.environ["LLPARSE_AS"] = pinned_llvm_mc(args.python_repo)

    def check(path: Path) -> tuple[Path, bool]:
        try:
            result = subprocess.run(
                [BIN, "--check", path], capture_output=True, timeout=300, cwd=ROOT
            )
        except subprocess.TimeoutExpired:
            return path, False
        return path, result.returncode == 0

    failed = 0
    with ThreadPoolExecutor(args.j) as pool:
        for path, ok in pool.map(check, tests):
            if not ok:
                failed += 1
                print(f"FAIL {path.relative_to(ROOT)}", flush=True)
    print(f"{len(tests) - failed} of {len(tests)} pass")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
