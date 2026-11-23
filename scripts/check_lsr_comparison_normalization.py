#!/usr/bin/env python3
"""Check the narrow operand-order classifier, including false-positive guards."""
from __future__ import annotations

import argparse
from io import StringIO
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from compare_x86_strength_reduce import normalize_operand_order


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_parse.parser import parse
    from llvm_print.print import print_context, print_module

    source = """
define i1 @f(i1 %cond, i64 %a, i64 %b) {
entry:
 br i1 %cond, label %left, label %right
left:
 br label %merge
right:
 br label %merge
merge:
 %p = phi i64 [%a, %left], [%b, %right]
 %x = add i64 %a, 1
 %y = add i64 %b, 2
 %test = icmp eq i64 %p, %a
 ret i1 %test
}
"""

    def canonical(text):
        module = parse(StringIO(text))
        assert module is not None
        normalize_operand_order(module)
        # Check use indices as well as printer output after reordering.
        for function in module.functions:
            users = [inst for block in function for inst in block]
            values = set(function.arguments) | set(function) | set(users)
            values.update(operand for inst in users for operand in inst.operands)
            for inst in users:
                for index, operand in enumerate(inst.operands):
                    assert sum(use.user is inst and use.index == index for use in operand.uses) == 1
            for value in values:
                for use in value.uses:
                    assert use.user.operands[use.index] is value
        out = StringIO()
        print_module(print_context(out, module), module)
        first = out.getvalue()
        normalize_operand_order(module)
        out = StringIO()
        print_module(print_context(out, module), module)
        assert first == out.getvalue(), "normalization must be idempotent"
        return first

    positives = negatives = 0
    for pred in ["eq", "ne"]:
        original = source.replace("icmp eq", f"icmp {pred}")
        expected = canonical(original)
        for reverse_phi in [False, True]:
            for reverse_cmp in [False, True]:
                other = original
                if reverse_phi:
                    other = other.replace("[%a, %left], [%b, %right]", "[%b, %right], [%a, %left]")
                if reverse_cmp:
                    other = other.replace(f"icmp {pred} i64 %p, %a", f"icmp {pred} i64 %a, %p")
                assert canonical(other) == expected
                positives += 1
    expected = canonical(source)
    mutations = [
        source.replace("[%a, %left], [%b, %right]", "[%b, %left], [%a, %right]"),
        source.replace("icmp eq", "icmp ne"),
        source.replace("add i64 %a", "sub i64 %a"),
        source.replace("add i64 %a", "add nsw i64 %a"),
        source.replace(" %x = add i64 %a, 1\n %y = add i64 %b, 2", " %y = add i64 %b, 2\n %x = add i64 %a, 1"),
    ]
    for mutation in mutations:
        assert canonical(mutation) != expected
        negatives += 1
    ordered = source.replace("icmp eq", "icmp ult")
    assert canonical(ordered) != canonical(ordered.replace("icmp ult i64 %p, %a", "icmp ult i64 %a, %p"))
    negatives += 1
    print(f"operand-order classifier: {positives} equivalent permutations, {negatives} distinct graphs; use indices and idempotence pass")


if __name__ == "__main__":
    main()
