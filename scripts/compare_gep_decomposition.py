#!/usr/bin/env python3
"""Compare linked Rust GEP offsets and original operand positions with Python."""
from __future__ import annotations

import argparse
import contextlib
from io import StringIO
import json
from pathlib import Path
import signal
import subprocess
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("paths", nargs="*", type=Path)
    parser.add_argument("--replay", type=Path, help="Use selected paths from a corpus probe JSON report")
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path, default=Path("target/debug/examples/llvm_gep_offsets"))
    parser.add_argument("--max-files", type=int)
    parser.add_argument("--python-timeout", type=float, default=5)
    args = parser.parse_args()
    if args.python_timeout <= 0 or args.max_files is not None and args.max_files < 1:
        parser.error("timeouts and file limits must be positive")
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.gep import decompose_gep
    from llvm_ir.instructions import GetElementPtr
    from llvm_ir.data_layout import LayoutError
    from llvm_parse.parser import parse

    if args.replay:
        paths = [Path(row["path"]) for row in json.loads(args.replay.read_text())["results"]]
    else:
        if not args.paths:
            parser.error("provide input paths or --replay")
        paths = sorted({file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])})
    if args.max_files is not None:
        paths = paths[:args.max_files]
    matched = unsupported = failed = offsets = 0
    def timeout(_signum: int, _frame: object) -> None:
        raise TimeoutError("Python parsing exceeded the time limit")

    signal.signal(signal.SIGALRM, timeout)
    for ordinal, path in enumerate(paths, 1):
        if ordinal % 50 == 0:
            print(f"progress {ordinal}/{len(paths)}", flush=True)
        try:
            signal.setitimer(signal.ITIMER_REAL, args.python_timeout)
            with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
                module = parse(StringIO(path.read_text()))
                layout = module.get_data_layout()
        except Exception:
            unsupported += 1
            continue
        finally:
            signal.setitimer(signal.ITIMER_REAL, 0)
        expected = []
        for function_index, function in enumerate(module.functions):
            for index, instruction in enumerate(inst for block in function for inst in block):
                if not isinstance(instruction, GetElementPtr):
                    continue
                try:
                    offset = decompose_gep(instruction, layout)
                    terms = ",".join(f"{instruction.operands.index(value)}:{stride}" for value, stride in offset.terms)
                    expected.append(f"{function_index}\t{index}\t{offset.index_type.bits}\t{offset.constant}\t{terms}")
                    offsets += 1
                except LayoutError:
                    expected.append(f"{function_index}\t{index}\tunsupported")
        try:
            result = subprocess.run([str(args.rust_binary.resolve()), str(path)], capture_output=True, text=True, timeout=30)
        except subprocess.TimeoutExpired:
            failed += 1
            print(f"RUST TIMEOUT {path}")
            continue
        if result.returncode:
            failed += 1
            print(f"RUST ERROR {path}: {result.stderr.strip()}")
        elif result.stdout.splitlines() != expected:
            failed += 1
            print(f"MISMATCH {path}")
            for left, right in zip(expected, result.stdout.splitlines()):
                if left != right:
                    print(f"  Python: {left}\n  Rust:   {right}")
                    break
        else:
            matched += 1
    print(f"matched={matched}, failed={failed}, python_unsupported={unsupported}, python_offsets={offsets}")
    return int(failed != 0)


if __name__ == "__main__":
    raise SystemExit(main())
