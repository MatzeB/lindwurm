#!/usr/bin/env python3
"""Expose PHI expansion using an invoke result before the invoke executes."""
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
    parser.add_argument("--prepare-edge", action="store_true", help="Explicitly split the normal edge before invoking the actual rewrite helper")
    args = parser.parse_args()
    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences, Expression, Extended
    from llvm_ir.instructions import Instruction
    from llvm_ir.types import IntegerType
    from llvm_ir.names import Namer
    from llvm_print.print import print_context, print_module
    from llvm_transform.lsr_expand import Expander
    from llvm_transform.lsr_formula import Registers, Formula, UseKind
    from llvm_transform.strength_reduction import _Instance, Fixup, LSRUse, dominator_tree

    source = (Path(__file__).resolve().parent.parent / "tests/fixtures/lsr_invoke_phi_edge.ll").read_text()
    module = parse(StringIO(source))
    function = module.symbols["f"]
    (loop,) = function_loops(function)
    manager = LoopRecurrences([loop])
    recurrences = manager.of(loop.header)
    value = next(i for b in function for i in b if i.name == "value")
    phi = next(i for b in function for i in b if i.name == "result")
    fresh_name = Namer(function)
    scope = SimpleNamespace(
        loop=loop, recurrences=recurrences, registers=Registers(recurrences),
        expander=Expander(manager, dominator_tree(function), fresh_name), fresh_name=fresh_name,
    )
    for name in ["_formula_type", "_expand_fixup", "_split_edge"]:
        setattr(scope, name, MethodType(getattr(_Instance, name), scope))
    if args.prepare_edge:
        _Instance._split_edge(scope, value.parent, phi.parent)
    # Truncation of this widened register is exactly the original i32 value.
    wide = Expression(IntegerType(64), recurrences.linear(64, 0, [(Extended(value, False, 64), 1)]),
                      recurrences.linear(64))
    _Instance._rewrite_phi(scope, LSRUse(UseKind.BASIC, None), Fixup(phi, value, False),
                           Formula(base_regs=[wide], has_base_reg=True))
    bad = any(isinstance(use.user, Instruction) and use.user.parent is value.parent
              and value.parent.instructions.index(use.user) < value.parent.instructions.index(value)
              for use in value.uses)
    expected_fixed = args.expect_fixed or args.prepare_edge
    assert bad != expected_fixed, (bad, expected_fixed)
    output = StringIO()
    print_module(print_context(output, module), module)
    if args.opt:
        with tempfile.TemporaryDirectory(prefix="llparse-invoke-phi-") as directory:
            original = Path(directory) / "original.ll"
            transformed = Path(directory) / "transformed.ll"
            original.write_text(source)
            transformed.write_text(output.getvalue())
            subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(original)], check=True)
            result = subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(transformed)], capture_output=True, text=True)
            assert (result.returncode == 0) == expected_fixed, result.stderr
            if not expected_fixed:
                assert "does not dominate all uses" in result.stderr, result.stderr
                print(result.stderr.strip())
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    print(f"Python {revision}: actual PHI rewrite {'preserves result availability' if expected_fixed else 'emits an invoke-result use before its definition'}")
    print("This checks an equivalent selected formula through the actual helpers, not full-pass formula selection.")


if __name__ == "__main__":
    main()
