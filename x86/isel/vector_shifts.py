"""Packed variable-shift forms and scalar splats shared by legality and isel.

Uniform word, dword and logical qword shifts use SSE2's low-qword count.
AVX2 has independent dword and logical qword counts; AVX-512VL additionally
provides arithmetic qword shifts, and with BW independent word counts.
"""

from __future__ import annotations

from ir.ir import OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.types import VectorType
from mir.mioperation import MIOperationName
from x86.gen import instructions as ins
from x86.gen.features import X86Feature

_UNIFORM = {
    (ops.I_Shl, 16): ins.I_PSLLWrr,
    (ops.I_Shl, 32): ins.I_PSLLDrr,
    (ops.I_Shl, 64): ins.I_PSLLQrr,
    (ops.I_LShr, 16): ins.I_PSRLWrr,
    (ops.I_LShr, 32): ins.I_PSRLDrr,
    (ops.I_LShr, 64): ins.I_PSRLQrr,
    (ops.I_AShr, 16): ins.I_PSRAWrr,
    (ops.I_AShr, 32): ins.I_PSRADrr,
}

_AVX2_VARIABLE = {
    (ops.I_Shl, 32): ins.I_VPSLLVDrr,
    (ops.I_Shl, 64): ins.I_VPSLLVQrr,
    (ops.I_LShr, 32): ins.I_VPSRLVDrr,
    (ops.I_LShr, 64): ins.I_VPSRLVQrr,
    (ops.I_AShr, 32): ins.I_VPSRAVDrr,
}

_AVX512_WORD = {
    ops.I_Shl: ins.I_VPSLLVWZ128rr,
    ops.I_LShr: ins.I_VPSRLVWZ128rr,
    ops.I_AShr: ins.I_VPSRAVWZ128rr,
}


def _scalar_lane(value: Value, lane: int, depth: int) -> Value | None:
    """Follow one lane through inserts and shuffles, with a bounded walk."""
    if depth == 0:
        return None
    if g.matches(value, ops.I_InsertElement):
        index = g.int_constant(g.input_value(value, 2))
        if index is None:
            return None
        if index == lane:
            return g.input_value(value, 1)
        return _scalar_lane(g.input_value(value, 0), lane, depth - 1)
    if not g.matches(value, ops.I_ShuffleVector):
        return None
    mask = g.vector_mask(value)
    if mask is None or lane >= len(mask) or (index := mask[lane]) is None:
        return None
    source = g.input_value(value, 0)
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    if index >= typ.num_elements:
        source = g.input_value(value, 1)
        index -= typ.num_elements
    return _scalar_lane(source, index, depth - 1)


def scalar_splat(value: Value) -> Value | None:
    """One inserted scalar in every defined shuffle lane, including splits
    that concatenate two splats. Poison mask lanes impose no constraint.
    Each lane follows at most sixteen insert/shuffle links."""
    if not g.matches(value, ops.I_ShuffleVector):
        return None
    mask = g.vector_mask(value)
    if mask is None:
        return None
    result = None
    for lane, source_lane in enumerate(mask):
        if source_lane is None:
            continue
        scalar = _scalar_lane(value, lane, 16)
        if scalar is None or (result is not None and scalar is not result):
            return None
        result = scalar
    return result


def uniform_shift_opcode(
    name: OperationName, width: int, features: X86Feature
) -> MIOperationName | None:
    """A packed shift whose count is the low qword of one XMM operand."""
    if (
        name is ops.I_AShr
        and width == 64
        and X86Feature.FeatureAVX512 in features
        and X86Feature.FeatureVLX in features
    ):
        return ins.I_VPSRAQZ128rr
    return _UNIFORM.get((name, width))


def variable_shift_opcode(
    name: OperationName, width: int, features: X86Feature
) -> MIOperationName | None:
    """A packed shift with an independent count in each integer lane."""
    if X86Feature.FeatureAVX2 in features:
        result = _AVX2_VARIABLE.get((name, width))
        if result is not None:
            return result
    if (
        X86Feature.FeatureAVX512 not in features
        or X86Feature.FeatureVLX not in features
    ):
        return None
    if name is ops.I_AShr and width == 64:
        return ins.I_VPSRAVQZ128rr
    if width == 16 and X86Feature.FeatureBWI in features:
        return _AVX512_WORD.get(name)
    return None
