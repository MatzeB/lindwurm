from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class Register:
    name: str
    asmname: str
    sub_registers: dict[SubRegIndex, Register]

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __repr__(self) -> str:
        return f"R_{self.name}"


@dataclass(slots=True, frozen=True)
class RegisterClass:
    name: str
    allocatable: bool
    alignment: int
    size_bits: int
    members: tuple[Register, ...]

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __repr__(self) -> str:
        return f"SR_{self.name}"


@dataclass(slots=True, frozen=True)
class SubRegIndex:
    name: str

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __repr__(self) -> str:
        return f"CLS_{self.name}"
