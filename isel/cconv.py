from __future__ import annotations

from dataclasses import dataclass, field

from target.registers import Register, RegisterClass

from .graph import FixedRegisterOperand, ISelArgument


def make_func_inout_arg(
    register_class: RegisterClass, register: Register
) -> ISelArgument:
    operand = FixedRegisterOperand(
        value=None, register_class=register_class, register=register
    )
    return ISelArgument(outs=[operand])


@dataclass(slots=True)
class CallingConvention:
    arguments: list[ISelArgument] = field(default_factory=list)
    return_values: list[ISelArgument] = field(default_factory=list)
    callee_saved_in: list[ISelArgument] = field(default_factory=list)
    callee_saved_out: list[ISelArgument] = field(default_factory=list)
