from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from .types import Type


@dataclass(slots=True)
class Value:
    type: Type
    name: str | None = field(init=False, default=None)
    uses: list[Use] = field(init=False, default_factory=list)


@dataclass(slots=True)
class Use:
    value: Value
    user: User


@dataclass(slots=True)
class User(Value):
    operands: list[Use]


class Constant(User):
    pass
