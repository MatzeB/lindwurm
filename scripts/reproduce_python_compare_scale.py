#!/usr/bin/env python3
"""Reproduce PY-020 using actual Python compare generation and rewrite helpers."""
from __future__ import annotations
import argparse
from io import StringIO
from pathlib import Path
import subprocess
import sys
import tempfile
from types import MethodType, SimpleNamespace
sys.dont_write_bytecode = True
from compare_lsr_expansion import HISTORICAL_REFERENCE as REFERENCE, ROOT


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path)
    parser.add_argument("--opt", type=Path, required=True)
    parser.add_argument("--expect-fixed", action="store_true", help="check the fix at af583f58 instead of reproducing the old bug")
    args = parser.parse_args()
    if args.python_root is None:
        historical = Path.home() / "dev/llparse_reference_25e56113"
        args.python_root = historical if not args.expect_fixed and historical.exists() else Path(__file__).resolve().parent.parent / "python"
    revision = subprocess.check_output(["git", "-C", str(args.python_root), "rev-parse", "HEAD"], text=True).strip()
    expected_revision = "af583f584cd339bab94fe36ddfd19d3b73b85670" if args.expect_fixed else REFERENCE
    assert revision == expected_revision, revision
    sys.path.insert(0, str(args.python_root))
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import LoopRecurrences
    from isel.lsr_expand import Expander
    from isel.lsr_formula import Formula, Registers, UseKind
    from isel.strength_reduction import _Instance, _RegUses, Fixup, LSRUse, dominator_tree
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    source = (ROOT / "tests/fixtures/lsr_compare_scales.ll").read_text()
    module = parse(StringIO(source))
    function = next(f for f in module.functions if f.name == "collapse")
    loop = function_loops(function)[0]
    iv = next(i for i in loop.header if i.name == "iv")
    compare = next(i for i in loop.header if i.name == "test")
    manager = LoopRecurrences(function_loops(function))
    recurrences = manager.of(loop.header)
    registers = Registers(recurrences)
    original = recurrences.describe(iv)
    assert original is not None and original.step.constant == 64
    use = LSRUse(UseKind.ICMP_ZERO, None)
    fixup = Fixup(compare, iv, False, 0)
    use.push_fixup(fixup)
    policy = X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0)))
    serial = 0

    def fresh(_name):
        nonlocal serial
        serial += 1
        return f"scale.test.{serial}"

    scope = SimpleNamespace(loop=loop, recurrences=recurrences, registers=registers,
                            factors={4: None}, policy=policy, reg_uses=_RegUses(),
                            expander=Expander(manager, dominator_tree(function), fresh))
    methods = ["_divisible", "_fits_over_loop", "_scalable_compare", "_insert_formula", "_count_registers", "_formula_type", "_expand_fixup"]
    if args.expect_fixed:
        methods += ["_loop_range", "_scaled_sum_fits"]
    for name in methods:
        setattr(scope, name, MethodType(getattr(_Instance, name), scope))
    # Exercise actual generation, legality and register-use accounting; the old
    # generator accepts the collapsed candidate, while the fixed one declines.
    _Instance._generate_icmp_zero_scales(scope, use, 0, Formula(has_base_reg=True, base_regs=[original]))
    if args.expect_fixed:
        assert not use.formulae, use.formulae
        assert scope._scalable_compare(original, 4) is None
    else:
        assert len(use.formulae) == 1
        scaled = use.formulae[0].base_regs[0]
        assert registers.is_zero(scaled), scaled
        _Instance._rewrite(scope, use, fixup, use.formulae[0], [])
    output = StringIO()
    print_module(print_context(output, module), module)

    def wrapper(expectations):
        text = "\ndefine i32 @main() {\nentry:\n"
        for i, expected in enumerate(expectations):
            text += f" %v{i} = call i1 @collapse(i8 {i+1})\n %ok{i} = icmp eq i1 %v{i}, {str(expected).lower()}\n"
            text += f" %all{i} = and i1 {'true' if i == 0 else '%all'+str(i-1)}, %ok{i}\n"
        return text + " %status = select i1 %all4, i32 0, i32 1\n ret i32 %status\n}\n"

    with tempfile.TemporaryDirectory(prefix="llparse-compare-scale-") as directory:
        path = Path(directory) / "case.ll"
        original_expected = [True, False, False, False, True]
        rewritten_expected = original_expected if args.expect_fixed else [True]*5
        for body, expected in [(source, original_expected), (output.getvalue(), rewritten_expected)]:
            path.write_text(body + wrapper(expected))
            subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
            subprocess.run([str(args.opt.with_name("lli")), str(path)], check=True)
    if args.expect_fixed:
        print(f"PY-020 fixed: actual generator rejects collapsed product; original truth table preserved; 10 LLVM execution checks; reference {revision}")
        return
    print(f"PY-020: actual compare generator accepts 4 * i8 {{0,+,64}} = zero; actual rewrite changes collapse(2) from false to true; 10 LLVM execution checks; reference {revision}")


if __name__ == "__main__":
    main()
