from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import DYNAMIC_STACK, FRAME_LAYOUTED, MIFunction
from mir.mioperation import (
    MIOperationName,
    is_mi_operation,
)
from mir.mistack import StackObject, frame_setup

from .operands import AddressProperties, RelocationType
from .policy import X86Policy, function_policy, has_calls

# SysV requires rsp % 16 == 0 at a `call`. The call that entered us pushed the
# return address, so on entry rsp % 16 == 8. A nonempty frame subtracts a size
# congruent to 8 modulo 16, aligning rsp throughout the body.
STACK_ALIGNMENT = 16
_ENTRY_MISALIGNMENT = 8


def stack_addresses(
    function: MIFunction,
) -> list[tuple[Operation, str, AddressProperties]]:
    """Instructions, property names and symbolic stack addresses, in program order."""
    result: list[tuple[Operation, str, AddressProperties]] = []
    for block in function.blocks:
        for operation in block.operations:
            if not is_mi_operation(operation):
                continue
            result.extend(
                (operation, name, props)
                for name, props in _operation_stack_addresses(operation)
            )
    return result


def _operation_stack_addresses(
    operation: Operation,
) -> list[tuple[str, AddressProperties]]:
    operation_name = operation.name
    assert isinstance(operation_name, MIOperationName)
    properties = operation.properties
    result: list[tuple[str, AddressProperties]] = []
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
        result.append((name, value))
    return result


def _align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) & ~(alignment - 1)


def x86_layout_frame(function: MIFunction, policy: X86Policy | None = None) -> None:
    """Assign rsp-relative offsets to all stack objects.

    Record each object's body-rsp-relative offset and the frame size, then set
    FRAME_LAYOUTED. Prologue/epilogue lowering resolves the symbolic addresses.
    """
    assert not function.has_property(FRAME_LAYOUTED), "Frame is already laid out"
    address_properties = [props for _, _, props in stack_addresses(function)]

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

    if function.has_property(DYNAMIC_STACK) and any(
        obj.outgoing_offset is not None for obj in stack_objects
    ):
        # A dynamic alloca's memory starts at the stack pointer, where the
        # outgoing arguments would go (x86/_isel_dynamic_stack.py).
        raise ValueError("Stack arguments in a function with dynamic allocas")
    offsets: dict[int, int] = {}
    # Reserve the maximum outgoing argument area at rsp+0. Locals and spills
    # must never overlap it, even when their first reference precedes a call.
    size = max(
        (
            obj.outgoing_offset + obj.size_bytes
            for obj in stack_objects
            if obj.outgoing_offset is not None
        ),
        default=0,
    )
    for stack_object in stack_objects:
        if (
            stack_object.alignment <= 0
            or stack_object.alignment & (stack_object.alignment - 1)
            or stack_object.alignment > STACK_ALIGNMENT
        ):
            raise ValueError("Stack object requires unsupported alignment")
        if stack_object.incoming_offset is not None:
            if (
                stack_object.outgoing_offset is not None
                or stack_object.incoming_offset < 0
            ):
                raise ValueError("Invalid incoming stack object")
            continue
        if stack_object.outgoing_offset is not None:
            if stack_object.outgoing_offset < 0:
                raise ValueError("Invalid outgoing stack object")
            offsets[id(stack_object)] = stack_object.outgoing_offset
            continue
        size = _align_up(size, stack_object.alignment)
        offsets[id(stack_object)] = size
        size += stack_object.size_bytes

    # The frame record lives immediately below the return address, regardless
    # of padding: [rbp] holds the caller's rbp and [rbp+8] the return address.
    if policy is None:
        policy = function_policy(function)
    if policy.has_frame_pointer:
        size += 8
    if size == 0 and not has_calls(function):
        frame_size = 0
    else:
        # Subtract 8 modulo 16 so rsp is 16-byte aligned inside the body.
        frame_size = (
            _align_up(size + _ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - _ENTRY_MISALIGNMENT
        )

    if frame_size >= 1 << 31:
        raise ValueError("Stack frame exceeds the supported signed 32-bit size")

    for stack_object in stack_objects:
        stack_object.offset = (
            frame_size + stack_object.incoming_offset
            if stack_object.incoming_offset is not None
            else offsets[id(stack_object)]
        )
    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        assert stack_object.offset is not None
        if not -(1 << 31) <= address.offset + stack_object.offset < 1 << 31:
            raise ValueError("Stack address exceeds the signed 32-bit displacement")

    function.frame_size = frame_size
    if frame_size:
        # Also support manually constructed MIR with stack accesses or calls.
        frame_setup(function)
    function.add_property(FRAME_LAYOUTED)
