"""Store a spilled SETCC result with SETCCm, and read its slot byte-wide.

Run after allocation and its edge moves, which regalloc/check.py follows,
and before frame layout. A byte boolean that the allocator spills at its
definition is stored with the 32-bit move of its register and reloaded with
another, though only its low byte means anything:

    setb    %r9b                      setb    0x20(%rsp)
    mov     %r9d, 0x20(%rsp)    ->    ...
    ...                               movzbl  0x20(%rsp), %eax
    mov     0x20(%rsp), %eax          and     0x24(%rsp), %al
    and     0x24(%rsp), %al

The fold takes a slot whose one store writes a SETCC result that nothing
else reads, where nothing accesses the slot between the two, and whose
reads are all byte-wide or are 32-bit reloads whose readers use only the
low byte. Those reloads become `movzbl`, so that no wider load reads the
byte store, which a store could not forward; the slot shrinks to the byte.
"""

from __future__ import annotations

from copy import copy
from dataclasses import fields
from typing import cast

from ir.ir import INVALID_BLOCK, Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from mir import analyses
from mir.mifunction import MIFunction
from mir.mioperation import MIOperation, MIOperationProperties
from mir.mistack import StackObject
from mir.stack_model import StackContentsType
from passes.analysis import AnalysisManager
from passes.run import managed_pass

from .combine import operand_value, result
from .frame import stack_addresses
from .gen.instructions import (
    I_MOV32mr,
    I_MOV32rm,
    I_MOV64mr,
    I_MOVZX32rm8,
    I_SETCCm,
    I_SETCCr,
    MOVZX32rm8Properties,
    SETCCrProperties,
)
from .mutate import insert_before, operand_bits
from .operands import (
    AddressOperand,
    AddressProperties,
    MemoryDestinationProperties,
    add_address_op,
    add_reg_op,
    add_state_op,
    add_state_res,
)
from .traits import MAY_STORE
from .trap import TrapProperties

# The allocator's stores of general purpose registers, which have the same
# operands.
_SPILL_STORES = (I_MOV32mr, I_MOV64mr)


@managed_pass
def store_spilled_setcc(
    function: MIFunction, *, am: AnalysisManager[MIFunction] | None = None
) -> None:
    """Fold each SETCC spill the module docstring describes."""
    analyses.preserve_flow(am)
    accesses: dict[StackObject, list[tuple[Operation, AddressProperties]]] = {}
    for operation, _, properties in stack_addresses(function):
        address = properties.address
        assert address is not None
        slot = address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        accesses.setdefault(slot, []).append((operation, properties))
    trapped = {
        slot
        for block in function.blocks
        for operation in block.operations
        if isinstance(operation.properties, TrapProperties)
        for slot in operation.properties.slots
    }
    for slot, uses in accesses.items():
        if slot not in trapped:
            _fold(slot, uses)


def _fold(slot: StackObject, uses: list[tuple[Operation, AddressProperties]]) -> None:
    stores = [operation for operation, _ in uses if operation.has_trait(MAY_STORE)]
    if len(stores) != 1 or stores[0].name not in _SPILL_STORES:
        return
    store = stores[0]
    source = operand_value(store, I_MOV32mr.OP_src)
    setcc = source.owner
    if (
        not isinstance(setcc, Operation)
        or setcc.name is not I_SETCCr
        or setcc.block is not store.block
        or len(source.uses) != 1
    ):
        return
    reloads: list[Operation] = []
    for operation, properties in uses:
        if operation is store:
            continue
        if properties.address is None or properties.address.offset != 0:
            return
        if _byte_wide(operation):
            continue
        if operation.name is not I_MOV32rm or not _low_byte_read(operation):
            return
        reloads.append(operation)
    operations = store.block.operations
    between = operations[operations.index(setcc) : operations.index(store)]
    users = {operation for operation, _ in uses}
    if any(operation in users for operation in between):
        return
    op = I_SETCCm
    combined: MIOperation = Operation(
        name=op,
        block=INVALID_BLOCK,
        properties=op.properties_type(cond=setcc.props(SETCCrProperties).cond),
    )
    state = operand_value(store, I_MOV32mr.OP_state)
    add_state_op(combined, op.OP_state, state)
    add_reg_op(combined, op.OP_EFLAGS, operand_value(setcc, I_SETCCr.OP_EFLAGS))
    address = cast(MemoryDestinationProperties, store.properties).dst
    assert address.base < 0 and address.index < 0 and address.segment is None
    add_address_op(combined, op.OP_dst, copy(address.address), None, None, 1)
    stored = result(store, I_MOV32mr.RES_state)
    replace_uses_with(stored, add_state_res(combined, op.RES_state))
    # The slot's contents version, which its reads take (x86/stack_ssa.py).
    for contents in store.results[stored.number + 1 :]:
        assert isinstance(contents.type, StackContentsType)
        replace_uses_with(contents, combined.add_result(contents.type))
    insert_before(setcc, combined)
    invalidate_operation(store)
    invalidate_operation(setcc)
    for reload in reloads:
        # The same operands, constraints included, at a narrower width.
        properties = MOVZX32rm8Properties()
        for field in fields(reload.props(MIOperationProperties)):
            setattr(
                properties, field.name, copy(getattr(reload.properties, field.name))
            )
        reload.properties = properties
        reload.name = I_MOVZX32rm8
    slot.size_bytes = 1
    slot.alignment = 1


def _byte_wide(operation: Operation) -> bool:
    name = operation.name
    return all(
        spec.size <= 8
        for spec in getattr(name, "operands_results", ())
        if isinstance(spec, AddressOperand)
    )


def _low_byte_read(reload: Operation) -> bool:
    """Whether the readers of `reload`'s register use only its low byte."""
    loaded = result(reload, I_MOV32rm.RES_dst)
    for use in loaded.uses:
        if not isinstance(use, OpOperand):
            return False
        bits = operand_bits(use.owner, use.number)
        if bits is None or bits > 8:
            return False
    return True
