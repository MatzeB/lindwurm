from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass, field
from typing import Any


@dataclass(slots=True)
class IRObjectWithUseList[IRValueT: Any, IROperandT: IROperand[Any]]:
    uses: list[IROperandT] = field(init=False, default_factory=list)


@dataclass(slots=True)
class IROperand[IRValueT: IRObjectWithUseList[Any, Any]]:
    owner: Operation
    _value: IRValueT | None
    number: int

    def __init__(self, owner: Operation, value: IRValueT | None, number: int) -> None:
        self.owner = owner
        self._value = value
        self.number = number
        if value is not None:
            value.uses.append(self)

    def set(self, value: IRValueT) -> None:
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
    def value(self) -> IRValueT:
        assert self._value is not None
        return self._value

    __hash__ = object.__hash__
    __eq__ = object.__eq__


class OpOperand(IROperand["Value"]):
    pass


class BlockOperand(IROperand["Block"]):
    pass


type Operand = OpOperand | BlockOperand


class Type:
    __slots__ = ()


@dataclass(slots=True)
class Value(IRObjectWithUseList["Value", OpOperand]):
    type: Type

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True)
class BlockArgument(Value):
    _owner: Block | None
    index: int
    name: str | None = None

    @property
    def owner(self) -> Block:
        owner = self._owner
        assert owner is not None
        return owner

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True)
class OpResult(Value):
    owner: Operation
    number: int

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True)
class Block(IRObjectWithUseList["Block", BlockOperand]):
    arguments: list[BlockArgument] = field(default_factory=list)
    operations: list[Operation] = field(default_factory=list)
    parent: Region | None = None

    name: str | None = field(init=False, default=None)

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __iter__(self) -> Iterator[Operation]:
        return iter(self.operations)

    def successor_operands(self) -> list[BlockOperand]:
        result: list[BlockOperand] = []
        operations = self.operations
        if not operations:
            return []
        terminator = operations[-1]
        for operand in terminator.operands:
            if isinstance(operand, BlockOperand):
                result.append(operand)
        return result

    def predecessor_operands(self) -> list[BlockOperand]:
        return list(self.uses)

    def terminator(self) -> Operation:
        return self.operations[-1]

    def add_argument(self, type: Type) -> BlockArgument:
        arguments = self.arguments
        index = len(arguments)
        argument = BlockArgument(type, self, index)
        arguments.append(argument)
        return argument


def successor_blocks(block: Block) -> list[Block]:
    result: list[Block] = []
    for operand in block.successor_operands():
        value = operand.value
        if value is None:
            continue
        result.append(value)
    return result


def predecessor_blocks(block: Block) -> list[Block]:
    result: list[Block] = []
    for block_operand in block.predecessor_operands():
        owner = block_operand.owner
        predecessor = owner._block
        if predecessor is None:
            continue
        result.append(predecessor)
    return result


@dataclass(slots=True)
class Region:
    blocks: list[Block] = field(init=False, default_factory=list)
    container: Operation | None

    def __iter__(self) -> Iterator[Block]:
        return iter(self.blocks)


@dataclass(slots=True, frozen=True)
class Trait:
    name: str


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


@dataclass(slots=True)
class Operation:
    name: OperationName
    _block: Block | None = None
    operands: list[Operand] = field(init=False, default_factory=list)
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

    def add_block_operand(self, block: Block) -> BlockOperand:
        operands = self.operands
        operand = BlockOperand(self, block, len(operands))
        operands.append(operand)
        return operand

    def add_operand(self, value: Value | None = None) -> OpOperand:
        operands = self.operands
        operand = OpOperand(self, value, len(operands))
        operands.append(operand)
        return operand

    def insert_operand(self, index: int, value: Value | None = None) -> OpOperand:
        operands = self.operands
        assert index <= len(operands)
        operand = OpOperand(self, value, index)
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

    __eq__ = object.__eq__
    __hash__ = object.__hash__


def block_argument_op(block: Block, argument: BlockArgument) -> OpOperand:
    dest_block = argument.owner
    index = argument.index
    terminator = block.terminator()
    operands = terminator.operands
    for op in operands:
        if isinstance(op, BlockOperand) and op.value is dest_block:
            result = operands[op.number + 1 + index]
            assert isinstance(result, OpOperand)
            return result
    raise Exception(f"{dest_block} is not a successor of {block}")
