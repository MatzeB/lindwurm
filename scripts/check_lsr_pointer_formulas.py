#!/usr/bin/env python3
"""Check boundaries of the two diagnostic pointer-formula projections."""
import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from lsr_pointer_formulas import commute_constant_byte_offsets, rebase_load_pointer_counters  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    offset = """
target datalayout = "e-p:64:64:64:64"
define i8 @f(ptr %base, i64 %i) {
entry:
 %p = getelementptr i8, ptr %base, i64 1
 %q = getelementptr i8, ptr %p, i64 %i
 %v = load i8, ptr %q
 ret i8 %v
}
"""
    def commute(source):
        return commute_constant_byte_offsets(parse_module(source), "f")
    assert commute(offset) == 1
    offset_negatives = [
        offset.replace("getelementptr i8", "getelementptr inbounds i8", 1),
        offset.replace("getelementptr i8", "getelementptr nuw i8", 1),
        offset.replace("i64 %i", "i32 %i").replace("i64 1", "i32 1"),
        offset.replace("e-p:64:64:64:64", "e-p:64:64:64:32"),
        offset.replace(" %v = load", " %extra = load i8, ptr %p\n %v = load"),
        offset.replace("getelementptr i8", "getelementptr i16"),
        offset.replace("e-p:64:64:64:64", "e-p:64:64:64:64-p1:64:64:64:64-ni:1").replace("ptr %", "ptr addrspace(1) %"),
    ]
    for other in offset_negatives:
        assert commute(other) == 0
    phase = """
target datalayout = "e-p:64:64:64:64"
@data = global [4 x i32] zeroinitializer
define i32 @f(i32 %wanted) {
entry:
 %start = getelementptr i8, ptr @data, i64 4
 br label %loop
loop:
 %p = phi ptr [%start, %entry], [%next, %body]
 %v = phi i32 [1, %entry], [%loaded, %body]
 %match = icmp eq i32 %v, %wanted
 br i1 %match, label %exit, label %body
body:
 %loaded = load i32, ptr %p
 %next = getelementptr i8, ptr %p, i64 4
 %done = icmp eq i32 %loaded, 0
 br i1 %done, label %exit, label %loop
exit:
 ret i32 0
}
"""
    def rebase(source):
        return rebase_load_pointer_counters(parse_module(source), "f")
    assert rebase(phase) == 1
    phase_negatives = [
        phase.replace("getelementptr i8", "getelementptr inbounds i8", 1),
        phase.replace(" %done = icmp", " %extra = load i32, ptr %p\n %done = icmp"),
        phase.replace(" %done = icmp", " %extra = load i32, ptr %next\n %done = icmp"),
        phase.replace("%next = getelementptr i8, ptr %p, i64 4", "%next = getelementptr i8, ptr %p, i64 8"),
        phase.replace(" %match = icmp", " %unused = ptrtoint ptr %p to i64\n %match = icmp"),
        phase.replace("e-p:64:64:64:64", "e-p:64:64:64:32"),
    ]
    for other in phase_negatives:
        assert rebase(other) == 0
    print(f"pointer formula projections: 2 positives, {len(offset_negatives) + len(phase_negatives)} scope/flag/use/width guards pass")


if __name__ == "__main__":
    main()
