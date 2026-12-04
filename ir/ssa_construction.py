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

See doc/ssa_construction.md for the algorithm and its limits.
"""

from __future__ import annotations

from collections import Counter, deque
from dataclasses import dataclass, field

from ir.ir import Block, BlockEdgeOperand, Type, Value
from ir.mutate import remove_block_argument, replace_uses_with


@dataclass(slots=True)
class SSAConstruct:
    block_values: dict[Block, BlockValues] = field(default_factory=dict, repr=False)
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
    values: list[Value | None] = field(default_factory=list, repr=False)
    block_arguments: list[BlockArgumentIndex] = field(default_factory=list, repr=False)
    predecessors_sealed: bool = False


def ssa_values(construct: SSAConstruct, block: Block) -> BlockValues:
    """Return the construction state for a block, creating it on first use."""
    bv = construct.block_values.get(block)
    if bv is None:
        bv = BlockValues(block, construct)
        construct.block_values[block] = bv
    return bv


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
    while len(bv.values) <= index:
        bv.values.append(None)
    value = bv.values[index]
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
    while len(bv.values) <= index:
        bv.values.append(None)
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
