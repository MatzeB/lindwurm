"""Construct SSA lazily with block arguments and explicit edge operands.

Use one SSAConstruct per region and one integer index per logical variable.
Read and write each block in instruction order. Seal its predecessors once
all incoming edges and their source blocks' final writes are known; the source
blocks need not themselves be sealed. Reads in an unsealed block create
incomplete arguments, which sealing fills and simplifies. Blocks with no
predecessors retain arguments for otherwise undefined inputs.

Existing arguments and instruction operands are preserved. Incoming operands
for helper-created arguments may remain unset until sealing. Do not change a
sealed block's predecessors or externally remove arguments during construction.
Attach returned values to IR uses before later sealing can replace them, or
read them again afterwards. The helper updates its own cached values lazily.

Where all edges and all blocks' final writes are known before the first read,
`SSAConstruct(sealed=True)` has every block sealed from the start, so that the
construction touches only the blocks it reads, writes or walks through.
Where reads come before the last write, `ssa_seal_all()` declares the same once
the writes are done. Where all variables are written in the same blocks,
`ssa_share_definitions()` finds once which of them reaches each block, and reads
go there instead of walking every block between for each variable.

See doc/ssa_construction.md for the algorithm and its limits.
"""

from __future__ import annotations

from collections import Counter, deque
from collections.abc import Iterable
from dataclasses import dataclass, field

from ir.ir import Block, Type, Value
from ir.mutate import remove_block_argument, replace_uses_with


@dataclass(slots=True)
class SSAConstruct:
    # Whether blocks are sealed when they are first seen.
    sealed: bool = False
    block_values: dict[Block, BlockValues] = field(default_factory=dict, repr=False)
    # Per block, the one whose last values it starts with: itself where it
    # needs arguments (`ssa_share_definitions()`).
    _sources: dict[Block, Block] = field(default_factory=dict, repr=False)
    _pending: deque[BlockArgumentIndex] = field(default_factory=deque, repr=False)
    _simplify: deque[Value] = field(default_factory=deque, repr=False)
    # Per complete argument, the values its incoming edges pass other than
    # itself, with the number of edges passing each: whether it is trivial,
    # without reading its edges.
    _incoming: dict[Value, Counter[Value]] = field(default_factory=dict, repr=False)
    # Per value, the arguments its uses on edges feed, with the number of
    # such uses, in the order of the first of them in its use list: the users
    # a replacement of the value queues, without reading its uses. Arguments
    # removed since are left in, and skipped.
    _feeds: dict[Value, dict[Value, int]] = field(default_factory=dict, repr=False)
    _replacements: dict[Value, Value] = field(default_factory=dict, repr=False)


@dataclass(slots=True, frozen=True)
class BlockArgumentIndex:
    block_argument: Value = field(repr=False)
    index: int


@dataclass(slots=True)
class BlockValues:
    block: Block = field(repr=False)
    construct: SSAConstruct = field(repr=False)
    # Variable numbers are shared by the region. A block may only know
    # about one spill slot with a high index.
    values: dict[int, Value] = field(default_factory=dict, repr=False)
    block_arguments: list[BlockArgumentIndex] = field(default_factory=list, repr=False)
    predecessors_sealed: bool = False


def ssa_values(construct: SSAConstruct, block: Block) -> BlockValues:
    """Return the construction state for a block, creating it on first use."""
    bv = construct.block_values.get(block)
    if bv is None:
        bv = BlockValues(block, construct, predecessors_sealed=construct.sealed)
        construct.block_values[block] = bv
    return bv


def ssa_seal_all(construct: SSAConstruct) -> None:
    """Seal every block of the region, those not seen yet as they are."""
    construct.sealed = True
    for bv in list(construct.block_values.values()):
        ssa_seal_predecessors(bv)


def ssa_share_definitions(
    construct: SSAConstruct, definitions: Iterable[Block], readers: Iterable[Block]
) -> None:
    """Declare that every variable is written in all of `definitions` and
    nowhere else, and that reads come from `readers` only.

    Then a block that one definition reaches on all paths starts with what
    that block leaves behind, and only the blocks where different ones meet
    need arguments, for every variable alike. Find both for the blocks
    between, in one walk back from the readers.
    """
    defining = set(definitions)
    # Predecessors first, but for back edges.
    order: list[Block] = []
    seen: set[Block] = set()
    for reader in readers:
        stack = [(reader, False)]
        while stack:
            block, expanded = stack.pop()
            if expanded:
                order.append(block)
                continue
            if block in seen:
                continue
            seen.add(block)
            stack.append((block, True))
            stack.extend(
                (edge.source, False)
                for edge in block.ins
                if edge.source not in defining and edge.source not in seen
            )
    sources = construct._sources
    changed = True
    while changed:
        changed = False
        for block in order:
            if sources.get(block) is block:
                continue
            reaching: Block | None = None
            for edge in block.ins:
                source = edge.source
                if source not in defining:
                    # None for a back edge not reached yet.
                    known = sources.get(source)
                    if known is None:
                        continue
                    source = known
                if reaching is None:
                    reaching = source
                elif reaching is not source:
                    reaching = block
                    break
            if reaching is None:
                if block.ins:
                    continue
                reaching = block
            if sources.get(block) is not reaching:
                sources[block] = reaching
                changed = True


