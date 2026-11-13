"""Unscheduled MIR is shown, and visited by the passes that care, in an
order the graph gives rather than in that of the operation lists."""

from __future__ import annotations

from collections.abc import Callable
from io import StringIO

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from mir.definition_order import definition_order, sort_into_definition_order
from mir.mifunction import SCHEDULED, MIFunction
from mir.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.print import print_context

# The lists hold the operations backwards and apart from what reads them.
SOURCE = """func @f {
  ^entry(%0:state, %p:llvm<ptr>, %q:llvm<ptr>, %x:llvm<i64>):
    %unread:llvm<i64> = g.iconst [9]
    %c:llvm<i1> = g.icmp [pred=$g.eq] %a, %zero
    %s2:state = g.store %sum, %q, %s1
    %sum:llvm<i64> = g.add %a, %x
    %elsewhere:llvm<i64> = g.add %x, %x
    %s1:state = g.store %x, %p, %sa
    %zero:llvm<i64> = g.iconst [0]
    %a:llvm<i64>, %sa:state = g.load %p, %0
    g.br %c
    > ^left %s2
    > ^right %s2
  ^left(%1:state):
    %twice:llvm<i64> = g.add %elsewhere, %elsewhere
    g.return
    > ^exit %1, %twice
  ^right(%2:state):
    g.return
    > ^exit %2, %x
  ^exit(%3:state, %4:llvm<i64>):
}
"""

SORTED = """func @f {
  ^entry(%0:state, %p:llvm<ptr>, %q:llvm<ptr>, %x:llvm<i64>):
    %a:llvm<i64>, %sa:state = g.load %p, %0
    %s1:state = g.store %x, %p, %sa
    %sum:llvm<i64> = g.add %a, %x
    %s2:state = g.store %sum, %q, %s1
    %zero:llvm<i64> = g.iconst [0]
    %c:llvm<i1> = g.icmp [pred=$g.eq] %a, %zero
    %elsewhere:llvm<i64> = g.add %x, %x
    %unread:llvm<i64> = g.iconst [9]
    g.br %c
    > ^left %s2
    > ^right %s2
  ^left(%1:state):
    %twice:llvm<i64> = g.add %elsewhere, %elsewhere
    g.return
    > ^exit %1, %twice
  ^right(%2:state):
    g.return
    > ^exit %2, %x
  ^exit(%3:state, %4:llvm<i64>):
}
"""


def _function(source: str = SOURCE) -> MIFunction:
    (function,) = parse_mir_fragment(StringIO(source))
    return function


def _text(function: MIFunction) -> str:
    output = StringIO()
    print_function(print_context(output), function)
    return output.getvalue()


def _names(operations: list[Operation]) -> list[str]:
    return [str(op.results[0]) if op.results else op.name.name for op in operations]


def test_a_dump_shows_definitions_in_front_of_their_uses() -> None:
    function = _function()
    listed = _names(function.entry().operations)
    # The effects follow their states, a computation stands in front of its
    # first reader, what another block reads comes behind those, and what
    # nothing reads last.
    assert _text(function) == SORTED
    # Printing leaves the lists alone.
    assert _names(function.entry().operations) == listed


def test_a_dump_read_back_prints_the_same() -> None:
    assert _text(_function(SORTED)) == SORTED


def _backwards(body: list[Operation]) -> list[Operation]:
    return body[::-1]


def _rotated(body: list[Operation]) -> list[Operation]:
    return body[3:] + body[:3]


@pytest.mark.parametrize("reorder", [_backwards, _rotated])
def test_the_order_does_not_follow_the_lists(
    reorder: Callable[[list[Operation]], list[Operation]],
) -> None:
    function = _function()
    entry = function.entry()
    # What nothing reads keeps its place among its like, so leave it out.
    body = [op for op in entry.operations[:-1] if str(op.results[0]) != "%unread"]
    entry.operations[:-1] = reorder(body)
    expected = SORTED.replace("    %unread:llvm<i64> = g.iconst [9]\n", "")
    assert _text(function).replace("    %unread:llvm<i64> = g.iconst [9]\n", "") == (
        expected
    )


def test_a_scheduled_function_is_shown_as_its_lists_are() -> None:
    function = _function()
    sort_into_definition_order(function.blocks)
    entry = function.entry()
    scheduled = _names(entry.operations)
    function.add_property(SCHEDULED)
    # Still a legal schedule, and not the definition order.
    entry.operations[6], entry.operations[7] = entry.operations[7], entry.operations[6]
    text = _text(function)
    assert text.index("%unread") < text.index("%elsewhere")
    assert _names(entry.operations) != scheduled


def test_sorting_puts_the_lists_into_the_order() -> None:
    function = _function()
    order = definition_order(function.blocks)
    sort_into_definition_order(function.blocks)
    for block in function.blocks:
        assert block.operations == order[block]
    assert definition_order(function.blocks) == order


def test_a_landing_pad_stays_first() -> None:
    function = _function("""func @f {
  ^entry(%0:state, %x:llvm<i64>):
    %lp:llvm<{ ptr, i32 }> = g.landing_pad [clauses=(), cleanup=true]
    %y:llvm<i64> = g.add %x, %x
    g.return
    > ^exit %0, %y
  ^exit(%1:state, %2:llvm<i64>):
}
""")
    entry = function.entry()
    assert entry.operations[0].name is ops.I_LandingPad
    assert definition_order(function.blocks)[entry][0] is entry.operations[0]
