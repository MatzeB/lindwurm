"""Remove spill stores into slots that hold the stored value already.

`remove_filled_stores()` runs on allocated MIR, once every store, reload and
edge transfer is in place. A store is removed when, on every path to it, the
last store into its slot wrote the same bits: the bytes of the frame stay what
they were at every point of the function, so nothing else has to change, and
whatever only fed the removed store is left to dead-code removal.

"The same bits" is proven by value numbering over the allocator's transfers,
which the target recognizes as for regalloc/check.py (`Move`, `SlotStore`,
`SlotLoad`): a copy holds what its source holds, a reload what its slot holds,
a block argument what its edges pass when they all pass the same, and so does
a slot at the top of a block. Two of those in one block that receive the same
on every edge hold the same, which is how a slot is found to hold a loop's
block argument: on each edge into the header it was stored what the argument
receives there. A slot nothing has stored to yet holds something of its own.
Everything else, an uncommitted ARBITRARY included, holds a value of its own.

The numbering is optimistic (Simpson's RPO algorithm): an edge not visited yet
does not speak against the others, and the walk repeats until nothing changes.
See doc/regalloc.md, "Stores into a filled slot".
"""

from __future__ import annotations

from collections.abc import Callable, Collection
from dataclasses import dataclass, field

from graph.dfs import postorder
from ir.ir import Block, BlockEdge, Operation, Value, successor_blocks
from ir.mutate import invalidate_operation, replace_uses_with
from mir.arbitrary import is_arbitrary_instance
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.mistack import StackObject
from mir.mistate import StateType

from .check import Move, SlotLoad, SlotStore, Transfer


class _Top:
    """What an edge not visited yet passes: nothing known against it."""

    __slots__ = ()


_TOP = _Top()

# The walks allowed beyond one per block before the numbering counts as not
# converging.
_SPARE_WALKS = 16

# A value number: the value, slot entry or interned tuple that stands for
# everything proven to hold the same bits. Compared by identity.
type _Number = object


@dataclass(slots=True)
class _Event:
    """A transfer of one block, in schedule order."""

    operation: Operation
    transfer: Transfer


# The slots at the end of a block not visited yet.
_NOTHING: dict[StackObject, _Number] = {}


@dataclass(slots=True)
class _Numbering:
    blocks: list[Block]
    reachable: set[Block]
    events: dict[Block, list[_Event]]
    # The register block arguments that take what their edges pass.
    arguments: dict[Block, list[Value]]
    # The slots whose contents a block needs from its predecessors.
    needed: dict[Block, list[StackObject]]
    # The values a walk gives a number: results of moves and reloads, and
    # the arguments above. Any other value is its own number.
    tracked: set[Value]
    numbers: dict[Value, _Number] = field(default_factory=dict)
    # Per block, what each slot holds at its top and at its end.
    entries: dict[Block, dict[StackObject, _Number]] = field(default_factory=dict)
    exits: dict[Block, dict[StackObject, _Number]] = field(default_factory=dict)
    # What a slot held in front of each store, and what the store writes.
    before: dict[Operation, _Number] = field(default_factory=dict)
    written: dict[Operation, _Number] = field(default_factory=dict)
    interned: dict[tuple[object, ...], tuple[object, ...]] = field(default_factory=dict)
    # One walk's joins by what their edges pass.
    joins: dict[tuple[object, ...], _Number] = field(default_factory=dict)
    # How many low bits a join's number holds, None for a whole register:
    # the most any edge passed in any walk so far. Kept from walk to walk
    # and only ever widened, see `_join()`.
    widths: dict[_Number, int | None] = field(default_factory=dict)
    changed: bool = False


