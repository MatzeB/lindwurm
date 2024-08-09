from __future__ import annotations

from dataclasses import dataclass

from target.registers import Register, RegisterUnits


@dataclass(slots=True)
class CallingConvention:
    arguments: list[Register]
    return_values: list[Register]
    callee_saves: list[Register]
    clobbers: RegisterUnits
