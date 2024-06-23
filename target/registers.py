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


register_classes: dict[str, RegisterClass] = {}
registers: dict[str, Register] = {}


def make_register(name: str, asmname: str) -> Register:
    register = Register(name, asmname)
    registers[name] = register
    return register


def make_register_class(
    name: str,
    size_bits: int,
    alignment: int,
    allocatable: bool,
    members: tuple[Register, ...],
) -> RegisterClass:
    register_class = RegisterClass(
        name=name,
        allocatable=allocatable,
        alignment=alignment,
        size_bits=size_bits,
        members=members,
    )
    register_classes[name] = register_class
    return register_class
