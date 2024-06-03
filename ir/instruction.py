from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

from .types import typ_void
from .values import User, Value

if TYPE_CHECKING:
    from .basic_block import BasicBlock


@dataclass(slots=True)
class Instruction(User):
    parent: BasicBlock | None = None


class Return(Instruction):
    def __init__(self, value: Value | None) -> None:
        if value is None:
            operands: tuple[Value, ...] = ()
        else:
            operands = (value,)
        super().__init__(type=typ_void, operands=operands)

    OP_VALUE = 0
