#!/usr/bin/env python3
"""Expose defined values lost to poison by congruent-IV replacement."""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile
from types import MethodType, SimpleNamespace


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--opt", type=Path)
    parser.add_argument("--expect-fixed", action="store_true")
    parser.add_argument(
        "--fixture", type=Path,
        default=Path(__file__).resolve().parent.parent / "tests/fixtures/recurrence_poison_lag.ll",
    )
    args = parser.parse_args()
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi, Add, Sub, ICmp, Return
    from llvm_ir.names import Namer
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from llvm_print.print import print_context, print_module
    from llvm_transform.lsr_expand import Expander
    from llvm_transform.strength_reduction import _Instance, dominator_tree
    source = args.fixture.read_text()
    module = parse(StringIO(source))

    def evaluate(module):
        function = next(f for f in module.functions if f.name == "poison_lag")
        loop = next(b for b in function if b.name == "loop")
        poison = object()
        values = {function.arguments[0]: poison}

        def get(value, environment):
            return value.value if isinstance(value, ConstantInt) else environment[value]

        entry = next(b for b in function if b.name == "entry")
        for instruction in entry:
            if isinstance(instruction, (Add, Sub)):
                a, b = (get(v, values) for v in instruction.operands)
                values[instruction] = poison if a is poison or b is poison else (
                    a + b if isinstance(instruction, Add) else a - b
                ) % (1 << instruction.type.bits)
        for iteration in range(2):
            current = dict(values)
            for instruction in loop:
                if isinstance(instruction, Phi):
                    pairs = list(zip(instruction.operands[::2], instruction.operands[1::2]))
                    value = next(v for v, b in pairs if b.name == ("entry" if iteration == 0 else "loop"))
                    current[instruction] = get(value, values)
            for instruction in loop:
                if isinstance(instruction, (Add, Sub)):
                    a, b = (get(v, current) for v in instruction.operands)
                    current[instruction] = poison if a is poison or b is poison else (a + b if isinstance(instruction, Add) else a - b) % (1 << instruction.type.bits)
                elif isinstance(instruction, ICmp):
                    a, b = (get(v, current) for v in instruction.operands)
                    assert a is not poison and b is not poison
                    assert (a == b) == (iteration == 1)
            values = current
        returned = next(i for b in function for i in b if isinstance(i, Return))
        result = get(returned.operands[0], values)
        return "poison" if result is poison else result

    assert evaluate(module) == 0
    function = next(f for f in module.functions if f.name == "poison_lag")
    (loop,) = function_loops(function)
    manager = LoopRecurrences(function_loops(function))
    scope = SimpleNamespace(loop=loop, latch=loop.header, recurrences=manager.of(loop.header),
                            expander=Expander(manager, dominator_tree(function), Namer(function)))
    scope._replace_congruent_increment = MethodType(_Instance._replace_congruent_increment, scope)
    _Instance._replace_congruent_phis(scope)
    result = evaluate(module)
    assert result == (0 if args.expect_fixed else "poison"), result
    output = StringIO()
    print_module(print_context(output, module), module)
    if args.opt:
        with tempfile.TemporaryDirectory(prefix="llparse-poison-lag-") as directory:
            for name, text in [("original", source), ("transformed", output.getvalue())]:
                path = Path(directory) / f"{name}.ll"
                path.write_text(text)
                subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    print(f"Python {revision}: actual congruent-PHI helper changes recovered return 0 into {result}")
    print("This checks strict poison propagation over two iterations, not an LLVM runtime poison detector or a full-pass selection claim.")


if __name__ == "__main__":
    main()
