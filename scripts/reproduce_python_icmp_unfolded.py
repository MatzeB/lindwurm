#!/usr/bin/env python3
"""Reproduce PY-019 through Python's actual selected-formula rewrite helper."""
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


def main() -> None:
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
    from isel.lsr_formula import Formula, Registers, UseKind, legal_use
    from isel.strength_reduction import _Instance, Fixup, LSRUse, dominator_tree
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    source = (ROOT / "tests/fixtures/lsr_apply.ll").read_text()
    module = parse(StringIO(source))
    function = next(f for f in module.functions if f.name == "compare")
    loop = function_loops(function)[0]
    iv = next(i for i in loop.header if i.name == "iv")
    compare = next(i for i in loop.header if i.name == "test")
    manager = LoopRecurrences(function_loops(function))
    recurrences = manager.of(loop.header)
    register = recurrences.describe(iv)
    assert register is not None
    formula = Formula(base_offset=-5, scale=-1, scaled_reg=register, unfolded_offset=5)
    use = LSRUse(UseKind.ICMP_ZERO, None)
    fixup = Fixup(compare, iv, False, 42)
    use.push_fixup(fixup)
    policy = X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0)))
    assert legal_use(policy, use.min_offset, use.max_offset, use.kind, use.access, formula)
    fresh_count = 0

    def fresh(_name: str) -> str:
        nonlocal fresh_count
        fresh_count += 1
        return f"unfolded.test.{fresh_count}"

    scope = SimpleNamespace(loop=loop, recurrences=recurrences, registers=Registers(recurrences), expander=Expander(manager, dominator_tree(function), fresh))
    scope._formula_type = MethodType(_Instance._formula_type, scope)
    scope._expand_fixup = MethodType(_Instance._expand_fixup, scope)
    _Instance._rewrite(scope, use, fixup, formula, [])
    output = StringIO()
    print_module(print_context(output, module), module)
    # Formula + fixup = -iv - 5 + 5 + 42 = 42 - iv. It must compare equal
    # only at 42. The helper instead emits iv+5 == 37, true only at 32.
    def wrapper(expected32: bool, expected42: bool) -> str:
        return f"""
define i32 @main() {{
entry:
  %a = call i1 @compare(i8 32)
  %b = call i1 @compare(i8 42)
  %a_ok = icmp eq i1 %a, {str(expected32).lower()}
  %b_ok = icmp eq i1 %b, {str(expected42).lower()}
  %ok = and i1 %a_ok, %b_ok
  %status = select i1 %ok, i32 0, i32 1
  ret i32 %status
}}
"""
    with tempfile.TemporaryDirectory(prefix="llparse-icmp-unfolded-") as directory:
        path = Path(directory) / "case.ll"
        rewritten_expected = (False, True) if args.expect_fixed else (True, False)
        for body, expected in [(source, (False, True)), (output.getvalue(), rewritten_expected)]:
            path.write_text(body + wrapper(*expected))
            subprocess.run([str(args.opt), "-passes=verify", "-disable-output", str(path)], check=True)
            subprocess.run([str(args.opt.with_name("lli")), str(path)], check=True)
    if args.expect_fixed:
        print(f"PY-019 fixed: rewrite preserves iv==42; original/fixed truth tables checked with LLVM; reference {revision}")
        return
    print(f"PY-019: legal -iv-5+5+42 formula rewrites iv==42 as iv==32; both results confirmed with LLVM; reference {revision}")


if __name__ == "__main__":
    main()
