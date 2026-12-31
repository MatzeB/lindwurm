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

from dataclasses import replace

from ir.ir import Operation, OpOperand
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from isel.atomic_expand import atomic_rmw_rule, integer_atomic_float_rule
from isel.extensions import Extension, ExtensionKind
from isel.generic_build import build_value
from isel.generic_ops import (
    CompareProperties,
    I_AtomicCmpXchg,
    I_AtomicRMW,
    I_ExtractValue,
    I_ICmp,
    I_Load,
    IndicesProperties,
    LegalizedScalarType,
    MemoryAccessProperties,
)
from isel.legalize import R_LEGALIZE_LOAD, ScalarLegalizationContext
from isel.rewrite import RewriteContext, RewriteRule
from llvm_ir.instructions import AtomicOrdering, Predicate
from llvm_ir.types import (
    IntegerType,
    PointerType,
    Type,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_i1,
)
from mir.mioperation import MIOperationName

from ..gen import instructions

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
    name = getattr(instructions, f"I_{family}{suffix}{_SIZES[bits]}")
    assert isinstance(name, MIOperationName)
    return name


# A releasing store with a signed byte offset, with RCPC-IMMO.
STLUR = {
    bits: getattr(instructions, f"I_STLUR{size}i") for bits, size in _SIZES.items()
}

ATOMIC_OPCODES = frozenset(
    (
        *(
            getattr(instructions, f"I_{f}{s}")
            for f in _ORDERED
            for s in _SIZES.values()
        ),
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
        if isinstance(use, OpOperand) and use.owner.name is I_ExtractValue
    ]
    successes = [part for part, indices in parts if indices == (1,)]
    if not successes:
        return False
    # The old value beside the exchange, which dominates every success read;
    # another read of it can be in a block that does not.
    block = op.block
    typ = g.value_type(op.operands[1].value)
    old = build_value(
        block, I_ExtractValue, typ, (op.results[0],), IndicesProperties((0,))
    )
    expected = op.operands[1].value
    for success in successes:
        equal = build_value(
            block,
            I_ICmp,
            typ_i1,
            (old, expected),
            CompareProperties(pred=Predicate.EQ),
        )
        replace_uses_with(success.results[0], equal)
        invalidate_operation(success)
    return True


def _declare_zero_extended(
    _ctx: ScalarLegalizationContext, operation: Operation
) -> bool:
    """The old value of a byte or halfword LSE instruction, and what LDARB,
    LDAPRB and their halfword forms load, arrive zero-extended in their W
    register, which their type then declares. So does the old value of a
    CAS, but declared it makes the success comparison of a CAS loop read
    the expected value after the CAS, which costs a copy on the back edge
    as long as the allocator puts the old value in another register."""
    value = operation.results[0]
    typ = value.type
    if not isinstance(typ, LegalizedScalarType) or typ.extension is not None:
        return False
    source_type = typ.source_type
    if not isinstance(source_type, IntegerType) or source_type.bits >= typ.carrier_bits:
        return False
    value.type = replace(
        typ,
        extension=Extension(ExtensionKind.ZERO, source_type.bits, typ.carrier_bits),
    )
    return True


# For the scalar legalization of aarch64/isel/leaf.py.
R_DECLARE_ATOMIC_EXTENSION = RewriteRule(
    _declare_zero_extended, operations=(I_AtomicRMW,)
)


def _acquiring_load(ctx: ScalarLegalizationContext, operation: Operation) -> bool:
    """An acquiring load declares its value zero-extended, then is
    legalized as any load: the first rule that succeeds is the only one."""
    ordering = operation.props(MemoryAccessProperties).ordering
    if ordering is None or not acquires(ordering):
        return False
    declared = _declare_zero_extended(ctx, operation)
    return R_LEGALIZE_LOAD.callback(ctx, operation) or declared


# Before the shared load rule.
R_DECLARE_ACQUIRING_LOAD = RewriteRule(_acquiring_load, operations=(I_Load,))

ATOMIC_REWRITES = (
    atomic_rmw_rule(native_atomic_rmw, frozenset(_SIZES), load_bits=64),
    # Ordered float accesses are those of their bits, through a W or X
    # register, as llc's; an unordered or monotonic one is a plain access
    # of its H, S or D register, which is single-copy atomic.
    integer_atomic_float_rule(
        frozenset((typ_half, typ_bfloat, typ_float, typ_double)), relaxed=False
    ),
    RewriteRule(_cmpxchg_success, operations=(I_AtomicCmpXchg,)),
)
