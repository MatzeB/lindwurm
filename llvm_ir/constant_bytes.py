"""Read the bytes of a constant global's initializer at a constant offset.

`constant_global_bytes()` answers what a load or copy from a constant global
sees, so that code generation can use immediates instead of reading memory,
as LLVM's SelectionDAG does for memcpy from constant strings. It returns
None whenever the answer is not a plain number: the global may be replaced
at link time or initialized behind the program's back, or the bytes hold an
address, which only the linker knows. Undefined and padding bytes read as
zero, as the emitted data has them.
"""

from __future__ import annotations

from . import instructions
from .constants import (
    ConstantAggregateZero,
    ConstantArray,
    ConstantByte,
    ConstantDataSequential,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    ConstantVector,
    GetElementPtrConstantExpr,
    PtrAddConstantExpr,
    UndefValue,
)
from .data_layout import DataLayout, LayoutError
from .gep import decompose_gep, signed_index
from .globals import GlobalVariable
from .linkage import Linkage
from .types import ArrayType, IntegerType, StructType, Type, VectorType
from .values import Value

# Linkages whose initializer is the one every reference sees. A weak or
# linkonce definition may lose to another module's, and `common` and
# `extern_weak` have no initializer of their own.
_DEFINITIVE = (
    Linkage.PRIVATE,
    Linkage.INTERNAL,
    Linkage.EXTERNAL,
    Linkage.WEAK_ODR,
    Linkage.LINKONCE_ODR,
    Linkage.AVAILABLE_EXTERNALLY,
)


def constant_global_address(
    pointer: Value, layout: DataLayout, depth: int = 0
) -> tuple[GlobalVariable, int] | None:
    """The constant global and byte offset a pointer constant or constant
    getelementptr chain addresses, or None."""
    if depth >= 8:
        return None
    if isinstance(pointer, GlobalVariable):
        return pointer, 0
    if isinstance(pointer, (instructions.GetElementPtr, GetElementPtrConstantExpr)):
        try:
            offset = decompose_gep(pointer, layout)
        except LayoutError:
            return None
        if offset.terms:
            return None
        base = constant_global_address(pointer.operands[0], layout, depth + 1)
        return (base[0], base[1] + offset.constant) if base is not None else None
    if isinstance(pointer, (instructions.PtrAdd, PtrAddConstantExpr)):
        offset = pointer.operands[1]
        if not isinstance(offset, ConstantInt) or not isinstance(
            offset.type, IntegerType
        ):
            return None
        base = constant_global_address(pointer.operands[0], layout, depth + 1)
        if base is None:
            return None
        index_bits = layout.index_size_bits(0)
        return base[0], base[1] + signed_index(
            offset.value, min(offset.type.bits, index_bits)
        )
    if isinstance(pointer, instructions.BitCast):
        return constant_global_address(pointer.operands[0], layout, depth + 1)
    if (
        isinstance(pointer, ConstantExpr)
        and pointer.opcode is ConstantExprOpcode.BITCAST
    ):
        return constant_global_address(pointer.operands[0], layout, depth + 1)
    return None


def has_definitive_constant_initializer(variable: GlobalVariable) -> bool:
    """Whether loads from `variable` always see its initializer."""
    return (
        variable.constant
        and variable.initializer is not None
        and variable.linkage in _DEFINITIVE
        and not variable.externally_initialized
        and variable.thread_local_mode is None
    )


def constant_global_bytes(
    variable: GlobalVariable, offset: int, size: int, layout: DataLayout
) -> bytes | None:
    """The `size` bytes at `offset` in `variable`'s initializer, or None."""
    if not layout.little_endian or not has_definitive_constant_initializer(variable):
        return None
    initializer = variable.initializer
    assert initializer is not None
    try:
        if offset < 0 or offset + size > layout.alloc_size(variable.value_type):
            return None
    except LayoutError:
        return None
    reader = _Reader(layout, offset, offset + size)
    try:
        if not reader.constant(initializer, variable.value_type, 0):
            return None
    except LayoutError:
        return None
    return bytes(reader.data)


class _Reader:
    """Fills the window [start, end) of an object; subtrees outside of it are
    not looked at."""

    def __init__(self, layout: DataLayout, start: int, end: int) -> None:
        self.layout = layout
        self.start = start
        self.end = end
        self.data = bytearray(end - start)

    def _integer(self, value: int, at: int, size: int) -> None:
        encoded = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "little")
        for index in range(max(at, self.start), min(at + size, self.end)):
            self.data[index - self.start] = encoded[index - at]

    def constant(self, constant: Value, type: Type, at: int) -> bool:
        layout = self.layout
        size = layout.alloc_size(type)
        if at >= self.end or at + size <= self.start:
            return True
        if isinstance(constant, (UndefValue, ConstantAggregateZero)):
            return True
        if isinstance(constant, ConstantPointerNull):
            return True
        if isinstance(constant, (ConstantInt, ConstantByte)):
            self._integer(constant.value, at, layout.store_size(type))
            return True
        if isinstance(constant, ConstantFP):
            self._integer(constant.bits, at, layout.store_size(type))
            return True
        if isinstance(constant, ConstantDataSequential):
            data = constant.data_elements
            for index in range(max(at, self.start), min(at + len(data), self.end)):
                self.data[index - self.start] = data[index - at]
            return True
        if isinstance(type, ArrayType) and isinstance(constant, ConstantArray):
            stride = layout.alloc_size(type.element_type)
            return all(
                self.constant(element, type.element_type, at + index * stride)
                for index, element in enumerate(constant.operands)
            )
        if isinstance(type, StructType) and isinstance(constant, ConstantStruct):
            struct = layout.struct_layout(type)
            return all(
                self.constant(field, field_type, at + offset)
                for field, offset, field_type in zip(
                    constant.operands,
                    struct.field_offsets,
                    type.element_types,
                    strict=True,
                )
            )
        if isinstance(type, VectorType) and isinstance(constant, ConstantVector):
            element = type.element_type
            stride = layout.store_size(element)
            if layout.size_in_bits(element) != 8 * stride:
                return False
            return all(
                self.constant(lane, element, at + index * stride)
                for index, lane in enumerate(constant.operands)
            )
        # Addresses and constant expressions are left to the linker.
        return False
