"""Describe direct private stack accesses and reconstruct their contents SSA.

Run immediately after allocation, before edge hoisting and late combining.
Spill creators promise DIRECT_ACCESSES. Other private objects gain that promise
only when every symbolic reference is a supported direct memory access: any
address materialization prevents promotion. No offsets are changed.
"""

from __future__ import annotations

from ir.ir import Operation
from mir import analyses
from mir.mifunction import FRAME_LOWERED, MIFunction
from mir.mioperation import MIOperationName
from mir.mistack import StackObject
from mir.stack_model import StackModel
from passes.analysis import AnalysisManager
from passes.run import managed_pass
from regalloc.stack_ssa import (
    StackAccess,
    reconstruct_stack_contents,
    remove_stack_contents,
)

from .frame import stack_addresses
from .gen.instructions import (
    I_ADC8mi,
    I_ADC8mi8,
    I_ADC8mr,
    I_ADC8rm,
    I_ADC16mi,
    I_ADC16mr,
    I_ADC16rm,
    I_ADC32mi,
    I_ADC32mr,
    I_ADC32rm,
    I_ADC64mi32,
    I_ADC64mr,
    I_ADC64rm,
    I_ADD8mi,
    I_ADD8mi8,
    I_ADD8mr,
    I_ADD8rm,
    I_ADD16mi,
    I_ADD16mr,
    I_ADD16rm,
    I_ADD32mi,
    I_ADD32mr,
    I_ADD32rm,
    I_ADD64mi32,
    I_ADD64mr,
    I_ADD64rm,
    I_AND8mi,
    I_AND8mi8,
    I_AND8mr,
    I_AND8rm,
    I_AND16mi,
    I_AND16mr,
    I_AND16rm,
    I_AND32mi,
    I_AND32mr,
    I_AND32rm,
    I_AND64mi32,
    I_AND64mr,
    I_AND64rm,
    I_CMP8mi,
    I_CMP8mi8,
    I_CMP8mr,
    I_CMP8rm,
    I_CMP16mi,
    I_CMP16mr,
    I_CMP16rm,
    I_CMP32mi,
    I_CMP32mr,
    I_CMP32rm,
    I_CMP64mi32,
    I_CMP64mr,
    I_CMP64rm,
    I_MOVSX16rm8,
    I_MOVSX32rm8,
    I_MOVSX32rm16,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_MOVZX16rm8,
    I_MOVZX32rm8,
    I_MOVZX32rm16,
    I_MOVZX64rm8,
    I_MOVZX64rm16,
    I_OR8mi,
    I_OR8mi8,
    I_OR8mr,
    I_OR8rm,
    I_OR16mi,
    I_OR16mr,
    I_OR16rm,
    I_OR32mi,
    I_OR32mr,
    I_OR32rm,
    I_OR64mi32,
    I_OR64mr,
    I_OR64rm,
    I_SBB8mi,
    I_SBB8mi8,
    I_SBB8mr,
    I_SBB8rm,
    I_SBB16mi,
    I_SBB16mr,
    I_SBB16rm,
    I_SBB32mi,
    I_SBB32mr,
    I_SBB32rm,
    I_SBB64mi32,
    I_SBB64mr,
    I_SBB64rm,
    I_SUB8mi,
    I_SUB8mi8,
    I_SUB8mr,
    I_SUB8rm,
    I_SUB16mi,
    I_SUB16mr,
    I_SUB16rm,
    I_SUB32mi,
    I_SUB32mr,
    I_SUB32rm,
    I_SUB64mi32,
    I_SUB64mr,
    I_SUB64rm,
    I_TEST8mi,
    I_TEST8mr,
    I_TEST16mi,
    I_TEST16mr,
    I_TEST32mi,
    I_TEST32mr,
    I_TEST64mi32,
    I_TEST64mr,
    I_XOR8mi,
    I_XOR8mi8,
    I_XOR8mr,
    I_XOR8rm,
    I_XOR16mi,
    I_XOR16mr,
    I_XOR16rm,
    I_XOR32mi,
    I_XOR32mr,
    I_XOR32rm,
    I_XOR64mi32,
    I_XOR64mr,
    I_XOR64rm,
)
from .inline_asm import InlineAsmProperties
from .instruction_lists import FULL_STORES, MOVE_LOADS
from .lifetime import LIFETIME_MARKERS, discard_unused_lifetimes
from .operands import AddressOperand, AddressProperties
from .traits import MAY_LOAD, MAY_STORE
from .trap import TrapProperties

