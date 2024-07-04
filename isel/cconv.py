from __future__ import annotations

from dataclasses import dataclass, field

from ir.mioperation import FixedRegisterConstraint


@dataclass(slots=True, frozen=True)
class CalleeSavedConstraints:
    entry: FixedRegisterConstraint
    exit: FixedRegisterConstraint


@dataclass(slots=True)
class CallingConvention:
    arguments: list[FixedRegisterConstraint] = field(default_factory=list)
    return_values: list[FixedRegisterConstraint] = field(default_factory=list)
    callee_saves: list[CalleeSavedConstraints] = field(default_factory=list)
