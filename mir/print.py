from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum
from typing import TextIO

from ir.ir import Block, Operation, Type, Value
from ir.print import PrintContext, print_block

from .mifunction import MIFunction, get_value_name
from .mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from .mistate import StateType


@dataclass(slots=True)
class MIValueNames:
    """Names come from the function's own registry rather than print order."""

    def get(self, value: Value | Block) -> str:
        return get_value_name(value)


def print_subregister_index(
    out: PrintContext, subregister_index: IntEnum | None
) -> None:
    if subregister_index is None:
        return
    out.write(f"@{subregister_index.name}")


def print_operand_constraint(out: PrintContext, type: Type | None) -> None:
    if isinstance(type, FixedRegisterOperand):
        out.write(f":%{type.expected_register.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, RegisterClassOperand):
        out.write(f":{type.register_class.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, StateType):
        out.write(":state")


def print_operand_type(out: PrintContext, operation: Operation, index: int) -> None:
    """The `print_operand_type` hook: MIR keeps a constraint per operand."""
    constraints = operand_constraints(operation)
    if index < len(constraints):
        print_operand_constraint(out, constraints[index])


def print_type(out: PrintContext, type: Type) -> None:
    """The `print_type` hook, used for results and block arguments.

    Before register allocation a RegisterClassResult prints its class; after,
    the register it was given.
    """
    if isinstance(type, FixedRegisterResult):
        out.write(f":%{type.register.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, RegisterClassResult):
        register = type._register
        if register is None:
            out.write(f":{type.register_class.name}")
        else:
            out.write(f":{register.name}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, StateType):
        out.write(":state")


def print_context(out: TextIO) -> PrintContext:
    return PrintContext(
        out=out,
        value_names=MIValueNames(),
        print_type=print_type,
        print_operand_type=print_operand_type,
    )


def print_function(out: PrintContext, function: MIFunction) -> None:
    out.write("isel_function {\n")
    for block in function:
        print_block(out, block)
    out.write("}\n")