# Inference needs a stronger proof than mayLoad/mayStore and an operand width.
# For example BT's register bit index can address bytes beyond its memory
# operand's nominal width. Opt in ordinary moves and bounded integer ALU ops;
# other instructions require an explicit DIRECT_ACCESSES promise.
_BOUNDED_ACCESSES: frozenset[MIOperationName] = (
    FULL_STORES
    | MOVE_LOADS
    | {
        I_ADC16mi,
        I_ADC16mr,
        I_ADC16rm,
        I_ADC32mi,
        I_ADC32mr,
        I_ADC32rm,
        I_ADC64mi32,
        I_ADC64mr,
        I_ADC64rm,
        I_ADC8mi,
        I_ADC8mi8,
        I_ADC8mr,
        I_ADC8rm,
        I_ADD16mi,
        I_ADD16mr,
        I_ADD16rm,
        I_ADD32mi,
        I_ADD32mr,
        I_ADD32rm,
        I_ADD64mi32,
        I_ADD64mr,
        I_ADD64rm,
        I_ADD8mi,
        I_ADD8mi8,
        I_ADD8mr,
        I_ADD8rm,
        I_AND16mi,
        I_AND16mr,
        I_AND16rm,
        I_AND32mi,
        I_AND32mr,
        I_AND32rm,
        I_AND64mi32,
        I_AND64mr,
        I_AND64rm,
        I_AND8mi,
        I_AND8mi8,
        I_AND8mr,
        I_AND8rm,
        I_CMP16mi,
        I_CMP16mr,
        I_CMP16rm,
        I_CMP32mi,
        I_CMP32mr,
        I_CMP32rm,
        I_CMP64mi32,
        I_CMP64mr,
        I_CMP64rm,
        I_CMP8mi,
        I_CMP8mi8,
        I_CMP8mr,
        I_CMP8rm,
        I_MOVSX16rm8,
        I_MOVSX32rm16,
        I_MOVSX32rm8,
        I_MOVSX64rm16,
        I_MOVSX64rm32,
        I_MOVSX64rm8,
        I_MOVZX16rm8,
        I_MOVZX32rm16,
        I_MOVZX32rm8,
        I_MOVZX64rm16,
        I_MOVZX64rm8,
        I_OR16mi,
        I_OR16mr,
        I_OR16rm,
        I_OR32mi,
        I_OR32mr,
        I_OR32rm,
        I_OR64mi32,
        I_OR64mr,
        I_OR64rm,
        I_OR8mi,
        I_OR8mi8,
        I_OR8mr,
        I_OR8rm,
        I_SBB16mi,
        I_SBB16mr,
        I_SBB16rm,
        I_SBB32mi,
        I_SBB32mr,
        I_SBB32rm,
        I_SBB64mi32,
        I_SBB64mr,
        I_SBB64rm,
        I_SBB8mi,
        I_SBB8mi8,
        I_SBB8mr,
        I_SBB8rm,
        I_SUB16mi,
        I_SUB16mr,
        I_SUB16rm,
        I_SUB32mi,
        I_SUB32mr,
        I_SUB32rm,
        I_SUB64mi32,
        I_SUB64mr,
        I_SUB64rm,
        I_SUB8mi,
        I_SUB8mi8,
        I_SUB8mr,
        I_SUB8rm,
        I_TEST16mi,
        I_TEST16mr,
        I_TEST32mi,
        I_TEST32mr,
        I_TEST64mi32,
        I_TEST64mr,
        I_TEST8mi,
        I_TEST8mr,
        I_XOR16mi,
        I_XOR16mr,
        I_XOR16rm,
        I_XOR32mi,
        I_XOR32mr,
        I_XOR32rm,
        I_XOR64mi32,
        I_XOR64mr,
        I_XOR64rm,
        I_XOR8mi,
        I_XOR8mi8,
        I_XOR8mr,
        I_XOR8rm,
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
    if isinstance(operation.properties, InlineAsmProperties) and any(
        entry.address is properties and entry.index >= 0
        for entry in operation.properties.asm.entries
    ):
        return StackAccess(operation, slot, reads=True, writes=False)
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
        and opcode in FULL_STORES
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
            and operation.name not in _BOUNDED_ACCESSES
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


@managed_pass
def x86_reconstruct_stack_contents(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    """Rebuild contents SSA after all allocator transfers/folds are finalized."""
    analyses.preserve_flow(am)
    if function.has_property(FRAME_LOWERED):
        raise ValueError("Stack SSA reconstruction requires symbolic frame addresses")
    remove_stack_contents(function)
    discard_unused_lifetimes(stack_addresses(function))
    reconstruct_stack_contents(function, stack_accesses(function))
