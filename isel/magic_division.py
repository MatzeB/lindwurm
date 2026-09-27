"""
Division by a constant as multiplication, the numbers for it.

A division is slow — tens of cycles for 64 bits — and a division by a
constant need not be one: multiplying by a suitable "magic" approximation of
`2^k / d` and keeping the high bits of the product gives the same quotient,
for every dividend of the width. This module computes the constants; a
target's instruction selection emits the instructions, since the best
sequence depends on how it multiplies (a full high half or a wider low one,
fixed registers or not).

## Interface

- `unsigned_division(d, width)` returns an `UnsignedDivision` for an unsigned
  divisor `2 <= d < 2^width` that is not a power of two. With `x` the dividend
  as `width` bits, the quotient is

      q = (x' * magic) >> (width + shift)
      x' = x                              if not increment ("round-up")
      x' = x + 1                          if increment ("round-down")

  where `magic < 2^width` always: the high half of a `width`-bit
  multiplication, shifted. `x + 1` needs one more bit; a target without it
  may saturate instead (`x + 1` for every `x` but the largest, which stays),
  which gives the same quotients.
- `signed_division(d, width)` returns a `SignedDivision` for a signed divisor
  with `|d| >= 2` that is not a power of two. With `x` signed and `mulhs` the
  signed high half:

      t = mulhs(x, magic)          (magic is signed)
      t = t + x                    if d > 0 and magic < 0
      t = t - x                    if d < 0 and magic > 0
      t = t >> shift               (arithmetic)
      q = t + (t >>> (width - 1))  (add one for a negative quotient)

  which truncates towards zero like `sdiv`.
- Powers of two need no magic: `x >> k` unsigned; signed, add `2^k - 1` to a
  negative dividend before the arithmetic shift, and negate for a negative
  divisor.
- `bounded_unsigned_division(d, largest)` returns a `BoundedDivision` for
  dividends known to be at most `largest`: `q = (x * magic) >> shift`, with
  the smallest shift, and so the smallest magic number, that works for them.
  Where the product fits the multiplier, that is a multiplication and a
  shift, without the high half of a wider product.
- The remainder is `x - q * d` in every case.
- `evaluate_unsigned()` and `evaluate_signed()` run a sequence in Python, for
  tests and for anyone who wants to check a width exhaustively.

## Choice of constants

Unsigned: the classic method rounds `2^(width+s) / d` up to the magic
number (Granlund and Montgomery, "Division by Invariant Integers using
Multiplication", PLDI 1994). For about a third of the divisors every shift
that works needs a magic number of `width + 1` bits, and compilers then fall
back on a longer sequence that adds the dividend back in. Rounding down
instead and multiplying `x + 1` (Robison, "N-Bit Unsigned Division via N-Bit
Multiply-Add", ARITH 2005; ridiculous_fish, "Labor of Division, Episode
III") always has a magic number of `width` bits where rounding up has none,
so that fallback is never needed. Both are checked with the tight conditions
of Lemire, Bartlett and Kaser, "Integer Division by Constants: Optimal
Bounds" (Heliyon, 2021), theorems 1 and 3, which find the smallest shift that
works rather than one a sufficient condition admits. Rounding up is
preferred: it needs no increment.

Signed: Hacker's Delight, figure 10-1, as LLVM's `BuildSDIV` uses it.
"""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(slots=True, frozen=True)
class UnsignedDivision:
    magic: int
    shift: int
    # Multiply `x + 1` rather than `x` (the round-down method).
    increment: bool


@dataclass(slots=True, frozen=True)
class SignedDivision:
    # As a signed `width`-bit number.
    magic: int
    shift: int


def is_power_of_two(value: int) -> bool:
    return value > 0 and value & (value - 1) == 0


