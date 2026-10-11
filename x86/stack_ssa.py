"""Describe direct private stack accesses and reconstruct their contents SSA.

Run immediately after allocation, before edge hoisting and late combining.
Spill creators promise DIRECT_ACCESSES; allocas and special scratch objects
remain opaque.
The promise excludes indirect/address-taken accesses. No offsets are changed.
"""

from __future__ import annotations

from mir.mifunction import FRAME_LOWERED, MIFunction
from mir.mioperation import MIOperationName
from mir.mistack import StackObject
from mir.stack_model import StackModel
from regalloc.stack_ssa import (
    StackAccess,
    reconstruct_stack_contents,
    remove_stack_contents,
)

from .frame import stack_addresses
from .operands import AddressOperand
from .traits import MAY_LOAD, MAY_STORE

# Only ordinary stores are known to overwrite every byte they address. Other
# writes conservatively read old contents too (masked/conditional writes, RMW).
_FULL_STORES = frozenset(
    {"MOV8mr", "MOV16mr", "MOV32mr", "MOV64mr", "MOVUPSmr", "VMOVUPSmr", "VMOVUPSYmr"}
)


def stack_accesses(function: MIFunction) -> list[StackAccess]:
    """Every symbolic access to objects with an explicit completeness promise."""
    accesses: list[StackAccess] = []
    for operation, name, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        if slot.model is StackModel.OPAQUE:
            continue
        opcode = operation.name
        assert isinstance(opcode, MIOperationName)
        addresses = [
            spec for spec in opcode.operands_results if isinstance(spec, AddressOperand)
        ]
        reads, writes = operation.has_trait(MAY_LOAD), operation.has_trait(MAY_STORE)
        if len(addresses) != 1 or addresses[0].name != name or not (reads or writes):
            raise ValueError(
                f"Unsupported access to modeled stack object by {opcode.name}"
            )
        size = addresses[0].size
        if (
            properties.base != -1
            or properties.index != -1
            or size <= 0
            or size % 8
            or address.offset < 0
            or address.offset + size // 8 > slot.size_bytes
        ):
            raise ValueError(
                f"Nonconstant or out-of-bounds modeled stack access by {opcode.name}"
            )
        full = (
            writes
            and opcode.name in _FULL_STORES
            and address.offset == 0
            and size // 8 == slot.size_bytes
        )
        accesses.append(StackAccess(operation, slot, reads, writes, full))
    return accesses


def x86_reconstruct_stack_contents(function: MIFunction) -> None:
    """Rebuild contents SSA after all allocator transfers/folds are finalized."""
    if function.has_property(FRAME_LOWERED):
        raise ValueError("Stack SSA reconstruction requires symbolic frame addresses")
    remove_stack_contents(function)
    reconstruct_stack_contents(function, stack_accesses(function))
