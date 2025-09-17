from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from typing import TYPE_CHECKING, ClassVar

from .types import Type, typ_label
from .values import User, Value

if TYPE_CHECKING:
    from .function import Function


@dataclass(slots=True)
class Instruction(User):
    _parent: BasicBlock | None

    def __init__(
        self,
        type: Type,
        operands: Iterable[Value],
        parent: BasicBlock | None,
    ) -> None:
        User.__init__(self, type=type, operands=operands)
        self._parent = parent

    @property
    def parent(self) -> BasicBlock:
        parent = self._parent
        assert parent is not None
        return parent

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    is_terminator: ClassVar[bool] = False


@dataclass(slots=True)
class BasicBlock(Value):
    _parent: Function | None = field(init=False, default=None)
    instructions: list[Instruction] = field(init=False, default_factory=list)
    name: str | None = field(init=False, default=None)

    def __init__(self) -> None:
        super(BasicBlock, self).__init__(type=typ_label)
        self._parent = None
        self.instructions = []

    @property
    def parent(self) -> Function:
        parent = self._parent
        assert parent is not None
        return parent

    def predecessors(self) -> list[BasicBlock]:
        result: list[BasicBlock] = []
        for use in self.uses:
            user = use.user
            if not isinstance(user, Instruction):
                continue
            parent = user._parent
            if parent is not None:
                result.append(parent)
        return result

    def successors(self) -> list[BasicBlock]:
        result: list[BasicBlock] = []
        instructions = self.instructions
        if not instructions:
            return []
        terminator = self.terminator()
        for operand in terminator.operands:
            if isinstance(operand, BasicBlock):
                result.append(operand)
        return result

    def append(self, instruction: Instruction) -> None:
        self.instructions.append(instruction)

    def extend(self, instructions: Iterable[Instruction]) -> None:
        self.instructions.extend(instructions)

    def __iter__(self) -> Iterator[Instruction]:
        return iter(self.instructions)

    def terminator(self) -> Instruction:
        return self.instructions[-1]

    __eq__ = object.__eq__
    __hash__ = object.__hash__
