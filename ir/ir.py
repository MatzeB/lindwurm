from __future__ import annotations

from collections.abc import Iterator, Sequence
from dataclasses import dataclass, field
from typing import Any


@dataclass(slots=True, repr=False)
class IROperand:
    _value: Value | None
    number: int

    def __post_init__(self) -> None:
        value = self._value
        if value is not None:
            value.uses.append(self)

    def set(self, value: Value) -> None:
        prev_value = self._value
        if prev_value is not None:
            prev_value.uses.remove(self)
        self._value = value
        value.uses.append(self)

    def clear(self) -> None:
        prev_value = self._value
        if prev_value is not None:
            prev_value.uses.remove(self)
        self._value = None

    @property
    def value(self) -> Value:
        assert self._value is not None
        return self._value

    def __repr__(self) -> str:
        return f"<{type(self).__name__} {self.number}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class Value:
    uses: list[IROperand] = field(init=False, default_factory=list)
    type: Type

    def __repr__(self) -> str:
        return f"<{type(self).__name__}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class OpOperand(IROperand):
    owner: Operation

    def __repr__(self) -> str:
        return f"<OpOperand {self.number} of {self.owner.name.name}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class BlockEdgeOperand(IROperand):
    owner: BlockEdge

    def __repr__(self) -> str:
        return f"<BlockEdgeOperand {self.number} of {self.owner!r}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


class Type:
    __slots__ = ()


@dataclass(slots=True, repr=False)
class BlockArgument(Value):
    _owner: Block | None
    index: int
    name: str | None = None

    @property
    def owner(self) -> Block:
        owner = self._owner
        assert owner is not None
        return owner

    def __repr__(self) -> str:
        return f"<BlockArgument {self.index} of {self._owner!r}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class OpResult(Value):
    owner: Operation
    number: int

    def __repr__(self) -> str:
        return f"<OpResult {self.number} of {self.owner.name.name}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class BlockEdge:
    """A CFG edge, linked in both source.outs and dest.ins. Edges also contain operands
    connecting values with the `dest` blocks `BlockArgument`s.
    """

    source: Block
    dest: Block
    operands: list[BlockEdgeOperand] = field(default_factory=list)

    def add_operand(self, value: Value | None = None) -> BlockEdgeOperand:
        operand = BlockEdgeOperand(value, len(self.operands), self)
        self.operands.append(operand)
        return operand

    def __repr__(self) -> str:
        return f"<BlockEdge {self.source.name} -> {self.dest.name}>"

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, repr=False)
class Block:
    ins: list[BlockEdge] = field(init=False, default_factory=list)
    outs: list[BlockEdge] = field(init=False, default_factory=list)
    arguments: list[BlockArgument] = field(default_factory=list)
    operations: list[Operation] = field(default_factory=list)
    parent: Region | None = None

    name: str | None = field(init=False, default=None)
    # What a dialect records about the block as a whole, as `properties` of an
    # Operation does for an operation; MIR keeps its alignment there.
    properties: Any = field(init=False, default=None)

    def __iter__(self) -> Iterator[Operation]:
        return iter(self.operations)

    def terminator(self) -> Operation:
        return self.operations[-1]

    def add_argument(self, type: Type) -> BlockArgument:
        arguments = self.arguments
        index = len(arguments)
        argument = BlockArgument(type, self, index)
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
        return f"<Block {self.name}>"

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


@dataclass(slots=True, frozen=True)
class Trait:
    name: str

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True, frozen=True)
class OperationName:
    name: str
    traits: set[Trait] = field(init=False, default_factory=set)

    def has_trait(self, trait: Trait) -> bool:
        return trait in self.traits

    __eq__ = object.__eq__
    __hash__ = object.__hash__


TERMINATOR = Trait("TERMINATOR")
KEEP = Trait("KEEP")


@dataclass(slots=True, repr=False)
class Operation:
    name: OperationName
    _block: Block | None = None
    operands: list[OpOperand] = field(init=False, default_factory=list)
    results: list[OpResult] = field(init=False, default_factory=list)
    properties: Any = None

    def __init__(
        self,
        name: OperationName,
        block: Block | None = None,
        properties: Any = None,
    ) -> None:
        self.name = name
        self._block = block
        self.operands = []
        self.results = []
        self.properties = properties

    @property
    def block(self) -> Block:
        block = self._block
        assert block is not None
        return block

    @block.setter
    def block(self, block: Block) -> None:
        self._block = block

    def add_operand(self, value: Value | None = None) -> OpOperand:
        operands = self.operands
        operand = OpOperand(value, len(operands), self)
        operands.append(operand)
        return operand

    def insert_operand(self, index: int, value: Value | None = None) -> OpOperand:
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

    def add_result(self, type: Type) -> OpResult:
        results = self.results
        result = OpResult(type, self, len(results))
        results.append(result)
        return result

    def has_trait(self, trait: Trait) -> bool:
        return self.name.has_trait(trait)

    def __repr__(self) -> str:
        block = self._block
        where = "detached" if block is None else f"in {block.name}"
        return f"<Operation {self.name.name} {where}>"

    __eq__ = object.__eq__
    __hash__ = object.__hash__
