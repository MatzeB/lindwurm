#!/usr/bin/env python3
"""Check the reviewed constant pointer-origin and bounded exit projections."""
import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_fixed_trip_tests import normalize_fixed_trip_tests  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    fold_global_byte_bases, move_initial_byte_offset_to_load,
    rebase_constant_address_indices, rebase_global_pointer_origins,
)

GLOBAL_PHASE = """
target datalayout = "e-p:64:64:64:64"
@data = global [64 x i8] zeroinitializer
define i8 @f(i64 %trips) {
entry:
 %start = getelementptr i8, ptr @data, i64 8
 br label %loop
loop:
 %p = phi ptr [%start, %entry], [%next, %loop]
 %i = phi i64 [0, %entry], [%inext, %loop]
 %a = getelementptr i8, ptr %p, i64 -1
 %v = load i8, ptr %a
 %w = load i8, ptr %p
 %sum = add i8 %v, %w
 %next = getelementptr i8, ptr %p, i64 1
 %inext = add i64 %i, 1
 %done = icmp eq i64 %inext, %trips
 br i1 %done, label %exit, label %loop
exit: ret i8 %sum
}
"""
LOAD_PHASE = """
target datalayout = "e-p:64:64:64:64"
define i64 @f(ptr %base, i64 %index, i64 %trips) {
entry:
 %prefix = getelementptr i8, ptr %base, i64 -8
 %start = getelementptr i8, ptr %prefix, i64 %index
 br label %loop
loop:
 %p = phi ptr [%start, %entry], [%next, %loop]
 %i = phi i64 [0, %entry], [%inext, %loop]
 %v = load i64, ptr %p
 %next = getelementptr i8, ptr %p, i64 -8
 %inext = add i64 %i, 1
 %done = icmp eq i64 %inext, %trips
 br i1 %done, label %exit, label %loop
exit: ret i64 %v
}
"""
BASE = """
target datalayout = "e-p:64:64:64:64"
@data = global [64 x i8] zeroinitializer
define i8 @f(i64 %index) {
entry:
 %base = getelementptr i8, ptr @data, i64 8
 %p = getelementptr i8, ptr %base, i64 %index
 %q = getelementptr i8, ptr %p, i64 -1
 %a = load i8, ptr %q
 %b = load i8, ptr %p
 %r = add i8 %a, %b
 ret i8 %r
}
"""
INDEX = """
target datalayout = "e-p:64:64:64:64"
@data = global [64 x i8] zeroinitializer
define i8 @f(i64 %trips) {
entry: br label %loop
loop:
 %index = phi i64 [-8, %entry], [%next, %loop]
 %i = phi i64 [0, %entry], [%inext, %loop]
 %p = getelementptr i8, ptr @data, i64 %index
 %q = getelementptr i8, ptr %p, i64 16
 %v = load i8, ptr %q
 %next = add i64 %index, 1
 %inext = add i64 %i, 1
 %done = icmp eq i64 %inext, %trips
 br i1 %done, label %exit, label %loop
exit: ret i8 %v
}
"""
TRIP = """
define i8 @f(i1 %early) {
entry: br label %loop
loop:
 %a = phi i8 [19, %entry], [%anext, %body]
 %b = phi i16 [-6, %entry], [%bnext, %body]
 br i1 %early, label %exit, label %body
body:
 %anext = add i8 %a, -1
 %bnext = add i16 %b, 2
 %done = icmp eq i16 %bnext, 0
 br i1 %done, label %exit, label %loop
exit: ret i8 %a
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    operations = [(GLOBAL_PHASE, rebase_global_pointer_origins), (LOAD_PHASE, move_initial_byte_offset_to_load),
                  (BASE, fold_global_byte_bases), (INDEX, rebase_constant_address_indices)]
    for source, operation in operations:
        module = parse_module(source)
        assert operation(module, 'f') == 1
        links(module)
        assert operation(module, 'f') == 0
    negatives = [
        (GLOBAL_PHASE.replace('%start = getelementptr i8', '%start = getelementptr inbounds i8'), rebase_global_pointer_origins),
        (GLOBAL_PHASE.replace(' %sum = add', ' %escape = ptrtoint ptr %p to i64\n %sum = add'), rebase_global_pointer_origins),
        (GLOBAL_PHASE.replace(' %sum = add', ' %extra = load i8, ptr %next\n %sum = add'), rebase_global_pointer_origins),
        (GLOBAL_PHASE.replace(' %sum = add', ' %extra = load i8, ptr %p\n %sum = add'), rebase_global_pointer_origins),
        (LOAD_PHASE.replace(' %v = load', ' %other = load i64, ptr %start\n %v = load'), move_initial_byte_offset_to_load),
        (LOAD_PHASE.replace('%prefix = getelementptr i8', '%prefix = getelementptr nuw i8'), move_initial_byte_offset_to_load),
        (LOAD_PHASE.replace('i64 -8\n %inext', 'i64 -16\n %inext'), move_initial_byte_offset_to_load),
        (BASE.replace(' %p = getelementptr', ' %extra = load i8, ptr %base\n %p = getelementptr'), fold_global_byte_bases),
        (BASE.replace('%q = getelementptr i8', '%q = getelementptr inbounds i8'), fold_global_byte_bases),
        (INDEX.replace(' %v = load', ' %escape = add i64 %index, 5\n %v = load'), rebase_constant_address_indices),
        (INDEX.replace('%next = add i64', '%next = add nsw i64'), rebase_constant_address_indices),
        (INDEX.replace(' %v = load i8, ptr %q', ' %v = load i8, ptr %p'), rebase_constant_address_indices),
    ]
    for source, operation in negatives:
        assert operation(parse_module(source), 'f') == 0
    for source, operation in operations:
        nonintegral = source.replace('e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64:64:64-ni:1')
        nonintegral = nonintegral.replace('@data = global', '@data = addrspace(1) global').replace(
            'ptr %', 'ptr addrspace(1) %').replace('ptr @data', 'ptr addrspace(1) @data').replace(
            'phi ptr [', 'phi ptr addrspace(1) [')
        for text in [source.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), nonintegral]:
            assert operation(parse_module(text), 'f') == 0
    module = parse_module(TRIP)
    result = normalize_fixed_trip_tests(module, 'f')
    assert len(result) == 1 and result[0]['trips'] == 3 and result[0]['canonical_bits'] == 8
    links(module)
    assert normalize_fixed_trip_tests(module, 'f') == []
    ne = TRIP.replace('icmp eq', 'icmp ne').replace('br i1 %done, label %exit, label %loop', 'br i1 %done, label %loop, label %exit')
    assert normalize_fixed_trip_tests(parse_module(ne), 'f')[0]['trips'] == 3
    bad_trips = [
        TRIP.replace('%anext = add i8 %a, -1', '%anext = add nsw i8 %a, 127'),
        TRIP.replace('[-6, %entry]', '[-600, %entry]'),
        TRIP.replace('[-6, %entry]', '[-5, %entry]'),
        TRIP.replace('br i1 %done, label %exit, label %loop', 'br i1 %done, label %loop, label %exit'),
    ]
    for text in bad_trips:
        assert normalize_fixed_trip_tests(parse_module(text), 'f') == []
    observed = TRIP.replace(' br i1 %done', ' %use = select i1 %done, i8 1, i8 0\n br i1 %done')
    assert normalize_fixed_trip_tests(parse_module(observed), 'f') == []
    wrap = TRIP.replace('[-6, %entry]', '[32767, %entry]').replace('%bnext = add i16 %b, 2', '%bnext = add i16 %b, 1').replace('%bnext, 0', '%bnext, -32767')
    assert normalize_fixed_trip_tests(parse_module(wrap), 'f')[0]['trips'] == 2
    assert normalize_fixed_trip_tests(parse_module(wrap.replace('%bnext = add i16', '%bnext = add nsw i16')), 'f') == []
    short_period = TRIP.replace('i8', 'i1').replace('[19, %entry]', '[1, %entry]')
    assert normalize_fixed_trip_tests(parse_module(short_period), 'f') == []
    full_period = TRIP.replace('i16', 'i8').replace('[-6, %entry]', '[0, %entry]').replace('%b, 2', '%b, 1')
    assert normalize_fixed_trip_tests(parse_module(full_period), 'f')[0]['trips'] == 256
    print('pointer phases: 4 projections/idempotence, 20 pointer guards, fixed-trip/NE/wrap/poison/live-predicate guards pass')


if __name__ == '__main__':
    main()
