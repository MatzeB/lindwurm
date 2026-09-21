from __future__ import annotations

from dataclasses import dataclass, field

from target.registers import Register, RegisterUnits


@dataclass(slots=True)
class CallingConvention:
    arguments: list[Register]
    return_values: list[Register]
    callee_saves: list[Register]
    clobbers: RegisterUnits
    # One location per source argument: register, or byte offset from the
    # caller's stack pointer immediately before CALL. GP and FP register banks
    # are independent, so stack arguments need not form a suffix.
    argument_locations: list[Register | int] = field(default_factory=list)
