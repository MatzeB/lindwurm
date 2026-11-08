#!/usr/bin/env python3
"""Check against LLVM itself that printing what was parsed loses nothing.

For every given `.ll` file that `llvm-as` accepts, this parses and prints it
and gives the result to `llvm-as` as well. LLVM's own printing of both modules,
through `llvm-dis`, has to come out the same:

    python scripts/parser_fidelity.py '/tmp/clang-output/*.ll'
    python scripts/parser_fidelity.py '~/dev/llvm-project/llvm/test/Assembler/*.ll'

Parsing our own output again shows that parser and printer agree with each
other. This shows that they agree with LLVM: it caught an explicit `align 1`
being dropped and float literals only newer LLVM versions read, neither of
which the round trip through our own parser could see.

Needs `llvm-as` and `llvm-dis` on the PATH. A file LLVM rejects is skipped: it
is a test that expects the failure, or written for another LLVM version.

Files that are known to fail and will stay that way are listed in
`parser_fidelity_expected.txt` next to this script, one per line with a word
for the reason. They are counted apart. The script fails if a file not on the
list differs, and also if one on the list no longer does, so that the list
stays true.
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
EXPECTED_FAILURES = os.path.join(
    os.path.dirname(os.path.abspath(__file__)), "parser_fidelity_expected.txt"
)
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
        [sys.executable, "-m", "llvm_parse.parser", path],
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


def read_expected_failures(path: str) -> dict[str, str]:
    """`<end of the path of a file> <reason>` per line; `#` starts a comment."""
    expected: dict[str, str] = {}
    if not os.path.exists(path):
        return expected
    with open(path, encoding="utf-8") as fp:
        for line in fp:
            words = line.split("#", 1)[0].split()
            if len(words) == 2:
                expected[words[0]] = words[1]
    return expected


def expected_reason(path: str, expected: dict[str, str]) -> str | None:
    for suffix, reason in expected.items():
        if path.endswith("/" + suffix) or path == suffix:
            return reason
    return None


def normalize(message: str) -> str:
    message = re.sub(r"^line \d+: ", "", message)
    return re.sub(r"[%@!#][\w.$\"-]+|\d+", "N", message)[:110]


def main() -> None:
    arguments = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    arguments.add_argument("patterns", nargs="+", help="glob patterns of .ll files")
    arguments.add_argument("--top", type=int, default=40, help="buckets to show")
    arguments.add_argument(
        "--expected",
        default=EXPECTED_FAILURES,
        help="list of the files expected to fail (default: %(default)s)",
    )
    arguments.add_argument(
        "--list",
        action="store_true",
        help="name every file that differs, not just one per kind of difference",
    )
    options = arguments.parse_args()

    files: list[str] = []
    for pattern in options.patterns:
        files.extend(sorted(glob.glob(os.path.expanduser(pattern), recursive=True)))
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count()) as executor:
        results = list(executor.map(check_file, files))

    expected = read_expected_failures(options.expected)
    statuses: Counter[str] = Counter()
    buckets: Counter[str] = Counter()
    examples: dict[str, tuple[str, str]] = {}
    unexpected = 0
    for path, status, detail in results:
        reason = expected_reason(path, expected)
        passed = status in ("SAME", "SAME BUT FOR THE ORDER", "SKIPPED")
        if reason is not None and not passed:
            statuses[f"EXPECTED ({reason})"] += 1
            continue
        statuses[status] += 1
        if passed and reason is None:
            continue
        if passed:
            # On the list, but nothing is wrong with it any more.
            status, detail = "NO LONGER FAILS", f"listed as: {reason}"
        unexpected += 1
        if options.list:
            print(f"{path}: {status}: {detail[:160]}")
        key = f"{status}: {normalize(detail)}"
        buckets[key] += 1
        examples.setdefault(key, (path, detail))

    print(dict(statuses))
    for key, count in buckets.most_common(options.top):
        path, detail = examples[key]
        name = os.path.basename(path)[:38]
        print(f"{count:5d}  {name:38s} {key[:16]:16s} {detail[:180]}")
    sys.exit(1 if unexpected else 0)


if __name__ == "__main__":
    main()
