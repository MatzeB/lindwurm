"""Packed saturating integer forms shared by legality and selection."""

from __future__ import annotations

from x86.gen.features import X86Feature


def saturation_opcode(kind: str, width: int) -> str | None:
    """SSE2's byte/word add/subtract with signed or unsigned saturation.

    The ordinary vector form mapping supplies VEX and AVX2 YMM variants.
    Wider lanes retain the generic scalar expansion.
    """
    if width not in (8, 16) or kind not in (
        "sadd.sat",
        "uadd.sat",
        "ssub.sat",
        "usub.sat",
    ):
        return None
    arithmetic = "ADD" if kind[1:4] == "add" else "SUB"
    saturation = "S" if kind.startswith("s") else "US"
    return "P" + arithmetic + saturation + ("B" if width == 8 else "W")


def expands_saturation(kind: str, width: int, features: X86Feature) -> bool:
    """Whether a saturating sum or difference of `width`-bit lanes without
    an instruction of its own becomes other vector operations
    (`expand_saturating_arithmetic()` in isel/vector_saturation.py), as
    LLVM's `expandAddSubSat()` and x86's `LowerADDSAT_SUBSAT()` do: dwords,
    which SSE2 compares and SSE4.1 takes the min/max of, and qwords where
    SSE4.2's `pcmpgtq` orders them. Qwords before that remain unrolled."""
    return (
        kind in ("sadd.sat", "uadd.sat", "ssub.sat", "usub.sat")
        and saturation_opcode(kind, width) is None
        and (width == 32 or (width == 64 and X86Feature.FeatureSSE42 in features))
    )
