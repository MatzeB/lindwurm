"""Known bits and sign bits of generic MIR integer terms, after LLVM's
computeKnownBits and ComputeNumSignBits.

`known_bits()` returns which bits of an integer, or of every lane of an
integer vector, are known zero and known one. It understands constants,
the bitwise operations, extensions, truncation, shifts, `add`, `sub`,
selects and PHIs; anything else is unknown. `num_sign_bits()` counts the
top bits known to equal the sign bit, and follows the lanes of a
`shufflevector` to its inputs as well. Like LLVM both stop at depth 6.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, OperationName
from isel.generic_ops import (
    I_Add,
    I_And,
    I_AShr,
    I_LShr,
    I_Or,
    I_Select,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_Sub,
    I_Trunc,
    I_Xor,
    I_ZExt,
)
from isel.simplify.context import (
    Term,
    as_constant,
    incoming,
    int_lanes,
    phi_block,
    scalar,
    term_type,
)
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.instructions import shuffle_mask
from llvm_ir.types import IntegerType, VectorType

MAX_DEPTH = 6
_UNDERSTOOD = frozenset(
    (
        I_And,
        I_Or,
        I_Xor,
        I_ZExt,
        I_SExt,
        I_Trunc,
        I_Shl,
        I_LShr,
        I_AShr,
        I_Add,
        I_Sub,
        I_Select,
    )
)


@dataclass(slots=True, frozen=True)
class KnownBits:
    bits: int
    zero: int = 0
    one: int = 0

    @property
    def mask(self) -> int:
        return (1 << self.bits) - 1

    @property
    def is_constant(self) -> bool:
        return self.zero | self.one == self.mask

    @property
    def minimum(self) -> int:
        """The smallest unsigned value."""
        return self.one

    @property
    def maximum(self) -> int:
        """The largest unsigned value."""
        return self.mask & ~self.zero

    def intersect(self, other: KnownBits) -> KnownBits:
        """What holds for both: the facts they share."""
        return KnownBits(self.bits, self.zero & other.zero, self.one & other.one)

    def count_max_active_bits(self) -> int:
        """The bit length of the largest possible value."""
        return self.maximum.bit_length()


def _bits_of(term: Term) -> int | None:
    typ = term_type(term)
    element = None if typ is None else scalar(typ)
    return element.bits if isinstance(element, IntegerType) else None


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


def _add_carry(left: KnownBits, right: KnownBits, carry: int) -> KnownBits:
    """LLVM's computeForAddCarry with a known carry in."""
    mask = left.mask
    possible_zero = (left.maximum + right.maximum + carry) & mask
    possible_one = (left.minimum + right.minimum + carry) & mask
    carry_zero = ~(possible_zero ^ left.zero ^ right.zero) & mask
    carry_one = (possible_one ^ left.one ^ right.one) & mask
    known = (left.zero | left.one) & (right.zero | right.one) & (carry_zero | carry_one)
    return KnownBits(left.bits, ~possible_zero & known & mask, possible_one & known)


def shift_known(name: OperationName, value: KnownBits, amount: KnownBits) -> KnownBits:
    """KnownBits::shl, lshr and ashr: the facts shared by every shift
    amount the amount's known bits allow; all zero if none is valid."""
    bits = value.bits
    mask = value.mask
    result: KnownBits | None = None
    for shift in range(min(bits, amount.maximum + 1)):
        if shift & amount.zero or (shift & amount.one) != amount.one:
            continue
        if name is I_Shl:
            low = (1 << shift) - 1
            known = KnownBits(
                bits, ((value.zero << shift) | low) & mask, (value.one << shift) & mask
            )
        else:
            high = mask & ~(mask >> shift)
            zero, one = value.zero >> shift, value.one >> shift
            sign = 1 << (bits - 1)
            if name is I_LShr or value.zero & sign:
                zero |= high
            elif value.one & sign:
                one |= high
            known = KnownBits(bits, zero, one)
        result = known if result is None else result.intersect(known)
    # Always poison: LLVM returns zero rather than a conflict.
    return result if result is not None else KnownBits(bits, mask, 0)


