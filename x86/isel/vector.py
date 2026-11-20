"""Fixed vector shape and feature queries for x86 selection.

MIR vector legalization and its target policy live in x86/isel/vector_legalize.py.
"""

from __future__ import annotations

from isel import matchers as g
from llvm_ir.constants import (
    ConstantInt,
)
from llvm_ir.function import Function
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mifunction import MIFunction
from mir.mistate import type_state
from x86.gen.features import X86Feature
from x86.policy import X86Policy

# Target intrinsics that are one instruction, by the name of its SSE form
# (selection takes the VEX and YMM forms from it), and their vector width:
# what hand-written SSE and AVX2 code calls, as OpenSSL's base64 encoder.
# `pblendvb` takes its mask third.
TARGET_INSTRUCTIONS: dict[str, tuple[str, int]] = {
    "llvm.x86.ssse3.pshuf.b.128": ("I_PSHUFBrr", 128),
    "llvm.x86.avx2.pshuf.b": ("I_PSHUFBrr", 256),
    "llvm.x86.sse2.pmulhu.w": ("I_PMULHUWrr", 128),
    "llvm.x86.avx2.pmulhu.w": ("I_PMULHUWrr", 256),
    "llvm.x86.sse2.pmulh.w": ("I_PMULHWrr", 128),
    "llvm.x86.avx2.pmulh.w": ("I_PMULHWrr", 256),
    "llvm.x86.sse41.pblendvb": ("I_PBLENDVBrr0", 128),
    "llvm.x86.avx2.pblendvb": ("I_PBLENDVBrr0", 256),
}

# Carry-less multiplication of a qword of each operand per 128-bit lane, by
# vector width: PCLMULQDQ, and VPCLMULQDQ's YMM form. There is no 512-bit
# form: vectors of 512 bits are YMM pieces at most.
CARRYLESS_MULTIPLY: dict[str, int] = {
    "llvm.x86.pclmulqdq": 128,
    "llvm.x86.pclmulqdq.256": 256,
}

# AES-NI rounds, by intrinsic: the stem of the instruction and the vector
# width. AESENC and its kin take a round key second; AESIMC and
# AESKEYGENASSIST one operand. The 256-bit forms are VAES's.
AES_INSTRUCTIONS: dict[str, tuple[str, int]] = {
    "llvm.x86.aesni.aesenc": ("AESENC", 128),
    "llvm.x86.aesni.aesenclast": ("AESENCLAST", 128),
    "llvm.x86.aesni.aesdec": ("AESDEC", 128),
    "llvm.x86.aesni.aesdeclast": ("AESDECLAST", 128),
    "llvm.x86.aesni.aesenc.256": ("AESENC", 256),
    "llvm.x86.aesni.aesenclast.256": ("AESENCLAST", 256),
    "llvm.x86.aesni.aesdec.256": ("AESDEC", 256),
    "llvm.x86.aesni.aesdeclast.256": ("AESDECLAST", 256),
    "llvm.x86.aesni.aesimc": ("AESIMC", 128),
    "llvm.x86.aesni.aeskeygenassist": ("AESKEYGENASSIST", 128),
}

# AVX-512's ternary logic of three vectors under an 8-bit truth table, by
# vector width: VPTERNLOGD and VPTERNLOGQ with VL, the same bits unmasked.
TERNARY_LOGIC: dict[str, int] = {
    "llvm.x86.avx512.pternlog.d.128": 128,
    "llvm.x86.avx512.pternlog.q.128": 128,
    "llvm.x86.avx512.pternlog.d.256": 256,
    "llvm.x86.avx512.pternlog.q.256": 256,
}


def element_bits(typ: VectorType) -> int:
    if typ.scalable:
        raise ValueError("X86 scalable vectors are not supported")
    element = typ.element_type
    if element is typ_float:
        return 32
    if element is typ_double:
        return 64
    if isinstance(element, IntegerType) and element.bits in (8, 16, 32, 64):
        return element.bits
    if isinstance(element, PointerType) and element.address_space_id == 0:
        return 64
    raise ValueError(f"Unsupported X86 vector element type: {element}")


def lane_only(typ: VectorType) -> bool:
    """Integer lanes of a width no x86 vector register holds, `<2 x i2>` or
    `<4 x i24>`, or wider than 64 bits: vector legalization scalarizes them
    (doc/vector_legalization.md, "Type actions"), and `element_bits()` has
    no answer for them."""
    element = typ.element_type
    return (
        isinstance(element, IntegerType)
        and element.bits != 1
        and element.bits not in (8, 16, 32, 64)
    )


def vector_bits(typ: Type) -> int:
    assert isinstance(typ, VectorType)
    bits = element_bits(typ) * typ.num_elements
    # 256 bits only in the graphs vector legalization gave YMM pieces.
    if bits not in (32, 64, 128, 256):
        raise ValueError(f"X86 vector requires legalization: {bits} bits")
    return bits


def lane_index(index: ConstantInt) -> int:
    """LLVM lane indices are unsigned, including narrow integer indices."""
    typ = index.type
    assert isinstance(typ, IntegerType)
    return index.value & ((1 << typ.bits) - 1)


def require_vector_features(function: Function | MIFunction, policy: X86Policy) -> None:
    """The complete initial vector lowering requires SSE2, even for float lanes.

    Constants, general shuffles and integer lanes can use SSE2 instructions.
    Check before legalization so split/removed vector operations cannot hide the
    requirement. CPU and explicit feature dependencies are resolved by policy.
    """
    required = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    if required in policy.features:
        return
    has_vectors = False
    if isinstance(function, MIFunction):
        has_vectors = any(
            isinstance(g.value_type(value), VectorType)
            for block in function
            for instruction in block
            for value in (
                *instruction.results,
                *(o.value for o in instruction.operands),
            )
            if value.type is not type_state
        )
    else:
        has_vectors = any(
            isinstance(value.type, VectorType)
            for block in function
            for instruction in block
            for value in (instruction, *instruction.operands)
        )
    if has_vectors:
        raise ValueError(
            f"@{function.name}: X86 vector selection requires SSE2 (and SSE)"
        )
