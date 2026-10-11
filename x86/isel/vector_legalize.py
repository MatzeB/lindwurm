"""SSE2 vector legality choices for the generic MIR vector legalizer."""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.vector_legalize import (
    VectorLegalizationPolicy,
    chunk_lanes,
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


def _legal_bits(bits: int) -> bool:
    return bits in (32, 64, 128)


# Lane-wise operations with a packed form in selection for legal shapes.
_PACKED_LANEWISE = frozenset(
    (
        ops.I_Add,
        ops.I_Sub,
        ops.I_Mul,
        ops.I_And,
        ops.I_Or,
        ops.I_Xor,
        ops.I_Shl,
        ops.I_LShr,
        ops.I_AShr,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FDiv,
        ops.I_FNeg,
        ops.I_Freeze,
        ops.I_Trunc,
        ops.I_ZExt,
        ops.I_SExt,
        ops.I_FPTrunc,
        ops.I_FPExt,
        ops.I_FPToSI,
        ops.I_FPToUI,
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_PtrToInt,
        ops.I_IntToPtr,
        ops.I_BitCast,
    )
)


class X86VectorLegalization(VectorLegalizationPolicy):
    """Vectors of 32, 64 or 128 bits are legal, one XMM register. Wider ones
    split into 128-bit pieces and a final 32- or 64-bit one; a lane-wise
    operation on them works on chunks of lanes that fit one piece of every
    operand (`chunk_lanes()`), and must have a packed form there."""

    __slots__ = ()

    def scalarize(self, operation: Operation, layout: DataLayout) -> bool:
        if operation.name in (ops.I_Constant, ops.I_UndefValue, ops.I_PoisonValue):
            return False
        inputs = g.data_inputs(operation)
        if operation.name is ops.I_ShuffleVector:
            inputs = inputs[:2]  # The mask is an opaque constant, not vector data.
        vectors: list[VectorType] = []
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
            if not _legal_bits(bits % 128 or 128):
                return True
            vectors.append(shape)
        if operation.name is ops.I_Call:
            name = (
                g.attr(
                    operation.operands[0].value,
                    "name",
                    "",
                )
                or ""
            )
            if name.startswith("llvm.masked.gather."):
                return True
            if name.startswith("llvm.vector.reduce."):
                # Integer add/and/or/xor reduce in one register (selection's
                # `_integer_reduce()`), split vectors after combining pieces.
                return not (
                    name.split(".")[3] in ("add", "and", "or", "xor")
                    and vectors
                    and isinstance(vectors[0].element_type, IntegerType)
                )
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
        if element_bits(typ) * typ.num_elements < 32:
            return True
        if (
            operation.name is ops.I_InsertElement
            and element_bits(typ) * typ.num_elements > 128
            and not g.is_undef_or_poison(inputs[0])
        ):
            # Building a split vector lane by lane costs a mask, shift and or
            # per lane in pieces on SSE2; its lanes are better off scalar. An
            # insert into poison, the start of a splat, is one move.
            return True
        if operation.name in _PACKED_LANEWISE or operation.name is ops.I_Call:
            lanes = chunk_lanes(self, layout, vectors)
            for shape in vectors:
                chunk = element_bits(shape) * min(lanes, shape.num_elements)
                if not _legal_bits(chunk):
                    return True
        if operation.name in (ops.I_SIToFP, ops.I_UIToFP):
            source = g.value_type(operation.operands[0].value)
            assert isinstance(source, VectorType)
            if source.element_type != IntegerType(32):
                return True
        if operation.name in (
            ops.I_FPToSI,
            ops.I_FPToUI,
        ) and typ.element_type != IntegerType(32):
            return True
        if operation.name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
            # SSE2 shifts words, dwords and qwords, arithmetically only the
            # first two (`_packed_shift()`).
            if element_bits(typ) == 8 or (
                operation.name is ops.I_AShr and element_bits(typ) == 64
            ):
                return True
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
        # SSE2 multiplies words, and dwords and qwords by pmuludq.
        return operation.name is ops.I_Mul and element_bits(typ) == 8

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
