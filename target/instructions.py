from __future__ import annotations

from dataclasses import dataclass
from typing import TypeAlias

from .registers import Register, RegisterClass

RegisterConstraint: TypeAlias = Register | RegisterClass


@dataclass(frozen=True, slots=True)
class InstructionKind:
    name: str
    asmstring: str
    in_constraints: tuple[RegisterConstraint, ...]
    in_names: tuple[str, ...]
    out_constraints: tuple[RegisterConstraint, ...]
    out_names: tuple[str, ...]
    data: type | None
