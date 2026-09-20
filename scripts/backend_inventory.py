#!/usr/bin/env python3
"""Measure what the backend cannot compile yet, function by function.

Takes the translation units of a CMake compilation database, turns each into
LLVM IR with the compiler and flags recorded there, parses it and sends every
function through the code generator on its own:

    python scripts/backend_inventory.py build/compile_commands.json \\
        --filter SingleSource/Benchmarks

A driver stops at the first function it cannot compile; this goes on, so every
reason shows up with the number of functions and files it stops, and with the
files it is the *only* obstacle of -- what fixing it alone would gain.
"""

from __future__ import annotations

import argparse
import contextlib
import io
import json
import multiprocessing
import os
import re
import shlex
import signal
import subprocess
import sys
import tempfile
import traceback
from collections import Counter
from dataclasses import dataclass, field
from types import FrameType

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

FUNCTION_TIMEOUT_SECONDS = 60
COMPILER = re.compile(r"(^|/)(clang|clang\+\+|gcc|g\+\+|cc|c\+\+|llpc)$")


@dataclass(slots=True)
class FileResult:
    source: str
    # Why the file never got as far as its functions, if it did not.
    frontend_failure: str | None = None
    functions: int = 0
    # The reason each function that failed did so.
    failures: list[str] = field(default_factory=list)


def _on_timeout(_signal: int, _frame: FrameType | None) -> None:
    raise TimeoutError("timeout")


def normalize(message: str) -> str:
    """Drop what differs between two occurrences of the same problem."""
    message = re.sub(r"^line \d+: ", "", message.strip())
    # The intrinsic is the interesting part of a builtin; its overload is not.
    message = re.sub(r"(llvm[\w.]*?)(\.(p|i|f|v|nxv)\d\w*)+\b", r"\1", message)
    message = message.replace("(contained_types=())", "")
    message = re.sub(r"\bv(\.\d+)?\b|%[\w.]+|@[\w.$]+", "<name>", message)
    message = re.sub(r"IntegerType\([^)]*bits=(\d+)\)", r"i\1", message)
    # Numbers say nothing, except where an assertion is: `regalloc.py:123`.
    message = re.sub(r"(?<![:\w])\d+\b", "N", message)
    return message[:110]


def emit_llvm_ir(entry: dict[str, str], output: str) -> str | None:
    """Run the recorded compile command with its output turned into IR.
    Returns what went wrong, if anything did."""
    arguments = shlex.split(entry["command"])
    start = next((i for i, word in enumerate(arguments) if COMPILER.search(word)), None)
    if start is None:
        return "no compiler in the recorded command"
    command = [arguments[start]]
    words = iter(arguments[start + 1 :])
    for word in words:
        if word == "-o":
            next(words, None)
        elif word != "-c":
            command.append(word)
    command += ["-S", "-emit-llvm", "-o", output]
    result = subprocess.run(
        command, cwd=entry["directory"], capture_output=True, text=True, check=False
    )
    if result.returncode != 0:
        lines = result.stderr.strip().splitlines()
        return f"clang: {lines[-1] if lines else 'failed'}"
    return None


