"""Fold an address computed apart into the memory operands that read it.

Instruction selection puts a pointer sum into the addressing modes of its
readers unless something needs the sum in a register (`protected_addresses()`
of x86/isel/_isel_address.py). A sum passed to a block argument is such a
need, and its readers go through the argument. When placement finds the
argument equal to the one `lea` its edges pass (mir/equal_arguments.py), the
need is gone, but selection is over.

`fold_address_steps()` makes up for it: a 64-bit `lea` that only adds a
constant to a register, and whose result is read by nothing but memory
operands as their base, goes into each of them, and is removed. Its readers
keep the register the `lea` read alive in its place. doc/x86_placement.md,
"Addresses of replaced arguments".
"""

from __future__ import annotations

from copy import copy

from ir.ir import Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName

from .gen.instructions import I_LEA64r
from .operands import (
    AddressOperand,
    AddressProperties,
    ConstantAddress,
    RelocationType,
)

_DISPLACEMENT_MIN = -(1 << 31)
_DISPLACEMENT_MAX = (1 << 31) - 1


def _step(operation: Operation) -> tuple[int, Value] | None:
    """The constant and the register of a 64-bit `lea` that only adds the
    two."""
    if operation.name is not I_LEA64r or len(operation.operands) != 1:
        return None
    address = getattr(operation.properties, "src", None)
    if not isinstance(address, AddressProperties):
        return None
    constant = address.address
    if (
        address.base != 0
        or address.index != -1
        or address.segment is not None
        or not isinstance(constant, ConstantAddress)
        or constant.relocation is not RelocationType.ABSOLUTE
        or constant.symbol_or_stackaddress is not None
    ):
        return None
    return constant.offset, operation.operands[0].value


def _based_address(use: OpOperand) -> tuple[str, AddressProperties] | None:
    """The address operand of the operation of `use` that has it as base
    and nowhere else, by property name."""
    operation = use.owner
    opcode = operation.name
    if not isinstance(opcode, MIOperationName):
        return None
    found: tuple[str, AddressProperties] | None = None
    for spec in opcode.operands_results:
        if not isinstance(spec, AddressOperand):
            continue
        assert spec.name is not None
        properties = getattr(operation.properties, spec.name)
        assert isinstance(properties, AddressProperties)
        if properties.index == use.number:
            return None
        if properties.base == use.number:
            if found is not None:
                return None
            found = spec.name, properties
    return found


def _folded(properties: AddressProperties, offset: int) -> AddressProperties | None:
    """`properties` with `offset` added to its displacement, if that fits."""
    constant = properties.address
    if constant is None:
        folded = ConstantAddress(offset)
    else:
        folded = copy(constant)
        folded.offset += offset
    if not _DISPLACEMENT_MIN <= folded.offset <= _DISPLACEMENT_MAX:
        return None
    result = copy(properties)
    result.address = folded
    return result


def fold_address_steps(function: MIFunction) -> bool:
    """Fold each `lea` of a register and a constant that only memory
    operands read, as their base, into those operands; return whether one
    went."""
    changed = False
    for block in function.blocks:
        for operation in list(block.operations):
            step = _step(operation)
            if step is None:
                continue
            offset, register = step
            result = operation.results[0]
            uses = list(result.uses)
            if not uses:
                continue
            plans: list[tuple[OpOperand, str, AddressProperties]] = []
            for use in uses:
                if not isinstance(use, OpOperand):
                    break
                based = _based_address(use)
                if based is None:
                    break
                name, properties = based
                folded = _folded(properties, offset)
                if folded is None:
                    break
                plans.append((use, name, folded))
            else:
                # An operation with two memory operands on the same sum has
                # two plans, each for another property.
                for use, name, folded in plans:
                    setattr(use.owner.properties, name, folded)
                    use.set(register)
                invalidate_operation(operation)
                changed = True
    return changed
