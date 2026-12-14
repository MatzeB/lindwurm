"""Reconstruct SSA for completely modeled, private stack-object contents.

The target supplies every direct access in schedule order. Reads consume the
current contents; full stores define fresh contents; partial stores additionally
consume the old contents. Memory-ordering operands/results are left intact.
Block arguments merge contents without emitted transfers: all versions name
the same storage. See doc/stack_coloring.md for coverage and invalidation.
"""

from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field

from graph.dominance import compute_dominator_tree
from ir.ir import Block, Operation, predecessor_blocks, successor_blocks
from ir.mutate import remove_block_argument
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_all,
    ssa_share_definitions,
    ssa_values,
    ssa_write,
)
from mir.mifunction import FRAME_LOWERED, REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import add_mi_operand, operand_constraints, remove_mi_operands
from mir.mistack import StackObject
from mir.stack_model import StackContentsType, StackModel

_STACK_SSA_BUDGET = 1 << 20


@dataclass(slots=True, frozen=True)
class StackAccess:
    operation: Operation = field(repr=False)
    stack_object: StackObject = field(repr=False)
    reads: bool
    writes: bool
    full_write: bool = False


def _single_store_slots(
    function: MIFunction, accesses: Sequence[StackAccess]
) -> dict[StackObject, Operation]:
    """Find slots whose single full store supplies every read."""
    writes: dict[StackObject, int | None] = {}
    for index, access in enumerate(accesses):
        if access.writes:
            slot = access.stack_object
            writes[slot] = (
                index
                if slot not in writes and access.full_write and not access.reads
                else None
            )
    candidates = {slot: index for slot, index in writes.items() if index is not None}
    if not candidates:
        return {}
    dominators = compute_dominator_tree(
        function.entry(), predecessor_blocks, successor_blocks
    )
    for index, access in enumerate(accesses):
        slot = access.stack_object
        store_index = candidates.get(slot)
        if not access.reads or store_index is None:
            continue
        store = accesses[store_index].operation.block
        reader = access.operation.block
        if (
            (store is reader and store_index >= index)
            or not dominators.is_reachable(store)
            or not dominators.is_reachable(reader)
            or not dominators.dominates(store, reader)
        ):
            del candidates[slot]
    return {slot: accesses[index].operation for slot, index in candidates.items()}


def reconstruct_stack_contents(
    function: MIFunction,
    accesses: Sequence[StackAccess],
    *,
    budget: int | None = None,
) -> None:
    """Append contents uses/definitions to modeled accesses, then seal SSA.

    Accesses must cover every use of each selected object and follow schedule
    order. Only nonescaping DIRECT_ACCESSES objects are accepted. Repeated
    stores to a slot need not correspond to the same original register value.
    """
    if (
        not function.has_property(SCHEDULED)
        or not function.has_property(REGISTERS_ASSIGNED)
        or function.has_property(FRAME_LOWERED)
    ):
        raise ValueError("Stack SSA requires scheduled, allocated, symbolic MIR")
    indices: dict[StackObject, int] = {}
    types: dict[StackObject, StackContentsType] = {}
    for access in accesses:
        slot = access.stack_object
        if slot.model is not StackModel.DIRECT_ACCESSES or not slot.does_not_escape:
            raise ValueError(
                "Stack SSA requires completely modeled nonescaping objects"
            )
        if (
            slot.incoming_offset is not None
            or slot.outgoing_offset is not None
            or slot.pushed is not None
        ):
            raise ValueError("Stack SSA does not model fixed ABI storage")
        if slot not in indices:
            indices[slot] = len(indices)
            types[slot] = StackContentsType(slot)
    # The accesses that are left to contents SSA, per object, in order.
    modeled: dict[StackObject, list[StackAccess]] = {}
    # Each remaining slot can need arguments in every block.
    # Frame layout can give these slots separate storage without contents SSA.
    # Consider this fallback only for the large cleanup graphs that produce
    # those artificial contents ranges. Other functions use ordinary SSA.
    boundaries = (
        len(function.blocks) + sum(len(block.ins) for block in function.blocks)
        if budget is not None or function.exceptions is not None
        else 0
    )
    limit = _STACK_SSA_BUDGET if budget is None else budget
    definitions = {}
    if len(indices) * boundaries > limit:
        definitions = {
            slot: operation.add_result(types[slot])
            for slot, operation in _single_store_slots(function, accesses).items()
        }
    build_phis = (len(indices) - len(definitions)) * boundaries <= limit
    for access in accesses:
        slot = access.stack_object
        operation = access.operation
        if slot in definitions:
            if access.reads:
                add_mi_operand(operation, types[slot], definitions[slot])
        elif build_phis:
            modeled.setdefault(slot, []).append(access)
    # A single store that supplies every read needs no walk over the blocks
    # between them.
    single = _single_store_slots(function, accesses) if build_phis else {}
    for slot, accessed in modeled.items():
        operation = single.get(slot)
        if operation is None:
            _construct_contents(types[slot], accessed)
            continue
        contents = operation.add_result(types[slot])
        for access in accessed:
            if access.reads:
                add_mi_operand(access.operation, types[slot], contents)
    for slot in indices if build_phis else definitions:
        slot.model = StackModel.CONTENTS_SSA
    # A read can precede all stores on some paths, e.g. after allocation of
    # a loop phi initialized with undef. Retain predecessorless arguments
    # for those incoming bytes. They participate in liveness like any other
    # contents, conservatively preventing writes from overlapping their reads.
    # Reconstruction describes memory flow; it does not prove initialization.


def _construct_contents(type: StackContentsType, accesses: list[StackAccess]) -> None:
    """Contents SSA of one object, in the blocks between its stores and loads."""
    construct = SSAConstruct()
    writers: dict[Block, None] = {}
    readers: dict[Block, None] = {}
    for access in accesses:
        operation = access.operation
        block = operation.block
        values = ssa_values(construct, block)
        if access.reads or (access.writes and not access.full_write):
            if block not in writers:
                readers[block] = None
            add_mi_operand(operation, type, ssa_read(values, 0, type))
        if access.writes:
            writers[block] = None
            ssa_write(values, 0, operation.add_result(type))
    if readers:
        ssa_share_definitions(construct, writers, readers)
    ssa_seal_all(construct)


def remove_stack_contents(function: MIFunction) -> None:
    """Drop contents operands/results and phis before reconstructing them.

    Retain DIRECT_ACCESSES so reconstruction remains possible while symbolic
    addresses exist. Existing machine operand/result indices are preserved.
    """
    slots: set[StackObject] = set()
    for block in function.blocks:
        for operation in block.operations:
            constraints = operand_constraints(operation)
            for index in range(len(constraints) - 1, -1, -1):
                constraint = constraints[index]
                if isinstance(constraint, StackContentsType):
                    slots.add(constraint.stack_object)
                    remove_mi_operands(operation, index, 1)
    for block in function.blocks:
        for argument in reversed(block.arguments.copy()):
            if isinstance(argument.type, StackContentsType):
                slots.add(argument.type.stack_object)
                remove_block_argument(argument)
    for block in function.blocks:
        for operation in block.operations:
            while operation.results and isinstance(
                operation.results[-1].type, StackContentsType
            ):
                result = operation.results.pop()
                assert not result.uses
                assert isinstance(result.type, StackContentsType)
                slots.add(result.type.stack_object)
    for slot in slots:
        slot.model = StackModel.DIRECT_ACCESSES
