"""Property copying policy for demand placement of pure x86 instructions."""

from __future__ import annotations

from copy import copy
from dataclasses import fields, replace
from enum import Enum

from graph.loops import compute_loopinfo
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation
from mir.definition_order import sort_into_definition_order
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties, RegisterClassResult, new_mi_operation
from mir.mistack import StackObject, is_frame_ready
from mir.pseudo_probe import PseudoProbe
from mir.registers import RegisterClass
from x86.gen.instructions import I_LEA64r, LEA64rProperties
from x86.operands import (
    AddressProperties,
    ConstantAddress,
    RelocationType,
    add_address_op,
)

# Below this potential number of cross-block facts, keep ordinary placement.
# Large cleanup ladders can otherwise carry hundreds of fixed addresses
# through thousands of blocks, even though each address has a few readers.
_FIXED_ADDRESS_BUDGET = 1 << 17


def _fixed_address(operation: Operation) -> ConstantAddress | None:
    source = operation.props(LEA64rProperties).src
    address = source.address
    if (
        address is None
        or source.base >= 0
        or source.index >= 0
        or source.segment is not None
        or any(not is_frame_ready(operand.value) for operand in operation.operands)
    ):
        return None
    if address.relocation is RelocationType.RIPREL:
        return address if isinstance(address.symbol_or_stackaddress, str) else None
    if address.relocation is not RelocationType.STACK_ADDRESS:
        return None
    slot = address.symbol_or_stackaddress
    assert isinstance(slot, StackObject)
    if slot.incoming_offset is not None or slot.outgoing_offset is not None:
        return None
    return address


def _read_block(operand: OpOperand | BlockEdgeOperand) -> Block:
    if isinstance(operand, OpOperand):
        return operand.owner.block
    return operand.owner.source


def localize_fixed_addresses(
    function: MIFunction, *, budget: int = _FIXED_ADDRESS_BUDGET
) -> None:
    """Recreate fixed frame and symbol addresses in large EH graphs.

    Do this after CSE and before the first scheduler/allocator liveness walk.
    With one definition per reading block, these recipes have no long
    live-through ranges. Do not introduce materializations inside a new loop.
    """
    if function.exceptions is None:
        return
    candidates: dict[Value, ConstantAddress] = {}
    for block in function.blocks:
        for operation in block.operations:
            if (
                operation.name is not I_LEA64r
                or (address := _fixed_address(operation)) is None
            ):
                continue
            (value,) = operation.results
            # Frequently read addresses are worth sharing. Bound rewriting
            # work too: Operand.set() searches the original value's uses.
            if not isinstance(value.type, RegisterClassResult) or len(value.uses) > 128:
                continue
            if any(
                isinstance(use, (OpOperand, BlockEdgeOperand))
                and _read_block(use) is not block
                for use in value.uses
            ):
                candidates[value] = address
    if len(candidates) * len(function.blocks) <= budget:
        return

    sort_into_definition_order(function.blocks)
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    recipes: dict[Value, ConstantAddress] = {}
    for value, address in candidates.items():
        definition = value.owner
        assert isinstance(definition, Operation)
        loop = loops.node2loop.get(definition.block, loops.root)
        if all(
            isinstance(use, (OpOperand, BlockEdgeOperand))
            and (
                (destination := loops.node2loop.get(_read_block(use), loops.root))
                is loop
                or destination is loops.root
            )
            for use in value.uses
        ):
            recipes[value] = address

    for block in function.blocks:
        local: dict[Value, Value] = {}
        for operand in (
            *(
                operand
                for operation in block.operations
                for operand in operation.operands
            ),
            *(operand for edge in block.outs for operand in edge.operands),
        ):
            value = operand.value
            address = recipes.get(value)
            if address is None or block is value_block(value):
                continue
            result = local.get(value)
            if result is None:
                operation = new_mi_operation(I_LEA64r, block)
                add_address_op(
                    operation, I_LEA64r.OP_src, replace(address), None, None, 0
                )
                assert isinstance(value.type, RegisterClassResult)
                result = operation.add_result(replace(value.type))
                local[value] = result
            operand.set(result)

    for value in recipes:
        if not value.uses:
            assert isinstance(value.owner, Operation)
            invalidate_operation(value.owner)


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
            value,
            (int, float, str, bool, Enum, RegisterClass, PseudoProbe, type(None)),
        ) and not (
            # A conditional move's probabilities (x86/operands.py).
            isinstance(value, tuple) and all(type(item) is int for item in value)
        ):
            return None
        setattr(properties, field.name, value)
    return properties
