#!/usr/bin/env python3
"""Find the first pass after which Rust's MIR of a function differs from Python's.

    python/.venv/bin/python scripts/bisect_stage.py FILE FUNCTION [--extra-args ARGS] [--python-repo DIR]

Bisects the stages `target/debug/cg_test --list-passes` names, from `isel.llvm2mir.llvm2mir` on,
running both `cg_test`s with `--stop-after=STAGE --function=FUNCTION` and comparing the function
text up to the names of values and blocks (the data block and declarations before it are left
out). The stages before llvm2mir print LLVM IR, which the two print differently, and emission
prints assembly, which `llvm2mir_compare.py --asm` compares; a difference already after llvm2mir
is reported as such. The outputs of the first differing stage are kept
next to each other in a temporary directory, whose path is printed.
"""

import argparse
import shlex
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from llvm2mir_compare import BIN, ROOT, check_binary, normalize  # noqa: E402


def functions(text: str) -> str:
    """The text from the first function on, renamed by `normalize()`."""
    start = text.find("func @")
    return normalize(text[start:]) if start >= 0 else ""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("file", type=Path)
    parser.add_argument("function")
    parser.add_argument("--extra-args", default="", help="options for both cg_tests")
    parser.add_argument("--python-repo", type=Path, default=ROOT / "python")
    args = parser.parse_args()
    check_binary()
    path = args.file.resolve()
    extra = [*shlex.split(args.extra_args), f"--function={args.function}"]
    stages = subprocess.run(
        [BIN, "--list-passes"], capture_output=True, text=True, check=True
    ).stdout.split()
    # Emission prints assembly (Python adds the MIR after it); `llvm2mir_compare.py --asm`
    # compares that.
    stages = [
        stage
        for stage in stages[stages.index("isel.llvm2mir.llvm2mir") :]
        if not stage.startswith("x86.emit.")
    ]
    keep = Path(tempfile.mkdtemp(prefix="bisect_stage."))

    def outputs(stage: str) -> tuple[str, str]:
        python = subprocess.run(
            [args.python_repo / ".venv/bin/python", "cg_test.py", f"--stop-after={stage}", *extra, path],
            capture_output=True, text=True, errors="surrogateescape", cwd=args.python_repo,
        )
        rust = subprocess.run(
            [BIN, f"--stop-after={stage}", *extra, path],
            capture_output=True,
            text=True,
            errors="surrogateescape",
            cwd=ROOT,
        )
        name = stage.rsplit(".", 1)[-1]
        (keep / f"{name}.python.mi").write_text(python.stdout + python.stderr)
        (keep / f"{name}.rust.mi").write_text(rust.stdout + rust.stderr)
        if python.returncode != 0:
            sys.exit(f"Python fails after {stage}: see {keep}")
        return python.stdout, rust.stdout

    def same(index: int) -> bool:
        python, rust = outputs(stages[index])
        result = rust and functions(python) == functions(rust)
        print(f"  {stages[index]}: {'same' if result else 'DIFF'}", file=sys.stderr)
        return bool(result)

    if not same(0):
        print(f"first differing: {stages[0]} (or the LLVM IR stages before it); outputs in {keep}")
        return
    low, high = 0, len(stages) - 1
    if same(high):
        print(f"no difference up to {stages[high]}")
        return
    while high - low > 1:
        middle = (low + high) // 2
        if same(middle):
            low = middle
        else:
            high = middle
    outputs(stages[high])
    print(f"first differing: {stages[high]} (after {stages[low]}); outputs in {keep}")


if __name__ == "__main__":
    main()
