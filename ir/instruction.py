from __future__ import annotations

from dataclasses import dataclass
from typing import TYPE_CHECKING

from .values import User

if TYPE_CHECKING:
    from .basic_block import BasicBlock


@dataclass(slots=True)
class Instruction(User):
    parent: BasicBlock | None = None


class Return(Instruction):
    OP_VALUE = 0
