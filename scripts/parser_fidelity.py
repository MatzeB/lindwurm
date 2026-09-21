#!/usr/bin/env python3
"""Check against LLVM itself that printing what was parsed loses nothing.

For every given `.ll` file that `llvm-as` accepts, this parses and prints it
and gives the result to `llvm-as` as well. LLVM's own printing of both modules,
through `llvm-dis`, has to come out the same:

    python scripts/parser_fidelity.py --all '/tmp/clang-output/*.ll'
    python scripts/parser_fidelity.py '~/dev/llvm-project/llvm/test/Assembler/*.ll'

Parsing our own output again shows that parser and printer agree with each
other. This shows that they agree with LLVM: it caught an explicit `align 1`
being dropped and float literals only newer LLVM versions read, neither of
which the round trip through our own parser could see.

Needs `llvm-as` and `llvm-dis` on the PATH. A file LLVM rejects is skipped: it
is a test that expects the failure, or written for another LLVM version.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import difflib
import glob
import os
import re
import shutil
import subprocess
import sys
from collections import Counter

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LLVM_AS = shutil.which("llvm-as") or "llvm-as"
LLVM_DIS = shutil.which("llvm-dis") or "llvm-dis"

# What the two printings may differ in without the module being another one:
# the header, attribute group numbers, and the order of predecessors in the
# comment behind a label, which follows the order of a use list.
IGNORED_LINE = re.compile(r"^(; ModuleID|source_filename|attributes #|\^)")
PREDECESSORS = re.compile(r"\s*; preds = .*$")


def canonical(text: str) -> tuple[list[str] | None, str]:
    """LLVM's own printing of a module, or why LLVM does not take it."""
    assembled = subprocess.run(
        [LLVM_AS, "-o", "-", "-"],
        input=text.encode(),
        capture_output=True,
        check=False,
    )
    if assembled.returncode != 0:
        lines = assembled.stderr.decode(errors="replace").strip().splitlines()
        return None, lines[0] if lines else "llvm-as failed"
    printed = subprocess.run(
        [LLVM_DIS, "-o", "-", "-"],
        input=assembled.stdout,
        capture_output=True,
        check=False,
    )
    lines = printed.stdout.decode(errors="replace").splitlines()
    return [
        PREDECESSORS.sub("", line) for line in lines if not IGNORED_LINE.match(line)
    ], ""


def unordered(lines: list[str]) -> list[str]:
    """The lines as a bag: LLVM puts the intrinsics it declares itself at the
    end, we print a declaration where it was made."""
    return sorted(re.sub(r"#\d+", "#N", line) for line in lines if line.strip())


def check_file(path: str) -> tuple[str, str, str]:
    """(path, status, detail)"""
    with open(path, encoding="utf-8", errors="replace") as fp:
        original = fp.read()
    expected, problem = canonical(original)
    if expected is None:
        return path, "SKIPPED", problem

    ours = subprocess.run(
        [sys.executable, "parser_test.py", path],
        capture_output=True,
        text=True,
        cwd=ROOT,
        check=False,
    )
    if ours.returncode != 0:
        lines = ours.stderr.splitlines()
        return path, "PARSE", lines[0] if lines else "?"
    actual, problem = canonical(ours.stdout)
    if actual is None:
        return path, "LLVM REJECTS OUR OUTPUT", problem
    if expected == actual:
        return path, "SAME", ""
    if unordered(expected) == unordered(actual):
        return path, "SAME BUT FOR THE ORDER", ""
    changed = [
        line
        for line in difflib.unified_diff(expected, actual, lineterm="", n=0)
        if line[:1] in "+-" and not line.startswith(("+++", "---"))
    ]
    return path, "DIFFERENT", f"{len(changed)} lines: " + " || ".join(changed[:2])


def normalize(message: str) -> str:
    message = re.sub(r"^line \d+: ", "", message)
    return re.sub(r"[%@!#][\w.$\"-]+|\d+", "N", message)[:110]


def main() -> None:
    arguments = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    arguments.add_argument("patterns", nargs="+", help="glob patterns of .ll files")
    arguments.add_argument("--top", type=int, default=40, help="buckets to show")
    arguments.add_argument(
        "--all",
        action="store_true",
        help="accepted for symmetry with parser_inventory.py; every file LLVM "
        "takes is checked anyway",
    )
    options = arguments.parse_args()

    files: list[str] = []
    for pattern in options.patterns:
        files.extend(sorted(glob.glob(os.path.expanduser(pattern), recursive=True)))
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as executor:
        results = list(executor.map(check_file, files))

    print(dict(Counter(status for _path, status, _detail in results)))
    buckets: Counter[str] = Counter()
    examples: dict[str, tuple[str, str]] = {}
    for path, status, detail in results:
        if status in ("SAME", "SAME BUT FOR THE ORDER", "SKIPPED"):
            continue
        key = f"{status}: {normalize(detail)}"
        buckets[key] += 1
        examples.setdefault(key, (path, detail))
    for key, count in buckets.most_common(options.top):
        path, detail = examples[key]
        name = os.path.basename(path)[:38]
        print(f"{count:5d}  {name:38s} {key[:12]:12s} {detail[:180]}")


if __name__ == "__main__":
    main()
