"""Split odd-sized integer loads and stores for little-endian targets.

Use R_SPLIT_ODD_MEMORY before scalar legalization. The target must have
64-bit pointer indices and support byte, halfword and word accesses.
"""

from __future__ import annotations

from math import gcd

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_iconst, build_value, build_values, function_of
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    LoadProperties,
    MemoryAccessProperties,
    StoreProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.types import IntegerType
from mir.mioperation import MIOperationProperties
from mir.mistate import input_state, type_state


def _byte_pieces(size: int) -> list[tuple[int, int]]:
    """`(offset, bytes)` of the power-of-two pieces of `size` bytes, largest
    first, as LLVM splits a load or store of a size no register access has."""
    pieces = []
    offset = 0
    for piece in (8, 4, 2, 1):
        while size - offset >= piece:
            pieces.append((offset, piece))
            offset += piece
    return pieces


def _piece_address(block: Block, address: Value, offset: int) -> Value:
    if not offset:
        return address
    return build_value(
        block,
        I_PtrAdd,
        g.value_type(address),
        (address, build_iconst(function_of(block), IntegerType(64), offset)),
        MIOperationProperties(),
    )


def _split_odd_memory(_ctx: RewriteContext, operation: Operation) -> bool:
    """A load or store of an integer of 17 to 63 bits other than 32, as
    power-of-two pieces of its store size in the state chain. Assume
    little endian and start at the low address. A load joins
    its pieces with zero extensions, shifts and ors, a store shifts its value
    down for each. A width of no whole bytes goes through the integer of its
    store size, `i28` through `i32`, `i36` through `i40`: the load truncates
    to it, the store zero-extends from it, as LLVM promotes them."""
    block = operation.block
    function = function_of(block)
    loading = operation.name is ops.I_Load
    original = g.value_type(
        operation.results[0] if loading else operation.operands[0].value
    )
    if not isinstance(original, IntegerType) or original.bits in (8, 16, 32, 64):
        return False
    if not 16 < original.bits < 64:
        return False
    if (
        operation.props(MemoryAccessProperties).volatile
        or operation.props(MemoryAccessProperties).ordering is not None
    ):
        raise ValueError(f"Volatile or atomic i{original.bits} access is not split")
    typ = IntegerType((original.bits + 7) // 8 * 8)
    access = operation.props(MemoryAccessProperties)
    align = access.align or 1
    state = input_state(operation)
    address = operation.operands[0 if loading else 1].value
    value: Value | None = None
    stored_value: Value = (
        operation.operands[0].value
        if loading or typ == original
        else build_value(
            block,
            ops.I_ZExt,
            typ,
            (operation.operands[0].value,),
            CastProperties(),
        )
    )
    stored_type = typ
    if not loading and typ == original and g.matches(stored_value, ops.I_Trunc):
        source = g.operation(stored_value).operands[0].value
        source_type = g.value_type(source)
        if isinstance(source_type, IntegerType) and source_type.bits in (32, 64):
            # Each piece truncates the shifted value before storing it.
            # All bits it reads are already below the original truncation.
            stored_value = source
            stored_type = source_type
    for offset, size in _byte_pieces(typ.bits // 8):
        piece_type = IntegerType(size * 8)
        piece_address = _piece_address(block, address, offset)
        piece_align = gcd(align, offset) if offset else align
        if loading:
            piece, state = build_values(
                block,
                ops.I_Load,
                (piece_type, type_state),
                (piece_address, state),
                LoadProperties(
                    align=piece_align, min_object_offset=access.piece_offset(offset)
                ),
            )
            part: Value = build_value(
                block, ops.I_ZExt, typ, (piece,), CastProperties()
            )
            if offset:
                part = build_value(
                    block,
                    ops.I_Shl,
                    typ,
                    (part, build_iconst(function, typ, offset * 8)),
                    BinOpProperties(),
                )
            value = (
                part
                if value is None
                else build_value(
                    block,
                    ops.I_Or,
                    typ,
                    (value, part),
                    BinOpProperties(),
                )
            )
        else:
            stored: Value = stored_value
            if offset:
                stored = build_value(
                    block,
                    ops.I_LShr,
                    stored_type,
                    (stored, build_iconst(function, stored_type, offset * 8)),
                    BinOpProperties(),
                )
            stored = build_value(
                block,
                ops.I_Trunc,
                piece_type,
                (stored,),
                CastProperties(),
            )
            (state,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (stored, piece_address, state),
                StoreProperties(
                    align=piece_align, min_object_offset=access.piece_offset(offset)
                ),
            )
    if value is not None and typ != original:
        value = build_value(block, ops.I_Trunc, original, (value,), CastProperties())
    for result in operation.results:
        if result.type is type_state:
            replace_uses_with(result, state)
        else:
            assert value is not None
            replace_uses_with(result, value)
    invalidate_operation(operation)
    return True


R_SPLIT_ODD_MEMORY = RewriteRule(
    _split_odd_memory, operations=(ops.I_Load, ops.I_Store)
)
