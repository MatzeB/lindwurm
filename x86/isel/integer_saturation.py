"""Packed saturating integer forms shared by legality and selection."""

from __future__ import annotations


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