def ssa_arguments(construct: SSAConstruct) -> list[Value]:
    """The complete arguments that construction has made and kept."""
    return list(construct._incoming)


def _canonical(construct: SSAConstruct, value: Value) -> Value:
    replacements = construct._replacements
    path: list[Value] = []
    while value in replacements:
        path.append(value)
        value = replacements[value]
    for previous in path:
        replacements[previous] = value
    return value


def _pad_edges(block: Block) -> None:
    """Reserve argument positions even while their values are still unknown."""
    for edge in block.ins:
        assert len(edge.operands) <= len(block.arguments)
        while len(edge.operands) < len(block.arguments):
            edge.add_operand()


def _read(bv: BlockValues, index: int, type: Type) -> Value:
    assert index >= 0
    value = bv.values.get(index)
    sources = bv.construct._sources
    while value is None and bv.predecessors_sealed:
        source = sources.get(bv.block, bv.block)
        if source is bv.block:
            break
        bv = ssa_values(bv.construct, source)
        value = bv.values.get(index)
    if value is not None:
        value = _canonical(bv.construct, value)
        bv.values[index] = value
        return value

    argument = bv.block.add_argument(type)
    _pad_edges(bv.block)
    # Publish before walking predecessors, to break cycles through this block.
    bv.values[index] = argument
    pending = BlockArgumentIndex(argument, index)
    if bv.predecessors_sealed:
        bv.construct._pending.append(pending)
    else:
        bv.block_arguments.append(pending)
    return argument


def ssa_read(bv: BlockValues, index: int, type: Type) -> Value:
    """Read the current definition, creating and resolving arguments as needed."""
    value = _read(bv, index, type)
    _drain(bv.construct)
    return _canonical(bv.construct, value)


def ssa_write(bv: BlockValues, index: int, value: Value) -> None:
    """Record a local definition, without replacing earlier reads of the index."""
    assert index >= 0
    bv.values[index] = _canonical(bv.construct, value)


def _fill(construct: SSAConstruct, pending: BlockArgumentIndex) -> None:
    argument = pending.block_argument
    assert isinstance(argument.owner, Block)
    incoming: Counter[Value] = Counter()
    feeds = construct._feeds
    for edge in argument.owner.ins:
        predecessor = ssa_values(construct, edge.source)
        value = _read(predecessor, pending.index, argument.type)
        edge.operands[argument.number].set(value)
        fed = feeds.setdefault(value, {})
        fed[argument] = fed.get(argument, 0) + 1
        if value is not argument:
            incoming[value] += 1
    construct._incoming[argument] = incoming
    construct._simplify.append(argument)


def _simplify(construct: SSAConstruct, argument: Value) -> None:
    incoming = construct._incoming.get(argument)
    # Trivial when all its inputs other than itself are one value. No input,
    # or only self references: do not invent an undefined value.
    if incoming is None or len(incoming) != 1:
        return
    (same,) = incoming

    # Replacing this argument can make the arguments it feeds trivial too:
    # their inputs from it now come from `same`.
    fed = construct._feeds.pop(argument, {})
    complete = construct._incoming
    users = [user for user in fed if user is not argument and user in complete]
    into = construct._feeds.setdefault(same, {})
    for user in users:
        count = fed[user]
        counts = complete[user]
        assert counts[argument] == count
        del counts[argument]
        if user is not same:
            counts[same] += count
        into[user] = into.get(user, 0) + count
    replace_uses_with(argument, same)
    remove_block_argument(argument)
    construct._replacements[argument] = same
    del complete[argument]
    construct._simplify.extend(users)


def _drain(construct: SSAConstruct) -> None:
    # Explicit queues keep both predecessor discovery and cascading trivial
    # argument removal independent of Python's recursion limit.
    while construct._pending:
        _fill(construct, construct._pending.popleft())
    while construct._simplify:
        _simplify(construct, construct._simplify.popleft())


def ssa_seal_predecessors(bv: BlockValues) -> None:
    """Finish incoming definitions; repeat sealing is harmless.

    New incoming edges and changes to predecessor definitions are forbidden
    afterwards. Further reads and writes within this block remain possible,
    provided its final definitions have not yet been consumed by successors.
    """
    if bv.predecessors_sealed:
        return
    # Seal even if there are no pending reads. A later read must resolve now.
    bv.predecessors_sealed = True
    _pad_edges(bv.block)
    bv.construct._pending.extend(bv.block_arguments)
    bv.block_arguments.clear()
    _drain(bv.construct)
