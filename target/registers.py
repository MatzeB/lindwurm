from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class Register:
    name: str


@dataclass(slots=True, frozen=True)
class RegisterClass:
    name: str
    members: tuple[Register, ...]
    allocatable: bool
    alignment: int


def make_register(name: str) -> Register:
    return Register(name)


def make_register_class(
    name: str, alignment: int, allocatable: bool, members: tuple[Register, ...]
) -> RegisterClass:
    return RegisterClass(name, members, allocatable, alignment)
