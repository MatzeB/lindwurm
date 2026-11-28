"""Factor same-base pointer joins for targets with two address registers.

Only address-only pointer arguments whose incoming addresses have one common
base and constant displacements qualify. The common base must dominate the
join, and a second address register is reserved for the merged offset.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from graph.dominance import compute_dominator_tree
from ir.ir import Block, Value, predecessor_blocks, successor_blocks, value_block
from isel import matchers as g
from isel.address_uses import only_addressed
from isel.generic_build import build_iconst, build_value
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import LLVMValueType
from llvm_ir.types import IntegerType, PointerType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties


def _base_offset(value: Value) -> tuple[Value, int] | None:
    offset = 0
    for _ in range(32):
        operation = g.defining_op(value)
        if operation is None or operation.name is not I_PtrAdd:
            if not -(1 << 31) <= offset < 1 << 31:
                return None
            return value, offset
        index = operation.operands[1].value
        increment = g.int_constant(index)
        if increment is None or g.value_type(index) != IntegerType(64):
            return None
        offset += increment
        value = operation.operands[0].value
    return None


def factor_address_arguments(function: MIFunction) -> bool:
    """Merge offsets instead of several live pointers to one object's fields."""
    layout = function.data_layout
    if layout.pointer_size_bits(0) != 64 or layout.index_size_bits(0) != 64:
        return False
    tree = compute_dominator_tree(
        function.blocks[0], predecessor_blocks, successor_blocks
    )
    changed = False
    integer = IntegerType(64)
    for block in function:
        if len(block.ins) < 2 or not block.operations or not tree.is_reachable(block):
            continue
        for argument in block.arguments:
            if not isinstance(argument.type, LLVMValueType):
                continue
            typ = argument.type.llvm_type
            if (
                not isinstance(typ, PointerType)
                or typ.address_space_id != 0
                or not argument.uses
                or not only_addressed(argument)
            ):
                continue
            incoming = [
                _base_offset(edge.operands[argument.number].value) for edge in block.ins
            ]
            first = incoming[0]
            if first is None:
                continue
            base = first[0]
            if any(item is None or item[0] is not base for item in incoming):
                continue
            offsets = [item[1] for item in incoming if item is not None]
            if len(set(offsets)) < 2:
                continue
            defining = value_block(base)
            if not tree.is_reachable(defining) or not tree.dominates(defining, block):
                continue
            if defining is block and not isinstance(base.owner, Block):
                continue
            uses = tuple(argument.uses)
            pointer = build_value(
                (block.operations[0]).block,
                I_PtrAdd,
                typ,
                (base, argument),
                MIOperationProperties(),
            )
            for use in uses:
                use.set(pointer)
            argument.type = LLVMValueType(integer)
            for edge, offset in zip(block.ins, offsets, strict=True):
                constant = build_iconst(function, integer, offset)
                edge.operands[argument.number].set(constant)
            changed = True
    return changed
