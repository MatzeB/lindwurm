from __future__ import annotations

from dataclasses import dataclass
from enum import IntEnum
from typing import TextIO

from ir.ir import Block, Operation, Type, Value
from ir.print import PrintContext, print_block

from .mifunction import (
    FUNCTION_PROPERTY_KEYWORDS,
    MIFunction,
    get_stack_object_name,
    get_value_name,
)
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


def print_frame(out: PrintContext, function: MIFunction) -> None:
    """The slots the function spills into, and the frame the prologue reserves.

    This comes after the blocks because that is the earliest it can: a slot is
    named the first time an address referring to it prints, so the set is only
    complete once every operation has been through. Printing it first would
    mean walking every address property up front, which is x86 knowledge this
    layer does not have.
    """
    stack_objects = function.stack_objects
    frame_size = function.frame_size
    if not stack_objects and frame_size == 0:
        return

    out.write("  frame {\n")
    for stack_object in stack_objects:
        name = get_stack_object_name(function, stack_object)
        out.write(
            f"    {name}: size={stack_object.size_bytes}, "
            f"align={stack_object.alignment}"
        )
        if stack_object.incoming_offset is not None:
            out.write(f", incoming={stack_object.incoming_offset}")
        if stack_object.outgoing_offset is not None:
            out.write(f", outgoing={stack_object.outgoing_offset}")
        out.write("\n")
    if frame_size != 0:
        out.write(f"    size={frame_size}\n")
    out.write("  }\n")


def print_function(out: PrintContext, function: MIFunction) -> None:
    out.write("mi_function")
    if function.name:
        out.write(f" {function.name}")
    for property, keyword in FUNCTION_PROPERTY_KEYWORDS:
        if function.has_property(property):
            out.write(f" {keyword}")
    out.write(" {\n")
    for block in function:
        print_block(out, block)
    print_frame(out, function)
    out.write("}\n")
