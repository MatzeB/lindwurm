from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    MIOperationName,
    is_mi_operation,
)
from mir.mistack import StackObject

from .encoding import AddressProperties, RelocationType

# SysV requires rsp % 16 == 0 at a `call`. The call that entered us pushed the
# return address, so on entry rsp % 16 == 8. A nonempty frame subtracts a size
# congruent to 8 modulo 16, aligning rsp throughout the body.
STACK_ALIGNMENT = 16
_ENTRY_MISALIGNMENT = 8


def _stack_addresses(function: MIFunction) -> list[AddressProperties]:
    """All address properties referring to a stack object, in program order."""
    result: list[AddressProperties] = []
    for block in function.blocks:
        for operation in block.operations:
            if not is_mi_operation(operation):
                continue
            result.extend(_operation_stack_addresses(operation))
    return result


def _operation_stack_addresses(operation: Operation) -> list[AddressProperties]:
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    properties = operation.properties
    result: list[AddressProperties] = []
    for spec in operation_name.operands_results:
        name = spec.name
        if name is None:
            continue
        value = getattr(properties, name, None)
        if not isinstance(value, AddressProperties):
            continue
        address = value.address
        if address is None:
            continue
        if address.relocation is not RelocationType.STACK_ADDRESS:
            continue
        if not isinstance(address.symbol_or_stackaddress, StackObject):
            continue
        result.append(value)
    return result


def _align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def _has_calls(function: MIFunction) -> bool:
    for block in function.blocks:
        for operation in block.operations:
            if operation.name.has_trait(MI_CLOBBERS):
                return True
    return False


def x86_layout_frame(function: MIFunction) -> None:
    """Assign rsp-relative offsets to all stack objects.

    Add each object's offset to its address references and record the number
    of bytes the prologue has to subtract from rsp.
    """
    address_properties = _stack_addresses(function)

    # Collect objects in first-use order so the layout is deterministic.
    stack_objects: list[StackObject] = []
    seen: set[int] = set()
    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        if id(stack_object) in seen:
            continue
        seen.add(id(stack_object))
        stack_objects.append(stack_object)

    offsets: dict[int, int] = {}
    size = 0
    for stack_object in stack_objects:
        if (
            stack_object.alignment <= 0
            or stack_object.alignment & (stack_object.alignment - 1)
            or stack_object.alignment > STACK_ALIGNMENT
        ):
            raise ValueError("Stack object requires unsupported alignment")
        size = _align_up(size, stack_object.alignment)
        offsets[id(stack_object)] = size
        size += stack_object.size_bytes

    if size == 0 and not _has_calls(function):
        frame_size = 0
    else:
        # Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
        frame_size = (
            _align_up(size + _ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - _ENTRY_MISALIGNMENT
        )

    if frame_size >= 1 << 31:
        raise ValueError("Stack frame exceeds the supported signed 32-bit size")

    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        address.offset += offsets[id(stack_object)]

    function.frame_size = frame_size