def _units(value: Value) -> int:
    """How many register units `value`'s registers have, 0 for none."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register.register_units.bit_count()
    if isinstance(constraint, RegisterClassResult):
        return max(r.register_units.bit_count() for r in constraint.register_class)
    return 0


def _intern(numbering: _Numbering, key: tuple[object, ...]) -> tuple[object, ...]:
    return numbering.interned.setdefault(key, key)


def _bits(numbering: _Numbering, number: _Number) -> int | None:
    """How many low bits `number` holds at most, None for a whole register:
    a truncation, or a join of truncations."""
    if isinstance(number, tuple) and number[0] == "low":
        bits = number[1]
        assert isinstance(bits, int)
        return bits
    return numbering.widths.get(number)


def _low(numbering: _Numbering, number: _Number, bits: int | None) -> _Number:
    """What a transfer of the low `bits` bits leaves of `number`: itself
    where it holds no more."""
    if bits is None or number is _TOP:
        return number
    held = _bits(numbering, number)
    if held is not None and held <= bits:
        return number
    return _intern(numbering, ("low", bits, number))


def _number(numbering: _Numbering, value: Value) -> _Number:
    if value in numbering.tracked:
        return numbering.numbers.get(value, _TOP)
    return value


def _assign(numbering: _Numbering, value: Value, number: _Number) -> None:
    if numbering.numbers.get(value, _TOP) is not number:
        numbering.numbers[value] = number
        numbering.changed = True


def _join(
    numbering: _Numbering, block: Block, own: _Number, incoming: tuple[_Number, ...]
) -> _Number:
    """The number of what `block` receives as `incoming` on its edges: that
    of the edges if they agree, that of an earlier join of the block that
    receives the same, or `own`.

    A join that every edge passes truncated holds no more bits than the
    widest of them, and a truncation of it to that many is the join itself.
    One of the edges may pass such a truncation, around a loop: the width
    is that of the walk before then, and it only grows, to the whole
    register at most. Were it worked out anew in each walk, the join would
    be narrow in one, for the truncation passed to it, and whole in the
    next, for its own number passed instead, without end."""
    first: _Number = _TOP
    agree = True
    widest: int | None = 0
    for number in incoming:
        if number is _TOP:
            continue
        bits = _bits(numbering, number)
        widest = None if bits is None or widest is None else max(widest, bits)
        if first is _TOP:
            first = number
        elif number is not first:
            agree = False
    if first is _TOP or agree:
        return first
    number = numbering.joins.setdefault(_intern(numbering, (block, *incoming)), own)
    if number in numbering.widths:
        known = numbering.widths[number]
        widest = None if known is None or widest is None else max(known, widest)
        if widest == known:
            return number
        numbering.changed = True
    numbering.widths[number] = widest
    return number


def _entry_contents(
    numbering: _Numbering, block: Block, edges: list[BlockEdge]
) -> dict[StackObject, _Number]:
    """What each slot `block` needs holds at its top. A function of many
    branches passes most slots by most joins, so the edges are compared
    before `_join()` is asked, which returns what they agree on."""
    needed = numbering.needed.get(block, ())
    if not needed:
        return {}
    old = numbering.entries.get(block, {})
    passed = [numbering.exits.get(edge.source, _NOTHING) for edge in edges]
    contents: dict[StackObject, _Number] = {}
    for slot in needed:
        if passed:
            number = passed[0].get(slot, _TOP)
            for other in passed:
                if other.get(slot, _TOP) is not number:
                    number = _join(
                        numbering,
                        block,
                        _intern(numbering, ("entry", block, slot)),
                        tuple(slots.get(slot, _TOP) for slots in passed),
                    )
                    break
        else:
            number = _intern(numbering, ("entry", block, slot))
        if old.get(slot, _TOP) is not number:
            numbering.changed = True
        contents[slot] = number
    return contents


def _walk(numbering: _Numbering) -> None:
    """Number every tracked value and slot once, blocks in reverse postorder."""
    numbering.joins.clear()
    for block in numbering.blocks:
        edges = [edge for edge in block.ins if edge.source in numbering.reachable]
        for argument in numbering.arguments.get(block, ()):
            incoming = tuple(
                _number(numbering, edge.operands[argument.number].value)
                for edge in edges
            )
            _assign(numbering, argument, _join(numbering, block, argument, incoming))
        contents = _entry_contents(numbering, block, edges)
        numbering.entries[block] = dict(contents)
        for event in numbering.events.get(block, ()):
            operation, transfer = event.operation, event.transfer
            if isinstance(transfer, Move):
                # Every operand is read before any result is written.
                moved = [
                    _low(
                        numbering,
                        _number(numbering, operation.operands[operand].value),
                        transfer.bits,
                    )
                    for operand, _ in transfer.pairs
                ]
                for (_, result), number in zip(transfer.pairs, moved, strict=True):
                    _assign(numbering, operation.results[result], number)
            elif isinstance(transfer, SlotLoad):
                slot = transfer.slot
                assert isinstance(slot, StackObject)
                _assign(
                    numbering,
                    operation.results[transfer.result],
                    _low(numbering, contents[slot], transfer.bits),
                )
            else:
                slot = transfer.slot
                assert isinstance(slot, StackObject)
                number = _low(
                    numbering,
                    _number(numbering, operation.operands[transfer.operand].value),
                    transfer.bits,
                )
                numbering.before[operation] = contents.get(slot, _TOP)
                numbering.written[operation] = number
                contents[slot] = number
        numbering.exits[block] = contents


def _candidates(
    function: MIFunction,
    slots: Collection[StackObject],
    classify: Callable[[Operation], Transfer | None],
) -> tuple[dict[Block, list[_Event]], set[StackObject]]:
    """The transfers of each block, and the slots a store may be removed
    from: those stored to more than once, by transfers of one width, of
    values in registers of one size. A slot holding a 128-bit value and a
    256-bit one is left alone: a copy of the first need not copy all that
    a store of the second's size writes."""
    events: dict[Block, list[_Event]] = {}
    stores: dict[StackObject, int] = {}
    widths: dict[StackObject, tuple[int | None, int]] = {}
    mixed: set[StackObject] = set()
    for block in function.blocks:
        for operation in block.operations:
            transfer = classify(operation)
            if transfer is None:
                continue
            if isinstance(transfer, Move):
                events.setdefault(block, []).append(_Event(operation, transfer))
                continue
            slot = transfer.slot
            if not isinstance(slot, StackObject) or slot not in slots:
                continue
            if isinstance(transfer, SlotStore):
                value = operation.operands[transfer.operand].value
                stores[slot] = stores.get(slot, 0) + 1
            else:
                value = operation.results[transfer.result]
            width = (transfer.bits, _units(value))
            if widths.setdefault(slot, width) != width:
                mixed.add(slot)
            events.setdefault(block, []).append(_Event(operation, transfer))
    candidates = {
        slot for slot, count in stores.items() if count > 1 and slot not in mixed
    }
    return events, candidates


