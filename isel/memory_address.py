"""Bounded byte-address comparisons in unscheduled generic MIR.

An address is one pointer base plus same-width affine integer terms and a
modular displacement. Only PtrAdd, Add/Sub, constant Mul/Shl and constants
are opened; other values remain opaque identity terms. Distinct copies of
one GlobalValue share a base. No object bounds, noalias attributes or LLVM
provenance are inferred. Narrow pointer-index arithmetic stays opaque.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Value
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.data_layout import DataLayout
from llvm_ir.globals import GlobalValue
from llvm_ir.types import IntegerType, PointerType


@dataclass(slots=True)
class MemoryAddress:
    base: Value = field(repr=False)
    bits: int
    address_space: int
    offset: int = 0
    terms: dict[Value, int] = field(default_factory=dict, repr=False)


def _index_terms(address: MemoryAddress, value: Value, budget: int) -> int | None:
    pending = [(value, 1)]
    while pending:
        value, scale = pending.pop()
        budget -= 1
        if budget < 0 or g.value_type(value) != IntegerType(address.bits):
            return None
        constant = g.int_constant(value)
        if constant is not None:
            address.offset += scale * constant
            continue
        if g.matches(value, ops.I_Add, ops.I_Sub):
            left, right = g.data_inputs(g.operation(value))
            pending.append((left, scale))
            pending.append((right, -scale if g.matches(value, ops.I_Sub) else scale))
            continue
        if g.matches(value, ops.I_Mul, ops.I_Shl):
            left, right = g.data_inputs(g.operation(value))
            amount = g.int_constant(right)
            if amount is None and g.matches(value, ops.I_Mul):
                left, right = right, left
                amount = g.int_constant(right)
            if amount is not None:
                if g.matches(value, ops.I_Shl):
                    if not 0 <= amount < address.bits:
                        return None
                    amount = 1 << amount
                pending.append((left, scale * amount))
                continue
        address.terms[value] = address.terms.get(value, 0) + scale
    return budget


def memory_address(pointer: Value, layout: DataLayout) -> MemoryAddress | None:
    """The pointer's bounded affine address, or None when the budget runs out."""
    typ = g.value_type(pointer)
    assert isinstance(typ, PointerType)
    bits = layout.pointer_size_bits(typ.address_space_id)
    address = MemoryAddress(pointer, bits, typ.address_space_id)
    if layout.index_size_bits(typ.address_space_id) != bits:
        return address
    budget = 64
    while g.matches(address.base, ops.I_PtrAdd):
        base, index = g.data_inputs(g.operation(address.base))
        remaining = _index_terms(address, index, budget - 1)
        if remaining is None:
            return None
        budget = remaining
        address.base = base
    mask = (1 << bits) - 1
    address.offset &= mask
    address.terms = {
        value: coefficient & mask
        for value, coefficient in address.terms.items()
        if coefficient & mask
    }
    return address


def address_difference(first: MemoryAddress, second: MemoryAddress) -> int | None:
    """Second minus first modulo their pointer width, if the bases/terms agree."""
    if (
        first.bits != second.bits
        or first.address_space != second.address_space
        or first.terms != second.terms
    ):
        return None
    if first.base is not second.base:
        base = g.payload(first.base)
        if not isinstance(base, GlobalValue) or base is not g.payload(second.base):
            return None
    return (second.offset - first.offset) & ((1 << first.bits) - 1)


def disjoint_ranges(
    first: MemoryAddress, first_size: int, second: MemoryAddress, second_size: int
) -> bool:
    """Prove two byte ranges disjoint, including modular address wraparound."""
    distance = address_difference(first, second)
    return (
        distance is not None
        and first_size <= distance <= (1 << first.bits) - second_size
    )
