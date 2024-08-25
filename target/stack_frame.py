from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True)
class StackAddress:
    size_bytes: int
    alignment: int
    name: str | None = None
