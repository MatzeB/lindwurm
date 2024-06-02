from __future__ import annotations

from dataclasses import dataclass, field

from .values import GlobalValue, Value


@dataclass(slots=True)
class Argument(Value):
    """Formal function argument"""

    number: int
    parent: Function | None = field(init=False, default=None)


@dataclass(slots=True)
class Function(GlobalValue):
    name: str
    arguments: list[Argument] = field(init=False, default_factory=list)
