"""NEON choices for the shared fixed-vector legalizer.

Integer pieces use one D or Q register. Padding belongs only to the
register representation. The memory and ABI boundaries keep their own
widths. The caller checks the NEON feature and excludes scalable types
before asking the shared pass to split a graph.
"""

from __future__ import annotations

from ir.ir import Operation
from isel.generic_ops import I_BitCast, I_Freeze, I_Load, I_Store
from isel.vector_legalize import (
    OperationAction,
    TypeAction,
    VectorLegalizationPolicy,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, VectorType


def native_integer_vector(typ: VectorType) -> bool:
    """One integer D or Q value, including the one-lane D view."""
    lane = typ.element_type
    return (
        not typ.scalable
        and isinstance(lane, IntegerType)
        and lane.bits in (8, 16, 32, 64)
        and lane.bits * typ.num_elements in (64, 128)
    )


def pointer_pair(typ: VectorType) -> bool:
    """Two integral addresses in a Q register, in address space zero."""
    return (
        not typ.scalable
        and typ.num_elements == 2
        and isinstance(typ.element_type, PointerType)
        and typ.element_type.address_space_id == 0
    )


class NeonPolicy(VectorLegalizationPolicy):
    """Use independent Q pieces and the smallest register for a tail."""

    __slots__ = ()

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        if pointer_pair(typ):
            return TypeAction.LEGAL
        lane = typ.element_type
        if (
            typ.scalable
            or not isinstance(lane, IntegerType)
            or lane.bits not in (8, 16, 32, 64)
        ):
            return TypeAction.SCALARIZE
        if native_integer_vector(typ):
            return TypeAction.LEGAL
        if typ.num_elements * lane.bits % 64 == 0:
            return TypeAction.SPLIT
        return TypeAction.WIDEN

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[VectorType, ...]:
        lane = typ.element_type
        assert isinstance(lane, IntegerType) and lane.bits in (8, 16, 32, 64)
        lanes = 128 // lane.bits
        whole, rest = divmod(typ.num_elements, lanes)
        parts = (VectorType(lane, lanes),) * whole
        if rest:
            parts += (VectorType(lane, lanes // 2 if rest <= lanes // 2 else lanes),)
        return parts

    def operation_action(
        self, operation: Operation, layout: DataLayout
    ) -> OperationAction:
        if operation.name in (I_Load, I_Store, I_BitCast, I_Freeze):
            return OperationAction.LEGAL
        return OperationAction.UNROLL


NEON = NeonPolicy()
