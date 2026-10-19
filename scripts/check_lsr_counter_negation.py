#!/usr/bin/env python3
"""Check the sign-projection, range-proof and native-provenance boundaries."""
import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module  # noqa: E402
from lsr_counter_negation import discharge_nonnegative_extensions, rebase_countdowns  # noqa: E402
from review_lsr_counter_negation import pair_graphs, retained  # noqa: E402

COUNTDOWN = """
define i8 @f(i8 noundef %start, ptr %out) {
entry: br label %loop
loop:
 %counter = phi i8 [%start, %entry], [%next, %loop]
 store i8 7, ptr %out
 %next = add i8 %counter, -1
 %test = icmp ne i8 %next, 0
 br i1 %test, label %loop, label %exit
exit: ret i8 0
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW

    module = parse_module(COUNTDOWN)
    assert len(rebase_countdowns(module, "f")) == 1
    links(module)
    assert rebase_countdowns(module, "f") == []
    positive = COUNTDOWN.replace("entry: br", "entry: %initial = sub i8 0, %start\n br").replace(
        "[%start, %entry]", "[%initial, %entry]").replace("%counter, -1", "%counter, 1")
    changes, _, promises = pair_graphs(parse_module(COUNTDOWN), parse_module(positive), "f")
    assert len(changes["python"]["counters"]) == 1 and not promises
    for step in (1, 8):
        module = parse_module(COUNTDOWN.replace("%counter, -1", f"%counter, -{step}"))
        assert rebase_countdowns(module, "f")[0]["step"] == step
        links(module)
    guards = [
        COUNTDOWN.replace("%next = add", "%next = add nsw"),
        COUNTDOWN.replace("%next = add", "%next = add nuw"),
        COUNTDOWN.replace("%test = icmp ne", "%test = icmp slt"),
        COUNTDOWN.replace("%next, 0", "%next, 1"),
        COUNTDOWN.replace("%test = icmp ne i8 %next", "%test = icmp ne i8 %counter"),
        COUNTDOWN.replace("store i8 7", "store i8 %counter"),
        COUNTDOWN.replace("exit: ret i8 0", "exit: ret i8 %next"),
        COUNTDOWN.replace("%counter, -1", "%counter, -128"),
        COUNTDOWN.replace("%counter, -1", "%counter, 1"),
        COUNTDOWN.replace("%next = add i8 %counter, -1", "%next = add i8 %counter, -1, !annotation !0") + '\n!0 = !{!"keep"}\n',
    ]
    for text in guards:
        assert rebase_countdowns(parse_module(text), "f") == []
    for text in [positive.replace("store i8 7", "store i8 8"),
                 positive.replace("%counter, 1", "%counter, 2"),
                 positive.replace("%initial = sub i8 0", "%initial = sub i8 1"),
                 positive.replace("%test = icmp ne i8 %next", "%test = icmp ne i8 %counter")]:
        try:
            pair_graphs(parse_module(COUNTDOWN), parse_module(text), "f")
        except ValueError:
            pass
        else:
            raise AssertionError("changed effect, update, origin or phase was accounted for")
    folded = COUNTDOWN.replace("entry: br", "entry: %sum = add i8 %start, 1\n br").replace(
        "[%start, %entry]", "[%sum, %entry]").replace("exit: ret i8 0", "exit: ret i8 %sum")
    module = parse_module(folded)
    assert rebase_countdowns(module, "f")[0]["folded_plain_start_add"]
    links(module)
    module = parse_module(folded.replace("%sum = add", "%sum = add nsw"))
    assert not rebase_countdowns(module, "f")[0]["folded_plain_start_add"]
    ranges = """
declare i32 @llvm.smax.i32(i32, i32)
define i64 @f(i1 %cond, i32 %x) {
entry: br i1 %cond, label %left, label %right
left: %bound = call i32 @llvm.smax.i32(i32 %x, i32 1)
 br label %merge
right: br label %merge
merge:
 %v = phi i32 [%bound, %left], [1000000, %right]
 %r = zext nneg i32 %v to i64
 ret i64 %r
}
"""
    assert len(discharge_nonnegative_extensions(parse_module(ranges), "f")) == 1
    for text in [ranges.replace("i32 1)", "i32 -1)"),
                 ranges.replace("[1000000, %right]", "[-1, %right]"),
                 ranges.replace("llvm.smax", "llvm.umax"),
                 ranges.replace("[1000000, %right]", "[undef, %right]")]:
        assert discharge_nonnegative_extensions(parse_module(text), "f") == []
    cyclic = """
define i64 @f(i1 %exit) {
entry: br label %loop
loop:
 %v = phi i32 [1, %entry], [%v, %loop]
 %r = zext nneg i32 %v to i64
 br i1 %exit, label %done, label %loop
done: ret i64 %r
}
"""
    assert discharge_nonnegative_extensions(parse_module(cyclic), "f") == []
    proof = dict.fromkeys(("original_instruction", "properties_unchanged", "inputs_unchanged",
                           "uses_equivalent", "dependencies_unchanged"), True)
    change = {"opcode": "Add", "python_flags": (0, None), "rust_flags": (FLAG_NSW | FLAG_NUW, None)}
    assert retained(change, proof)
    for field in proof:
        assert not retained(change, {**proof, field: False})
    assert not retained({**change, "opcode": "ZExt"}, proof)
    assert not retained({**change, "python_flags": (FLAG_NSW, None), "rust_flags": (0, None)}, proof)
    print("counter negation: sign/step/folding positives; 10 scope and 4 whole-graph controls; range and provenance guards pass")


if __name__ == "__main__":
    main()
