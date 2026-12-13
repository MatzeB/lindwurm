"""Group private stack objects whose contents can share frame storage.

Requires scheduled contents SSA. The target supplies objects in deterministic
layout order and excludes any storage reserved for its ABI or prologue.
Only nonescaping CONTENTS_SSA objects participate. Every version, including
unused writes and merge arguments, contributes to interference. The returned
colors describe storage sizes/alignment; objects and IR are left unchanged.
See doc/stack_coloring.md for the algorithm and preservation requirements.
"""

from __future__ import annotations

from collections.abc import Sequence
from collections.abc import Set as AbstractSet
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdgeOperand, OpOperand, Value, value_block
from mir.mifunction import SCHEDULED, MIFunction
from mir.mistack import StackObject
from mir.stack_model import StackContentsType, StackModel
from regalloc.liveness_query import SSALivenessQuery


@dataclass(slots=True, eq=False)
class StackColor:
    objects: list[StackObject] = field(repr=False)
    size_bytes: int
    alignment: int
    # The blocks in which the contents of one of the objects are live.
    blocks: set[Block] = field(default_factory=set, repr=False)


def _eligible(slot: StackObject, excluded: AbstractSet[StackObject]) -> bool:
    return (
        slot not in excluded
        and slot.does_not_escape
        and slot.model is StackModel.CONTENTS_SSA
        and slot.incoming_offset is None
        and slot.outgoing_offset is None
        and slot.pushed is None
        and slot.size_bytes > 0
    )


def _size_order(slot: StackObject) -> tuple[int, int]:
    return -slot.size_bytes, -slot.alignment


def _interfere(
    query: SSALivenessQuery, first: list[Value], second: list[Value]
) -> bool:
    return any(query.interferes(a, b) for a in first for b in second)


def _live_blocks(values: list[Value]) -> set[Block]:
    """The blocks in which one of `values` is defined or live: values interfere
    only in a block that both have."""
    blocks: set[Block] = set()
    for value in values:
        seen = {value_block(value)}
        pending = [
            use.owner.source if isinstance(use, BlockEdgeOperand) else use.owner.block
            for use in value.uses
            if isinstance(use, (BlockEdgeOperand, OpOperand))
        ]
        while pending:
            block = pending.pop()
            if block not in seen:
                seen.add(block)
                pending.extend(edge.source for edge in block.ins)
        blocks |= seen
    return blocks


def color_stack_objects(
    function: MIFunction,
    objects: Sequence[StackObject],
    *,
    excluded: AbstractSet[StackObject] = frozenset(),
) -> dict[StackObject, StackColor]:
    """Greedily share storage, largest objects first; ties retain input order.

    An object must fit with every member of a color, across all their contents
    versions. A color reserves the maximum size/alignment of its members.
    Objects absent from the result must receive their own storage. No schedule,
    operands, object identities, or offsets change here.
    """
    versions: dict[StackObject, list[Value]] = {
        slot: [] for slot in objects if _eligible(slot, excluded)
    }
    if len(versions) < 2:
        return {}
    if not function.has_property(SCHEDULED):
        raise ValueError("Stack coloring requires scheduled contents SSA")
    for block in function.blocks:
        for value in (
            *block.arguments,
            *(result for operation in block.operations for result in operation.results),
        ):
            constraint = value.type
            if isinstance(constraint, StackContentsType):
                values = versions.get(constraint.stack_object)
                if values is not None:
                    values.append(value)
    # Do not share an object whose storage references have no modeled contents.
    candidates = [slot for slot, values in versions.items() if values]
    if len(candidates) < 2:
        return {}
    query = SSALivenessQuery(function)
    live = {slot: _live_blocks(versions[slot]) for slot in candidates}
    colors: list[StackColor] = []
    result: dict[StackObject, StackColor] = {}
    for slot in sorted(candidates, key=_size_order):
        for color in colors:
            if not color.blocks.isdisjoint(live[slot]) and any(
                not live[other].isdisjoint(live[slot])
                and _interfere(query, versions[slot], versions[other])
                for other in color.objects
            ):
                continue
            color.objects.append(slot)
            color.size_bytes = max(color.size_bytes, slot.size_bytes)
            color.alignment = max(color.alignment, slot.alignment)
            color.blocks |= live[slot]
            break
        else:
            color = StackColor([slot], slot.size_bytes, slot.alignment, set(live[slot]))
            colors.append(color)
        result[slot] = color
    return result
