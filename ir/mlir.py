from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Generic, Iterator, TypeAlias, TypeVar

IRValueT = TypeVar("IRValueT", bound="IRObjectWithUseList[Any]")


@dataclass(slots=True)
class IROperand(Generic[IRValueT]):
    owner: Operation
    _value: IRValueT | None
    number: int


@dataclass(slots=True)
class IRObjectWithUseList(Generic[IRValueT]):
    uses: list[IROperand[IRValueT]] = field(init=False, default_factory=list)


def replace_uses_with(object: IRValueT, replacement: IRValueT) -> None:
    if object is replacement:
        return
    for use in object.uses:
        use._value = replacement
        replacement.uses.append(use)
    object.uses.clear()


@dataclass(slots=True)
class Type:
    pass


@dataclass(slots=True)
class OpOperand(IROperand["Value"]):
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

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True)
class BlockOperand(IROperand["Block"]):
    def set(self, value: Block) -> None:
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
    def value(self) -> Block:
        assert self._value is not None
        return self._value

    __hash__ = object.__hash__
    __eq__ = object.__eq__


Operand: TypeAlias = OpOperand | BlockOperand


@dataclass(slots=True)
class Value(IRObjectWithUseList["Value"]):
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
    result_number: int

    __hash__ = object.__hash__
    __eq__ = object.__eq__


@dataclass(slots=True)
class Block(IRObjectWithUseList["Block"]):
    arguments: list[BlockArgument] = field(default_factory=list)
    operations: list[Operation] = field(default_factory=list)
    parent: Region | None = None

    name: str | None = field(init=False, default=None)

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __iter__(self) -> Iterator[Operation]:
        return iter(self.operations)

    def successors(self) -> list[Block]:
        result: list[Block] = []
        operations = self.operations
        if not operations:
            return []
        terminator = operations[-1]
        for operand in terminator.operands:
            if isinstance(operand, BlockOperand):
                value = operand.value
                if value is None:
                    continue
                result.append(value)
        return result

    def predecessors(self) -> list[Block]:
        result: list[Block] = []
        for block_operand in self.uses:
            owner = block_operand.owner
            predecessor = owner._block
            if predecessor is None:
                continue
            result.append(predecessor)
        return result

    def terminator(self) -> Operation:
        return self.operations[-1]

    def add_argument(self, type: Type) -> BlockArgument:
        arguments = self.arguments
        index = len(arguments)
        argument = BlockArgument(type, self, index)
        arguments.append(argument)
        return argument


@dataclass(slots=True)
class Region:
    blocks: list[Block] = field(init=False, default_factory=list)
    container: Operation | None = None

    def __iter__(self) -> Iterator[Block]:
        return iter(self.blocks)


@dataclass(slots=True, frozen=True)
class Trait:
    # TODO: doesn't match MLIR
    name: str


@dataclass(slots=True)
class OperationName:
    # TODO: doesn't match MLIR
    name: str
    traits: set[Trait] = field(init=False, default_factory=set)

    def has_trait(self, trait: Trait) -> bool:
        return trait in self.traits

    __eq__ = object.__eq__
    __hash__ = object.__hash__


TERMINATOR = Trait("terminator")
CONSTANT = Trait("constant")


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

    def add_block_operand(self, block: Block) -> BlockOperand:
        operands = self.operands
        operand = BlockOperand(self, block, len(operands))
        block.uses.append(operand)
        operands.append(operand)
        return operand

    def add_operand(self, value: Value | None = None) -> OpOperand:
        operands = self.operands
        operand = OpOperand(self, value, len(operands))
        operands.append(operand)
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