def known_bits(term: Term, depth: int = 0) -> KnownBits | None:
    """What is known of the bits of an integer term; None for other types."""
    bits = _bits_of(term)
    if bits is None:
        return None
    constant = as_constant(term)
    if constant is not None:
        return _constant(constant, bits)
    unknown = KnownBits(bits)
    if depth >= MAX_DEPTH or isinstance(term, Constant):
        return unknown
    if phi_block(term) is not None:
        # As LLVM, the incoming values get the last level of the budget.
        # A following PHI must consume it too, including mutual PHI cycles.
        result: KnownBits | None = None
        for _source, value in incoming(term):
            if value is term:
                continue
            known = known_bits(value, max(depth + 1, MAX_DEPTH - 1)) or unknown
            result = known if result is None else result.intersect(known)
        return result or unknown
    operation = term.owner
    name = operation.name
    if name not in _UNDERSTOOD:
        return unknown
    assert isinstance(operation, Operation)
    operands = operation.operands
    if name is I_Select:
        left = known_bits(operands[1].value, depth + 1) or unknown
        right = known_bits(operands[2].value, depth + 1) or unknown
        return left.intersect(right)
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
    if name is I_Add or name is I_Sub:
        left = known_bits(operands[0].value, depth + 1) or unknown
        right = known_bits(operands[1].value, depth + 1) or unknown
        if name is I_Add:
            return _add_carry(left, right, 0)
        # LHS - RHS is LHS + ~RHS + 1.
        return _add_carry(left, KnownBits(bits, right.one, right.zero), 1)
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
    # Shifts
    value = known_bits(operands[0].value, depth + 1) or unknown
    amount = known_bits(operands[1].value, depth + 1) or unknown
    return shift_known(name, value, amount)


def _constant_sign_bits(constant: Constant, bits: int) -> int | None:
    lanes = int_lanes(constant)
    if lanes is None:
        return None
    result = bits
    for lane in lanes:
        if isinstance(lane, UndefValue):
            if isinstance(lane, PoisonValue):
                continue
            return 1
        sign = lane >> (bits - 1)
        flipped = lane ^ ((1 << bits) - 1) if sign else lane
        result = min(result, bits - flipped.bit_length())
    return result


def num_sign_bits(term: Term, depth: int = 0) -> int:
    """How many top bits are known to be copies of the sign bit, at least 1
    (LLVM's ComputeNumSignBits)."""
    bits = _bits_of(term)
    if bits is None:
        return 1
    constant = as_constant(term)
    if constant is not None:
        return _constant_sign_bits(constant, bits) or 1
    first = 1
    if depth < MAX_DEPTH and not isinstance(term, Constant):
        first = _operation_sign_bits(term, bits, depth)
    known = known_bits(term, depth)
    from_known = 1
    if known is not None:
        sign = 1 << (bits - 1)
        if known.zero & sign:
            from_known = bits - ((~known.zero) & known.mask).bit_length()
        elif known.one & sign:
            from_known = bits - ((~known.one) & known.mask).bit_length()
    return max(first, from_known, 1)


def _shuffle_sign_bits(operation: Operation, bits: int, depth: int) -> int:
    """A lane of a shuffle is a lane of one of its inputs: the fewer sign
    bits of the inputs its mask reads. A lane the mask leaves poison takes
    part in nothing."""
    operands = operation.operands
    source = term_type(operands[0].value)
    mask_constant = as_constant(operands[2].value)
    if not isinstance(source, VectorType) or source.scalable or mask_constant is None:
        return 1
    mask = shuffle_mask(mask_constant)
    if mask is None:
        return 1
    lanes = source.num_elements
    result = bits
    if any(index is not None and index < lanes for index in mask):
        result = min(result, num_sign_bits(operands[0].value, depth + 1))
    if any(index is not None and index >= lanes for index in mask):
        result = min(result, num_sign_bits(operands[1].value, depth + 1))
    return result


def _operation_sign_bits(term: Term, bits: int, depth: int) -> int:
    if phi_block(term) is not None:
        values = [value for _source, value in incoming(term) if value is not term]
        if not values:
            return 1
        return min(
            num_sign_bits(value, max(depth + 1, MAX_DEPTH - 1)) for value in values
        )
    assert not isinstance(term, Constant)
    operation = term.owner
    name = operation.name
    if name is I_ShuffleVector:
        assert isinstance(operation, Operation)
        return _shuffle_sign_bits(operation, bits, depth)
    if name not in _UNDERSTOOD:
        return 1
    assert isinstance(operation, Operation)
    operands = operation.operands
    if name is I_SExt:
        source = operands[0].value
        source_bits = _bits_of(source) or bits
        return bits - source_bits + num_sign_bits(source, depth + 1)
    if name is I_Trunc:
        source = operands[0].value
        source_bits = _bits_of(source) or bits
        inner = num_sign_bits(source, depth + 1)
        return max(inner - (source_bits - bits), 1)
    if name is I_AShr or name is I_Shl:
        amount_known = known_bits(operands[1].value, depth + 1)
        if amount_known is None or not amount_known.is_constant:
            return 1
        amount = amount_known.one
        if amount >= bits:
            return 1
        inner = num_sign_bits(operands[0].value, depth + 1)
        if name is I_AShr:
            return min(bits, inner + amount)
        return inner - amount if amount < inner else 1
    if name is I_And or name is I_Or or name is I_Xor:
        return min(
            num_sign_bits(operands[0].value, depth + 1),
            num_sign_bits(operands[1].value, depth + 1),
        )
    if name is I_Select:
        return min(
            num_sign_bits(operands[1].value, depth + 1),
            num_sign_bits(operands[2].value, depth + 1),
        )
    return 1
