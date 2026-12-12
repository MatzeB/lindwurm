"""Color proven lifetime regions after placement and register allocation.

The caller supplies whole-object lifetime regions, checked against explicit
pointer uses. Memory accesses through escaped pointers obey those boundaries.
Events additionally include final direct memory references, extending
liveness when an access moved before START or after END.

Two objects conflict when one of them starts where the other may be live.
Both may be live at one point without a conflict: where a path with one and
a path with the other meet, as in the block that resumes unwinding, each
execution has at most one of them. For example, with two temporaries whose
constructors may throw:

    START a; f(a) -> pad_a; END a; START b; f(b) -> pad_b; END b; return
    pad_a: -> resume        pad_b: -> resume
    resume: _Unwind_Resume()    # a or b may be live; they share storage

A path need not end a region: what is live where control leaves the
function stays the only owner of its storage until then. Markers that
disagree with each other disable sharing for their object.
doc/stack_coloring.md ("Why the conflict rule is sound") has the argument.

Contents SSA has a separate coverage contract and its colors are never
mixed with these region colors.
"""

from __future__ import annotations

from collections.abc import Iterator, Mapping, Sequence
from dataclasses import dataclass
from enum import Enum, auto

from ir.ir import Block, Operation
from mir.mifunction import SCHEDULED, MIFunction
from mir.mistack import StackObject

from .stack_coloring import StackColor


class LifetimeEvent(Enum):
    START = auto()
    END = auto()
    ACCESS = auto()


# The events of one operation: the bit of each object it names, and what it
# does to it.
_Step = list[tuple[int, LifetimeEvent]]


@dataclass(slots=True)
class _States:
    """Sets of objects, a bit for each: those that are dead and those that
    are live on some path to a point. Neither holds an object in
    unreachable code."""

    dead: int
    live: int

    def apply(self, step: _Step, *, accesses: bool) -> int:
        """Go past one operation; return the objects it makes live that may
        have been dead before it."""
        started = 0
        for bit, event in step:
            if event is LifetimeEvent.END:
                self.dead |= bit
                self.live &= ~bit
            elif accesses or event is LifetimeEvent.START:
                started |= self.dead & bit
                self.live |= bit
                self.dead &= ~bit
        return started


def _entry_states(
    function: MIFunction,
    steps: Mapping[Block, list[_Step]],
    all_objects: int,
    *,
    accesses: bool,
) -> dict[Block, _States]:
    """The states at the start of every reachable block, for all objects at
    once. Sets only grow, so the worklist ends at the least fixed point."""
    # What a block leaves behind, whatever enters it: the objects whose last
    # event makes them dead, and live. The others pass through.
    effects: dict[Block, _States] = {}
    for block, block_steps in steps.items():
        effect = _States(0, 0)
        for step in block_steps:
            effect.apply(step, accesses=accesses)
        effects[block] = effect
    entry = function.entry()
    incoming = {entry: _States(all_objects, 0)}
    work = [entry]
    queued = {entry}
    while work:
        block = work.pop()
        queued.discard(block)
        states = incoming[block]
        dead, live = states.dead, states.live
        if (effect := effects.get(block)) is not None:
            passing = ~(effect.dead | effect.live)
            dead = dead & passing | effect.dead
            live = live & passing | effect.live
        for edge in block.outs:
            successor = incoming.get(edge.dest)
            if successor is None:
                incoming[edge.dest] = _States(dead, live)
            elif dead & ~successor.dead or live & ~successor.live:
                successor.dead |= dead
                successor.live |= live
            else:
                continue
            if edge.dest not in queued:
                queued.add(edge.dest)
                work.append(edge.dest)
    return incoming


