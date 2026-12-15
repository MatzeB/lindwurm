"""Order the bodies of innermost one-block loops by earliest start, after
register allocation.

`order_loop_bodies(function, target)` reorders each block that branches to
itself, its registers fixed: an operation follows what it reads (its SSA
operands, among them state), the last writer of a register it reads,
writes or clobbers, the readers of a register it writes, and in memory
every store or side effect before or after it; loads pass each other. The
terminator stays last, and a pair the target wants adjacent
(`should_schedule_adjacent`), adjacent already, stays so. Among the ready
operations the one whose inputs are ready earliest goes first, by the
target's `latency` along the longest path to it; ties keep the old order.
It returns the number of blocks it changed.

For example, in a loop whose loads feed long chains of compares and blends,
the loads of the second half move up beside those of the first half, and
the short arithmetic that waits for nothing comes before the chains that
wait for the loads:

    before: load a; chain(a); load b; chain(b); fade(x)
    after:  load a; fade(x); load b; chain(a); chain(b)

A processor whose scheduler holds a limited number of waiting operations
dispatches in program order and stops when it is full; an order by
earliest start fills it with fewer operations that wait. Nothing changes
in registers, copies or instruction count. doc/scheduling.md, "Loop bodies
after allocation", has the reasons and limits.

Requires REGISTERS_ASSIGNED; a block with a call, an unscheduled operation,
a value without a register or more than 1000 operations is left alone.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass
from itertools import pairwise

from ir.ir import Block, Operation, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import (
    IS_CALL,
    MI_CLOBBERS,
    clobbered_register_units,
    is_mi_operation,
)
from mir.mistate import AntiDependencyType, StateType
from mir.registers import RegisterUnits, assigned_register
from mir.traits import UNSCHEDULED

from .adjacency import ShouldScheduleAdjacent

# Larger bodies stay as they are: the search is quadratic in their length.
_LIMIT = 1000


@dataclass(slots=True, frozen=True)
class LoopOrderTarget:
    # Cycles from an operation's inputs to its results.
    latency: Callable[[Operation], int]
    reads_memory: Callable[[Operation], bool]
    # Stores and other side effects: nothing in memory passes them.
    writes_memory: Callable[[Operation], bool]
    should_schedule_adjacent: ShouldScheduleAdjacent | None = None


@dataclass(slots=True)
class _Node:
    operation: Operation
    index: int
    reads: RegisterUnits
    writes: RegisterUnits
    loads: bool
    stores: bool
    predecessors: list[int]
    earliest: int = 0


def _is_dependency_token(value: Value) -> bool:
    return isinstance(value.type, (StateType, AntiDependencyType))


def _units(value: Value) -> RegisterUnits | None:
    """The units of `value`'s register, 0 for a token or an undefined value,
    None where it has none."""
    if _is_dependency_token(value):
        return 0
    register = assigned_register(value)
    if register is not None:
        return register.register_units
    if is_arbitrary(value):
        return 0
    return None


def _node(operation: Operation, index: int, target: LoopOrderTarget) -> _Node | None:
    if (
        not is_mi_operation(operation)
        or operation.has_trait(UNSCHEDULED)
        or operation.has_trait(IS_CALL)
    ):
        return None
    reads = 0
    for operand in operation.operands:
        units = _units(operand.value)
        if units is None:
            return None
        reads |= units
    writes = 0
    for result in operation.results:
        units = _units(result)
        if units is None:
            return None
        writes |= units
    if operation.has_trait(MI_CLOBBERS):
        writes |= clobbered_register_units(operation)
    return _Node(
        operation,
        index,
        reads,
        writes,
        target.reads_memory(operation),
        target.writes_memory(operation),
        [],
    )


def _depends(later: _Node, earlier: _Node) -> bool:
    if later.reads & earlier.writes or later.writes & (earlier.reads | earlier.writes):
        return True
    if earlier.stores and (later.loads or later.stores):
        return True
    return later.stores and earlier.loads


def _is_self_loop(block: Block) -> bool:
    return any(edge.dest is block for edge in block.outs)


def _order_block(block: Block, target: LoopOrderTarget) -> bool:
    operations = block.operations
    nodes: list[_Node] = []
    for index, operation in enumerate(operations):
        node = _node(operation, index, target)
        if node is None:
            return False
        nodes.append(node)
    count = len(nodes)
    if count < 3 or count > _LIMIT:
        return False
    position = {node.operation: node.index for node in nodes}
    latency = [target.latency(node.operation) for node in nodes]
    for node in nodes:
        local = []
        register_sources = []
        for operand in node.operation.operands:
            owner = operand.value.owner
            if isinstance(owner, Operation) and owner in position:
                local.append(position[owner])
                if not _is_dependency_token(operand.value):
                    register_sources.append(position[owner])
        for earlier in nodes[: node.index]:
            if earlier.index in local or _depends(node, earlier):
                node.predecessors.append(earlier.index)
        if node.index == count - 1:
            node.predecessors = list(range(count - 1))
        node.earliest = max(
            (
                nodes[p].earliest + (latency[p] if p in register_sources else 0)
                for p in node.predecessors
            ),
            default=0,
        )
    # A pair to keep together: the second goes right after the first.
    follower: dict[int, int] = {}
    if target.should_schedule_adjacent is not None:
        for first, second in pairwise(nodes):
            if target.should_schedule_adjacent(first.operation, second.operation):
                follower[first.index] = second.index
    followers = set(follower.values())
    done = [False] * count
    order: list[int] = []
    while len(order) < count:
        best: int | None = None
        for node in nodes:
            k = node.index
            if done[k] or k in followers:
                continue
            if not all(done[p] for p in node.predecessors):
                continue
            second = follower.get(k)
            if second is not None and not all(
                done[p] or p == k for p in nodes[second].predecessors
            ):
                continue
            if best is None or node.earliest < nodes[best].earliest:
                best = k
        assert best is not None, "a loop body without a ready operation"
        order.append(best)
        done[best] = True
        second = follower.get(best)
        if second is not None:
            order.append(second)
            done[second] = True
    if order == list(range(count)):
        return False
    block.operations[:] = [nodes[k].operation for k in order]
    return True


def order_loop_bodies(function: MIFunction, target: LoopOrderTarget) -> int:
    assert function.has_property(REGISTERS_ASSIGNED)
    changed = 0
    for block in function.blocks:
        if _is_self_loop(block) and _order_block(block, target):
            changed += 1
    return changed
