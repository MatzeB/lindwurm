"""Known bits of generic MIR integer terms, after LLVM's computeKnownBits.

`known_bits()` returns which bits of an integer, or of every lane of an
integer vector, are known zero and known one. It understands constants,
the bitwise operations, extensions, truncation and shifts by a constant;
anything else is unknown. Like LLVM it stops at depth 6.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation
from isel.generic_ops import (
    I_And,
    I_AShr,
    I_LShr,
    I_Or,
    I_SExt,
    I_Shl,
    I_Trunc,
    I_Xor,
    I_ZExt,
)
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.types import IntegerType

from .context import Term, as_constant, int_lanes, scalar, splat, term_type

MAX_DEPTH = 6
_UNDERSTOOD = frozenset(
    (I_And, I_Or, I_Xor, I_ZExt, I_SExt, I_Trunc, I_Shl, I_LShr, I_AShr)
)


@dataclass(slots=True, frozen=True)
class KnownBits:
    bits: int
    zero: int = 0
    one: int = 0

    @property
    def mask(self) -> int:
        return (1 << self.bits) - 1


def _constant(constant: Constant, bits: int) -> KnownBits:
    lanes = int_lanes(constant)
    if lanes is None:
        return KnownBits(bits)
    mask = (1 << bits) - 1
    zero = one = mask
    for lane in lanes:
        if isinstance(lane, PoisonValue):
            continue
        if isinstance(lane, UndefValue):
            return KnownBits(bits)
        zero &= ~lane & mask
        one &= lane
    if zero & one:
        # Only poison lanes: nothing is known.
        return KnownBits(bits)
    return KnownBits(bits, zero, one)


def _shift_amount(term: Term, bits: int) -> int | None:
    amount = splat(term)
    return amount if amount is not None and amount < bits else None


def known_bits(term: Term, depth: int = 0) -> KnownBits | None:
    """What is known of the bits of an integer term; None for other types."""
    element = scalar(term_type(term) or IntegerType(1))
    if not isinstance(element, IntegerType) or term_type(term) is None:
        return None
    bits = element.bits
    constant = as_constant(term)
    if constant is not None:
        return _constant(constant, bits)
    unknown = KnownBits(bits)
    if depth >= MAX_DEPTH or isinstance(term, Constant):
        return unknown
    operation = term.owner
    name = operation.name
    if name not in _UNDERSTOOD:
        return unknown
    assert isinstance(operation, Operation)
    operands = operation.operands
    if name is I_And or name is I_Or or name is I_Xor:
        left = known_bits(operands[0].value, depth + 1) or unknown
        right = known_bits(operands[1].value, depth + 1) or unknown
        if name is I_And:
            return KnownBits(bits, left.zero | right.zero, left.one & right.one)
        if name is I_Or:
            return KnownBits(bits, left.zero & right.zero, left.one | right.one)
        return KnownBits(
            bits,
            (left.zero & right.zero) | (left.one & right.one),
            (left.zero & right.one) | (left.one & right.zero),
        )
    if name is I_ZExt or name is I_SExt or name is I_Trunc:
        inner = known_bits(operands[0].value, depth + 1)
        if inner is None:
            return unknown
        mask = (1 << bits) - 1
        if name is I_Trunc:
            return KnownBits(bits, inner.zero & mask, inner.one & mask)
        high = mask & ~inner.mask
        sign = 1 << (inner.bits - 1)
        if name is I_ZExt or inner.zero & sign:
            return KnownBits(bits, inner.zero | high, inner.one)
        if inner.one & sign:
            return KnownBits(bits, inner.zero, inner.one | high)
        return KnownBits(bits, inner.zero, inner.one)
    if name is I_Shl or name is I_LShr or name is I_AShr:
        amount = _shift_amount(operands[1].value, bits)
        if amount is None:
            return unknown
        inner = known_bits(operands[0].value, depth + 1) or unknown
        mask = (1 << bits) - 1
        if name is I_Shl:
            low = (1 << amount) - 1
            return KnownBits(
                bits,
                ((inner.zero << amount) | low) & mask,
                (inner.one << amount) & mask,
            )
        high = mask & ~(mask >> amount)
        zero, one = inner.zero >> amount, inner.one >> amount
        if name is I_LShr:
            return KnownBits(bits, zero | high, one)
        sign = 1 << (bits - 1)
        if inner.zero & sign:
            zero |= high
        elif inner.one & sign:
            one |= high
        return KnownBits(bits, zero, one)
    return unknown
