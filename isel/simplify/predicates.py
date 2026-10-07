"""Integer comparison predicates: LLVM's CmpInst predicate algebra, and
comparing integers by a predicate."""

from __future__ import annotations

from llvm_ir.instructions import Predicate

SIGNED = frozenset((Predicate.SLT, Predicate.SGT, Predicate.SLE, Predicate.SGE))
UNSIGNED = frozenset((Predicate.ULT, Predicate.UGT, Predicate.ULE, Predicate.UGE))
EQUALITY = frozenset((Predicate.EQ, Predicate.NE))
INTEGER = SIGNED | UNSIGNED | EQUALITY

_SWAPPED = {
    Predicate.EQ: Predicate.EQ,
    Predicate.NE: Predicate.NE,
    Predicate.SLT: Predicate.SGT,
    Predicate.SGT: Predicate.SLT,
    Predicate.SLE: Predicate.SGE,
    Predicate.SGE: Predicate.SLE,
    Predicate.ULT: Predicate.UGT,
    Predicate.UGT: Predicate.ULT,
    Predicate.ULE: Predicate.UGE,
    Predicate.UGE: Predicate.ULE,
}
_INVERSE = {
    Predicate.EQ: Predicate.NE,
    Predicate.NE: Predicate.EQ,
    Predicate.SLT: Predicate.SGE,
    Predicate.SGE: Predicate.SLT,
    Predicate.SGT: Predicate.SLE,
    Predicate.SLE: Predicate.SGT,
    Predicate.ULT: Predicate.UGE,
    Predicate.UGE: Predicate.ULT,
    Predicate.UGT: Predicate.ULE,
    Predicate.ULE: Predicate.UGT,
}
_TO_UNSIGNED = {
    Predicate.SLT: Predicate.ULT,
    Predicate.SGT: Predicate.UGT,
    Predicate.SLE: Predicate.ULE,
    Predicate.SGE: Predicate.UGE,
}
_TO_SIGNED = {value: key for key, value in _TO_UNSIGNED.items()}
_TO_STRICT = {
    Predicate.SLE: Predicate.SLT,
    Predicate.SGE: Predicate.SGT,
    Predicate.ULE: Predicate.ULT,
    Predicate.UGE: Predicate.UGT,
}


def swapped(predicate: Predicate) -> Predicate:
    """The predicate with the operands exchanged."""
    return _SWAPPED[predicate]


def inverse(predicate: Predicate) -> Predicate:
    """The predicate that holds exactly where this one does not."""
    return _INVERSE[predicate]


def unsigned(predicate: Predicate) -> Predicate:
    """Signed ordering as unsigned; others unchanged."""
    return _TO_UNSIGNED.get(predicate, predicate)


def signed(predicate: Predicate) -> Predicate:
    """Unsigned ordering as signed; others unchanged."""
    return _TO_SIGNED.get(predicate, predicate)


def is_signed(predicate: Predicate) -> bool:
    return predicate in SIGNED


def is_unsigned(predicate: Predicate) -> bool:
    return predicate in UNSIGNED


def is_equality(predicate: Predicate) -> bool:
    return predicate in EQUALITY


def is_relational(predicate: Predicate) -> bool:
    return predicate in SIGNED or predicate in UNSIGNED


def is_strict(predicate: Predicate) -> bool:
    return predicate in (Predicate.SLT, Predicate.SGT, Predicate.ULT, Predicate.UGT)


def strict(predicate: Predicate) -> Predicate:
    """The strict form of a non-strict ordering; others unchanged."""
    return _TO_STRICT.get(predicate, predicate)


def true_when_equal(predicate: Predicate) -> bool:
    return predicate in (
        Predicate.EQ,
        Predicate.SLE,
        Predicate.SGE,
        Predicate.ULE,
        Predicate.UGE,
    )


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


def compare(predicate: Predicate, left: int, right: int, bits: int) -> bool:
    """`left predicate right` of two `bits`-wide integers, given modulo
    2**bits or signed."""
    mask = (1 << bits) - 1
    if predicate in SIGNED:
        left, right = _signed(left, bits), _signed(right, bits)
    else:
        left, right = left & mask, right & mask
    if predicate is Predicate.EQ:
        return left == right
    if predicate is Predicate.NE:
        return left != right
    if predicate in (Predicate.SLT, Predicate.ULT):
        return left < right
    if predicate in (Predicate.SGT, Predicate.UGT):
        return left > right
    if predicate in (Predicate.SLE, Predicate.ULE):
        return left <= right
    return left >= right


def implied_by_matching(premise: Predicate, conclusion: Predicate) -> bool | None:
    """LLVM's isImpliedByMatchingCmp for comparisons of the same operands:
    True if `premise` implies `conclusion`, False if it implies its
    inverse, None if neither."""
    if premise is conclusion:
        return True
    if premise is inverse(conclusion):
        return False
    if _implies_true(premise, conclusion):
        return True
    if _implies_true(premise, inverse(conclusion)):
        return False
    return None


_IMPLIES: dict[Predicate, frozenset[Predicate]] = {
    Predicate.EQ: frozenset(
        (
            Predicate.UGE,
            Predicate.ULE,
            Predicate.SGE,
            Predicate.SLE,
        )
    ),
    Predicate.UGT: frozenset((Predicate.NE, Predicate.UGE)),
    Predicate.ULT: frozenset((Predicate.NE, Predicate.ULE)),
    Predicate.SGT: frozenset((Predicate.NE, Predicate.SGE)),
    Predicate.SLT: frozenset((Predicate.NE, Predicate.SLE)),
}


def _implies_true(premise: Predicate, conclusion: Predicate) -> bool:
    return conclusion in _IMPLIES.get(premise, frozenset())


# Floating predicates as LLVM encodes them: a set of the outcomes equal (1),
# greater (2), less (4) and unordered (8) for which they hold.
FP_MASK = {
    Predicate.FCMP_FALSE: 0,
    Predicate.OEQ: 1,
    Predicate.OGT: 2,
    Predicate.OGE: 3,
    Predicate.OLT: 4,
    Predicate.OLE: 5,
    Predicate.ONE: 6,
    Predicate.ORD: 7,
    Predicate.UNO: 8,
    Predicate.UEQ: 9,
    Predicate.UGT: 10,
    Predicate.UGE: 11,
    Predicate.ULT: 12,
    Predicate.ULE: 13,
    Predicate.UNE: 14,
    Predicate.FCMP_TRUE: 15,
}
_FP_PREDICATE = {mask: predicate for predicate, mask in FP_MASK.items()}
FP_EQUAL, FP_GREATER, FP_LESS, FP_UNORDERED = 1, 2, 4, 8


def fp_predicate(mask: int) -> Predicate:
    return _FP_PREDICATE[mask]


def fp_inverse(predicate: Predicate) -> Predicate:
    return _FP_PREDICATE[FP_MASK[predicate] ^ 15]


def fp_swapped(predicate: Predicate) -> Predicate:
    mask = FP_MASK[predicate]
    swapped_mask = mask & 9 | (mask & FP_GREATER) << 1 | (mask & FP_LESS) >> 1
    return _FP_PREDICATE[swapped_mask]


def fp_unordered(predicate: Predicate) -> bool:
    """CmpInst::isUnordered: the unordered predicates but `true`."""
    return predicate is not Predicate.FCMP_TRUE and bool(FP_MASK[predicate] & 8)
