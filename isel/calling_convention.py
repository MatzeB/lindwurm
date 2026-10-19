from __future__ import annotations

from dataclasses import dataclass, field

from mir.register import Register, RegisterUnits


@dataclass(slots=True)
class CallingConvention:
    arguments: list[Register]
    return_values: list[Register]
    callee_saves: list[Register]
    clobbers: RegisterUnits
    # One location per scalar argument part (i128 has two i64 parts): a
    # register, or byte offset from the caller's stack pointer before CALL.
    # GP and FP banks are independent; stack arguments need not form a suffix.
    argument_locations: list[Register | int] = field(default_factory=list)
