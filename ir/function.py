from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

from .globals import GlobalValue
from .values import Value

if TYPE_CHECKING:
    from .basic_block import BasicBlock


@dataclass(slots=True)
class Argument(Value):
    """Formal function argument"""

    number: int
    parent: Function | None = field(init=False, default=None)


@dataclass(slots=True)
class Function(GlobalValue):
    name: str
    arguments: list[Argument] = field(default_factory=list)
    basic_blocks: list[BasicBlock] = field(init=False, default_factory=list)
