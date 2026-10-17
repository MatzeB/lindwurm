"""Packed integer minimum/maximum forms shared by legality and selection."""

from __future__ import annotations

from x86.gen.features import X86Feature

MINMAX_KINDS = frozenset(("smin", "smax", "umin", "umax"))


def minmax_opcode(kind: str, width: int, features: X86Feature) -> str | None:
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
    stem = "PMIN" if kind.endswith("min") else "PMAX"
    return stem + ("S" if signed else "U") + {8: "B", 16: "W", 32: "D"}[width]
