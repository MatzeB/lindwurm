from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from .attributes import Attribute, AttributeGroup
from .globals import GlobalObject
from .values import Value

if TYPE_CHECKING:
    from collections.abc import Iterable, Iterator

    from .basic_block import BasicBlock
    from .module import Module


@dataclass(slots=True)
class Argument(Value):
    """Formal function argument"""

    number: int
    attributes: tuple[Attribute, ...] = ()
    _parent: Function | None = field(init=False, default=None)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Function(GlobalObject):
    _parent: Module | None = None
    arguments: list[Argument] = field(default_factory=list)
    return_attributes: tuple[Attribute, ...] = ()
    attributes: tuple[Attribute, ...] = ()
    attribute_groups: list[AttributeGroup] = field(default_factory=list)
    basic_blocks: list[BasicBlock] = field(init=False, default_factory=list)

    @property
    def parent(self) -> Module:
        parent = self._parent
        assert parent is not None
        return parent

    def __iter__(self) -> Iterator[BasicBlock]:
        return iter(self.basic_blocks)

    def __bool__(self) -> bool:
        return bool(self.basic_blocks)

    def append(self, basic_block: BasicBlock) -> None:
        self.basic_blocks.append(basic_block)

    def extend(self, basic_blocks: Iterable[BasicBlock]) -> None:
        self.basic_blocks.extend(basic_blocks)

    __eq__ = object.__eq__
    __hash__ = object.__hash__
