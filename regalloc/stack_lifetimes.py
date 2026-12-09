"""Color proven lifetime regions after placement and register allocation.

The caller supplies whole-object lifetime regions, checked against explicit
pointer uses. Memory accesses through escaped pointers obey those boundaries.
Events additionally include final direct memory references, extending
liveness when an access moved before START.
Unbalanced or missing boundaries disable sharing. Contents SSA has a separate
coverage contract and its colors are never mixed with these region colors.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from enum import Enum, auto

from ir.ir import Block, Operation
from mir.mifunction import SCHEDULED, MIFunction
from mir.mistack import StackObject

from .stack_coloring import StackColor


class LifetimeEvent(Enum):
    START = auto()
    END = auto()
    ACCESS = auto()


def _transfer(mask: int, event: LifetimeEvent | None, accesses: bool) -> int:
    if not mask:
        return 0
    if event is LifetimeEvent.END:
        return 1
    if event is LifetimeEvent.START or (accesses and event is LifetimeEvent.ACCESS):
        return 2
    return mask


def _entry_masks(
    function: MIFunction, events: Mapping[Operation, LifetimeEvent], *, accesses: bool
) -> dict[Block, int]:
    # The last effective event fixes the outgoing state for any reachable
    # entry. Compute it once so loops do not rescan the instruction stream.
    block_exit: dict[Block, int] = {}
    event_blocks = {operation.block for operation in events}
    for block in event_blocks:
        for operation in reversed(block.operations):
            event = events.get(operation)
            if event is not None and (event is not LifetimeEvent.ACCESS or accesses):
                block_exit[block] = _transfer(1, event, accesses)
                break
    # Revisit a block only when a predecessor's outgoing mask changes: a
    # round-robin sweep advances the state about one block per pass against
    # the block order, quadratic in large cleanup graphs. The masks only
    # grow (OR of two bits), so the least fixed point is the same.
    entry = function.entry()
    incoming: dict[Block, int] = dict.fromkeys(function.blocks, 0)
    outgoing: dict[Block, int] = {}
    work = [entry]
    queued = {entry}
    while work:
        block = work.pop()
        queued.discard(block)
        mask = 1 if block is entry else 0
        for edge in block.ins:
            mask |= outgoing.get(edge.source, 0)
        incoming[block] = mask
        if mask:
            mask = block_exit.get(block, mask)
        if mask != outgoing.get(block, 0):
            outgoing[block] = mask
            for edge in block.outs:
                if edge.dest not in queued:
                    queued.add(edge.dest)
                    work.append(edge.dest)
    return incoming


def _live_points(
    function: MIFunction, events: Mapping[Operation, LifetimeEvent]
) -> set[Operation] | None:
    if not {LifetimeEvent.START, LifetimeEvent.END} <= set(events.values()):
        return None
    incoming = _entry_masks(function, events, accesses=False)
    for block in function.blocks:
        mask = incoming[block]
        for operation in block.operations:
            event = events.get(operation)
            if event is LifetimeEvent.START and mask != 1:
                return None
            if event is LifetimeEvent.END and mask != 2:
                return None
            mask = _transfer(mask, event, False)
        if not block.outs and mask & 2:
            return None
    # A moved direct access extends liveness from that point to
    # an END on every path. No END on a path means live through its exit.
    incoming = _entry_masks(function, events, accesses=True)
    points: set[Operation] = set()
    for block in function.blocks:
        mask = incoming[block]
        for operation in block.operations:
            after = _transfer(mask, events.get(operation), True)
            if (mask | after) & 2:
                points.add(operation)
            mask = after
    return points


def _size_order(slot: StackObject) -> tuple[int, int]:
    return -slot.size_bytes, -slot.alignment


def color_lifetime_regions(
    function: MIFunction,
    objects: Sequence[StackObject],
    events: Mapping[StackObject, Mapping[Operation, LifetimeEvent]],
) -> dict[StackObject, StackColor]:
    """Share only proven regions disjoint at every scheduled program point."""
    if len(events) < 2:
        return {}
    if not function.has_property(SCHEDULED):
        raise ValueError("Lifetime coloring requires scheduled operations")
    points = {
        slot: live
        for slot in objects
        if slot in events and (live := _live_points(function, events[slot])) is not None
    }
    result: dict[StackObject, StackColor] = {}
    colors: list[StackColor] = []
    for slot in sorted(points, key=_size_order):
        for color in colors:
            if any(
                not points[slot].isdisjoint(points[other]) for other in color.objects
            ):
                continue
            color.objects.append(slot)
            color.size_bytes = max(color.size_bytes, slot.size_bytes)
            color.alignment = max(color.alignment, slot.alignment)
            break
        else:
            color = StackColor([slot], slot.size_bytes, slot.alignment)
            colors.append(color)
        result[slot] = color
    return result
