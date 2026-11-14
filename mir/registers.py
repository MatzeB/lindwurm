"""Physical registers and register classes, the registers of MIR values once
they are assigned, and register liveness stepped backward across one
operation."""

from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass
from enum import IntEnum
from typing import cast

from ir.ir import Operation, Value

from .mioperation import (
    MI_CLOBBERS,
    ClobberProperties,
    FixedRegisterResult,
    RegisterClassResult,
)

type RegisterUnits = int  # bitset of register units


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


type SubRegIndex = IntEnum


def get_recursive_sub_register(
    register: Register, subreg_index: SubRegIndex
) -> Register | None:
    while True:
        sub_registers = register.sub_registers
        subreg = sub_registers.get(subreg_index)
        if subreg is not None:
            return subreg
        if not sub_registers:
            return None
        register = next(iter(sub_registers.values()))


def outer_register(register: Register, register_class: RegisterClass) -> Register:
    """The member of `register_class` that contains `register`, as the YMM
    register contains its XMM register."""
    units = register.register_units
    for member in register_class:
        if member.register_units & units == units and (
            member is register or _contains(member, register)
        ):
            return member
    raise ValueError(f"no register of {register_class.name} contains {register.name}")


def _contains(register: Register, part: Register) -> bool:
    return any(
        sub is part or _contains(sub, part) for sub in register.sub_registers.values()
    )


def assigned_register(value: Value) -> Register | None:
    """The base allocation, without applying a use's subregister selector."""
    constraint = value.type
    if isinstance(constraint, FixedRegisterResult):
        return constraint.register
    if isinstance(constraint, RegisterClassResult):
        return constraint._register
    return None


def step_backward(operation: Operation, live_units: RegisterUnits) -> RegisterUnits:
    """Return units live before ``operation``, given those live after it.

    Seed with units live at block exit, including outgoing edge operands. This
    tracks whole assigned registers, like the MIR register verifier; subregister
    selectors do not split an SSA allocation into independent lifetimes.

    Kill writes (including unused results) and clobbers before adding reads,
    so tied inputs and call arguments remain live before the instruction.
    """
    for result in operation.results:
        register = assigned_register(result)
        if register is not None:
            live_units &= ~register.register_units
    if operation.has_trait(MI_CLOBBERS):
        live_units &= ~cast(ClobberProperties, operation.properties).clobbers
    for operand in operation.operands:
        register = assigned_register(operand.value)
        if register is not None:
            live_units |= register.register_units
    return live_units
