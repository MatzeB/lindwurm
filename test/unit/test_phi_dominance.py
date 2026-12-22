"""Availability on the incoming edges of a generic MIR block argument."""

from __future__ import annotations

from io import StringIO

from ir.ir import Block
from isel.simplify.context import SimplifyContext, as_constant, dominates_phi, incoming
from llvm_parse.parser import parse
from test.mir.fixtures import transfer_to_mir


def test_phi_inputs_are_simultaneous() -> None:
    module = parse(
        StringIO("""
        define i64 @f(i64 %n) {
        entry:
          %start = add i64 %n, 1
          br label %loop
        loop:
          %a = phi i64 [ %start, %entry ], [ %next, %loop ]
          %b = phi i64 [ 0, %entry ], [ %a, %loop ]
          %next = add i64 %a, 1
          %done = icmp eq i64 %next, 0
          br i1 %done, label %exit, label %loop
        exit:
          ret i64 %b
        }
    """)
    )
    assert module is not None
    function = transfer_to_mir(module.functions[0])
    entry, loop = function.blocks[:2]
    _, a, b = loop.arguments
    start = dict(incoming(a))[entry]
    update = dict(incoming(a))[loop]
    zero = dict(incoming(b))[entry]
    literal = as_constant(zero)
    assert literal is not None

    # Constants and function arguments need no dominator tree.
    ctx = SimplifyContext(function.data_layout, False, {})
    assert dominates_phi(ctx, entry.arguments[1], b)
    assert dominates_phi(ctx, zero, b)
    assert dominates_phi(ctx, literal, b)
    assert not dominates_phi(ctx, start, b)
    ctx.function = function
    assert dominates_phi(ctx, start, b)
    assert not dominates_phi(ctx, update, b)
    assert not dominates_phi(ctx, a, b)
    assert not dominates_phi(ctx, b, a)
    assert not dominates_phi(ctx, b, b)
    # An unreachable block without predecessors is not the entry.
    detached = Block(parent=function)
    assert not dominates_phi(ctx, detached.add_argument(a.type), b)