def _inconsistent(
    function: MIFunction, steps: Mapping[Block, list[_Step]], all_objects: int
) -> int:
    """The objects with a START they may be live at or an END they may be
    dead at: their markers no longer say what the proof checked."""
    incoming = _entry_states(function, steps, all_objects, accesses=False)
    rejected = 0
    for block, block_steps in steps.items():
        if (states := incoming.get(block)) is None:
            continue
        for step in block_steps:
            for bit, event in step:
                if event is LifetimeEvent.START:
                    rejected |= states.live & bit
                elif event is LifetimeEvent.END:
                    rejected |= states.dead & bit
            states.apply(step, accesses=False)
    return rejected


def _bits(mask: int) -> Iterator[int]:
    while mask:
        bit = mask & -mask
        yield bit
        mask ^= bit


def _conflicts(
    function: MIFunction, steps: Mapping[Block, list[_Step]], all_objects: int
) -> dict[int, int]:
    """For the bit of each object, the others that may be live where it
    starts. The relation is not symmetric: a conflict needs one side."""
    incoming = _entry_states(function, steps, all_objects, accesses=True)
    conflicts = dict.fromkeys(_bits(all_objects), 0)
    for block, block_steps in steps.items():
        if (states := incoming.get(block)) is None:
            continue
        for step in block_steps:
            # An access outside the region its markers give starts the
            # object as a marker does.
            for bit in _bits(states.apply(step, accesses=True)):
                conflicts[bit] |= states.live & ~bit
    return conflicts


def _steps(
    function: MIFunction,
    events: Mapping[StackObject, Mapping[Operation, LifetimeEvent]],
    bits: Mapping[StackObject, int],
    keep: int,
) -> dict[Block, list[_Step]]:
    """The events of the objects in `keep`, by block and in schedule order."""
    by_operation: dict[Operation, _Step] = {}
    for slot, slot_events in events.items():
        if bits.get(slot, 0) & keep:
            for operation, event in slot_events.items():
                by_operation.setdefault(operation, []).append((bits[slot], event))
    blocks = {operation.block for operation in by_operation}
    return {
        block: [
            by_operation[operation]
            for operation in block.operations
            if operation in by_operation
        ]
        for block in function.blocks
        if block in blocks
    }


@dataclass(slots=True)
class _Region:
    """A color with the bits of its members and of what conflicts with one."""

    color: StackColor
    members: int
    conflicts: int


def _size_order(slot: StackObject) -> tuple[int, int]:
    return -slot.size_bytes, -slot.alignment


def color_lifetime_regions(
    function: MIFunction,
    objects: Sequence[StackObject],
    events: Mapping[StackObject, Mapping[Operation, LifetimeEvent]],
) -> dict[StackObject, StackColor]:
    """Let objects share storage that no execution has live together."""
    if len(events) < 2:
        return {}
    if not function.has_property(SCHEDULED):
        raise ValueError("Lifetime coloring requires scheduled operations")
    # Without a START, nothing shows where indirect accesses begin.
    bits = {
        slot: 1 << index
        for index, slot in enumerate(
            slot
            for slot in objects
            if slot in events and LifetimeEvent.START in events[slot].values()
        )
    }
    all_objects = (1 << len(bits)) - 1
    steps = _steps(function, events, bits, all_objects)
    proven = all_objects & ~_inconsistent(function, steps, all_objects)
    if proven != all_objects:
        steps = _steps(function, events, bits, proven)
    conflicts = _conflicts(function, steps, proven)
    result: dict[StackObject, StackColor] = {}
    regions: list[_Region] = []
    for slot in sorted((s for s in bits if bits[s] & proven), key=_size_order):
        bit = bits[slot]
        for region in regions:
            if conflicts[bit] & region.members or region.conflicts & bit:
                continue
            color = region.color
            color.objects.append(slot)
            color.size_bytes = max(color.size_bytes, slot.size_bytes)
            color.alignment = max(color.alignment, slot.alignment)
            region.members |= bit
            region.conflicts |= conflicts[bit]
            break
        else:
            color = StackColor([slot], slot.size_bytes, slot.alignment)
            regions.append(_Region(color, bit, conflicts[bit]))
        result[slot] = color
    return result
