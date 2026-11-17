"""Reassociate scheduled sums for the critical path, as LLVM's MachineCombiner
does for associative operations.

`reassociate_scheduled(function, target)` rewrites `t = a op b; s = t op c`
into `t = a op c; s = t op b` where `b` is ready later than `a` and `c` and
the change shortens the chain to `s`: the inner operation then runs while
`b` is still being computed, and `b` waits for one operation instead of
two. BLAKE2b's `a = a + b + m` is the case, with `b` from the previous
step's rotation and `a` and the message word `m` long ready:

    %t = LEA64r [(#0,#1)] %a, %b          %t = LEA64r [(#0,#1)] %a, %m
    %s = LEA64r [(#0,#1)] %t, %m    ->    %s = LEA64r [(#0,#1)] %t, %b

It runs on the blocks of loops, where a cycle on a chain repeats, in scheduled
machine MIR before register allocation, and only swaps
two operands, so the schedule, the instructions and the register pressure
stay as they are: `c`'s read moves up to the inner operation and `b`'s down
to the outer one. Reassociating before scheduling would hand the scheduler
other trees, and its register-need order turns them into another schedule
with other spills.

Depth is the longest path from the block's inputs (block arguments and
values of other blocks, depth 0) through register operands, each operation
adding the latency `target.latency` gives; state operands order memory and
add nothing. Operations are visited in schedule order, so a late value moves
outwards along a chain one step per operation.

`target.family(operation)` names the associative and commutative kind of an
operation, with the indices of its two operands, or None: operations of one
family compute the same function of their operand pair, as an x86 LEA of
base plus index and an ADD do. Conditions: the inner operation is in the
outer one's block, of the same family, and read by nothing else; neither
operation's other results (flags) are read; the swapped operands are not
tied and take the same register class; the two operations can read as many
loads from memory as before (`target.folded_load`), one each; and `b` lives
across nothing new: the two are adjacent, `b` lives on anyway, or `c` stops
living at the inner operation in exchange. Where the schedule computes `c`
between the two, the inner operation moves down to the outer one if it
writes nothing but its result: its inputs are ready earlier, only the outer
operation reads it, and it can land inside no other value's flags.
"""

from __future__ import annotations

from collections.abc import Callable, Hashable
from dataclasses import dataclass

from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import MI_CLOBBERS, RegisterClassOperand, operand_constraints
from mir.mistate import StateType

Family = tuple[Hashable, int, int]


@dataclass(frozen=True, slots=True)
class ReassociationTarget:
    """What reassociation needs of a target."""

    family: Callable[[Operation], Family | None]
    latency: Callable[[Operation], int]
    # Whether the one reader of a value may read it from memory instead, a
    # load that selection left for allocation to fold. An operation reads at
    # most one operand of its pair from memory.
    folded_load: Callable[[Value], bool]


def reassociate_scheduled(
    function: MIFunction, target: ReassociationTarget, enabled: bool = True
) -> bool:
    """Reassociate the sums of every block (see the module docstring);
    return whether any changed."""
    if not enabled:
        return False
    assert function.has_property(SCHEDULED)
    info = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    changed = False
    for block in function.blocks:
        loop = info.node2loop.get(block)
        if loop is not None and loop.depth > 0:
            changed |= _reassociate_block(block, target)
    return changed


def _reassociate_block(block: Block, target: ReassociationTarget) -> bool:
    position = {operation: index for index, operation in enumerate(block.operations)}
    depth: dict[Value, int] = {}
    changed = False
    for operation in list(block.operations):
        family = target.family(operation)
        if family is not None and _reassociate(
            operation, family, block, position, depth, target
        ):
            changed = True
        ready = max(
            (
                depth.get(operand.value, 0)
                for operand in operation.operands
                if not isinstance(operand.value.type, StateType)
            ),
            default=0,
        )
        own = ready + target.latency(operation)
        for result in operation.results:
            depth[result] = own
    return changed


