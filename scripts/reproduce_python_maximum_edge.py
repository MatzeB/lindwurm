#!/usr/bin/env python3
"""Run the Python full pass on an equality edge that continues the loop."""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--opt", type=Path, required=True)
    parser.add_argument("--expect-fixed", action="store_true")
    args = parser.parse_args()
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_ir.data_layout import DataLayout
    from llvm_print.print import print_context, print_module
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from x86.policy import x86_policy
    from x86.strength_reduction import x86_strength_reduce
    source = (Path(__file__).resolve().parent.parent / "tests/fixtures/lsr_maximum_bounds.ll").read_text()
    module = parse(StringIO(source))
    function = next(f for f in module.functions if f.name == "wrong_edge")
    x86_strength_reduce(function, DataLayout(DEFAULT_DATA_LAYOUT), x86_policy(function))
    output = StringIO()
    print_module(print_context(output, module), module)
    runner = "\ndefine i32 @main() {\n %value = call i8 @wrong_edge(i8 1)\n %wide = zext i8 %value to i32\n ret i32 %wide\n}\n"
    results = []
    with tempfile.TemporaryDirectory(prefix="llparse-maximum-edge-") as directory:
        for name, text in [("original", source), ("transformed", output.getvalue())]:
            path = Path(directory) / f"{name}.ll"
            path.write_text(text + runner)
            subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
            result = subprocess.run([str(args.opt.with_name("lli")), str(path)], capture_output=True, text=True, timeout=30)
            assert not result.stderr, result.stderr
            results.append(result.returncode)
    assert results == [1, 1 if args.expect_fixed else 192], results
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    print(f"Python {revision}: LLVM-verified full-pass outputs as i8 bit patterns: original={results[0]}, transformed={results[1]}")
    print("192 is signed i8 -64. The source equality edge continues; only the inequality edge exits.")


if __name__ == "__main__":
    main()
