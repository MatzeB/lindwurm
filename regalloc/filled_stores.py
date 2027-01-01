"""Remove spill stores into slots that hold the stored value already.

`remove_filled_stores()` runs on allocated MIR, once every store, reload and
edge transfer is in place. A store is removed when, on every path to it, the
last store into its slot wrote the same bits: the bytes of the frame stay what
they were at every point of the function, so nothing else has to change, and
whatever only fed the removed store is left to dead-code removal.

"The same bits" is proven by value numbering over the allocator's transfers,
which the target recognizes as for regalloc/check.py (`Move`, `SlotStore`,
`SlotConstant`, `SlotLoad`): a copy holds what its source holds, a reload what
its slot holds, a block argument what its edges pass when they all pass the
same, and so does a slot at the top of a block. Two of those in one block that
receive the same on every edge hold the same, which is how a slot is found to
hold a loop's block argument: on each edge into the header it was stored what
the argument receives there. An immediate is known by its number, apart from
any register that holds the same. A slot nothing has stored to yet holds
something of its own. Everything else, an uncommitted ARBITRARY included, holds
a value of its own.

The numbering is optimistic (Simpson's RPO algorithm): an edge not visited yet
does not speak against the others, and the walk repeats until nothing changes.
See doc/regalloc_spills.md, "Stores into a filled slot".
"""

from __future__ import annotations

from bisect import bisect_right
from collections.abc import Callable, Collection, Iterable
from dataclasses import dataclass, field

