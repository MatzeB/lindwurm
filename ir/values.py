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


@dataclass(slots=True)
class Use:
    user: User
    index: int


@dataclass(slots=True)
class User(Value):
    operands: tuple[Value, ...] = field(kw_only=True, default=())

    def __init__(self, type: Type, operands: Iterable[Value]) -> None:
        super().__init__(type=type)
        self.operands = tuple(operands)
        for index, op in enumerate(operands):
            op.uses.append(Use(self, index))


class Constant(User):
    pass


@dataclass(slots=True)
class IntegerConstant(Constant):
    value: int
