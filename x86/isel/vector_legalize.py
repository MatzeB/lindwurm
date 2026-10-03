"""SSE2 vector legality choices for the generic MIR vector legalizer."""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.vector_legalize import (
    VectorLegalizationPolicy,
    lane_intrinsic,
    legalize_vectors,
)
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, Type, VectorType, typ_double, typ_float
from mir.mifunction import MIFunction
from mir.mistate import type_state
from x86.isel.vector import element_bits, require_vector_features
from x86.policy import X86Policy


def _native_intrinsic(operation: Operation, name: str) -> bool:
    """Whether vector selection has a packed form of element-wise intrinsic
    `name` (`select_intrinsic()`): `sqrt`, `fabs` and `fmuladd` of float and
    double lanes. Selection checks the rest."""
    typ = g.attr(operation, "function_type").return_type
    return (
        isinstance(typ, VectorType)
        and typ.element_type in (typ_float, typ_double)
        and name.removeprefix("llvm.").split(".")[0] in ("sqrt", "fabs", "fmuladd")
    )


class X86VectorLegalization(VectorLegalizationPolicy):
    __slots__ = ()

    def scalarize(self, operation: Operation, layout: DataLayout) -> bool:
        if operation.name in (ops.I_Constant, ops.I_UndefValue, ops.I_PoisonValue):
            return False
        inputs = g.data_inputs(operation)
        if operation.name is ops.I_ShuffleVector:
            inputs = inputs[:2]  # The mask is an opaque constant, not vector data.
        for value in (*operation.results, *inputs):
            if value.type is type_state:
                continue
            shape = g.value_type(value)
            if not isinstance(shape, VectorType):
                continue
            if shape.scalable:
                raise ValueError("X86 scalable vectors are not supported")
            if isinstance(
                shape.element_type, IntegerType
            ) and shape.element_type.bits not in (8, 16, 32, 64):
                return True
            bits = element_bits(shape) * shape.num_elements
            if (bits % 128 or 128) not in (32, 64, 128):
                return True
        if operation.name is ops.I_Call:
            name = (
                g.attr(
                    operation.operands[0].value,
                    "name",
                    "",
                )
                or ""
            )
            if name.startswith(("llvm.vector.reduce.", "llvm.masked.gather.")):
                return True
            if lane_intrinsic(name) is not None and not _native_intrinsic(
                operation, name
            ):
                return True
        if not operation.results or operation.results[0].type is type_state:
            return False
        typ = g.value_type(operation.results[0])
        if not isinstance(typ, VectorType):
            return False
        if operation.name in (
            ops.I_ICmp,
            ops.I_FCmp,
            ops.I_Select,
            ops.I_GetElementPtr,
            ops.I_UDiv,
            ops.I_SDiv,
            ops.I_URem,
            ops.I_SRem,
        ):
            return True
        bits = element_bits(typ) * typ.num_elements
        if bits not in (32, 64, 128) and (
            bits < 32 or operation.name is not ops.I_Load
        ):
            return True
        if operation.name in (ops.I_SIToFP, ops.I_UIToFP):
            source = g.value_type(operation.operands[0].value)
            assert isinstance(source, VectorType)
            if source.element_type != IntegerType(32):
                return True
        if operation.name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
            counts = g.payload(operation.operands[1].value)
            if not isinstance(counts, ConstantVector) or not all(
                isinstance(v, ConstantInt) for v in counts.operands
            ):
                return True
            if (
                len({v.value for v in counts.operands if isinstance(v, ConstantInt)})
                != 1
            ):
                return True
        return False

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[Type, ...]:
        bits = element_bits(typ)
        if bits * typ.num_elements in (32, 64, 128):
            return (typ,)
        lanes = 128 // bits
        parts = tuple(
            VectorType(typ.element_type, min(lanes, typ.num_elements - start))
            for start in range(0, typ.num_elements, lanes)
        )
        if any(part.num_elements * bits not in (32, 64, 128) for part in parts):
            raise ValueError("X86 vector memory requires scalar legalization")
        return parts


X86_VECTOR_LEGALIZATION = X86VectorLegalization()


def legalize_x86_vectors(
    function: MIFunction,
    layout: DataLayout,
    policy: X86Policy,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Check vector features before rewriting unsupported vector graphs."""
    require_vector_features(function, policy)
    return legalize_vectors(
        function, X86_VECTOR_LEGALIZATION, layout, parallel_loads=parallel_loads
    )
