"""Packed integer minimum/maximum and absolute value forms shared by legality
and selection."""

from __future__ import annotations

from ir.ir import Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationName
from x86.gen.features import X86Feature
from x86.gen.instructions import PACKED_ABS_FORMS, PACKED_MINMAX_FORMS

MINMAX_KINDS = frozenset(("smin", "smax", "umin", "umax"))


def minmax_opcode(
    kind: str, width: int, features: X86Feature
) -> MIOperationName | None:
    """The SSE opcode for a lane-wise intrinsic, or None without its ISA.

    AVX2's YMM forms are selected from these by the usual width mapping.
    Qwords have no packed min/max before AVX-512 and remain unrolled.
    """
    if kind not in MINMAX_KINDS:
        return None
    signed = kind.startswith("s")
    if width not in (8, 16, 32):
        return None
    if (signed, width) not in (
        (True, 16),
        (False, 8),
    ) and X86Feature.FeatureSSE41 not in features:
        return None
    return PACKED_MINMAX_FORMS[kind, width]


def abs_opcode(width: int, features: X86Feature) -> MIOperationName | None:
    """The opcode of `llvm.abs` on `width`-bit lanes, or None: SSSE3's
    `pabsb`/`pabsw`/`pabsd`, and AVX-512's `vpabsq` with VL. Others become
    other operations (`expands_abs()`) or remain unrolled."""
    if (
        width == 64
        and X86Feature.FeatureAVX512 in features
        and X86Feature.FeatureVLX in features
    ):
        return PACKED_ABS_FORMS[width]
    if width not in (8, 16, 32) or X86Feature.FeatureSSSE3 not in features:
        return None
    return PACKED_ABS_FORMS[width]


def expands_abs(width: int, features: X86Feature) -> bool:
    """Whether `llvm.abs` on `width`-bit lanes without its own instruction
    becomes `(x ^ s) - s`, s the sign `x >> (width - 1)` in every bit, as
    in LLVM's `expandABS()`: dwords, whose sign `psrad` makes, and qwords,
    for which selection takes the sign from the high dwords, or with SSE4.1
    blends `0 - x` and `x` on the sign bit, as LLVM's x86 `LowerABS()`
    does. Bytes and words without SSSE3 remain unrolled."""
    return abs_opcode(width, features) is None and width in (32, 64)


def packed_minmax(kind: str, width: int, features: X86Feature) -> bool:
    """Whether a lane-wise min/max of `width`-bit lanes stays packed: as its
    own instruction (`minmax_opcode()`), or else as a packed compare and a
    select (`expands_minmax()`)."""
    return kind in MINMAX_KINDS and (
        minmax_opcode(kind, width, features) is not None
        or expands_minmax(kind, width, features)
    )


def expands_minmax(kind: str, width: int, features: X86Feature) -> bool:
    """Whether a lane-wise min/max without its own instruction becomes a
    compare and a select, as in LLVM's `expandIntMINMAX()`: `pcmpgt` of
    every lane width SSE2 has, unsigned ones of sign-flipped lanes, and
    qwords with SSE4.2's `pcmpgtq`, blended by `pblendvb` with SSE4.1 and
    by and, andn and or before."""
    return (
        kind in MINMAX_KINDS
        and minmax_opcode(kind, width, features) is None
        and (
            width in (8, 16, 32)
            or (width == 64 and X86Feature.FeatureSSE42 in features)
        )
    )


def _clamp_operand(value: Value, kind: str) -> tuple[Value, int] | None:
    """The nonconstant input and signed splat bound of an integer min/max."""
    operation = g.defining_op(value)
    typ = g.value_type(value)
    if operation is None or operation.name is not ops.I_BuiltinCall:
        return None
    if not isinstance(typ, VectorType) or not isinstance(typ.element_type, IntegerType):
        return None
    name = operation.props(BuiltinCallProperties).callee_name
    if name != f"llvm.{kind}.v{typ.num_elements}i{typ.element_type.bits}":
        return None
    if g.call_properties(operation).function_type.variable_arguments:
        return None
    arguments = g.call_arguments(operation)
    if len(arguments) != 2 or any(g.value_type(arg) != typ for arg in arguments):
        return None
    for constant, other in (arguments, arguments[::-1]):
        payload = g.payload(constant)
        if isinstance(payload, ConstantVector) and all(
            isinstance(lane, ConstantInt) for lane in payload.operands
        ):
            bounds = {
                lane.value for lane in payload.operands if isinstance(lane, ConstantInt)
            }
            if len(bounds) == 1:
                return other, bounds.pop()
    return None


def unsigned_bound(value: Value) -> int | None:
    """The bound of `umin(x, c)`, a splat constant `c`: no lane exceeds it."""
    clamped = _clamp_operand(value, "umin")
    if clamped is None:
        return None
    typ = g.value_type(value)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    return clamped[1] & ((1 << typ.element_type.bits) - 1)


def clamp_bounds(value: Value) -> tuple[Value, int, int] | None:
    """The source and bounds of a two-sided signed min/max clamp."""
    for outer, inner in (("smin", "smax"), ("smax", "smin")):
        clamped = _clamp_operand(value, outer)
        if clamped is None:
            continue
        nested = _clamp_operand(clamped[0], inner)
        if nested is not None:
            low, high = (
                (nested[1], clamped[1]) if outer == "smin" else (clamped[1], nested[1])
            )
            return nested[0], low, high
    return None


def folded_saturation_only(operation: Operation, depth: int = 0) -> bool:
    """Unsupported packed min/max may survive only inside a folded clamp.

    Keep SSE2 i32 clamps packed until selection can consume them as one
    PACKSSDW. Every use must belong to such a chain; an escaping clamp
    value still needs normal min/max legalization. At most two calls are
    visited, so an unrelated min/max feeding the clamp is not exempted.
    """
    if depth > 1 or operation.name is not ops.I_BuiltinCall:
        return False
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, VectorType) or typ.element_type != IntegerType(32):
        return False
    # Non-power-of-two and one-lane casts may widen to a different lane
    # count, breaking the two-call pattern before instruction selection.
    lanes = typ.num_elements
    if lanes < 2 or lanes & (lanes - 1):
        return False
    target = operation.props(BuiltinCallProperties).callee_name
    if target not in (
        f"llvm.smin.v{typ.num_elements}i32",
        f"llvm.smax.v{typ.num_elements}i32",
    ):
        return False
    uses = operation.results[0].uses
    if len(uses) != 1:
        return False
    for use in uses:
        if not isinstance(use, OpOperand):
            return False
        consumer = use.owner
        if consumer.name is ops.I_Trunc:
            result = g.value_type(consumer.results[0])
            clamp = clamp_bounds(consumer.operands[0].value)
            if (
                not isinstance(result, VectorType)
                or result.element_type != IntegerType(16)
                or result.num_elements != typ.num_elements
                or clamp is None
                or clamp[1:] != (-32768, 32767)
            ):
                return False
            outer = consumer.operands[0].value
            inner = _clamp_operand(outer, "smin") or _clamp_operand(outer, "smax")
            assert inner is not None
            # Keeping an unsupported outer call packed is only safe if
            # legalization also keeps its inner clamp, without rebuilding
            # it from scalar lanes for an escaping user.
            if len(outer.uses) != 1 or len(inner[0].uses) != 1:
                return False
        elif not folded_saturation_only(consumer, depth + 1):
            return False
    return True
