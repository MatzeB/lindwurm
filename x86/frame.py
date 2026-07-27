from __future__ import annotations

from dataclasses import dataclass

from ir.ir import BlockArgument, Operation, OpOperand, OpResult, Value
from ir.mutate import invalidate_operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterResult,
    MIOperationName,
    RegisterClassResult,
    is_mi_operation,
)
from mir.mistack import StackObject
from target.registers import Register

from .cconv import GR_CALLEE_SAVED
from .encoding import AddressProperties, RelocationType
from .mutate import reload, spill
from .registers import R_RSP

SAVED_REGISTERS = frozenset(GR_CALLEE_SAVED) - {R_RSP}

# SysV requires rsp % 16 == 0 at a `call`. The call that entered us pushed the
# return address, so on entry rsp % 16 == 8 and the frame size has to keep it
# that way.
STACK_ALIGNMENT = 16
_ENTRY_MISALIGNMENT = 8


@dataclass(slots=True)
class CalleeSave:
    """A callee-saved register's save/restore pair, so it can be undone again."""

    register: Register
    argument: BlockArgument
    store: Operation
    reloads: list[tuple[Operation, OpOperand]]


def x86_insert_callee_saves(function: MIFunction) -> list[CalleeSave]:
    """Save callee-saved registers to the frame at entry, restore them at exit.

    The calling convention hands the callee-saved registers to the entry block
    as arguments and expects them back unchanged at the return, which otherwise
    pins every one of them for the whole function. Storing them once up front
    shortens those live ranges to almost nothing and lets the allocator use the
    registers in between.

    We save all of them speculatively; x86_remove_unused_callee_saves() drops
    the ones the allocator turned out not to need.
    """
    entry = function.entry()
    # The saves go to the very top of the entry block so the registers are free
    # for the rest of it. They read the AnyState value, which therefore has to
    # come first; scheduling may have moved it further down.
    any_state = function.any_state()
    assert isinstance(any_state, OpResult)
    operations = entry.operations
    any_state_op = any_state.owner
    operations.remove(any_state_op)
    operations.insert(0, any_state_op)
    insert_point = operations[1]

    result: list[CalleeSave] = []
    for argument in list(entry.arguments):
        argument_type = argument.type
        if not isinstance(argument_type, FixedRegisterResult):
            continue
        register = argument_type.register
        if register not in SAVED_REGISTERS:
            continue
        if not argument.uses:
            continue

        uses = list(argument.uses)
        spill_result, stack_object = spill(insert_point, argument)
        assert isinstance(spill_result, OpResult)
        stack_object.name = f"csr.{register.name}"
        reloads: list[tuple[Operation, OpOperand]] = []
        for use in uses:
            assert isinstance(use, OpOperand)
            reloaded = reload(use.owner, stack_object, function.any_state())
            use.set(reloaded)
            assert isinstance(reloaded, OpResult)
            reloads.append((reloaded.owner, use))
        result.append(
            CalleeSave(
                register=register,
                argument=argument,
                store=spill_result.owner,
                reloads=reloads,
            )
        )
    return result


def _assigned_registers(function: MIFunction, ignore: set[int]) -> set[Register]:
    """Registers the allocator handed out, ignoring operations in `ignore`.

    Block arguments with a fixed register are the entry/exit plumbing of the
    calling convention rather than a real use, so only allocator-chosen ones
    count.
    """
    used: set[Register] = set()

    def add(value: Value, fixed_counts: bool) -> None:
        value_type = value.type
        if isinstance(value_type, FixedRegisterResult):
            if fixed_counts:
                used.add(value_type.register)
        elif isinstance(value_type, RegisterClassResult):
            register = value_type._register
            if register is not None:
                used.add(register)

    for block in function.blocks:
        for argument in block.arguments:
            add(argument, fixed_counts=False)
        for operation in block.operations:
            if id(operation) in ignore:
                continue
            for operation_result in operation.results:
                add(operation_result, fixed_counts=True)
    return used


def x86_remove_unused_callee_saves(
    function: MIFunction, callee_saves: list[CalleeSave]
) -> None:
    """Drop save/restore pairs for callee-saved registers nothing else uses."""
    ignore = {id(save.store) for save in callee_saves}
    for save in callee_saves:
        ignore.update(id(operation) for operation, _operand in save.reloads)
    used = _assigned_registers(function, ignore)

    for save in callee_saves:
        if save.register in used:
            continue
        for operation, operand in save.reloads:
            operand.set(save.argument)
            invalidate_operation(operation)
        invalidate_operation(save.store)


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

    Rewrites every stack address into a plain rsp + offset reference and returns
    the number of bytes the prologue has to subtract from rsp.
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
        size = _align_up(size, stack_object.alignment)
        offsets[id(stack_object)] = size
        size += stack_object.size_bytes

    if size == 0 and not _has_calls(function):
        frame_size = 0
    else:
        # Keep rsp % 16 == 8 inside the body so it is 16-byte aligned at calls.
        frame_size = (
            _align_up(size + _ENTRY_MISALIGNMENT, STACK_ALIGNMENT) - _ENTRY_MISALIGNMENT
        )

    for properties in address_properties:
        address = properties.address
        assert address is not None
        stack_object = address.symbol_or_stackaddress
        assert isinstance(stack_object, StackObject)
        address.offset += offsets[id(stack_object)]

    function.frame_size = frame_size
