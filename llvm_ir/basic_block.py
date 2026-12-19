from __future__ import annotations

from collections.abc import Iterable, Iterator
from dataclasses import dataclass, field
from typing import TYPE_CHECKING, ClassVar

from .types import Type, typ_label
from .values import User, Value

if TYPE_CHECKING:
    from .function import Function
    from .metadata import MetadataAttachment


@dataclass(slots=True)
class Instruction(User):
    _parent: BasicBlock | None = field(repr=False)
    metadata: list[MetadataAttachment] = field(
        init=False, default_factory=list, repr=False
    )
    # The FLAG_* bits of llvm_ir.instructions: `nsw`, `exact`, `fast`, ...
    flags: int = field(init=False, default=0)

    def __init__(
        self,
        type: Type,
        operands: Iterable[Value],
        parent: BasicBlock | None,
    ) -> None:
        User.__init__(self, type=type, operands=operands)
        self._parent = parent
        self.metadata = []
        self.flags = 0

    @property
    def parent(self) -> BasicBlock:
        parent = self._parent
        assert parent is not None
        return parent

    is_terminator: ClassVar[bool] = False

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class BasicBlock(Value):
    type: Type = field(init=False, default=typ_label)
    _parent: Function | None = field(init=False, default=None, repr=False)
    instructions: list[Instruction] = field(init=False, default_factory=list)

    @property
    def parent(self) -> Function:
        parent = self._parent
        assert parent is not None
        return parent

    def predecessors(self) -> list[BasicBlock]:
        """The blocks whose terminator branches here, once per edge. A phi
        naming this block as incoming block does not make its own block one."""
        result: list[BasicBlock] = []
        for use in self.uses:
            user = use.user
            if not isinstance(user, Instruction) or not user.is_terminator:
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
        instruction._parent = self
        self.instructions.append(instruction)

    def extend(self, instructions: Iterable[Instruction]) -> None:
        for instruction in instructions:
            self.append(instruction)

    def __iter__(self) -> Iterator[Instruction]:
        return iter(self.instructions)

    def terminator(self) -> Instruction:
        return self.instructions[-1]

    __eq__ = object.__eq__
    __hash__ = object.__hash__