def _reassociate(
    outer: Operation,
    family: Family,
    block: Block,
    position: dict[Operation, int],
    depth: dict[Value, int],
    target: ReassociationTarget,
) -> bool:
    """Swap an operand of `outer` with one of the operation computing its
    other operand where that shortens the chain to `outer`'s result."""
    if not _only_first_result_read(outer):
        return False
    kind, first, second = family
    step = target.latency(outer)
    best: tuple[int, Operation, int, int] | None = None
    for inside, outside in ((first, second), (second, first)):
        inner = _inner(outer, inside, kind, block, position, target)
        if inner is None or not _replaceable(outer, outside):
            continue
        inner_family = target.family(inner)
        assert inner_family is not None
        _, x, y = inner_family
        c = outer.operands[outside].value
        dx, dy, dc = (
            depth.get(value, 0)
            for value in (inner.operands[x].value, inner.operands[y].value, c)
        )
        # Keep the later of the inner operands outside, with c inside instead.
        late, early_depth = (y, dx) if dy >= dx else (x, dy)
        late_value = inner.operands[late].value
        if (
            not _replaceable(inner, late)
            or not _same_slots(inner, late, outer, outside)
            or not (_defined_before(c, inner, block, position) or _movable(inner))
        ):
            continue
        before = max(max(dx, dy) + step, dc) + step
        after = max(max(early_depth, dc) + step, max(dx, dy)) + step
        early = inner.operands[x if late == y else y].value
        if _memory_reads(target, early, c, late_value) < _memory_reads(
            target, inner.operands[x].value, inner.operands[y].value, c
        ) or _lengthens(inner, outer, late_value, c, block, position):
            continue
        if after < before and (best is None or after < best[0]):
            best = (after, inner, late, outside)
    if best is None:
        return False
    _, inner, late, outside = best
    c = outer.operands[outside].value
    if not _defined_before(c, inner, block, position):
        # The schedule computes c between the two: the inner operation,
        # which only the outer one reads, follows it to the outer one.
        operations = block.operations
        operations.remove(inner)
        operations.insert(operations.index(outer), inner)
        for index, operation in enumerate(operations):
            position[operation] = index
    late_value = inner.operands[late].value
    inner.operands[late].set(c)
    outer.operands[outside].set(late_value)
    inner_family = target.family(inner)
    assert inner_family is not None
    _, x, y = inner_family
    own = max(
        depth.get(inner.operands[x].value, 0), depth.get(inner.operands[y].value, 0)
    ) + target.latency(inner)
    for result in inner.results:
        depth[result] = own
    return True


def _inner(
    outer: Operation,
    index: int,
    kind: Hashable,
    block: Block,
    position: dict[Operation, int],
    target: ReassociationTarget,
) -> Operation | None:
    """The operation of the same family that only `outer` reads, at operand
    `index`."""
    value = outer.operands[index].value
    inner = value.owner
    if (
        not isinstance(inner, Operation)
        or inner.block is not block
        or value is not inner.results[0]
        or len(value.uses) != 1
        or not _only_first_result_read(inner)
        or position[inner] > position[outer]
    ):
        return None
    family = target.family(inner)
    if family is None or family[0] != kind:
        return None
    return inner


def _lengthens(
    inner: Operation,
    outer: Operation,
    late: Value,
    c: Value,
    block: Block,
    position: dict[Operation, int],
) -> bool:
    """Whether the swap keeps a register busy longer: `late`, read at the
    outer operation instead of the inner one, lives across what the schedule
    puts between them, unless it lives on anyway, or `c`, read at the inner
    operation instead, stops living there. Where the inner operation moves
    down, its other input takes over the lifetime of its result."""
    if position[outer] - position[inner] <= 1 or _lives_past(
        late, outer, block, position
    ):
        return False
    if not _defined_before(c, inner, block, position):
        return True
    return _lives_past(c, outer, block, position) or any(
        isinstance(use, OpOperand)
        and use.owner is not outer
        and position[use.owner] > position[inner]
        for use in c.uses
    )


def _lives_past(
    value: Value, operation: Operation, block: Block, position: dict[Operation, int]
) -> bool:
    """Whether `value` lives on after `operation`: something after it or
    outside its block reads it, or another block defines it, which in a
    loop keeps it for every iteration."""
    owner = value.owner
    if (owner.block if isinstance(owner, Operation) else owner) is not block:
        return True
    return any(
        not isinstance(use, OpOperand)
        or use.owner.block is not block
        or position[use.owner] > position[operation]
        for use in value.uses
    )


def _memory_reads(
    target: ReassociationTarget, first: Value, second: Value, outside: Value
) -> int:
    """The loads that `inner = first op second; outer = inner op outside`
    can read from memory, one per operation."""
    return min(1, target.folded_load(first) + target.folded_load(second)) + int(
        target.folded_load(outside)
    )


def _movable(operation: Operation) -> bool:
    """Whether `operation` may move down to its reader: it writes nothing
    but its one result, no flags another value might hold in between."""
    return len(operation.results) == 1 and not operation.has_trait(MI_CLOBBERS)


def _only_first_result_read(operation: Operation) -> bool:
    return bool(operation.results) and not any(
        result.uses for result in operation.results[1:]
    )


def _replaceable(operation: Operation, index: int) -> bool:
    constraint = operand_constraints(operation)[index]
    return isinstance(constraint, RegisterClassOperand) and constraint.tied_to is None


def _same_slots(inner: Operation, late: int, outer: Operation, outside: int) -> bool:
    """Whether the two operands take values of the same register class, so
    that their values can trade places."""
    one = operand_constraints(inner)[late]
    other = operand_constraints(outer)[outside]
    assert isinstance(one, RegisterClassOperand)
    assert isinstance(other, RegisterClassOperand)
    return (
        one.register_class is other.register_class
        and one.subregister_index is other.subregister_index
        and one.outer_class is other.outer_class
    )


def _defined_before(
    value: Value, operation: Operation, block: Block, position: dict[Operation, int]
) -> bool:
    owner = value.owner
    if not isinstance(owner, Operation) or owner.block is not block:
        return True
    return position[owner] < position[operation]
