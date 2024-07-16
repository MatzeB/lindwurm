from __future__ import annotations

from dataclasses import dataclass, field
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from typing import Iterable

    from .types import Type


@dataclass(slots=True)
class Value:
    type: Type
    name: str | None = field(init=False, default=None)
    uses: list[Use] = field(init=False, default_factory=list)

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class Use:
    user: User
    index: int


@dataclass(slots=True)
class User(Value):
    operands: list[Value] = field(kw_only=True, default_factory=list)

    def __init__(self, type: Type, operands: Iterable[Value]) -> None:
        Value.__init__(self, type=type)
        self.operands = list(operands)
        for index, op in enumerate(operands):
            op.uses.append(Use(self, index))

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class Constant(User):
    pass


@dataclass(slots=True)
class IntegerConstant(Constant):
    value: int

    __eq__ = object.__eq__
    __hash__ = object.__hash__
