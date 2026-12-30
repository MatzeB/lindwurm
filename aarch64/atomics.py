"""The AArch64 instructions of atomic accesses and barriers, by family,
ordering and width (doc/aarch64_isel.md, "Atomic operations").

`atomic_opcode()` names one of the generated LSE or acquire/release
instructions; `ATOMIC_OPCODES` holds all of them, whose operands are the
registers of their assembly string. Orderings follow LLVM's
`AtomicOrdering`: `acquires()` and `releases()` say which half of the A/L
suffix an ordering asks for.
"""

from __future__ import annotations

from llvm_ir.instructions import AtomicOrdering
from mir.mioperation import MIOperationName

from .gen import instructions as i

_SIZES = {8: "B", 16: "H", 32: "W", 64: "X"}
_ORDERED = ("LDAR", "LDAPR", "STLR")
LSE_FAMILIES = (
    "CAS",
    "SWP",
    "LDADD",
    "LDCLR",
    "LDSET",
    "LDEOR",
    "LDSMAX",
    "LDSMIN",
    "LDUMAX",
    "LDUMIN",
)


def acquires(ordering: AtomicOrdering) -> bool:
    return ordering in (
        AtomicOrdering.ACQUIRE,
        AtomicOrdering.ACQUIRE_RELEASE,
        AtomicOrdering.SEQUENTIALLY_CONSISTENT,
    )


def releases(ordering: AtomicOrdering) -> bool:
    return ordering in (
        AtomicOrdering.RELEASE,
        AtomicOrdering.ACQUIRE_RELEASE,
        AtomicOrdering.SEQUENTIALLY_CONSISTENT,
    )


def atomic_opcode(
    family: str, bits: int, *, acquire: bool = False, release: bool = False
) -> MIOperationName:
    """The instruction of `family` (an LSE one, LDAR, LDAPR or STLR) for
    `bits`, with the A and L forms the orderings ask for."""
    suffix = ("A" if acquire else "") + ("L" if release else "")
    name = getattr(i, f"I_{family}{suffix}{_SIZES[bits]}")
    assert isinstance(name, MIOperationName)
    return name


# A releasing store with a signed byte offset, with RCPC-IMMO.
STLUR = {bits: getattr(i, f"I_STLUR{size}i") for bits, size in _SIZES.items()}

ATOMIC_OPCODES = frozenset(
    (
        *(getattr(i, f"I_{f}{s}") for f in _ORDERED for s in _SIZES.values()),
        *STLUR.values(),
        *(
            atomic_opcode(f, bits, acquire=a, release=rel)
            for f in LSE_FAMILIES
            for bits in _SIZES
            for a in (False, True)
            for rel in (False, True)
        ),
    )
)

# The `dmb` options selection uses: loads before later accesses, or all.
DMB_ISHLD = 9
DMB_ISH = 11
BARRIERS = {DMB_ISHLD: "ishld", DMB_ISH: "ish"}
