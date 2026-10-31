from __future__ import annotations

from collections.abc import Iterator, Sequence
from dataclasses import dataclass, field
from typing import Any


@dataclass(slots=True, frozen=True)
class Trait:
    name: str

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, frozen=True)
class OperationName:
    name: str
    namespace: str | None = field(default=None, kw_only=True)
    text_name: str | None = field(default=None, kw_only=True)
    traits: set[Trait] = field(init=False, default_factory=set)

    def has_trait(self, trait: Trait) -> bool:
        return trait in self.traits

    __eq__ = object.__eq__
    __hash__ = object.__hash__


TERMINATOR = Trait("TERMINATOR")
KEEP = Trait("KEEP")
BLOCK = OperationName("BLOCK")
INVALID = OperationName("INVALID")


@dataclass(slots=True, repr=False, eq=False)
class ValueProducer:
    """An SSA definition site, identified by its opcode."""

    name: OperationName

    def has_trait(self, trait: Trait) -> bool:
        return self.name.has_trait(trait)


@dataclass(slots=True, repr=False)
class Operand:
    """An input, initially INVALID_VALUE if unresolved; mutate with set()/clear()."""

    value: Value
    number: int

    def __post_init__(self) -> None:
        value = self.value
        if value is not INVALID_VALUE:
            value.uses.append(self)

    def set(self, value: Value) -> None:
        prev_value = self.value
        if prev_value is not INVALID_VALUE:
            prev_value.uses.remove(self)
        self.value = value
        if value is not INVALID_VALUE:
            value.uses.append(self)

    def clear(self) -> None:
        prev_value = self.value
        if prev_value is not INVALID_VALUE:
            prev_value.uses.remove(self)
        self.value = INVALID_VALUE

    def __repr__(self) -> str:
        return f"<{type(self).__name__} {self.number}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class Value:
    """An SSA value, numbered in its owner's arguments or results."""

    uses: list[Operand] = field(init=False, default_factory=list)
    type: Type
    owner: ValueProducer
    number: int

    def __repr__(self) -> str:
        if self is INVALID_VALUE:
            return "<INVALID_VALUE>"
        return f"<Value {self.number} of {self.owner.name.name}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class OpOperand(Operand):
    owner: Operation

    def __repr__(self) -> str:
        return f"<OpOperand {self.number} of {self.owner.name.name}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class BlockEdgeOperand(Operand):
    owner: BlockEdge

    def __repr__(self) -> str:
        return f"<BlockEdgeOperand {self.number} of {self.owner!r}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


class Type:
    __slots__ = ()


@dataclass(slots=True, repr=False)
class Block(ValueProducer):
    name: OperationName = field(init=False, default=BLOCK)
    ins: list[BlockEdge] = field(init=False, default_factory=list)
    outs: list[BlockEdge] = field(init=False, default_factory=list)
    arguments: list[Value] = field(default_factory=list)
    operations: list[Operation] = field(default_factory=list)
    parent: Region | None = None

    # What a dialect records about the block as a whole, as `properties` of an
    # Operation does for an operation; MIR keeps its alignment there.
    properties: Any = field(init=False, default=None)

    def __iter__(self) -> Iterator[Operation]:
        return iter(self.operations)

    def terminator(self) -> Operation:
        return self.operations[-1]

    def add_argument(self, type: Type) -> Value:
        arguments = self.arguments
        index = len(arguments)
        argument = Value(type, self, index)
        arguments.append(argument)
        return argument

    def add_successor(self, dest: Block, values: Sequence[Value] = ()) -> BlockEdge:
        """Append an edge to both endpoints, with operands in the given order."""
        return self.insert_successor(len(self.outs), dest, values)

    def insert_successor(
        self, index: int, dest: Block, values: Sequence[Value] = ()
    ) -> BlockEdge:
        """Insert an edge to `dest` at `index` in `self.outs`, using `values`."""
        assert 0 <= index <= len(self.outs)
        edge = BlockEdge(self, dest)
        for value in values:
            edge.add_operand(value)
        self.outs.insert(index, edge)
        dest.ins.append(edge)
        return edge

    def __repr__(self) -> str:
        if self is INVALID_BLOCK:
            return "<INVALID_BLOCK>"
        return object.__repr__(self)

    __hash__ = object.__hash__
    __eq__ = object.__eq__


# Shared construction/teardown sentinels. They are not part of any region;
# INVALID_VALUE deliberately has no registered uses.
INVALID_BLOCK = Block()
INVALID_BLOCK.name = INVALID
INVALID_VALUE = Value(Type(), INVALID_BLOCK, -1)


@dataclass(slots=True, repr=False)
class BlockEdge:
    """A CFG edge, linked in both source.outs and dest.ins. Edges also contain operands
    connecting values with the destination block's arguments.
    """

    source: Block
    dest: Block
    operands: list[BlockEdgeOperand] = field(default_factory=list)

    def add_operand(self, value: Value = INVALID_VALUE) -> BlockEdgeOperand:
        operand = BlockEdgeOperand(value, len(self.operands), self)
        self.operands.append(operand)
        return operand

    def __repr__(self) -> str:
        return f"<BlockEdge {self.source!r} -> {self.dest!r}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


def successor_blocks(block: Block) -> list[Block]:
    return [edge.dest for edge in block.outs]


def predecessor_blocks(block: Block) -> list[Block]:
    return [edge.source for edge in block.ins]


@dataclass(slots=True, repr=False)
class Region:
    blocks: list[Block] = field(init=False, default_factory=list)
    container: Operation | None

    def __iter__(self) -> Iterator[Block]:
        return iter(self.blocks)

    def __repr__(self) -> str:
        return f"<{type(self).__name__} of {len(self.blocks)} blocks>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class Operation(ValueProducer):
    """An instruction; detached operations have block INVALID_BLOCK."""

    block: Block = INVALID_BLOCK
    operands: list[OpOperand] = field(init=False, default_factory=list)
    results: list[Value] = field(init=False, default_factory=list)
    properties: object = None

    def props[P](self, properties_type: type[P]) -> P:
        """The existing properties, checked against the requested class."""
        properties = self.properties
        assert isinstance(properties, properties_type), (
            f"{self.name.name} properties: expected {properties_type.__name__}, "
            f"got {type(properties).__name__}"
        )
        return properties

    def add_operand(self, value: Value = INVALID_VALUE) -> OpOperand:
        operands = self.operands
        operand = OpOperand(value, len(operands), self)
        operands.append(operand)
        return operand

    def insert_operand(self, index: int, value: Value = INVALID_VALUE) -> OpOperand:
        operands = self.operands
        assert index <= len(operands)
        operand = OpOperand(value, index, self)
        for op in operands[index:]:
            op.number += 1
        operands.insert(index, operand)
        return operand

    def set_operand(self, index: int, value: Value) -> None:
        operand = self.operands[index]
        assert isinstance(operand, OpOperand)
        operand.set(value)

    def add_result(self, type: Type) -> Value:
        results = self.results
        result = Value(type, self, len(results))
        results.append(result)
        return result

    def __repr__(self) -> str:
        block = self.block
        where = "detached" if block is INVALID_BLOCK else f"in {block!r}"
        return f"<Operation {self.name.name} {where}>"

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def value_block(value: Value | Operation) -> Block:
    """The defining block, or INVALID_BLOCK for a detached operation."""
    owner = value.owner if isinstance(value, Value) else value
    if isinstance(owner, Block):
        return owner
    assert isinstance(owner, Operation)
    return owner.block
