"""A PHI query consumes its last recursion level even when another PHI follows."""

from __future__ import annotations

from io import StringIO

from isel.generic_analysis.known_bits import MAX_DEPTH, known_bits, num_sign_bits
from llvm_parse.parser import parse
from test.mir.fixtures import transfer_to_mir


def test_mutually_recursive_phis_exhaust_the_query_budget() -> None:
    module = parse(
        StringIO("""
        define i64 @exchange(i64 %x, i64 %y, i32 %n) {
        entry:
          br label %loop
        loop:
          %a = phi i64 [ %x, %entry ], [ %b, %latch ]
          %b = phi i64 [ %y, %entry ], [ %a, %latch ]
          %i = phi i32 [ 0, %entry ], [ %next, %latch ]
          %next = add i32 %i, 1
          %more = icmp ult i32 %i, %n
          br i1 %more, label %latch, label %exit
        latch:
          br label %loop
        exit:
          ret i64 %a
        }
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    loop = next(block for block in function.blocks if len(block.ins) == 2)
    for argument in loop.arguments[1:3]:
        for depth in range(MAX_DEPTH + 1):
            bits = known_bits(argument, depth)
            assert bits is not None and bits.bits == 64
            assert bits.zero == bits.one == 0
            assert num_sign_bits(argument, depth) == 1
