#!/usr/bin/env python3
"""Compare inline LLVM programs from Python's strength-reduction unit tests."""

from __future__ import annotations

import ast
import argparse
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--rust-binary", type=Path)
    parser.add_argument("--ignore-local-names", action="store_true")
    parser.add_argument("--classify-operand-order", action="store_true")
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--rust-roundtrip", type=Path)
    args = parser.parse_args()
    source = args.python_root / "test/unit/test_strength_reduction.py"
    tree = ast.parse(source.read_text())
    fixtures: dict[str, str] = {}
    for function in (node for node in tree.body if isinstance(node, ast.FunctionDef)):
        # Export direct literal assignments/call arguments. Strings inside
        # joins, f-strings or concatenations are only program fragments.
        programs = []
        for node in ast.walk(function):
            values = node.args if isinstance(node, ast.Call) else [node.value] if isinstance(node, (ast.Assign, ast.AnnAssign)) else []
            for value in values:
                if isinstance(value, ast.Constant) and isinstance(value.value, str) and "define " in value.value:
                    programs.append(value.value)
        if len(programs) == 1:
            fixtures[function.name] = programs[0]
    with tempfile.TemporaryDirectory(prefix="llparse-strength-sources-") as directory:
        root = Path(directory)
        for name, program in fixtures.items():
            (root / f"{name}.ll").write_text(program)
        print(f"extracted {len(fixtures)} inline LLVM programs", flush=True)
        result = subprocess.run(
            [
                sys.executable,
                str(Path(__file__).with_name("compare_x86_strength_reduce.py")),
                "--python-root",
                str(args.python_root),
                *(["--rust-binary", str(args.rust_binary)] if args.rust_binary else []),
                *(["--ignore-local-names"] if args.ignore_local_names else []),
                *(["--classify-operand-order"] if args.classify_operand_order else []),
                *(["--output-dir", str(args.output_dir)] if args.output_dir else []),
                *(["--rust-roundtrip", str(args.rust_roundtrip)] if args.rust_roundtrip else []),
                str(root),
            ],
            check=False,
        )
        return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
