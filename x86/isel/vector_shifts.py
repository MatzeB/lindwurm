"""Packed variable-shift forms and scalar splats shared by legality and isel.

Uniform word, dword and logical qword shifts use SSE2's low-qword count.
AVX2 has independent dword and logical qword counts; AVX-512VL additionally
provides arithmetic qword shifts, and with BW independent word counts.
Constant logical word shifts can also use packed multiplication with AVX2.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import IntegerType, VectorType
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


def counts_a_shift(splat: Operation) -> bool:
    """Whether a shift may read its count through `splat`, directly or
    through more shuffles and inserts: `scalar_splat()` then takes the
    scalar behind them, which has to be in a general register."""
    seen = {splat}
    work = [splat]
    while work:
        for use in g.data_uses(work.pop()):
            if not isinstance(use, OpOperand):
                continue
            reader = use.owner
            if reader.name in (ops.I_Shl, ops.I_LShr, ops.I_AShr):
                if use.number == 1:
                    return True
            elif (
                reader.name in (ops.I_ShuffleVector, ops.I_InsertElement)
                and reader not in seen
            ):
                seen.add(reader)
                work.append(reader)
    return False


def uniform_shift_opcode(
    name: OperationName, width: int, features: X86Feature, *, zmm: bool = False
) -> MIOperationName | None:
    """A packed shift whose count is the low qword of one XMM operand."""
    if (
        name is ops.I_AShr
        and width == 64
        and X86Feature.FeatureAVX512 in features
        and (zmm or X86Feature.FeatureVLX in features)
    ):
        return ins.I_VPSRAQZ128rr
    return _UNIFORM.get((name, width))


def variable_shift_opcode(
    name: OperationName, width: int, features: X86Feature, *, zmm: bool = False
) -> MIOperationName | None:
    """A packed shift with an independent count in each integer lane."""
    if X86Feature.FeatureAVX2 in features:
        result = _AVX2_VARIABLE.get((name, width))
        if result is not None:
            return result
    if X86Feature.FeatureAVX512 not in features or (
        not zmm and X86Feature.FeatureVLX not in features
    ):
        return None
    if name is ops.I_AShr and width == 64:
        return ins.I_VPSRAVQZ128rr
    if width == 16 and X86Feature.FeatureBWI in features:
        return _AVX512_WORD.get(name)
    return None


def word_shift_multiply(
    name: OperationName, features: X86Feature
) -> MIOperationName | None:
    """A packed multiply implementing independent constant word shifts."""
    if X86Feature.FeatureAVX2 not in features:
        return None
    if name is ops.I_Shl:
        return ins.I_PMULLWrr
    if name is ops.I_LShr:
        return ins.I_PMULHUWrr
    return None


# Rotates of dword and qword lanes, AVX-512F with VL: by an immediate and by
# each lane's own count, left for `fshl`, right for `fshr`.
_ROTATES = {
    ("fshl", 32, True): ins.I_VPROLDZ128ri,
    ("fshl", 64, True): ins.I_VPROLQZ128ri,
    ("fshr", 32, True): ins.I_VPRORDZ128ri,
    ("fshr", 64, True): ins.I_VPRORQZ128ri,
    ("fshl", 32, False): ins.I_VPROLVDZ128rr,
    ("fshl", 64, False): ins.I_VPROLVQZ128rr,
    ("fshr", 32, False): ins.I_VPRORVDZ128rr,
    ("fshr", 64, False): ins.I_VPRORVQZ128rr,
}

# Shifts by an immediate of word, dword and qword lanes, SSE2: left, then
# logical right.
_IMMEDIATE_SHIFTS = {
    16: (ins.I_PSLLWri, ins.I_PSRLWri),
    32: (ins.I_PSLLDri, ins.I_PSRLDri),
    64: (ins.I_PSLLQri, ins.I_PSRLQri),
}


def splat_count(value: Value) -> int | None:
    """The integer every lane of a constant vector holds, if one does."""
    constant = g.payload(value) if g.matches(value, ops.I_Constant) else None
    if not isinstance(constant, ConstantVector):
        return None
    lanes = {
        lane.value if isinstance(lane, ConstantInt) else None
        for lane in constant.operands
    }
    return lanes.pop() if len(lanes) == 1 and None not in lanes else None


def funnel_shift_form(
    kind: str,
    typ: VectorType,
    first: Value,
    second: Value,
    count: Value,
    features: X86Feature,
) -> tuple[MIOperationName, int | None] | tuple[str, int] | None:
    """How a vector `llvm.fshl`/`llvm.fshr` is selected, as LLVM's x86
    lowering does, or None to take it apart lane by lane:

    - a rotate (both data inputs the same) of dword or qword lanes with
      AVX-512F and VL: VPROL/VPROR with the count modulo the width as an
      immediate where all lanes have the same constant one, VPROLV/VPRORV
      with each lane's count otherwise; the instruction and the immediate;
    - a constant count the same in all lanes, of word, dword or qword
      lanes: "shifts" and that count modulo the width, for two shifts by
      an immediate and an OR.
    """
    if kind not in ("fshl", "fshr") or not isinstance(typ.element_type, IntegerType):
        return None
    width = typ.element_type.bits
    constant = splat_count(count)
    amount = None if constant is None else constant % width
    if (
        first is second
        and width in (32, 64)
        and X86Feature.FeatureAVX512 in features
        and X86Feature.FeatureVLX in features
    ):
        return _ROTATES[kind, width, amount is not None], amount
    if amount is not None and width in _IMMEDIATE_SHIFTS:
        return "shifts", amount
    return None


def immediate_shifts(width: int) -> tuple[MIOperationName, MIOperationName]:
    """SSE2's left and logical right shift by an immediate of `width` lanes."""
    return _IMMEDIATE_SHIFTS[width]
