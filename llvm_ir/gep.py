"""Fixed-layout scalar GEP decomposition, independent of any machine target."""

from __future__ import annotations

from dataclasses import dataclass

from .constants import ConstantInt, GetElementPtrConstantExpr
from .data_layout import DataLayout, LayoutError
from .instructions import GetElementPtr
from .types import ArrayType, ByteType, IntegerType, PointerType, StructType, VectorType
from .values import Value


def signed_index(value: int, bits: int) -> int:
    """Interpret the low bits as a signed index (including i1 true == -1)."""
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >= 1 << (bits - 1) else value


@dataclass(slots=True)
class GEPOffset:
    index_type: IntegerType
    terms: list[tuple[Value, int]]
    constant: int
    # For an inbounds GEP each intermediate address is in the object.
    # A variable index can return to its start, but a field offset after
    # that index still counts, even when the index itself is negative.
    min_object_offset: int


def decompose_gep(
    gep: GetElementPtr | GetElementPtrConstantExpr, layout: DataLayout
) -> GEPOffset:
    """Validate and return variable index/byte-stride terms plus a constant.

    Each variable index must be sign-extended/truncated before multiplying.
    Do not distribute that conversion through the index's defining arithmetic.
    """
    pointer = gep.type
    if not isinstance(pointer, PointerType):
        raise LayoutError("Vector-result GEPs are not supported")
    if not gep.operands or gep.operands[0].type != pointer:
        raise LayoutError("GEP base must have the result pointer type")
    bits = layout.index_size_bits(pointer.address_space_id)
    current = gep.source_element_type
    if current is None:
        raise LayoutError("GEP requires a source element type")
    layout.alloc_size(current)  # Reject unsized/scalable types even with no indices.
    terms: list[tuple[Value, int]] = []
    minimum = 0
    constant = 0
    for position, index in enumerate(gep.operands[1:]):
        if not isinstance(index.type, IntegerType):
            raise LayoutError("GEP indices must be scalar integers")
        if position == 0:
            stride = layout.alloc_size(current)
        elif isinstance(current, StructType):
            if not isinstance(index, ConstantInt) or index.type.bits != 32:
                raise LayoutError("GEP struct index must be a constant i32")
            field = index.value
            if not 0 <= field < len(current.element_types):
                raise LayoutError("GEP struct index out of range")
            delta = layout.struct_layout(current).field_offsets[field]
            constant += delta
            minimum += delta
            current = current.element_types[field]
            continue
        elif isinstance(current, (ArrayType, VectorType)):
            container = current
            current = container.element_type
            if isinstance(container, VectorType):
                if (
                    isinstance(current, (IntegerType, ByteType)) and current.bits % 8
                ) or (
                    isinstance(current, PointerType)
                    and layout.pointer_size_bits(current.address_space_id) % 8
                ):
                    raise LayoutError("GEP vector element is not byte-addressable")
                stride = layout.store_size(current)
            else:
                stride = layout.alloc_size(current)
        else:
            raise LayoutError("GEP index descends into a non-aggregate type")
        stride = signed_index(stride, bits)
        if isinstance(index, ConstantInt):
            delta = signed_index(index.value, index.type.bits) * stride
            constant += delta
            minimum = max(0, minimum + delta)
        elif stride:
            minimum = 0
            terms.append((index, stride))
    return GEPOffset(
        IntegerType(bits),
        terms,
        signed_index(constant, bits),
        minimum if gep.inbounds else 0,
    )
