from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING, Iterable, Iterator

from .types import typ_label
from .values import Value

if TYPE_CHECKING:
    from .function import Function
    from .instruction import Instruction


@dataclass(slots=True)
class BasicBlock(Value):
    parent: Function | None = field(init=False, default=None)
    instructions: list[Instruction] = field(init=False, default_factory=list)
    predecessors: list[BasicBlock] = field(init=False, default_factory=list)
    successors: list[BasicBlock] = field(init=False, default_factory=list)
    name: str | None = field(init=False, default=None)

    def __init__(self) -> None:
        super(BasicBlock, self).__init__(type=typ_label)  # noqa: UP008
        self.parent = None
        self.instructions = []
        self.predecessors = []
        self.successors = []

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
