#!/usr/bin/env python3
"""Compare the supported first cg_test.py stage with Python llparse.

Report unsupported Rust inputs according to whether Python changes them.
"""

from __future__ import annotations

import argparse
import contextlib
import difflib
import subprocess
import sys
from io import StringIO
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="+", type=Path)
    options.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    options.add_argument(
        "--rust-binary",
        type=Path,
        default=Path(__file__).resolve().parent.parent
        / "target/debug/examples/x86_strength_reduce",
    )
    args = options.parse_args()

    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.data_layout import DataLayout  # noqa: PLC0415
    from llvm_parse.parser import parse  # noqa: PLC0415
    from llvm_print.print import print_context, print_module  # noqa: PLC0415
    from x86.emit_data import DEFAULT_DATA_LAYOUT  # noqa: PLC0415
    from x86.policy import x86_policy  # noqa: PLC0415
    from x86.strength_reduction import x86_strength_reduce  # noqa: PLC0415

    def canonical(source: str, run_pass: bool) -> str:
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source))
            if module is None:
                raise ValueError("Python parser returned no module")
            if run_pass:
                layout = DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT)
                for function in module.functions:
                    if function.basic_blocks:
                        x86_strength_reduce(function, layout, x86_policy(function))
            output = StringIO()
            print_module(print_context(output, module), module)
            return output.getvalue()

    files = sorted(
        {file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])}
    )
    counts = {"matched": 0, "mismatched": 0, "rust_unsupported": 0, "unsupported_changed": 0, "unsupported_unchanged": 0, "rust_failed": 0, "python_unsupported": 0}
    for path in files:
        try:
            source = path.read_text()
            before = canonical(source, False)
            expected = canonical(source, True)
        except Exception as error:
            counts["python_unsupported"] += 1
            print(f"PYTHON ERROR {path}: {error}")
            continue
        result = subprocess.run(
            [str(args.rust_binary), str(path)], capture_output=True, text=True, check=False
        )
        if result.returncode:
            if "loop strength reduction is not ported yet" in result.stderr:
                counts["rust_unsupported"] += 1
                if expected == before:
                    counts["unsupported_unchanged"] += 1
                    print(f"UNSUPPORTED UNCHANGED {path}")
                else:
                    counts["unsupported_changed"] += 1
                    print(f"UNSUPPORTED CHANGED {path}")
            else:
                counts["rust_failed"] += 1
                print(f"RUST ERROR {path}: {result.stderr.strip()}")
            continue
        try:
            actual = canonical(result.stdout, False)
        except Exception as error:
            counts["python_unsupported"] += 1
            print(f"PYTHON ERROR {path}: {error}")
            continue
        if expected == actual:
            counts["matched"] += 1
        else:
            counts["mismatched"] += 1
            print(f"MISMATCH {path} (Python changed={expected != before})")
            print(
                "".join(
                    list(
                        difflib.unified_diff(
                            expected.splitlines(keepends=True),
                            actual.splitlines(keepends=True),
                            fromfile="Python stage",
                            tofile="Rust stage",
                        )
                    )[:40]
                )
            )
    print(f"checked {len(files)} files: " + ", ".join(f"{key}={value}" for key, value in counts.items()))
    return int(counts["mismatched"] > 0 or counts["rust_failed"] > 0)


if __name__ == "__main__":
    raise SystemExit(main())
