#!/usr/bin/env python3
"""Exercise the pure-placement graph matcher and its false-positive guards."""

import argparse
from itertools import permutations
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from lsr_graph_order import equal_under_pure_placement  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    source = """
declare void @observe(i32)
define i32 @f(ptr %p, ptr %q, i32 %a, i32 %b) {
entry:
 %x = add nsw i32 %a, 1
 %l = load volatile i32, ptr %p
 %y = mul i32 %b, 2
 call void @observe(i32 %l)
 %m = load i32, ptr %q
 %z = add i32 %x, %y
 ret i32 %z
}
"""
    def matches(other, base=source):
        return equal_under_pure_placement(parse_module(base), parse_module(other))

    positives = [
        source,
        source.replace(" %x = add nsw i32 %a, 1\n", "").replace(" %z = add", " %x = add nsw i32 %a, 1\n %z = add"),
        source.replace(" %y = mul i32 %b, 2\n", "").replace(" %x = add", " %y = mul i32 %b, 2\n %x = add"),
        source.replace("%x", "%renamed_x").replace("%y", "%renamed_y"),
    ]
    for other in positives:
        assert matches(other)
    negatives = [
        source.replace("add nsw", "add"),
        source.replace("add nsw", "add nuw nsw"),
        source.replace("mul i32 %b, 2", "mul i32 %b, 3"),
        source.replace("ret i32 %z", "ret i32 %x"),
        source.replace("load volatile", "load"),
        source.replace("ptr %p\n", "ptr %q\n", 1),
        source.replace("call void @observe(i32 %l)", "call void @observe(i32 %x)"),
        source.replace(" %m = load i32, ptr %q\n", "").replace(" %l = load", " %m = load i32, ptr %q\n %l = load"),
        source.replace(" call void @observe(i32 %l)\n", "").replace(" %z = add", " call void @observe(i32 %l)\n %z = add"),
    ]
    for other in negatives:
        assert not matches(other)
    # Moving a potentially trapping divide across a call must stay visible.
    division = source.replace(" %y = mul i32 %b, 2", " %y = udiv i32 %b, %a")
    moved = division.replace(" %y = udiv i32 %b, %a\n", "").replace(
        " %m = load", " %y = udiv i32 %b, %a\n %m = load")
    assert not matches(moved, division)
    # Keep a duplicated pure operation's identity and sharing observable.
    duplicate = source.replace(" %z = add", " %xx = add nsw i32 %a, 1\n %z = add")
    assert not matches(duplicate)
    print(f"graph placement: {len(positives)} equivalent graphs, {len(negatives) + 2} distinct/unsafe changes rejected")
    layout = """
declare void @observe(i32)
define i32 @f(i1 %c, ptr %p, ptr %q, i32 %a, i32 %b) {
entry:
 br i1 %c, label %left, label %right
left:
 call void @observe(i32 %a)
 br label %merge
right:
 call void @observe(i32 %b)
 br label %merge
merge:
 %i = phi i32 [%a, %left], [%b, %right]
 %v = phi ptr [%p, %left], [%q, %right]
 %l = load i32, ptr %v
 %r = add i32 %i, %l
 ret i32 %r
}
"""
    def layout_matches(other):
        return equal_under_pure_placement(parse_module(layout), parse_module(other), allow_layout=True)

    left = "left:\n call void @observe(i32 %a)\n br label %merge\n"
    right = "right:\n call void @observe(i32 %b)\n br label %merge\n"
    reordered = layout.replace(left + right, right + left)
    reordered_phis = reordered.replace(
        " %i = phi i32 [%a, %left], [%b, %right]\n %v = phi ptr [%p, %left], [%q, %right]",
        " %v = phi ptr [%p, %left], [%q, %right]\n %i = phi i32 [%a, %left], [%b, %right]",
    )
    for other in (layout, reordered, reordered_phis):
        assert layout_matches(other)
    for other in (
        reordered_phis.replace("[%p, %left], [%q, %right]", "[%q, %left], [%p, %right]"),
        reordered_phis.replace("[%a, %left], [%b, %right]", "[%b, %left], [%a, %right]"),
        reordered.replace("br i1 %c, label %left, label %right", "br i1 %c, label %right, label %left"),
        reordered.replace("call void @observe(i32 %a)", "call void @observe(i32 %b)"),
        reordered.replace("load i32", "load volatile i32"),
    ):
        assert not layout_matches(other)
    print("graph layout: 3 equivalent graphs; 5 changed PHI/branch/effect/property associations rejected")
    cyclic = '''declare void @observe(i32)
define i32 @f(i32 %n) {
entry: br label %loop
loop:
 %a = phi i32 [0, %entry], [%an, %loop]
 %b = phi i32 [0, %entry], [%bn, %loop]
 %i = phi i32 [0, %entry], [%in, %loop]
 %an = add i32 %a, 3
 %bn = sub i32 %b, 7
 %in = add i32 %i, 1
 %sum = xor i32 %a, %b
 call void @observe(i32 %sum)
 %done = icmp eq i32 %in, %n
 br i1 %done, label %exit, label %loop
exit: ret i32 %sum
}
'''
    lines = [line + '\n' for line in cyclic.splitlines() if ' = phi ' in line]
    for order in permutations(lines):
        other = cyclic.replace(''.join(lines), ''.join(order))
        for reversed_edges in (False, True):
            candidate = other
            if reversed_edges:
                for name in ('a', 'b', 'i'):
                    update = {'a': 'an', 'b': 'bn', 'i': 'in'}[name]
                    candidate = candidate.replace(f'[0, %entry], [%{update}, %loop]', f'[%{update}, %loop], [0, %entry]')
            assert equal_under_pure_placement(parse_module(cyclic), parse_module(candidate), allow_layout=True)
    for other in (
        cyclic.replace('[%an, %loop]', '[%bn, %loop]'),
        cyclic.replace('%a = phi i32 [0,', '%a = phi i32 [1,'),
        cyclic.replace('add i32 %a, 3', 'add nsw i32 %a, 3'),
        cyclic.replace('sub i32 %b, 7', 'sub i32 %b, 8'),
        cyclic.replace('call void @observe(i32 %sum)', 'call void @observe(i32 %a)'),
        cyclic.replace('ret i32 %sum', 'ret i32 %i'),
        cyclic.replace('label %exit, label %loop', 'label %loop, label %exit'),
        cyclic.replace('[%an, %loop]\n', '[%an, %loop], !annotation !0\n') + '\n!0 = !{!"keep"}\n',
    ):
        assert not equal_under_pure_placement(parse_module(cyclic), parse_module(other), allow_layout=True)
    frozen = cyclic.replace('entry: br', 'entry:\n %x = freeze i32 undef\n %y = freeze i32 undef\n br').replace(
        '%a = phi i32 [0,', '%a = phi i32 [%x,').replace('%b = phi i32 [0,', '%b = phi i32 [%y,')
    collapsed = frozen.replace('%b = phi i32 [%y,', '%b = phi i32 [%x,')
    assert not equal_under_pure_placement(parse_module(frozen), parse_module(collapsed), allow_layout=True)
    print('PHI roles: 12 reordered cyclic graphs; 9 changed values/edges/properties/effects/choices rejected')
    for predicate in ('eq', 'ne'):
        symmetric = cyclic.replace('icmp eq', 'icmp ' + predicate)
        swapped = symmetric.replace(f'icmp {predicate} i32 %in, %n', f'icmp {predicate} i32 %n, %in')
        assert equal_under_pure_placement(parse_module(symmetric), parse_module(swapped), allow_layout=True)
        promised = symmetric.replace('icmp ' + predicate, 'icmp samesign ' + predicate)
        promised_swapped = swapped.replace('icmp ' + predicate, 'icmp samesign ' + predicate)
        assert equal_under_pure_placement(parse_module(promised), parse_module(promised_swapped), allow_layout=True)
        assert not equal_under_pure_placement(parse_module(symmetric), parse_module(promised_swapped), allow_layout=True)
    ordered = cyclic.replace('icmp eq', 'icmp ult')
    assert not equal_under_pure_placement(parse_module(ordered), parse_module(
        ordered.replace('icmp ult i32 %in, %n', 'icmp ult i32 %n, %in')), allow_layout=True)
    print('ready comparisons: EQ/NE swaps pair with unchanged flags; ordered swaps and changed samesign promises are rejected')


if __name__ == "__main__":
    main()
