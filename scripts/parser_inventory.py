#!/usr/bin/env python3
"""Measure what the LLVM IR parser and printer cannot handle yet.

Parses every given `.ll` file, prints the module and parses that again, then
groups the files that failed by their first error message:

    python scripts/parser_inventory.py '~/dev/llvm-project/llvm/test/Assembler/*.ll'

LLVM's own tests make a good corpus. Tests that expect the assembler to fail
and files holding several modules (`split-file`) are skipped. Only the first
error of a file counts, so what hides behind it shows up once it is fixed.
"""

from __future__ import annotations

import argparse
import glob
import io
import multiprocessing
import os
import re
import signal
import sys
from collections import Counter
from types import FrameType

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

NEGATIVE_TEST = re.compile(
    r"RUN:.*\bnot\s+(--crash\s+)?(llvm-as|opt|llc|llvm-dis|llvm-link|verify-uselistorder)"
)
TIMEOUT_SECONDS = 120
# Set by `--all`: the files are plain modules, not tests with RUN lines.
CHECK_EVERY_FILE = False


def _parse(text: str, errors: io.StringIO) -> object | None:
    import llvm_parse.parser as parser_module
    import llvm_parse.scanner as scanner_module
    from llvm_parse.parser import Parser
    from llvm_parse.scanner import Scanner

    # Both modules write their diagnostics to the stderr they imported.
    parser_module.sys.stderr = errors
    scanner_module.stderr = errors
    scanner = Scanner(io.StringIO(text))
    scanner.begin()
    parser = Parser(scanner)
    parser.begin()
    return parser.parse()


def check_file(path: str) -> tuple[str, str, str]:
    """(path, status, first message); the status is OK, SKIP or what failed."""
    from llvm_ir.module import Module
    from llvm_print.print import print_context, print_module

    try:
        with open(path, encoding="utf-8", errors="replace") as fp:
            text = fp.read()
    except OSError:
        return path, "SKIP", ""
    head = text[:3000]
    if not CHECK_EVERY_FILE and (
        NEGATIVE_TEST.search(head) or "split-file" in head or "RUN:" not in head
    ):
        return path, "SKIP", ""

    errors = io.StringIO()
    signal.alarm(TIMEOUT_SECONDS)
    try:
        module = _parse(text, errors)
        if isinstance(module, Module):
            out = io.StringIO()
            print_module(print_context(out, module), module)
            printed = out.getvalue()
            if (unknown := re.search(r"\$unknown\w*", printed)) is not None:
                return path, "PRINT", f"printer wrote {unknown.group(0)}"
            errors = io.StringIO()
            if _parse(printed, errors) is None:
                lines = errors.getvalue().splitlines()
                return path, "REPARSE", lines[0] if lines else "?"
            return path, "OK", ""
    except Exception as e:
        return path, "CRASH", f"{type(e).__name__}: {str(e)[:80]}"
    finally:
        signal.alarm(0)
    lines = errors.getvalue().splitlines()
    return path, "PARSE", lines[0] if lines else "?"


def normalize(message: str) -> str:
    """Drop what differs between files reporting the same problem."""
    message = re.sub(r"^line \d+: ", "", message)
    message = re.sub(r"'[%@!$#][^']*'", "'<name>'", message)
    message = re.sub(r"'-?\d[^']*'", "'<number>'", message)
    return re.sub(r"'\"[^']*'", "'<string>'", message)


def _on_timeout(_signal: int, _frame: FrameType | None) -> None:
    raise TimeoutError("timeout")


def main() -> None:
    arguments = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    arguments.add_argument("patterns", nargs="+", help="glob patterns of .ll files")
    arguments.add_argument("--top", type=int, default=60, help="buckets to show")
    arguments.add_argument(
        "--all",
        action="store_true",
        help="check every file, such as compiler output, not only LLVM tests",
    )
    options = arguments.parse_args()
    global CHECK_EVERY_FILE
    CHECK_EVERY_FILE = options.all

    signal.signal(signal.SIGALRM, _on_timeout)
    files: list[str] = []
    for pattern in options.patterns:
        files.extend(sorted(glob.glob(os.path.expanduser(pattern), recursive=True)))
    with multiprocessing.Pool() as pool:
        results = pool.map(check_file, files, chunksize=20)

    print(dict(Counter(status for _path, status, _message in results)))
    buckets: Counter[str] = Counter()
    examples: dict[str, str] = {}
    for path, status, message in results:
        if status in ("OK", "SKIP"):
            continue
        key = f"{status}: {normalize(message)}"
        buckets[key] += 1
        examples.setdefault(key, path)
    for key, count in buckets.most_common(options.top):
        print(f"{count:5d}  {key[:90]:90s} {os.path.basename(examples[key])}")


if __name__ == "__main__":
    main()
