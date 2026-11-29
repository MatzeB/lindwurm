#!/usr/bin/env python3
"""Compare the token streams of the Rust LLVM scanner and Python's on LLVM IR files.

    python/.venv/bin/python scripts/scanner_compare.py [-j N] [--corpus DIR] [--sample N]
        [--seed S] [--max-bytes B] [FILE...]

Without files: every `.ll` file under the Python repo's `test/`, or of `--corpus`. Each file
is scanned by `python -m llvm_parse.scanner` and by the `llvm_scan` example
(`cargo build --release --example llvm_scan` first); their dumps and messages must be equal.
Prints the differing files and a count; exits 1 if any differs.
"""

import argparse
import os
import random
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PYTHON = ROOT / "python"
RUST = ROOT / "target" / "release" / "examples" / "llvm_scan"


def scan(command: list[str], path: Path, cwd: Path) -> tuple[str, str]:
    # Names that are no UTF-8 print as their bytes.
    env = {**os.environ, "PYTHONIOENCODING": "utf-8:surrogateescape"}
    with open(path, "rb") as source:
        result = subprocess.run(command, stdin=source, capture_output=True, cwd=cwd, env=env)
    return (
        result.stdout.decode("utf-8", errors="replace"),
        result.stderr.decode("utf-8", errors="replace"),
    )


def compare(path: Path) -> tuple[Path, str | None]:
    python = scan([sys.executable, "-m", "llvm_parse.scanner"], path, PYTHON)
    rust = scan([str(RUST)], path, ROOT)
    if python[0] != rust[0]:
        a, b = python[0].splitlines(), rust[0].splitlines()
        for index, (x, y) in enumerate(zip(a, b)):
            if x != y:
                return path, f"token {index}: Python {x!r}, Rust {y!r}"
        return path, f"Python has {len(a)} tokens, Rust {len(b)}"
    # Python prints a message as it finds it, so a traceback may follow; compare the messages.
    def messages(stderr: str) -> list[str]:
        return [line for line in stderr.splitlines() if line.startswith("line ")]

    if messages(python[1]) != messages(rust[1]):
        return path, f"messages differ: Python {messages(python[1])}, Rust {messages(rust[1])}"
    return path, None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("files", nargs="*", type=Path)
    parser.add_argument("-j", type=int, default=os.cpu_count())
    parser.add_argument("--corpus", type=Path)
    parser.add_argument("--sample", type=int)
    parser.add_argument("--seed", type=int, default=0)
    parser.add_argument(
        "--max-bytes", type=int, help="leave out larger files (Python's scanner is slow)"
    )
    args = parser.parse_args()
    if not RUST.exists():
        parser.error(f"{RUST} is missing: cargo build --release --example llvm_scan")
    files = args.files or sorted((args.corpus or PYTHON / "test").rglob("*.ll"))
    files = [f.resolve() for f in files]
    if args.max_bytes is not None:
        files = [f for f in files if f.stat().st_size <= args.max_bytes]
    if args.sample is not None and args.sample < len(files):
        files = sorted(random.Random(args.seed).sample(files, args.sample))
    differing = 0
    with ThreadPoolExecutor(args.j) as pool:
        for path, difference in pool.map(compare, files):
            if difference is not None:
                differing += 1
                print(f"{path}: {difference}")
    print(f"{len(files) - differing} of {len(files)} files scan alike")
    sys.exit(1 if differing else 0)


if __name__ == "__main__":
    main()
