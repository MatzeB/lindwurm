from __future__ import annotations

from dataclasses import dataclass, field

from .graph import ISelBlockIn


@dataclass(slots=True, frozen=True)
class CalleeSaved:
    entry_arg: ISelBlockIn
    exit_arg: ISelBlockIn


@dataclass(slots=True)
class CallingConvention:
    arguments: list[ISelBlockIn] = field(default_factory=list)
    return_values: list[ISelBlockIn] = field(default_factory=list)
    callee_saves: list[CalleeSaved] = field(default_factory=list)
