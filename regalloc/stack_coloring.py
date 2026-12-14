"""Group private stack objects whose contents can share frame storage.

Requires scheduled contents SSA. The target supplies objects in deterministic
layout order and excludes any storage reserved for its ABI or prologue.
Only nonescaping CONTENTS_SSA objects participate. Every version, including
unused writes and merge arguments, contributes to interference. The returned
colors describe storage sizes/alignment; objects and IR are left unchanged.
See doc/stack_coloring.md for the algorithm and preservation requirements.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from collections.abc import Set as AbstractSet
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdgeOperand, OpOperand, Value, value_block
from mir.arbitrary import is_arbitrary
from mir.mifunction import SCHEDULED, MIFunction
from mir.mistack import StackObject
from mir.stack_model import StackContentsType, StackModel


@dataclass(slots=True, eq=False)
class StackColor:
    objects: list[StackObject] = field(repr=False)
    size_bytes: int
    alignment: int
    # The objects by number, as bits.
    members: int = field(default=0, repr=False)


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


def _live_out(numbers: dict[Value, int]) -> dict[Block, list[Value]]:
    """Which of the values are needed after each block's terminator, by its
    edges included."""
    live_out: dict[Block, list[Value]] = {}
    for value in numbers:
        definition = value_block(value)
        # Blocks at whose end the value is live, and those it is live into.
        leaving: list[Block] = []
        entered: set[Block] = {definition}
        left: set[Block] = set()
        for use in value.uses:
            if isinstance(use, BlockEdgeOperand):
                leaving.append(use.owner.source)
            elif isinstance(use, OpOperand):
                block = use.owner.block
                if block not in entered:
                    entered.add(block)
                    leaving.extend(edge.source for edge in block.ins)
        while leaving:
            block = leaving.pop()
            if block in left:
                continue
            left.add(block)
            live_out.setdefault(block, []).append(value)
            if block not in entered:
                entered.add(block)
                leaving.extend(edge.source for edge in block.ins)
    return live_out


@dataclass(slots=True)
class _Live:
    """Contents versions live at a point, with their objects as bits."""

    numbers: dict[Value, int]
    values: set[Value] = field(default_factory=set)
    # How many of the versions each object has.
    counts: dict[int, int] = field(default_factory=dict)
    objects: int = 0

    def add(self, value: Value) -> None:
        if value in self.values:
            return
        self.values.add(value)
        number = self.numbers[value]
        count = self.counts.get(number, 0)
        self.counts[number] = count + 1
        if not count:
            self.objects |= 1 << number

    def define(self, conflicts: list[int], values: Iterable[Value]) -> None:
        """Note the conflicts of `values`, defined together here, and take
        them out."""
        numbers = self.numbers
        defined = [value for value in values if value in numbers]
        if not defined:
            return
        together = self.objects
        for value in defined:
            together |= 1 << numbers[value]
        for value in defined:
            # With the object's own bit, which nothing asks for.
            number = numbers[value]
            conflicts[number] |= together
            if value in self.values:
                self.values.remove(value)
                self.counts[number] -= 1
                if not self.counts[number]:
                    self.objects ^= 1 << number


def _conflicts(
    function: MIFunction, numbers: dict[Value, int], count: int
) -> list[int]:
    """For each of `count` objects, as bits, those whose contents are live
    where one of its own is defined. `numbers` gives the object of each
    contents version. Of two versions live at once one is defined while the
    other is live, so either object has the other's bit."""
    conflicts = [0] * count
    live_out = _live_out(numbers)
    for block in function.blocks:
        live = _Live(numbers)
        for value in live_out.get(block, ()):
            live.add(value)
        for operation in reversed(block.operations):
            live.define(conflicts, operation.results)
            for operand in operation.operands:
                if operand.value in numbers:
                    live.add(operand.value)
        live.define(conflicts, block.arguments)
    return conflicts


# Per bit of a byte, whether it is set in each byte, as a binary digit.
_BIT_DIGITS = [
    bytes(ord("0") + (byte >> bit & 1) for byte in range(256)) for bit in range(8)
]


@dataclass(slots=True)
class _Columns:
    """The bits of `rows`, read by column: which rows have a given bit."""

    rows: list[int]
    width: int = field(init=False)
    # The rows one after the other, the last one first.
    data: bytes = field(init=False)

    def __post_init__(self) -> None:
        self.width = (len(self.rows) + 7) // 8
        self.data = b"".join(
            row.to_bytes(self.width, "little") for row in reversed(self.rows)
        )

    def column(self, number: int) -> int:
        digits = self.data[number >> 3 :: self.width].translate(_BIT_DIGITS[number & 7])
        return int(digits, 2)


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
    candidates.sort(key=_size_order)
    conflicts = _conflicts(
        function,
        {
            value: number
            for number, slot in enumerate(candidates)
            for value in versions[slot]
            if not is_arbitrary(value)
        },
        len(candidates),
    )
    columns = _Columns(conflicts)
    # The colors by the number of their first object, and those as bits: in
    # the order the colors were made in.
    colors: dict[int, StackColor] = {}
    firsts = 0
    result: dict[StackObject, StackColor] = {}
    for number, slot in enumerate(candidates):
        conflicting = conflicts[number]
        if firsts & ~conflicting:
            conflicting |= columns.column(number)
        fitting = firsts & ~conflicting
        while fitting:
            first = fitting & -fitting
            color = colors[first.bit_length() - 1]
            if not color.members & conflicting:
                color.objects.append(slot)
                color.size_bytes = max(color.size_bytes, slot.size_bytes)
                color.alignment = max(color.alignment, slot.alignment)
                break
            fitting ^= first
        else:
            color = colors[number] = StackColor([slot], slot.size_bytes, slot.alignment)
            firsts |= 1 << number
        color.members |= 1 << number
        result[slot] = color
    return result