def unsigned_division(d: int, width: int) -> UnsignedDivision:
    assert 2 <= d < 1 << width and not is_power_of_two(d)
    largest = (1 << width) - 1
    # Theorem 1: a magic number `c = ceil(m / d)` with `m = 2^(width + s)` is
    # exact for every x up to `largest` iff `c / m < (1 + 1 / k) / d` with
    # k = largest - (largest + 1) mod d.
    k = largest - (largest + 1) % d
    # Theorem 3: `c = floor(m / d)` with x + 1 is exact iff
    # `(1 - 1 / j) / d <= c / m`, j = largest - largest mod d + 1 (and
    # c / m < 1 / d, which holds since d is no power of two).
    j = largest - largest % d + 1
    limit = d.bit_length()
    for shift in range(limit + 1):
        m = 1 << (width + shift)
        up = -(-m // d)
        if up <= largest and up * d * k < m * (k + 1):
            return UnsignedDivision(up, shift, increment=False)
    for shift in range(limit + 1):
        m = 1 << (width + shift)
        down = m // d
        if down <= largest and down * d * j >= m * (j - 1):
            return UnsignedDivision(down, shift, increment=True)
    raise AssertionError(f"no magic number for {d} in {width} bits")


@dataclass(slots=True, frozen=True)
class BoundedDivision:
    """`q = (x * magic) >> shift` for every `0 <= x <= largest`."""

    magic: int
    shift: int


def bounded_unsigned_division(d: int, largest: int) -> BoundedDivision:
    """The smallest magic number that divides every dividend up to `largest`
    by `d`, `2 <= d` not a power of two: theorem 1 of Lemire, Bartlett and
    Kaser holds for any largest dividend, not only `2^width - 1`, and a
    smaller one admits a smaller shift and magic number, as LLVM's
    `BuildUDIV` uses the dividend's known leading zeros."""
    assert d >= 2 and not is_power_of_two(d) and largest >= 1
    k = largest - (largest + 1) % d
    shift = d.bit_length() - 1
    while True:
        m = 1 << shift
        up = -(-m // d)
        if up * d * k < m * (k + 1):
            return BoundedDivision(up, shift)
        shift += 1


def signed_division(d: int, width: int) -> SignedDivision:
    """Hacker's Delight, figure 10-1, in unbounded integers."""
    modulus = 1 << width
    assert -(1 << (width - 1)) <= d < 1 << (width - 1)
    ad = abs(d)
    assert ad >= 2 and not is_power_of_two(ad)
    two_n1 = 1 << (width - 1)
    t = two_n1 + (1 if d < 0 else 0)
    anc = t - 1 - t % ad
    p = width - 1
    q1, r1 = divmod(two_n1, anc)
    q2, r2 = divmod(two_n1, ad)
    while True:
        p += 1
        q1, r1 = 2 * q1, 2 * r1
        if r1 >= anc:
            q1, r1 = q1 + 1, r1 - anc
        q2, r2 = 2 * q2, 2 * r2
        if r2 >= ad:
            q2, r2 = q2 + 1, r2 - ad
        delta = ad - r2
        if not (q1 < delta or (q1 == delta and r1 == 0)):
            break
    magic = (q2 + 1) % modulus
    if d < 0:
        magic = (-magic) % modulus
    if magic >= two_n1:
        magic -= modulus
    return SignedDivision(magic, p - width)


def _unsigned(value: int, width: int) -> int:
    return value & ((1 << width) - 1)


def _signed(value: int, width: int) -> int:
    value = _unsigned(value, width)
    return value - (1 << width) if value >> (width - 1) else value


def evaluate_unsigned(
    x: int, plan: UnsignedDivision, width: int, *, saturate: bool = False
) -> int:
    """The quotient the sequence of `plan` computes for the unsigned `x`;
    `saturate` keeps `x + 1` within `width` bits the way a target may."""
    if plan.increment:
        x = min(x + 1, (1 << width) - 1) if saturate else x + 1
    return (x * plan.magic) >> (width + plan.shift)


def evaluate_signed(x: int, plan: SignedDivision, d: int, width: int) -> int:
    """The quotient the sequence of `plan` computes for the signed `x`."""
    t = (x * plan.magic) >> width
    if d > 0 and plan.magic < 0:
        t += x
    elif d < 0 and plan.magic > 0:
        t -= x
    t = _signed(t, width) >> plan.shift
    return _signed(t + (_unsigned(t, width) >> (width - 1)), width)
