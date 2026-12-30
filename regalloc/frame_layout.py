"""Target-neutral parts of frame layout: which objects share storage and in
which order the rest get offsets.

A target lists its references to stack objects, each with the operation
and what it does to the object (`Reference`). From those,
`lifetime_events()` gives the region events of address-taken objects whose
lifetimes selection proved (`lifetime_scoped`), `stack_colors()` the colors
of contents-SSA objects (regalloc/stack_coloring.py) and of those regions
(regalloc/stack_lifetimes.py), `density_order()` the order of offsets by
access frequency, and `place_units()` the offsets, padding filled by later
smaller units. The target keeps everything around the units: argument
areas, the save area, the frame record, alignment of the whole frame.
doc/stack_coloring.md has the colorings.
"""

from __future__ import annotations

from collections.abc import Collection, Iterable, Sequence
from enum import Enum, auto

from analysis.block_frequency import BlockFrequencyInfo
from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mistack import StackObject
from mir.stack_model import StackModel

from .stack_coloring import StackColor, color_stack_objects
from .stack_lifetimes import LifetimeEvent, color_lifetime_regions


class Reference(Enum):
    """What a reference to a stack object does to it."""

    # Reads or writes its storage, or lets something else do so.
    ACCESS = auto()
    # Computes its address without accessing it.
    ADDRESS = auto()
    # A lifetime marker of the whole object.
    START = auto()
    END = auto()
    # A lifetime marker of something else than the whole object: the
    # object's markers cannot be trusted.
    MALFORMED = auto()


type References = Sequence[tuple[Operation, StackObject, Reference]]

_EVENTS = {
    Reference.ACCESS: LifetimeEvent.ACCESS,
    Reference.START: LifetimeEvent.START,
    Reference.END: LifetimeEvent.END,
}


def align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def lifetime_events(
    objects: Iterable[StackObject],
    excluded: Collection[StackObject],
    references: References,
) -> dict[StackObject, dict[Operation, LifetimeEvent]]:
    """The events of each object with proven lifetime regions that may share
    storage, or nothing if fewer than two can."""
    events: dict[StackObject, dict[Operation, LifetimeEvent]] = {
        slot: {}
        for slot in objects
        if slot.lifetime_scoped
        and slot.model is StackModel.OPAQUE
        and slot not in excluded
        and slot.pushed is None
        and slot.incoming_offset is None
        and slot.outgoing_offset is None
        and slot.size_bytes > 0
    }
    if len(events) < 2:
        return {}
    for operation, slot, kind in references:
        if slot not in events:
            continue
        if kind is Reference.MALFORMED:
            del events[slot]
            continue
        if kind is Reference.ADDRESS:
            continue
        events[slot][operation] = _EVENTS[kind]
    return events


def stack_colors(
    function: MIFunction,
    objects: list[StackObject],
    excluded: set[StackObject],
    references: References,
    enabled: bool = True,
) -> dict[StackObject, StackColor]:
    """The colors whose members share an offset; `excluded` take none."""
    if not enabled:
        return {}
    colors = color_stack_objects(function, objects, excluded=excluded)
    colors.update(
        color_lifetime_regions(
            function, objects, lifetime_events(objects, excluded, references)
        )
    )
    return colors


def take_hole(holes: list[tuple[int, int]], size: int, alignment: int) -> int | None:
    """The lowest offset in `holes` that fits `size` bytes at `alignment`,
    taken out of them, or None."""
    for index, (start, end) in enumerate(holes):
        offset = align_up(start, alignment)
        if offset + size > end:
            continue
        rest = [(start, offset), (offset + size, end)]
        holes[index : index + 1] = [hole for hole in rest if hole[0] < hole[1]]
        return offset
    return None


def density_order(
    units: list[StackColor | StackObject],
    colors: dict[StackObject, StackColor],
    references: References,
    frequencies: BlockFrequencyInfo,
    from_top: bool,
) -> list[StackColor | StackObject]:
    """`units` in allocation order, starting at the bottom of the frame: the
    most frequently accessed bytes first, nearest the stack pointer, so that
    their accesses get short displacements, or last, nearest the frame
    pointer, when `from_top` says that stack objects are addressed from it.
    Each reference counts with the frequency of its block. Ties keep the
    order of `units`, first reference first."""
    if len(units) < 2:
        return units
    weights: dict[StackColor | StackObject, float] = dict.fromkeys(units, 0.0)
    for operation, stack_object, _ in references:
        unit = colors.get(stack_object, stack_object)
        if unit in weights:
            weights[unit] += frequencies.bounded_weight(operation.block)
    sign = 1 if from_top else -1
    keys = {
        unit: (sign * weights[unit] / max(unit.size_bytes, 1), index)
        for index, unit in enumerate(units)
    }
    return sorted(units, key=keys.__getitem__)


def place_units(
    units: Iterable[StackColor | StackObject], size: int
) -> tuple[dict[StackColor | StackObject, int], int]:
    """Offsets of `units` in their order from `size` up, each in the first
    alignment padding left below that fits it, and the size after them."""
    offsets: dict[StackColor | StackObject, int] = {}
    # Alignment padding left behind, as [start, end) ranges a later, smaller
    # unit can take.
    holes: list[tuple[int, int]] = []
    for unit in units:
        offset = take_hole(holes, unit.size_bytes, unit.alignment)
        if offset is None:
            offset = align_up(size, unit.alignment)
            if offset > size:
                holes.append((size, offset))
            size = offset + unit.size_bytes
        offsets[unit] = offset
    return offsets, size
