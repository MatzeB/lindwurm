"""The physical registers of MIR values once they are assigned, and register
liveness stepped backward across one operation."""

from __future__ import annotations

from typing import cast

from ir.ir import Operation, Value
from mir.register import Register, RegisterUnits

from .mioperation import (
    MI_CLOBBERS,
    ClobberProperties,
    FixedRegisterResult,
    RegisterClassResult,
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
