from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum
from typing import Iterator, TypeAlias

RegisterUnits: TypeAlias = int  # bitset of register units


@dataclass(slots=True, frozen=True)
class Register:
    name: str
    register_units: RegisterUnits
    asmname: str
    sub_registers: dict[SubRegIndex, Register]

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __repr__(self) -> str:
        return f"R_{self.name}"


@dataclass(slots=True, frozen=True)
class RegisterClass:
    name: str
    register_units: RegisterUnits
    allocatable: bool
    alignment: int
    size_bits: int
    members: tuple[Register, ...]

    __hash__ = object.__hash__
    __eq__ = object.__eq__

    def __repr__(self) -> str:
        return f"SR_{self.name}"

    def __contains__(self, item: object) -> bool:
        return item in self.members

    def __iter__(self) -> Iterator[Register]:
        return iter(self.members)


SubRegIndex: TypeAlias = IntEnum
