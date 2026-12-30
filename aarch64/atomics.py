"""The AArch64 instructions of atomic accesses and barriers, by family,
ordering and width (doc/aarch64_isel.md, "Atomic operations").

`atomic_opcode()` names one of the generated LSE or acquire/release
instructions; `ATOMIC_OPCODES` holds all of them, whose operands are the
registers of their assembly string. Orderings follow LLVM's
`AtomicOrdering`: `acquires()` and `releases()` say which half of the A/L
suffix an ordering asks for.

On generic MIR, before the leaf check, `ATOMIC_REWRITES` leaves selection
one LSE instruction per operation: the `atomicrmw` operations without one
become compare-exchange loops (isel/atomic_expand.py), and the success of
a `cmpxchg` a comparison of its old value with the expected one, so that
what selection takes apart is the old value alone.
"""

from __future__ import annotations

from ir.ir import Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.atomic_expand import atomic_rmw_rule
from isel.generic_build import build_value
from isel.generic_ops import CompareProperties, IndicesProperties
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.instructions import AtomicOrdering, Predicate
from llvm_ir.types import IntegerType, PointerType, Type, typ_i1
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

# The LSE family of each `atomicrmw` operation; `sub` adds the negated
# value and `and` clears the complement, as llc.
RMW_FAMILIES = {
    "xchg": "SWP",
    "add": "LDADD",
    "sub": "LDADD",
    "and": "LDCLR",
    "or": "LDSET",
    "xor": "LDEOR",
    "max": "LDSMAX",
    "min": "LDSMIN",
    "umax": "LDUMAX",
    "umin": "LDUMIN",
}


def atomic_bits(typ: Type) -> int | None:
    """The width of an integer or pointer one LSE instruction accesses."""
    if isinstance(typ, PointerType):
        return 64
    if isinstance(typ, IntegerType) and typ.bits in _SIZES:
        return typ.bits
    return None


def native_atomic_rmw(kind: str, typ: Type, _old_value_read: bool) -> bool:
    if isinstance(typ, PointerType):
        return kind == "xchg"
    return kind in RMW_FAMILIES and atomic_bits(typ) is not None


def _cmpxchg_success(_ctx: RewriteContext, op: Operation) -> bool:
    """Compare the old value with the expected one for the success bit."""
    parts = [
        (use.owner, use.owner.props(IndicesProperties).indices)
        for use in op.results[0].uses
        if isinstance(use, OpOperand) and use.owner.name is ops.I_ExtractValue
    ]
    successes = [part for part, indices in parts if indices == (1,)]
    if not successes:
        return False
    # The old value beside the exchange, which dominates every success read;
    # another read of it can be in a block that does not.
    block = op.block
    typ = g.value_type(op.operands[1].value)
    old = build_value(
        block, ops.I_ExtractValue, typ, (op.results[0],), IndicesProperties((0,))
    )
    expected = op.operands[1].value
    for success in successes:
        equal = build_value(
            block,
            ops.I_ICmp,
            typ_i1,
            (old, expected),
            CompareProperties(pred=Predicate.EQ),
        )
        replace_uses_with(success.results[0], equal)
        invalidate_operation(success)
    return True


ATOMIC_REWRITES = (
    atomic_rmw_rule(native_atomic_rmw, frozenset(_SIZES), load_bits=64),
    RewriteRule(_cmpxchg_success, operations=(ops.I_AtomicCmpXchg,)),
)
