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
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    args = parser.parse_args()
    source = args.python_root / "test/unit/test_strength_reduction.py"
    tree = ast.parse(source.read_text())
    fixtures: dict[str, str] = {}
    for function in (node for node in tree.body if isinstance(node, ast.FunctionDef)):
        programs = [
            node.value
            for node in ast.walk(function)
            if isinstance(node, ast.Constant)
            and isinstance(node.value, str)
            and "define " in node.value
        ]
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
                str(root),
            ],
            check=False,
        )
        return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
