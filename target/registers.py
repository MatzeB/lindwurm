from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass
from enum import IntEnum
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from ir.ir import Operation, Value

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


def assigned_register(value: Value) -> Register | None:
    """The base allocation, without applying a use's subregister selector."""
    # MIR constraints import the register types above.
    from mir.mioperation import FixedRegisterResult, RegisterClassResult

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
    # MIR constraints themselves import the register types from this module.
    from mir.mioperation import MI_CLOBBERS

    for result in operation.results:
        register = assigned_register(result)
        if register is not None:
            live_units &= ~register.register_units
    if operation.has_trait(MI_CLOBBERS):
        live_units &= ~operation.properties.clobbers
    for operand in operation.operands:
        register = assigned_register(operand.value)
        if register is not None:
            live_units |= register.register_units
    return live_units
