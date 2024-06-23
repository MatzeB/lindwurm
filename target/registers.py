from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class Register:
    name: str
    asmname: str

    def __repr__(self) -> str:
        return f"R_{self.name}"


@dataclass(slots=True, frozen=True)
class RegisterClass:
    name: str
    allocatable: bool
    alignment: int
    size_bits: int
    members: tuple[Register, ...]


@dataclass(slots=True, frozen=True)
class SubRegIndex:
    name: str
