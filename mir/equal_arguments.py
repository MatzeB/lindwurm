"""Block arguments that always hold what another value holds.

`equal_arguments()` finds them and `merge_equal_arguments()` replaces each
by the value it equals, its leader, and removes it with the edge operands
that fed it.

An argument that every edge passes the same value is that value, and two
arguments of one block that receive the same on every edge are one value.
"The same" counts the arguments found equal so far, so the relation follows
cycles of them: a value passed around a loop unchanged, and two variables of
a loop nest that start alike and are passed on alike. The numbering is
optimistic (Simpson's RPO algorithm): an edge not visited yet does not speak
against the others, and the walk repeats until nothing changes.

The leader is the value passed, or the first of the arguments of a block.
Its definition dominates the block of every argument it stands for, so it
may be read wherever one of them is, and wherever one of them is read the
leader's current instance is the one that argument took.

Only arguments in a register class take part, each with a leader in the
same class and of the same bits. An argument that some edge passes an
uncommitted ARBITRARY value is left alone: it is undefined on that edge. So
is one that an edge passes a result of a terminator, as `asm goto` has them:
that value exists on the edges out of its block only, and a reader moved up to
its definition would come before it.
doc/placement.md, "Equal block arguments".
"""

from __future__ import annotations

from collections.abc import Callable

from graph.dfs import postorder
from ir.ir import TERMINATOR, Block, Value, successor_blocks
from ir.mutate import remove_block_argument, replace_uses_with
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction
from mir.mioperation import RegisterClassResult


class _Unvisited:
    """What an edge passes whose source no walk has numbered yet."""

    __slots__ = ()


_UNVISITED = _Unvisited()

# The walks allowed beyond one per block before the numbering counts as not
# settling.
_SPARE_WALKS = 16


def same_register_kind(first: Value, second: Value) -> bool:
    """Whether two values are the same bits of registers of one class, so
    that one holding what the other holds holds all of it."""
    a, b = first.type, second.type
    return (
        isinstance(a, RegisterClassResult)
        and isinstance(b, RegisterClassResult)
        and a.register_class is b.register_class
        and a.subregister_index is b.subregister_index
    )


def _takes_part(argument: Value, block: Block) -> bool:
    if not isinstance(argument.type, RegisterClassResult):
        return False
    for edge in block.ins:
        value = edge.operands[argument.number].value
        if is_arbitrary(value) or value.owner.has_trait(TERMINATOR):
            return False
    return True


def equal_arguments(
    function: MIFunction, eligible: Callable[[Value], bool] | None = None
) -> dict[Value, Value]:
    """The block arguments of `function` that hold what another value holds
    wherever they are read, each with that value, its leader. Arguments
    that `eligible` rejects keep to themselves; they can still lead others.
    """
    order = postorder((function.entry(),), successors=successor_blocks)
    order.reverse()
    reachable = set(order)
    joined: dict[Block, list[Value]] = {}
    for block in order:
        if not block.ins:
            continue
        arguments = [
            argument
            for argument in block.arguments
            if _takes_part(argument, block) and (eligible is None or eligible(argument))
        ]
        if arguments:
            joined[block] = arguments
    tracked = {argument for arguments in joined.values() for argument in arguments}
    numbers: dict[Value, Value] = {}
    for _ in range(len(order) + _SPARE_WALKS):
        changed = False
        for block, arguments in joined.items():
            edges = [edge for edge in block.ins if edge.source in reachable]
            joins: dict[tuple[object, ...], list[Value]] = {}
            for argument in arguments:
                incoming: list[object] = []
                first: Value | None = None
                agree = True
                for edge in edges:
                    value = edge.operands[argument.number].value
                    number = numbers.get(value) if value in tracked else value
                    if number is None:
                        incoming.append(_UNVISITED)
                        continue
                    incoming.append(number)
                    if first is None:
                        first = number
                    elif number is not first:
                        agree = False
                if first is not None and agree and same_register_kind(first, argument):
                    leader = first
                else:
                    same = joins.setdefault(tuple(incoming), [])
                    leader = next(
                        (
                            other
                            for other in same
                            if same_register_kind(other, argument)
                        ),
                        argument,
                    )
                    if leader is argument:
                        same.append(argument)
                if numbers.get(argument) is not leader:
                    numbers[argument] = leader
                    changed = True
        if not changed:
            return {
                argument: leader
                for argument, leader in numbers.items()
                if leader is not argument
            }
    # A numbering that does not settle proves nothing.
    return {}


def merge_equal_arguments(
    function: MIFunction, eligible: Callable[[Value], bool] | None = None
) -> int:
    """Replace every block argument of `function` that equals another value
    by that value and remove it; return how many went. `eligible` says which
    arguments may go. What only fed a removed argument is left without a
    use, for the caller's dead code removal."""
    leaders = equal_arguments(function, eligible)
    for argument, leader in leaders.items():
        replace_uses_with(argument, leader)
    for argument in leaders:
        remove_block_argument(argument)
    return len(leaders)
