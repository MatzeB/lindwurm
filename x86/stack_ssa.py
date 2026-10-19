"""Describe direct private stack accesses and reconstruct their contents SSA.

Run immediately after allocation, before edge hoisting and late combining.
Spill creators promise DIRECT_ACCESSES. Other private objects gain that promise
only when every symbolic reference is a supported direct memory access: any
address materialization prevents promotion. No offsets are changed.
"""

from __future__ import annotations

from ir.ir import Operation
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
from .lifetime import LIFETIME_MARKERS, discard_unused_lifetimes
from .operands import AddressOperand, AddressProperties
from .traits import MAY_LOAD, MAY_STORE
from .trap import TrapProperties

# Only ordinary stores are known to overwrite every byte they address. Other
# writes conservatively read old contents too (masked/conditional writes, RMW).
_MOVES = (
    "MOV8",
    "MOV16",
    "MOV32",
    "MOV64",
    "MOVSS",
    "MOVSD",
    "MOVUPS",
    "MOVAPS",
    "MOVUPD",
    "MOVAPD",
    "MOVDQU",
    "MOVDQA",
    "VMOVSS",
    "VMOVSD",
    "VMOVUPS",
    "VMOVUPSY",
    "VMOVAPS",
    "VMOVAPSY",
    "VMOVUPD",
    "VMOVUPDY",
    "VMOVAPD",
    "VMOVAPDY",
    "VMOVDQU",
    "VMOVDQUY",
    "VMOVDQA",
    "VMOVDQAY",
)
_FULL_STORES = frozenset({f"{name}mr" for name in _MOVES}) | {
    "MOV8mi",
    "MOV16mi",
    "MOV32mi",
    "MOV64mi32",
}
# Inference needs a stronger proof than mayLoad/mayStore and an operand width.
# For example BT's register bit index can address bytes beyond its memory
# operand's nominal width. Opt in ordinary moves and bounded integer ALU ops;
# other instructions require an explicit DIRECT_ACCESSES promise.
_BOUNDED_ACCESSES = (
    _FULL_STORES
    | {f"{name}rm" for name in _MOVES}
    | {
        f"MOV{extension}{bits}rm{source}"
        for extension in ("SX", "ZX")
        for bits in (16, 32, 64)
        for source in (8, 16, 32)
        if source < bits
    }
    | {
        f"{name}{bits}{form}"
        for name in ("ADD", "SUB", "AND", "OR", "XOR", "ADC", "SBB", "CMP", "TEST")
        for bits in (8, 16, 32, 64)
        for form in ("rm", "mr", "mi", "mi8", "mi32")
    }
)


def _stack_access(
    operation: Operation, name: str, properties: AddressProperties, slot: StackObject
) -> StackAccess:
    address = properties.address
    assert address is not None
    opcode = operation.name
    assert isinstance(opcode, MIOperationName)
    if opcode in LIFETIME_MARKERS:
        if (
            address.offset != 0
            or properties.base != -1
            or properties.index != -1
            or properties.segment is not None
        ):
            raise ValueError("Lifetime boundary must name an entire stack object")
        return StackAccess(operation, slot, reads=False, writes=True, full_write=True)
    addresses = [
        spec for spec in opcode.operands_results if isinstance(spec, AddressOperand)
    ]
    reads, writes = operation.has_trait(MAY_LOAD), operation.has_trait(MAY_STORE)
    if len(addresses) != 1 or addresses[0].name != name or not (reads or writes):
        raise ValueError(f"Unsupported access to modeled stack object by {opcode.name}")
    size = addresses[0].size
    if (
        properties.base != -1
        or properties.index != -1
        or properties.segment is not None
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
    return StackAccess(operation, slot, reads, writes, full)


def stack_accesses(function: MIFunction) -> list[StackAccess]:
    """Describe complete direct accesses, proving coverage for opaque locals.

    A symbolic address used only by direct memory operands cannot escape or
    have unmodeled indirect users. Scan every reference before promoting an
    object; one LEA or unsupported reference invalidates the entire candidate.
    Existing promises remain strict: unsupported accesses to those are errors.
    """
    accesses: list[StackAccess] = []
    candidates: set[StackObject] = set()
    rejected: set[StackObject] = set()
    for operation, name, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        opaque = slot.model is StackModel.OPAQUE
        if opaque and (
            slot.incoming_offset is not None
            or slot.outgoing_offset is not None
            or slot.pushed is not None
        ):
            continue
        if (
            opaque
            and operation.name.name not in _BOUNDED_ACCESSES
            and operation.name not in LIFETIME_MARKERS
        ):
            rejected.add(slot)
            continue
        try:
            access = _stack_access(operation, name, properties, slot)
        except ValueError:
            if not opaque:
                raise
            rejected.add(slot)
            continue
        accesses.append(access)
        if opaque:
            candidates.add(slot)
    for slot in candidates - rejected:
        slot.does_not_escape = True
        slot.model = StackModel.DIRECT_ACCESSES
    accesses = [access for access in accesses if access.stack_object not in rejected]
    return _with_trap_reads(function, accesses)


def _with_trap_reads(
    function: MIFunction, accesses: list[StackAccess]
) -> list[StackAccess]:
    """`accesses` with the slot reads of the traps that keep the caller's
    values (x86/trap.py), in schedule order: a slot such a trap reads stays
    alive up to it."""
    reads = [
        StackAccess(operation, slot, reads=True, writes=False)
        for block in function.blocks
        for operation in block.operations
        if isinstance(operation.properties, TrapProperties)
        for slot in operation.properties.slots
    ]
    if not reads:
        return accesses
    position = {
        operation: (block_index, operation_index)
        for block_index, block in enumerate(function.blocks)
        for operation_index, operation in enumerate(block.operations)
    }
    return sorted([*accesses, *reads], key=lambda access: position[access.operation])


def x86_reconstruct_stack_contents(function: MIFunction) -> None:
    """Rebuild contents SSA after all allocator transfers/folds are finalized."""
    if function.has_property(FRAME_LOWERED):
        raise ValueError("Stack SSA reconstruction requires symbolic frame addresses")
    remove_stack_contents(function)
    discard_unused_lifetimes(stack_addresses(function))
    reconstruct_stack_contents(function, stack_accesses(function))