def function_failure(
    function: object, number: int, symbol_names: dict[str, str]
) -> str | None:
    import ir.verify as verify_module
    import x86.isel as isel_module
    from cg_test import CGContext, cg_function

    context = CGContext(
        asm_out=io.StringIO(), debug_out=None, symbol_names=symbol_names
    )
    errors = io.StringIO()
    # Both write their diagnostics to the stderr they imported.
    isel_module.stderr = errors
    verify_module.stderr = errors
    signal.alarm(FUNCTION_TIMEOUT_SECONDS)
    try:
        with (
            contextlib.redirect_stderr(errors),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            cg_function(context, function, number)  # ty: ignore[invalid-argument-type]
    except (SystemExit, Exception) as e:
        lines = [line for line in errors.getvalue().splitlines() if line.strip()]
        # isel reports a missing pattern and carries on, into the verifier or
        # an exception; the pattern is the cause.
        for line in lines:
            if "No ISEL pattern" in line:
                return line
        if isinstance(e, SystemExit):
            # The second line says what failed, the first only that.
            detail = lines[1] if len(lines) > 1 else (lines[0] if lines else "exit")
            return "verifier: " + re.sub(r"^\s*after [\w -]+: ", "", detail)
        if str(e):
            return f"{type(e).__name__}: {e}"
        # An assertion without a message: where it is says what it is.
        frame = traceback.extract_tb(e.__traceback__)[-1]
        where = f"{os.path.basename(frame.filename)}:{frame.lineno} in {frame.name}"
        return f"{type(e).__name__} at {where}: {frame.line}"
    finally:
        signal.alarm(0)
    return None


def check_entry(entry: dict[str, str]) -> FileResult:
    from llvm_parse.parser import parse
    from x86.emit import x86_symbol_names

    result = FileResult(entry["file"])
    with tempfile.TemporaryDirectory(prefix="backend-inventory-") as directory:
        llvm_ir = os.path.join(directory, "module.ll")
        result.frontend_failure = emit_llvm_ir(entry, llvm_ir)
        if result.frontend_failure is not None:
            return result
        errors = io.StringIO()
        with open(llvm_ir, encoding="utf-8") as fp, contextlib.redirect_stderr(errors):
            import llvm_parse.parser as parser_module
            import llvm_parse.scanner as scanner_module

            parser_module.sys.stderr = errors
            scanner_module.stderr = errors
            module = parse(fp)
    if module is None:
        lines = errors.getvalue().splitlines()
        result.frontend_failure = f"parser: {lines[0] if lines else '?'}"
        return result

    symbol_names = x86_symbol_names(module.globals)
    number = 0
    for function in module.functions:
        if not function:
            continue
        result.functions += 1
        failure = function_failure(function, number, symbol_names)
        if failure is not None:
            result.failures.append(normalize(failure))
        number += 1
    return result


def main() -> None:
    arguments = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    arguments.add_argument("database", help="compile_commands.json")
    arguments.add_argument("--filter", default="", help="substring of the sources")
    arguments.add_argument("--top", type=int, default=40, help="reasons to show")
    options = arguments.parse_args()

    signal.signal(signal.SIGALRM, _on_timeout)
    with open(options.database, encoding="utf-8") as fp:
        entries = [e for e in json.load(fp) if options.filter in e["file"]]
    with multiprocessing.Pool() as pool:
        results = pool.map(check_entry, entries, chunksize=1)

    compiled = [r for r in results if r.frontend_failure is None]
    complete = [r for r in compiled if not r.failures]
    functions = sum(r.functions for r in compiled)
    failed_functions = sum(len(r.failures) for r in compiled)
    print(f"translation units:    {len(results)}")
    print(f"  reach the backend:  {len(compiled)}")
    print(f"  compile completely: {len(complete)}")
    print(f"functions:            {functions}, of which {failed_functions} fail")

    frontend = Counter(
        normalize(r.frontend_failure) for r in results if r.frontend_failure
    )
    if frontend:
        print("\nStopped before the backend (files):")
        for reason, count in frontend.most_common(options.top):
            print(f"{count:6d}  {reason}")

    by_function: Counter[str] = Counter()
    by_file: Counter[str] = Counter()
    only_obstacle: Counter[str] = Counter()
    for r in compiled:
        by_function.update(r.failures)
        reasons = set(r.failures)
        by_file.update(reasons)
        if len(reasons) == 1:
            only_obstacle.update(reasons)
    print("\nfunctions  files  only obstacle in  reason")
    for reason, count in by_function.most_common(options.top):
        print(f"{count:9d} {by_file[reason]:6d} {only_obstacle[reason]:17d}  {reason}")

    print("\nCompile completely:")
    for r in complete:
        print(f"  {r.source.split('/SingleSource/')[-1]} ({r.functions} functions)")


if __name__ == "__main__":
    main()