def _needed_slots(
    blocks: list[Block],
    reachable: set[Block],
    events: dict[Block, list[_Event]],
) -> dict[Block, list[StackObject]]:
    """The slots each block reads or stores to before it has stored to them
    itself, and those its successors need that it does not store to: what
    it has to know of its predecessors' ends."""
    stored: dict[Block, set[StackObject]] = {}
    needed: dict[Block, dict[StackObject, None]] = {}
    pending: list[tuple[Block, StackObject]] = []
    for block in blocks:
        written: set[StackObject] = set()
        for event in events.get(block, ()):
            transfer = event.transfer
            if isinstance(transfer, Move):
                continue
            slot = transfer.slot
            assert isinstance(slot, StackObject)
            if slot not in written:
                pending.append((block, slot))
            if isinstance(transfer, SlotStore):
                written.add(slot)
        stored[block] = written
    while pending:
        block, slot = pending.pop()
        slots = needed.setdefault(block, {})
        if slot in slots:
            continue
        slots[slot] = None
        for edge in block.ins:
            source = edge.source
            if source in reachable and slot not in stored[source]:
                pending.append((source, slot))
    return {block: list(slots) for block, slots in needed.items()}


def remove_filled_stores(
    function: MIFunction,
    slots: Collection[StackObject],
    classify: Callable[[Operation], Transfer | None],
) -> int:
    """Remove the stores into `slots` that write what the slot holds on
    every path to them; return how many went.

    `slots` are private to the allocator, written only by the operations
    `classify` takes for a `SlotStore`. Call it once the function's stores
    and edge transfers are complete.
    """
    events, candidates = _candidates(function, slots, classify)
    if not candidates:
        return 0
    blocks = postorder((function.entry(),), successors=successor_blocks)
    blocks.reverse()
    reachable = set(blocks)
    tracked: set[Value] = set()
    for block in blocks:
        kept: list[_Event] = []
        for event in events.get(block, ()):
            operation, transfer = event.operation, event.transfer
            if isinstance(transfer, Move):
                if any(
                    is_arbitrary_instance(operation.operands[operand].value)
                    for operand, _ in transfer.pairs
                ):
                    continue
                tracked.update(operation.results[r] for _, r in transfer.pairs)
            elif transfer.slot not in candidates:
                continue
            elif isinstance(transfer, SlotLoad):
                tracked.add(operation.results[transfer.result])
            kept.append(event)
        events[block] = kept
    arguments: dict[Block, list[Value]] = {}
    for block in blocks:
        if not block.ins:
            continue
        joined = [
            argument
            for argument in block.arguments
            if isinstance(argument.type, (RegisterClassResult, FixedRegisterResult))
            and not any(
                is_arbitrary_instance(edge.operands[argument.number].value)
                for edge in block.ins
            )
        ]
        if joined:
            arguments[block] = joined
            tracked.update(joined)
    numbering = _Numbering(
        blocks,
        reachable,
        events,
        arguments,
        _needed_slots(blocks, reachable, events),
        tracked,
    )
    walks = 0
    while True:
        numbering.changed = False
        _walk(numbering)
        if not numbering.changed:
            break
        # A handful of walks is the rule; without an end to them a number
        # is going back and forth, which is a bug here.
        walks += 1
        assert walks <= len(blocks) + _SPARE_WALKS, "numbering does not settle"
    removed = 0
    for operation, held in numbering.before.items():
        if held is _TOP or held is not numbering.written[operation]:
            continue
        transfer = classify(operation)
        assert isinstance(transfer, SlotStore)
        if is_arbitrary_instance(operation.operands[transfer.operand].value):
            continue
        state = next(
            operand.value
            for operand in operation.operands
            if isinstance(operand.value.type, StateType)
        )
        for result in operation.results:
            assert isinstance(result.type, StateType)
            replace_uses_with(result, state)
            function.value_names.pop(result, None)
        invalidate_operation(operation)
        removed += 1
    return removed
