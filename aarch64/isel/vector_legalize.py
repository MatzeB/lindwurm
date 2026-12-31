"""NEON choices for the shared fixed-vector legalizer.

Integer pieces use one D or Q register. Padding belongs only to the
register representation. The memory and ABI boundaries keep their own
widths. The caller checks the NEON feature and excludes scalable types
before asking the shared pass to split a graph.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName
from isel import matchers as g
from isel.generic_build import build_value
from isel.generic_ops import (
    CastProperties,
    I_Add,
    I_And,
    I_AShr,
    I_BitCast,
    I_BuiltinCall,
    I_ExtractElement,
    I_Freeze,
    I_ICmp,
    I_InsertElement,
    I_IntToPtr,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_Store,
    I_Sub,
    I_Trunc,
    I_Xor,
    I_ZExt,
)
from isel.vector_legalize import (
    OperationAction,
    TypeAction,
    VectorLegalizationPolicy,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType, VectorType
from mir.mioperation import MIOperationName

VECTOR_BINARY: dict[OperationName, str] = {
    I_Add: "add",
    I_Sub: "sub",
    I_Mul: "mul",
    I_And: "and",
    I_Or: "orr",
    I_Xor: "eor",
    I_Shl: "shl",
    I_LShr: "ushr",
    I_AShr: "sshr",
}
VECTOR_TRANSFERS = frozenset(
    (
        I_BitCast,
        I_Freeze,
        I_Load,
        I_Store,
        I_ShuffleVector,
        I_InsertElement,
        I_ExtractElement,
        I_PtrToAddr,
        I_PtrToInt,
        I_IntToPtr,
    )
)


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


def _whole_cast(src: VectorType, dst: VectorType) -> bool:
    """Every step of this cast consumes or produces whole D registers."""
    a, b = src.element_type, dst.element_type
    return (
        isinstance(a, IntegerType)
        and a.bits in (8, 16, 32, 64)
        and isinstance(b, IntegerType)
        and b.bits in (8, 16, 32, 64)
        and min(a.bits, b.bits) * src.num_elements % 64 == 0
    )


def stage_cast(op: Operation) -> None:
    """Make one doubling or halving per cast. The shared splitter then
    takes a D half of each Q or joins two narrowed halves with a shuffle."""
    name = op.name
    if name not in (I_SExt, I_ZExt, I_Trunc):
        return
    assert isinstance(name, MIOperationName)
    value = op.operands[0].value
    src = g.value_type(value)
    dst = g.value_type(op.results[0])
    if (
        not isinstance(src, VectorType)
        or not isinstance(dst, VectorType)
        or not _whole_cast(src, dst)
    ):
        return
    assert isinstance(src.element_type, IntegerType) and isinstance(
        dst.element_type, IntegerType
    )
    bits, end = src.element_type.bits, dst.element_type.bits
    while max(bits, end) > 2 * min(bits, end):
        bits = bits // 2 if name is I_Trunc else bits * 2
        typ = VectorType(IntegerType(bits), src.num_elements)
        value = build_value(op.block, name, typ, [value], CastProperties())
    op.operands[0].set(value)


class NeonPolicy(VectorLegalizationPolicy):
    """Use independent Q pieces and the smallest register for a tail."""

    __slots__ = ()

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        if pointer_pair(typ) or (
            not typ.scalable and typ.element_type == IntegerType(1)
        ):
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
        if self.type_action(typ, layout) is TypeAction.LEGAL:
            return (typ,)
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
        if operation.name is I_Mul:
            # A truncation no longer forces its whole component to lanes.
            # NEON still has no multiply for 64-bit integer lanes.
            typ = g.value_type(operation.results[0])
            if isinstance(typ, VectorType) and typ.element_type == IntegerType(64):
                return OperationAction.UNROLL
        if operation.name in (I_SExt, I_ZExt, I_Trunc):
            src = g.value_type(operation.operands[0].value)
            dst = g.value_type(operation.results[0])
            if (
                isinstance(src, VectorType)
                and isinstance(dst, VectorType)
                and (src.element_type == IntegerType(1) or _whole_cast(src, dst))
            ):
                return OperationAction.LEGAL
            return OperationAction.UNROLL
        if operation.name in (I_ICmp, I_BuiltinCall):
            return OperationAction.LEGAL
        if operation.name in VECTOR_TRANSFERS or operation.name in VECTOR_BINARY:
            return OperationAction.LEGAL
        return OperationAction.UNROLL


NEON = NeonPolicy()
