#!/usr/bin/env python3
"""Compare supported cg_test.py stages with Python llparse.

Report unsupported Rust inputs according to whether Python changes them.
"""

from __future__ import annotations

import argparse
import contextlib
import difflib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path


def main() -> int:
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("paths", nargs="*", type=Path)
    options.add_argument("--replay", type=Path, help="Use paths from a corpus probe JSON report")
    options.add_argument("--stage", choices=("strength", "geps"), default="strength")
    options.add_argument("--per-function", action="store_true")
    options.add_argument("--rust-arg", action="append", default=[], help="Forward an extra binary argument; repeat and use --rust-arg=--flag for options")
    options.add_argument(
        "--ignore-local-names", action="store_true",
        help="Compare numbered local values/blocks, allowing passes to retain different debug names",
    )
    options.add_argument("--max-functions", type=int, metavar="N", help="check at most N definitions per file in per-function mode")
    options.add_argument("--sample-files", type=int, metavar="N", help="sample N evenly spaced files from the sorted input")
    options.add_argument("--max-bytes", type=int, metavar="N", help="skip files larger than N bytes before sampling")
    options.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    options.add_argument(
        "--rust-binary",
        type=Path,
        default=None,
    )
    args = options.parse_args()

    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.data_layout import DataLayout  # noqa: PLC0415
    from llvm_parse.parser import parse  # noqa: PLC0415
    from llvm_print.print import print_context, print_module  # noqa: PLC0415
    from isel.preparation import lower_geps  # noqa: PLC0415
    from x86.emit_data import DEFAULT_DATA_LAYOUT  # noqa: PLC0415
    from x86.policy import x86_policy  # noqa: PLC0415
    from x86.strength_reduction import x86_strength_reduce  # noqa: PLC0415

    def canonical(source: str, run_pass: bool, selected: str | None = None) -> str:
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source))
            if module is None:
                raise ValueError("Python parser returned no module")
            if run_pass:
                layout = DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT)
                for function in module.functions:
                    if function.basic_blocks and (selected is None or function.name == selected):
                        if args.stage == "geps":
                            lower_geps(function, layout, scalar_only=True)
                        else:
                            x86_strength_reduce(function, layout, x86_policy(function))
            if args.ignore_local_names:
                for function in module.functions:
                    for argument in function.arguments:
                        argument.name = None
                    for block in function:
                        block.name = None
                        for instruction in block:
                            instruction.name = None
            output = StringIO()
            print_module(print_context(output, module), module)
            return output.getvalue()

    def definitions(source: str) -> list[str]:
        with contextlib.redirect_stdout(StringIO()), contextlib.redirect_stderr(StringIO()):
            module = parse(StringIO(source))
            if module is None:
                raise ValueError("Python parser returned no module")
            return [function.name for function in module.functions if function.basic_blocks]

    if args.replay:
        files = [Path(row["path"]) for row in json.loads(args.replay.read_text())["results"]]
    else:
        if not args.paths:
            options.error("provide input paths or --replay")
        files = sorted(
            {file for path in args.paths for file in (path.rglob("*.ll") if path.is_dir() else [path])}
        )
    if args.max_bytes is not None:
        files = [file for file in files if file.stat().st_size <= args.max_bytes]
    if args.sample_files is not None and len(files) > args.sample_files:
        if args.sample_files < 1:
            options.error("--sample-files must be positive")
        if args.sample_files == 1:
            files = [files[0]]
        else:
            files = [files[i * (len(files) - 1) // (args.sample_files - 1)] for i in range(args.sample_files)]
    counts = {"matched": 0, "mismatched": 0, "rust_unsupported": 0, "unsupported_changed": 0, "unsupported_unchanged": 0, "rust_failed": 0, "python_unsupported": 0}
    checked = 0
    for path in files:
        try:
            source = path.read_text()
            before = canonical(source, False)
            cases = definitions(source) if args.per_function else [None]
            if args.max_functions is not None and args.per_function:
                cases = cases[: args.max_functions]
        except Exception as error:
            counts["python_unsupported"] += 1
            print(f"PYTHON ERROR {path}: {error}")
            continue
        for selected in cases:
            checked += 1
            label = f"{path}@{selected}" if selected is not None else str(path)
            try:
                expected = canonical(source, True, selected)
            except Exception as error:
                counts["python_unsupported"] += 1
                print(f"PYTHON ERROR {label}: {error}")
                continue
            binary = args.rust_binary or (Path(__file__).resolve().parent.parent / "target/debug/examples" / ("scalar_gep_preparation" if args.stage == "geps" else "x86_strength_reduce"))
            command = [str(binary), *args.rust_arg]
            if selected is not None:
                command += ["--function", selected]
            command.append(str(path))
            result = subprocess.run(command, capture_output=True, text=True, check=False)
            if result.returncode:
                if ("scalar GEP preparation is not supported" if args.stage == "geps" else "loop strength reduction is not ported yet") in result.stderr:
                    counts["rust_unsupported"] += 1
                    if expected == before:
                        counts["unsupported_unchanged"] += 1
                        print(f"UNSUPPORTED UNCHANGED {label}")
                    else:
                        counts["unsupported_changed"] += 1
                        print(f"UNSUPPORTED CHANGED {label}")
                else:
                    counts["rust_failed"] += 1
                    print(f"RUST ERROR {label}: {result.stderr.strip()}")
                continue
            try:
                actual = canonical(result.stdout, False)
            except Exception as error:
                counts["python_unsupported"] += 1
                print(f"PYTHON ERROR {label}: {error}")
                continue
            if expected == actual:
                counts["matched"] += 1
            else:
                counts["mismatched"] += 1
                print(f"MISMATCH {label} (Python changed={expected != before})")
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
    print(f"checked {checked} cases from {len(files)} files: " + ", ".join(f"{key}={value}" for key, value in counts.items()))
    return int(counts["mismatched"] > 0 or counts["rust_failed"] > 0)


if __name__ == "__main__":
    raise SystemExit(main())
