from __future__ import annotations

from dataclasses import dataclass

from .types import Type


@dataclass(frozen=True, slots=True)
class Attribute:
    name: str
    argument: Type | int | None = None
