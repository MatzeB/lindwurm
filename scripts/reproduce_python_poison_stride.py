#!/usr/bin/env python3
"""Reproduce poison introduced by the actual Python strength-reduction pass."""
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
    parser.add_argument("--opt", type=Path)
    parser.add_argument("--expect-fixed", action="store_true")
    args = parser.parse_args()
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Add, Sub, Phi, Call
    from llvm_ir.data_layout import DataLayout
    from llvm_print.print import print_context, print_module
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    from x86.policy import x86_policy
    from x86.strength_reduction import x86_strength_reduce
    source = (Path(__file__).resolve().parent.parent / "tests/fixtures/lsr_poison_exit.ll").read_text()

    def first_argument(module):
        function = next(f for f in module.functions if f.name == "f")
        poison = object()

        def evaluate(value):
            if value is function.arguments[0]:
                return poison
            if isinstance(value, ConstantInt):
                return value.value
            if isinstance(value, Phi):
                incoming = value.operands
                return evaluate(next(incoming[n] for n in range(0, len(incoming), 2) if incoming[n + 1].name == "entry"))
            if isinstance(value, (Add, Sub)):
                left, right = map(evaluate, value.operands)
                if left is poison or right is poison:
                    return poison
                return (left + right if isinstance(value, Add) else left - right) % (1 << 64)
            raise AssertionError(type(value))

        call = next(i for b in function for i in b if isinstance(i, Call))
        assert any(a.name == "noundef" for a in call.argument_attributes[0])
        result = evaluate(call.operands[1])
        return "poison" if result is poison else result

    module = parse(StringIO(source))
    assert first_argument(module) == 0
    function = next(f for f in module.functions if f.name == "f")
    x86_strength_reduce(function, DataLayout(DEFAULT_DATA_LAYOUT), x86_policy(function))
    actual = first_argument(module)
    assert actual == (0 if args.expect_fixed else "poison"), actual
    output = StringIO()
    print_module(print_context(output, module), module)
    if args.opt:
        with tempfile.TemporaryDirectory(prefix="llparse-poison-stride-") as directory:
            for name, text in [("original", source), ("transformed", output.getvalue())]:
                path = Path(directory) / f"{name}.ll"
                path.write_text(text)
                subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    print(f"Python {revision}: first noundef call argument with poison stride: original=0, transformed={actual}")
    print("This is a first-iteration strict-poison dataflow check, not an LLVM runtime poison detector.")


if __name__ == "__main__":
    main()
