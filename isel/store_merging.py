"""Merge stores of constants to adjacent addresses, after LLVM's
MergeConsecutiveStores.

`merge_constant_stores(function, max_bytes)` replaces two stores of integer
constants, one right after the other in memory order, whose addresses are
the same base plus constants with the second starting where the first ends
(or the other way round), by one store of both constants' bytes at the lower
address: `store i32 7, a; store i32 7, a+4` becomes `store i64
0x0000000700000007, a`. It repeats until nothing merges, so four `i16`
stores become one `i64`. Only sizes of 2, 4 and up to `max_bytes` come out,
both halves the same size.

Between the two stores nothing may read or write memory or trap
(`llvm_instruction_needs_state()`, atomics, fences, invokes); the merged
store takes the place of the second one. Volatile and atomic stores are
left alone. The data layout is little-endian, which the targets check. The
merged store keeps the lower address's alignment, which x86 does not need.
"""

from __future__ import annotations

from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import ConstantInt, PtrAddConstantExpr
from llvm_ir.function import Function
from llvm_ir.instructions import (
    AtomicCmpXchg,
    AtomicRMW,
    Fence,
    Invoke,
    PtrAdd,
    Store,
)
from llvm_ir.transform import erase_instruction, insert_before
from llvm_ir.types import IntegerType
from llvm_ir.values import Value

from .isel import llvm_instruction_needs_state


def _base_offset(pointer: Value) -> tuple[Value, int]:
    """The pointer as a base plus a constant byte offset."""
    offset = 0
    while isinstance(pointer, (PtrAdd, PtrAddConstantExpr)):
        base, amount = pointer.operands
        if not isinstance(amount, ConstantInt):
            break
        assert isinstance(amount.type, IntegerType)
        bits = amount.type.bits
        value = amount.value & ((1 << bits) - 1)
        if value >> (bits - 1):
            value -= 1 << bits
        offset += value
        pointer = base
    return pointer, offset


def _mergeable(store: Store) -> tuple[Value, int, int, int] | None:
    """Base, offset, size in bytes and unsigned value of a store of an
    integer constant of 1, 2 or 4 bytes; None for any other store."""
    if store.volatile or store.ordering is not None:
        return None
    value = store.operands[Store.OP_value]
    typ = value.type
    if not isinstance(value, ConstantInt) or not isinstance(typ, IntegerType):
        return None
    if typ.bits not in (8, 16, 32):
        return None
    size = typ.bits // 8
    base, offset = _base_offset(store.operands[Store.OP_ptr])
    return base, offset, size, value.value & ((1 << typ.bits) - 1)


def _same_base(first: Value, second: Value) -> bool:
    """Constants are not uniqued: two copies of a global's address are its
    global, but equal constant expressions differ."""
    return first is second


def _merge_block(block: BasicBlock, max_bytes: int) -> bool:
    changed = False
    previous: Store | None = None
    for instruction in list(block.instructions):
        if not isinstance(instruction, Store):
            if llvm_instruction_needs_state(instruction) or isinstance(
                instruction, (AtomicCmpXchg, AtomicRMW, Fence, Invoke)
            ):
                previous = None
            continue
        merged = (
            _merged(previous, instruction, max_bytes) if previous is not None else None
        )
        if previous is None or merged is None:
            previous = instruction
            continue
        insert_before(instruction, merged)
        erase_instruction(previous)
        erase_instruction(instruction)
        previous = merged
        changed = True
    return changed


def _merged(first: Store, second: Store, max_bytes: int) -> Store | None:
    a = _mergeable(first)
    b = _mergeable(second)
    if a is None or b is None:
        return None
    base_a, offset_a, size, value_a = a
    base_b, offset_b, size_b, value_b = b
    if size != size_b or 2 * size > max_bytes or not _same_base(base_a, base_b):
        return None
    if offset_b == offset_a + size:
        low, high, pointer, align = value_a, value_b, first, first.align
    elif offset_a == offset_b + size:
        low, high, pointer, align = value_b, value_a, second, second.align
    else:
        return None
    typ = IntegerType(16 * size)
    constant = ConstantInt(type=typ, value=low | high << (8 * size))
    if constant.value >> (typ.bits - 1):
        # ConstantInt holds the signed value of its width.
        constant = ConstantInt(type=typ, value=constant.value - (1 << typ.bits))
    return Store(None, constant, pointer.operands[Store.OP_ptr], align)


def merge_constant_stores(function: Function, max_bytes: int) -> bool:
    """Merge in place; whether anything changed."""
    changed = False
    for block in function:
        while _merge_block(block, max_bytes):
            changed = True
    return changed
