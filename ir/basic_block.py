from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING, Iterable, Iterator

from .types import Type, typ_label
from .values import User, Value

if TYPE_CHECKING:
    from .function import Function


@dataclass(slots=True)
class Instruction(User):
    parent: BasicBlock | None = None

    def __init__(
        self,
        type: Type,
        operands: Iterable[Value],
        parent: BasicBlock | None = None,
    ) -> None:
        User.__init__(self, type=type, operands=operands)
        self.parent = parent


@dataclass(slots=True)
class BasicBlock(Value):
    parent: Function | None = field(init=False, default=None)
    instructions: list[Instruction] = field(init=False, default_factory=list)
    name: str | None = field(init=False, default=None)

    def __init__(self) -> None:
        super(BasicBlock, self).__init__(type=typ_label)  # noqa: UP008
        self.parent = None
        self.instructions = []

    def predecessors(self) -> list[BasicBlock]:
        result: list[BasicBlock] = []
        for use in self.uses:
            user = use.user
            if not isinstance(user, Instruction):
                continue
            parent = user.parent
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

    def __hash__(self) -> int:
        return hash(id(self))

    def __eq__(self, other: object) -> bool:
        return self is other
