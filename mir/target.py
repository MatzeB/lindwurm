"""The target declarations shared by every function in a MIR file."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class MIRTarget:
    triple: str
    data_layout: str

    def __post_init__(self) -> None:
        if not self.triple.strip() or not self.data_layout.strip():
            raise ValueError("MIR target triple and data layout must be non-empty")
