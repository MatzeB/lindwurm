#!/usr/bin/env python3
"""Compare Rust LLVM IR round trips with the Python llparse printer.

Run with the Python environment of the original llparse checkout. Files that
Python cannot parse are reported separately and omitted from parity counts.
"""

from __future__ import annotations

import argparse
import contextlib
import difflib
import signal
import subprocess
import sys
from io import StringIO
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="+", type=Path, help=".ll files or directories")
    options.add_argument(
        "--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python"
    )
    options.add_argument(
        "--rust-binary",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "target/debug/examples/llvm_roundtrip",
    )
    options.add_argument("--require-python", action="store_true")
    options.add_argument(
        "--keep-declared-intrinsic-attributes",
        action="store_true",
        help="Python's default (and Rust's --no-llvm-intrinsic-attributes): intrinsic declarations keep their written attributes instead of LLVM's",
    )
    options.add_argument("--max-files", type=int)
    options.add_argument("--python-timeout", type=float, default=5.0)
    args = options.parse_args()

    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_parse.parser import parse  # noqa: PLC0415 -- external checkout
    from llvm_print.print import print_context, print_module  # noqa: PLC0415

    def timeout_handler(_signum: int, _frame: object) -> None:
        raise TimeoutError(f"Python parser exceeded {args.python_timeout:g} seconds")

    signal.signal(signal.SIGALRM, timeout_handler)

    def canonical(source: str) -> str:
        # The original parser reports unsupported syntax on stderr before
        # raising. Keep corpus output focused on parity failures.
        signal.setitimer(signal.ITIMER_REAL, args.python_timeout)
        try:
            with contextlib.redirect_stderr(StringIO()), contextlib.redirect_stdout(StringIO()):
                # Rust follows LLVM's reader and assigns intrinsic attributes.
                module = parse(StringIO(source), llvm_intrinsic_attributes=not args.keep_declared_intrinsic_attributes)
                if module is None:
                    raise ValueError("Python parser returned no module")
                output = StringIO()
                print_module(print_context(output, module), module)
                return output.getvalue()
        finally:
            signal.setitimer(signal.ITIMER_REAL, 0)

    files = sorted(
        {file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])}
    )
    if args.max_files is not None:
        files = files[: args.max_files]
    counts = {"matched": 0, "mismatched": 0, "rust_failed": 0, "python_unsupported": 0, "python_timeout": 0}
    first_diff = None
    for index, path in enumerate(files, 1):
        if index % 500 == 0:
            print(f"progress {index}/{len(files)}", flush=True)
        try:
            expected = canonical(path.read_text())
        except TimeoutError:
            counts["python_timeout"] += 1
            print(f"PYTHON TIMEOUT {path}", flush=True)
            continue
        except Exception:
            counts["python_unsupported"] += 1
            continue
        result = subprocess.run(
            [
                str(args.rust_binary),
                "--print",
                *(["--no-llvm-intrinsic-attributes"] if args.keep_declared_intrinsic_attributes else []),
                str(path),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode:
            counts["rust_failed"] += 1
            print(f"RUST ERROR {path}: {result.stderr.strip()}")
            continue
        try:
            actual = canonical(result.stdout)
        except TimeoutError as error:
            counts["python_timeout"] += 1
            print(f"PYTHON REPARSE TIMEOUT {path}: {error}", flush=True)
            continue
        except Exception as error:
            counts["rust_failed"] += 1
            print(f"PYTHON REPARSE ERROR {path}: {error}")
            continue
        if expected == actual:
            counts["matched"] += 1
        else:
            counts["mismatched"] += 1
            print(f"MISMATCH {path}")
            if first_diff is None:
                first_diff = "".join(
                    list(
                        difflib.unified_diff(
                            expected.splitlines(keepends=True),
                            actual.splitlines(keepends=True),
                            fromfile="Python(original)",
                            tofile="Python(Rust output)",
                        )
                    )[:80]
                )

    print(f"checked {len(files)} files: " + ", ".join(f"{key}={value}" for key, value in counts.items()))
    if first_diff:
        print("First mismatch:\n" + first_diff)
    return int(
        counts["mismatched"] > 0
        or counts["rust_failed"] > 0
        or (args.require_python and (counts["python_unsupported"] > 0 or counts["python_timeout"] > 0))
    )


if __name__ == "__main__":
    raise SystemExit(main())
