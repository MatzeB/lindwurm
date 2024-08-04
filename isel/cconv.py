from __future__ import annotations

from dataclasses import dataclass, field

from target.registers import Register


@dataclass(slots=True)
class CallingConvention:
    arguments: list[Register] = field(default_factory=list)
    return_values: list[Register] = field(default_factory=list)
    callee_saves: list[Register] = field(default_factory=list)