from graph.dfs import postorder
from graph.dominance import (
    DominatorTree,
    DomTreeNode,
    compute_dominator_tree,
    dominance_frontiers,
)
from ir.ir import (
    Block,
    BlockEdge,
    Operation,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation, replace_uses_with
from mir.arbitrary import is_arbitrary_instance
from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.mistack import StackObject
from mir.mistate import StateType

from .check import Move, SlotConstant, SlotLoad, SlotStore, Transfer


class _Top:
    """What an edge not visited yet passes: nothing known against it."""

    __slots__ = ()


_TOP = _Top()

# The walks allowed beyond one per block before the numbering counts as not
# converging.
_SPARE_WALKS = 16

# Maximum predecessor pairs examined for one missed equality. Each store
# has the same budget regardless of which other stores were considered.
_EQUALITY_EDGE_LIMIT = 128

# A value number: the value, slot entry or interned tuple that stands for
# everything proven to hold the same bits. Compared by identity.
type _Number = object


@dataclass(slots=True)
class _Event:
    """A transfer of one block, in schedule order."""

    operation: Operation
    transfer: Transfer


type _SlotDefinition = Operation | _SlotJoin | StackObject


@dataclass(slots=True, eq=False)
class _SlotJoin:
    """The contents of one slot where its reaching stores meet."""

    block: Block
    incoming: tuple[_SlotDefinition, ...] = field(default=(), repr=False)
    number: _Number = field(default=_TOP, repr=False)


@dataclass(slots=True)
class _SlotSources:
    # Each load or store reads the value of its reaching definition.
    reaching: dict[Operation, _SlotDefinition] = field(default_factory=dict)
    joins: dict[Block, list[_SlotJoin]] = field(default_factory=dict)


@dataclass(slots=True)
class _Numbering:
    blocks: list[Block]
    edges: dict[Block, list[BlockEdge]]
    events: dict[Block, list[_Event]]
    # The register block arguments that take what their edges pass.
    arguments: dict[Block, list[Value]]
    slots: _SlotSources
    # The values a walk gives a number: results of moves and reloads, and
    # the arguments above. Any other value is its own number.
    tracked: set[Value]
    numbers: dict[Value, _Number] = field(default_factory=dict)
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


def register_units_of(value: Value) -> int:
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


def _slot_number(numbering: _Numbering, definition: _SlotDefinition) -> _Number:
    if isinstance(definition, Operation):
        return numbering.written.get(definition, _TOP)
    if isinstance(definition, _SlotJoin):
        return definition.number
    # A slot has its own initial value before any store.
    return definition


def _join_block(numbering: _Numbering, number: _Number) -> Block | None:
    if isinstance(number, _SlotJoin):
        return number.block
    if (
        isinstance(number, Value)
        and isinstance(number.owner, Block)
        and number in numbering.tracked
    ):
        return number.owner
    return None


def _edge_numbers(
    numbering: _Numbering, join: _Number, block: Block
) -> Iterable[_Number]:
    if isinstance(join, _SlotJoin):
        return (_slot_number(numbering, source) for source in join.incoming)
    assert isinstance(join, Value)
    return (
        _number(numbering, edge.operands[join.number].value)
        for edge in numbering.edges[block]
    )


def _available_on_entry(
    tree: DominatorTree[Block], number: _Number, block: Block
) -> bool:
    if isinstance(number, Value):
        definition = value_block(number)
    elif isinstance(number, _SlotJoin):
        definition = number.block
    elif isinstance(number, StackObject):
        return True
    else:
        return isinstance(number, tuple) and number[0] == "constant"
    return definition is not block and tree.dominates(definition, block)


def _equal_reaching_numbers(
    numbering: _Numbering, tree: DominatorTree[Block], left: _Number, right: _Number
) -> bool:
    """Prove equality at the store by comparing corresponding incoming edges.

    A slot can pass through a register join with no store frontier of its
    own there. Project the later join onto its predecessors while keeping
    the earlier, dominating number fixed. For joins at the same entry,
    advance both together. The visited pairs are obligations of this one
    proof: a back edge may repeat a pair, but every path into the cycle
    must also agree before any store is removed.
    """
    pending = [(left, right)]
    seen: set[tuple[_Number, _Number]] = set()
    remaining = _EQUALITY_EDGE_LIMIT
    while pending:
        pair = pending.pop()
        left, right = pair
        if left is _TOP or right is _TOP:
            return False
        if left is right or pair in seen:
            continue
        seen.add(pair)
        left_block = _join_block(numbering, left)
        right_block = _join_block(numbering, right)
        if left_block is not None and left_block is right_block:
            block = left_block
            incoming = zip(
                _edge_numbers(numbering, left, block),
                _edge_numbers(numbering, right, block),
                strict=True,
            )
        elif left_block is not None and _available_on_entry(tree, right, left_block):
            block = left_block
            incoming = (
                (source, right) for source in _edge_numbers(numbering, left, block)
            )
        elif right_block is not None and _available_on_entry(tree, left, right_block):
            block = right_block
            incoming = (
                (left, source) for source in _edge_numbers(numbering, right, block)
            )
        else:
            return False
        remaining -= len(numbering.edges[block])
        if remaining < 0:
            return False
        pending.extend(incoming)
    return True


def _walk(numbering: _Numbering) -> None:
    """Number every tracked value and slot once, blocks in reverse postorder."""
    numbering.joins.clear()
    for block in numbering.blocks:
        edges = numbering.edges[block]
        for argument in numbering.arguments.get(block, ()):
            incoming = tuple(
                _number(numbering, edge.operands[argument.number].value)
                for edge in edges
            )
            _assign(numbering, argument, _join(numbering, block, argument, incoming))
        for join in numbering.slots.joins.get(block, ()):
            incoming = tuple(_slot_number(numbering, item) for item in join.incoming)
            number = _join(numbering, block, join, incoming)
            if number is not join.number:
                join.number = number
                numbering.changed = True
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
                definition = numbering.slots.reaching[operation]
                _assign(
                    numbering,
                    operation.results[transfer.result],
                    _low(numbering, _slot_number(numbering, definition), transfer.bits),
                )
            else:
                definition = numbering.slots.reaching[operation]
                stored = (
                    _intern(numbering, ("constant", transfer.constant))
                    if isinstance(transfer, SlotConstant)
                    else _number(numbering, operation.operands[transfer.operand].value)
                )
                number = _low(numbering, stored, transfer.bits)
                numbering.before[operation] = _slot_number(numbering, definition)
                if numbering.written.get(operation, _TOP) is not number:
                    numbering.changed = True
                numbering.written[operation] = number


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
    widths: dict[StackObject, int | None] = {}
    units: dict[StackObject, int] = {}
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
            if not isinstance(transfer, SlotLoad):
                stores[slot] = stores.get(slot, 0) + 1
            if widths.setdefault(slot, transfer.bits) != transfer.bits:
                mixed.add(slot)
            if not isinstance(transfer, SlotConstant):
                size = register_units_of(
                    operation.operands[transfer.operand].value
                    if isinstance(transfer, SlotStore)
                    else operation.results[transfer.result]
                )
                if units.setdefault(slot, size) != size:
                    mixed.add(slot)
            events.setdefault(block, []).append(_Event(operation, transfer))
    candidates = {
        slot for slot, count in stores.items() if count > 1 and slot not in mixed
    }
    return events, candidates


@dataclass(slots=True)
class _SlotAccesses:
    stores: dict[Block, Operation] = field(default_factory=dict)
    reads_at_entry: list[tuple[Block, Operation]] = field(default_factory=list)


def _frontier_closure(
    stores: dict[Block, Operation], frontiers: dict[Block, dict[Block, None]]
) -> set[Block]:
    pending = list(stores)
    joins: set[Block] = set()
    while pending:
        for join in frontiers[pending.pop()]:
            if join not in joins:
                joins.add(join)
                if join not in stores:
                    pending.append(join)
    return joins


@dataclass(slots=True)
class _DefinitionRanges:
    """The innermost defining subtree at each change of dominator preorder."""

    positions: list[int]
    blocks: list[Block | None]

    def at(self, info: DomTreeNode[Block] | None) -> Block | None:
        if info is None:
            return None
        return self.blocks[bisect_right(self.positions, info.pre) - 1]


def _definition_ranges(
    tree: DominatorTree[Block], stores: dict[Block, Operation], joins: set[Block]
) -> _DefinitionRanges:
    # Each definition's subtree covers one interval. At its end the nearest
    # enclosing definition resumes, without walking or storing the blocks in
    # between. The append order also resolves coincident interval boundaries.
    nodes = sorted(
        (tree.nodes[block] for block in stores.keys() | joins),
        key=lambda node: node.pre,
    )
    positions = [-1]
    blocks: list[Block | None] = [None]
    enclosing: list[DomTreeNode[Block]] = []
    for node in nodes:
        while enclosing and enclosing[-1].last < node.pre:
            positions.append(enclosing.pop().last + 1)
            blocks.append(enclosing[-1].node if enclosing else None)
        positions.append(node.pre)
        blocks.append(node.node)
        enclosing.append(node)
    while enclosing:
        positions.append(enclosing.pop().last + 1)
        blocks.append(enclosing[-1].node if enclosing else None)
    return _DefinitionRanges(positions, blocks)


@dataclass(slots=True)
class _SlotResolver:
    slot: StackObject
    stores: dict[Block, Operation]
    ranges: _DefinitionRanges
    sources: _SlotSources
    joins: dict[Block, _SlotJoin] = field(default_factory=dict)
    pending: list[_SlotJoin] = field(default_factory=list)

    def join(self, block: Block) -> _SlotJoin:
        join = self.joins.get(block)
        if join is None:
            join = self.joins[block] = _SlotJoin(block)
            self.sources.joins.setdefault(block, []).append(join)
            self.pending.append(join)
        return join

    def at_exit(self, info: DomTreeNode[Block] | None) -> _SlotDefinition:
        block = self.ranges.at(info)
        if block is None:
            return self.slot
        store = self.stores.get(block)
        return self.join(block) if store is None else store


def _slot_sources(
    tree: DominatorTree[Block],
    blocks: list[Block],
    edges: dict[Block, list[BlockEdge]],
    events: dict[Block, list[_Event]],
) -> _SlotSources:
    """Resolve each access to a reaching store, live join or initial value."""
    sources = _SlotSources()
    accesses: dict[StackObject, _SlotAccesses] = {}
    for block in blocks:
        for event in events.get(block, ()):
            operation, transfer = event.operation, event.transfer
            if isinstance(transfer, Move):
                continue
            slot = transfer.slot
            assert isinstance(slot, StackObject)
            slot_accesses = accesses.get(slot)
            if slot_accesses is None:
                slot_accesses = accesses[slot] = _SlotAccesses()
            previous = slot_accesses.stores.get(block)
            if previous is None:
                slot_accesses.reads_at_entry.append((block, operation))
            else:
                sources.reaching[operation] = previous
            if not isinstance(transfer, SlotLoad):
                slot_accesses.stores[block] = operation

    frontiers = dominance_frontiers(tree, predecessor_blocks)
    for slot, slot_accesses in accesses.items():
        stores = slot_accesses.stores
        frontier = _frontier_closure(stores, frontiers)
        resolver = _SlotResolver(
            slot, stores, _definition_ranges(tree, stores, frontier), sources
        )
        for block, operation in slot_accesses.reads_at_entry:
            sources.reaching[operation] = (
                resolver.join(block)
                if block in frontier
                else resolver.at_exit(tree.nodes[block].idom)
            )
        # A join is only created when an access or another live join reads it.
        while resolver.pending:
            join = resolver.pending.pop()
            join.incoming = tuple(
                resolver.at_exit(tree.nodes[edge.source]) for edge in edges[join.block]
            )
    return sources


def remove_filled_stores(
    function: MIFunction,
    slots: Collection[StackObject],
    classify: Callable[[Operation], Transfer | None],
) -> int:
    """Remove the stores into `slots` that write what the slot holds on
    every path to them; return how many went.

    `slots` are private to the allocator, written only by the operations
    `classify` takes for a `SlotStore` or `SlotConstant`. Call it once the
    function's stores and edge transfers are complete.
    """
    events, candidates = _candidates(function, slots, classify)
    if not candidates:
        return 0
    blocks = postorder((function.entry(),), successors=successor_blocks)
    blocks.reverse()
    reachable = set(blocks)
    edges = {
        block: [edge for edge in block.ins if edge.source in reachable]
        for block in blocks
    }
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
    tree = compute_dominator_tree(blocks[0], predecessor_blocks, successor_blocks)
    numbering = _Numbering(
        blocks,
        edges,
        events,
        arguments,
        _slot_sources(tree, blocks, edges, events),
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
        written = numbering.written[operation]
        if held is _TOP or (
            held is not written
            and not _equal_reaching_numbers(numbering, tree, held, written)
        ):
            continue
        transfer = classify(operation)
        if isinstance(transfer, SlotStore) and is_arbitrary_instance(
            operation.operands[transfer.operand].value
        ):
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
