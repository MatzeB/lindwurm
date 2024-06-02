from __future__ import annotations
from dataclasses import dataclass, field


@dataclass(slots=True)
class Type:
    pass


@dataclass(slots=True)
class Value:
    type: Type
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


class GlobalValue(Constant):
    pass
