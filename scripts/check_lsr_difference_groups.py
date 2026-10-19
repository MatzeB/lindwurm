#!/usr/bin/env python3
"""Check triage boundaries, particularly promise and operand associations."""

import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import classify_pair  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    source = """
define i32 @f(i1 %condition, i32 %a, i32 %b) {
entry:
 br i1 %condition, label %left, label %right
left:
 br label %merge
right:
 br label %merge
merge:
 %p = phi i32 [%a, %left], [%b, %right]
 %v = add i32 %p, 1
 ret i32 %v
}
"""
    def classify(other):
        return classify_pair(source, other, "f")

    order = classify(source.replace("[%a, %left], [%b, %right]", "[%b, %right], [%a, %left]"))
    assert order["group"] == "operand_order_only"
    assert order["review"] == "structurally_accounted"
    for flag in ("nsw", "nuw", "nuw nsw"):
        other = source.replace("add i32", f"add {flag} i32")
        for result in (classify(other), classify_pair(other, source, "f")):
            assert result["group"] == "promise_only_review"
            assert result["review"] == "open", "flag differences require a directional proof"
    mutations = [
        source.replace("[%a, %left], [%b, %right]", "[%b, %left], [%a, %right]"),
        source.replace("add i32", "sub i32"),
        source.replace("add i32 %p, 1", "add nsw i32 %p, 2"),
        source.replace("ret i32 %v", "ret i32 %p"),
    ]
    for mutation in mutations:
        result = classify(mutation)
        assert result["group"] not in ("operand_order_only", "promise_only_review")
        assert result["review"] == "open"
    dead = source.replace(" %v = add", " %dead = mul i32 %a, 2\n %v = add")
    assert classify(dead)["group"] == "formula_or_cleanup_review"
    phi = source.replace(" %v = add", " %q = phi i32 [%b, %left], [%a, %right]\n %v = add")
    assert classify(phi)["group"] == "counter_excess_review"
    assert classify_pair(phi, source, "f")["group"] == "counter_reduction_review"
    print("14 triage checks pass; changed associations, flags, constants and live uses remain open")
    from review_lsr_promises import changed_promises

    flagged = source.replace("add i32", "add nsw i32")
    assert len(changed_promises(source, flagged, "f")) == 1
    extra = "define i32 @g(i32 %a) {\nentry:\n %v = add i32 %a, 1\n ret i32 %v\n}\n"
    for a, b in [
        (source, flagged.replace("add nsw i32 %p, 1", "add nsw i32 %p, 2")),
        (source + extra, flagged + extra.replace("add i32", "add nsw i32")),
    ]:
        try:
            changed_promises(a, b, "f")
        except ValueError:
            pass
        else:
            raise AssertionError("promise review must reject changed computation or outside-function promises")
    print("3 promise-review scope checks pass")
    from review_lsr_promises import placed_changed_promises

    ordered = source.replace(" %v = add", " %dead = mul i32 %a, 2\n %v = add")
    moved = ordered.replace(" %dead = mul i32 %a, 2\n", "").replace(" ret i32", " %dead = mul i32 %a, 2\n ret i32").replace("add i32", "add nsw i32")
    changes = placed_changed_promises(ordered, moved, "f")
    assert len(changes) == 1 and changes[0]["opcode"] == "Add" and changes[0]["position"] == 1
    for a, b in [
        (ordered, moved.replace("add nsw i32 %p, 1", "add nsw i32 %p, 2")),
        (ordered + extra, moved + extra.replace("add i32", "add nsw i32")),
    ]:
        try:
            placed_changed_promises(a, b, "f")
        except ValueError:
            pass
        else:
            raise AssertionError("placement must not hide changed computations or outside promises")
    print("3 mixed promise/placement pairing checks pass")


if __name__ == "__main__":
    main()
