#!/usr/bin/env python3
"""Check dead-code, stable-reuse and CFG projection boundaries."""
import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from lsr_cleanup_review import collapse_empty_forwarders, delete_unused_pure, share_dominating_integer_arithmetic, share_dominating_integer_casts, share_noundef_call_arithmetic, share_stable_pure  # noqa: E402


def links(module):
    values = set()
    for function in module.functions:
        for block in function:
            for inst in block:
                assert inst.parent is block
                values.add(inst)
                for index, operand in enumerate(inst.operands):
                    values.add(operand)
                    assert sum(use.user is inst and use.index == index for use in operand.uses) == 1
    for value in values:
        for use in value.uses:
            assert use.user.operands[use.index] is value


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    source = """
declare i32 @external(i32)
declare i32 @llvm.smax.i32(i32, i32)
define i32 @f(i32 noundef %a, ptr noundef %p) {
entry:
 %x = add i32 %a, 1
 %y = shl i32 %x, 2
 %m = call i32 @llvm.smax.i32(i32 %a, i32 1)
 %opaque = call i32 @external(i32 %a)
 %load = load volatile i32, ptr %p
 %divide = udiv i32 %a, 0
 ret i32 %a
}
"""
    module = parse_module(source)
    assert delete_unused_pure(module, "f") == {"Add": 1, "Call": 1, "Shl": 1}
    links(module)
    assert delete_unused_pure(module, "f") == {}
    # A result used by a return, general calls, memory and potentially trapping
    # operations cannot be erased by this diagnostic rule.
    live = parse_module(source.replace("ret i32 %a", "ret i32 %m"))
    assert delete_unused_pure(live, "f") == {"Add": 1, "Shl": 1}
    barrier = parse_module(source.replace("@llvm.smax.i32(i32 %a, i32 1)", "@llvm.smax.i32(i32 %a, i32 1) convergent"))
    assert delete_unused_pure(barrier, "f") == {"Add": 1, "Shl": 1}
    contract = parse_module(source.replace("@llvm.smax.i32(i32 %a, i32 1)", "@llvm.smax.i32(i32 noundef %a, i32 1)"))
    assert delete_unused_pure(contract, "f") == {"Add": 1, "Shl": 1}
    duplicate = """
define i32 @f(i32 noundef %a) {
entry:
 %x = add i32 %a, 1
 %y = add i32 %a, 1
 %r = add i32 %x, %y
 ret i32 %r
}
"""
    module = parse_module(duplicate)
    assert share_stable_pure(module, "f") == {"Add": 1}
    links(module)
    assert share_stable_pure(module, "f") == {}
    for text in [
        duplicate.replace("i32 noundef %a", "i32 %a"),
        duplicate.replace("%x = add", "%x = add nsw"),
        duplicate.replace("%y = add i32 %a, 1", "%y = add i32 %a, 2"),
        duplicate.replace("add i32 %a, 1", "add i32 undef, 1"),
        duplicate.replace("add i32 %a, 1", "add i32 poison, 1"),
    ]:
        assert share_stable_pure(parse_module(text), "f") == {}
    frozen = duplicate.replace(" %x = add", " %frozen = freeze i32 undef\n %x = add").replace("add i32 %a, 1", "add i32 %frozen, 1")
    assert share_stable_pure(parse_module(frozen), "f") == {"Add": 1}
    independent = frozen.replace(" %y = add", " %other = freeze i32 undef\n %y = add").replace("%y = add i32 %frozen", "%y = add i32 %other")
    assert share_stable_pure(parse_module(independent), "f") == {}
    call_phi = '''declare void @observe(i8)
define i8 @f(ptr %input, ptr %out, i1 %done) {
entry:
 %seed = load volatile i8, ptr %input
 br label %head
head:
 %i = phi i8 [%seed, %entry], [%b, %latch]
 call void @observe(i8 noundef %i)
 br i1 %done, label %exit, label %latch
latch:
 %a = add i8 %i, 1
 store i8 %a, ptr %out
 %b = add i8 %i, 1
 store i8 %b, ptr %out
 br label %head
exit: ret i8 %i
}
'''
    from lsr_cleanup_review import stable
    contracted = '''declare noundef i64 @opaque()
define i64 @f(ptr %out) {
 %x = call i64 @opaque()
 %y = call i64 @opaque()
 %unused = call i64 @opaque()
 %a = add i64 %x, 1
 store i64 %a, ptr %out
 %b = add i64 %x, 1
 %other = add i64 %y, 1
 %sum = add i64 %b, %other
 ret i64 %sum
}
'''
    for text in (contracted, contracted.replace('declare noundef', 'declare').replace('call i64', 'call noundef i64')):
        module = parse_module(text)
        calls = [i for f in module.functions for b in f for i in b if type(i).__name__ == 'Call']
        assert len(calls) == 3 and all(stable(c) for c in calls)
        assert share_stable_pure(module, 'f') == {'Add': 1}
        delete_unused_pure(module, 'f')
        assert all(c.parent is not None for c in calls)
        links(module)
    for text in (contracted.replace('declare noundef', 'declare'),
                 contracted.replace('declare noundef i64 @opaque()', 'declare i64 @opaque() "noundef"'),
                 contracted.replace('declare noundef i64 @opaque()', 'declare i64 @opaque(i64 noundef)').replace('call i64 @opaque()', 'call i64 @opaque(i64 1)')):
        module = parse_module(text)
        calls = [i for f in module.functions for b in f for i in b if type(i).__name__ == 'Call']
        assert all(not stable(c) for c in calls)
        assert share_stable_pure(module, 'f') == {}
        links(module)
    module = parse_module(call_phi)
    phi = next(i for f in module.functions for b in f for i in b if i.name == 'i')
    assert not stable(phi)  # A load initializer never becomes globally stable.
    assert share_noundef_call_arithmetic(module, 'f')['shared'] == {'Add': 1}
    links(module)
    assert not stable(phi)
    assert share_noundef_call_arithmetic(module, 'f')['shared'] == {}
    for text in [
        call_phi.replace('i8 noundef %i', 'i8 %i'),
        call_phi.replace('@observe(i8 noundef %i)', '@observe(i8 noundef %seed)'),
        call_phi.replace('@observe(i8 noundef %i)', '@observe(i8 noundef %i) returns_twice'),
        call_phi.replace('add i8 %i, 1', 'add nsw i8 %i, 1'),
        call_phi.replace('%b = add i8 %i, 1', '%b = add i8 %i, 2'),
        call_phi.replace('add i8 %i, 1', 'add i8 undef, 1'),
        call_phi.replace('add i8 %i, 1', 'add i8 poison, 1'),
        call_phi.replace(
            'latch:\n', 'bridge: br label %latch\nlatch:\n').replace(
                'br i1 %done, label %exit, label %latch', 'br i1 %done, label %bridge, label %latch'),
        call_phi.replace(' %b = add i8 %i, 1', ' %b = add i8 %i, 1, !annotation !0') + '\n!0 = !{!"keep"}\n',
    ]:
        guarded = parse_module(text)
        assert share_noundef_call_arithmetic(guarded, 'f')['shared'] == {}
        links(guarded)
    stack = '''target datalayout = "e-p:64:64:64:64"
define ptr @f(i64 %size) {
entry:
 %a = alloca [12 x double], align 16
 %b = alloca [12 x double], align 16
 %dynamic = alloca i8, i64 %size
 %zero = alloca i8, i64 0
 %p = getelementptr i8, ptr %a, i64 24
 %q = getelementptr i8, ptr %a, i64 24
 %other = getelementptr i8, ptr %b, i64 24
 ret ptr %q
}
'''
    module = parse_module(stack)
    values = {i.name: i for f in module.functions for b in f for i in b}
    assert stable(values['a']) and stable(values['b']) and stable(values['zero'])
    assert not stable(values['dynamic'])
    assert share_stable_pure(module, 'f') == {'GetElementPtr': 1}
    assert values['a'].parent is not None and values['b'].parent is not None
    assert values['other'].operands[0] is values['b']
    assert delete_unused_pure(module, 'f') == {'GetElementPtr': 1}
    assert all(values[n].parent is not None for n in ('a', 'b', 'zero', 'dynamic'))
    links(module)
    for keyword, allocated in (('inalloca', 'i8'), ('swifterror', 'ptr')):
        text = f'define void @f() {{\nentry: %a = alloca {keyword} {allocated}\n ret void\n}}\n'
        guarded = parse_module(text)
        assert not stable(next(i for f in guarded.functions for b in f for i in b if i.name == 'a'))
    casts = """
define i64 @f(i8 noundef %seed, i1 %cond, ptr %out) {
entry:
 %first = sext i8 %seed to i64
 store i64 %first, ptr %out
 br i1 %cond, label %left, label %right
left:
 %second = sext i8 %seed to i64
 ret i64 %second
right:
 %third = sext i8 %seed to i64
 ret i64 %third
}
"""
    module = parse_module(casts)
    assert share_dominating_integer_casts(module, "f") == {"SExt": 2}
    links(module)
    assert share_dominating_integer_casts(module, "f") == {}
    for text in [casts.replace("i8 noundef %seed", "i8 %seed"),
                 casts.replace("%first = sext", "%first = zext"),
                 casts.replace("%first = sext i8 %seed to i64", '%first = sext i8 %seed to i64, !annotation !0') + '\n!0 = !{!"keep"}\n',
                 casts.replace("%first = sext i8 %seed to i64", "%first = zext nneg i8 %seed to i64").replace("%second = sext", "%second = zext").replace("%third = sext", "%third = zext")]:
        assert share_dominating_integer_casts(parse_module(text), "f") == {}
    sibling = casts.replace(" %first = sext i8 %seed to i64\n store i64 %first, ptr %out\n", "").replace(
        "left:\n", "left:\n %first = sext i8 %seed to i64\n store i64 %first, ptr %out\n")
    module = parse_module(sibling)
    assert share_dominating_integer_casts(module, "f") == {"SExt": 1}
    # The right sibling keeps its independent cast; the left one is shared.
    assert any(type(i).__name__ == "SExt" for f in module.functions for b in f if b.name == "right" for i in b)
    links(module)
    arithmetic = """
define i8 @f(i8 noundef %seed, i1 %cond) {
entry: br label %setup
left:
 %second = add i8 %seed, -1
 ret i8 %second
right:
 %third = add i8 %seed, -1
 ret i8 %third
setup:
 %first = add i8 %seed, 255
 br i1 %cond, label %left, label %right
}
"""
    # Dominators can follow their children in layout. Literals match by bits;
    # every supported opcode preserves the original available Value identity.
    for opcode, name in [('add', 'Add'), ('sub', 'Sub'), ('mul', 'Mul'),
                         ('shl', 'Shl'), ('lshr', 'LShr'), ('udiv', 'UDiv')]:
        text = arithmetic.replace(' = add ', f' = {opcode} ')
        module = parse_module(text)
        first = next(i for f in module.functions for b in f for i in b if i.name == 'first')
        assert share_dominating_integer_arithmetic(module, 'f') == {name: 2}
        assert all(i.operands[0] is first for f in module.functions for b in f
                   for i in b if type(i).__name__ == 'Ret')
        links(module)
        assert share_dominating_integer_arithmetic(module, 'f') == {}
    for text in [
        arithmetic.replace('i8 noundef %seed', 'i8 %seed'),
        arithmetic.replace('%first = add', '%first = sub'),
        arithmetic.replace('%first = add', '%first = add nsw'),
        arithmetic.replace('%first = add', '%first = add nuw'),
        arithmetic.replace('%seed, 255', '%seed, 254'),
        arithmetic.replace('%seed, 255', '%seed, 255, !annotation !0') + '\n!0 = !{!"keep"}\n',
        arithmetic.replace(' %first = add i8 %seed, 255\n', ''),
        arithmetic.replace('entry: br', 'entry: %a = freeze i8 undef\n %b = freeze i8 undef\n br')
        .replace('%first = add i8 %seed', '%first = add i8 %a')
        .replace('%second = add i8 %seed', '%second = add i8 %b'),
    ]:
        guarded = parse_module(text)
        assert share_dominating_integer_arithmetic(guarded, 'f') == {}
        links(guarded)
    common_choice = arithmetic.replace('entry: br', 'entry: %frozen = freeze i8 undef\n br').replace(
        'add i8 %seed', 'add i8 %frozen')
    module = parse_module(common_choice)
    assert share_dominating_integer_arithmetic(module, 'f') == {'Add': 2}
    links(module)
    forward = """
define i32 @f(i1 %cond, i32 %a, i32 %b) {
entry: br i1 %cond, label %edge, label %other
edge: br label %merge
other: br label %merge
merge:
 %v = phi i32 [%a, %edge], [%b, %other]
 ret i32 %v
}
"""
    module = parse_module(forward)
    assert collapse_empty_forwarders(module, "f") == 1
    links(module)
    assert collapse_empty_forwarders(module, "f") == 0
    # The other forwarding edge is retained to preserve parallel-edge PHIs.
    for text in [
        forward.replace("edge: br", "edge: %unused = add i32 %a, 1\n br"),
        forward.replace("edge: br label %merge", "edge: br label %merge, !llvm.loop !0") + "\n!0 = distinct !{!0}\n",
        forward.replace("label %other\nedge", "label %merge\nedge").replace("other: br label %merge\n", "").replace("[%b, %other]", "[%b, %entry]"),
    ]:
        protected = parse_module(text)
        collapse_empty_forwarders(protected, "f")
        assert any(block.name == "edge" for function in protected.functions for block in function)
        links(protected)
    switch = """
define i32 @f(i32 %a) {
entry: switch i32 %a, label %exit [i32 0, label %edge\n i32 1, label %edge]
edge: br label %exit
exit: ret i32 0
}
"""
    module = parse_module(switch)
    assert collapse_empty_forwarders(module, "f") == 1
    links(module)
    print("cleanup review: dead/live/barrier, stable/undef/freeze/flags, dominating arithmetic/casts, CFG/PHI/parallel edges and reciprocal uses pass")


if __name__ == "__main__":
    main()
