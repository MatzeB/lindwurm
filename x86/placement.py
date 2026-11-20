"""Property copying policy for demand placement of pure x86 instructions."""

from __future__ import annotations

from copy import copy
from dataclasses import fields
from enum import Enum

from ir.ir import Operation
from mir.mioperation import MIOperationProperties
from mir.registers import RegisterClass
from x86.operands import AddressProperties, ConstantAddress


def clone_properties(operation: Operation) -> MIOperationProperties | None:
    """Copy mutable addresses, retaining the identity of symbols/stack objects."""
    original = operation.properties
    if not isinstance(original, MIOperationProperties):
        return None
    properties = copy(original)
    for field in fields(original):
        if field.name == "operand_constraints":
            continue
        value = getattr(original, field.name)
        if isinstance(value, AddressProperties):
            value = copy(value)
            value.address = copy(value.address)
        elif isinstance(value, ConstantAddress):
            value = copy(value)
        elif not isinstance(
            value, (int, float, str, bool, Enum, RegisterClass, type(None))
        ) and not (
            # A conditional move's probabilities (x86/operands.py).
            isinstance(value, tuple) and all(type(item) is int for item in value)
        ):
            return None
        setattr(properties, field.name, value)
    return properties
