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

- `unsigned_division(d, width, largest)` returns an `UnsignedDivision` for
  an unsigned divisor `2 <= d < 2^width` that is not a power of two, for
  dividends up to `largest` (default `2^width - 1`). With `x` the dividend
  as `width` bits, the quotient is

      q = (x' * magic) >> (width + shift)
      x' = x >> pre_shift                 if not increment ("round-up")
      x' = x + 1                          if increment ("round-down")

  where `magic < 2^width` always: the high half of a `width`-bit
  multiplication, shifted. `x + 1` needs one more bit; a target without it
  may saturate instead (`x + 1` for every `x` but the largest, which stays),
  which gives the same quotients. `pre_shift` is nonzero only for an even
  divisor that would otherwise need the increment, and the two never come
  together.
- `signed_division(d, width)` returns a `SignedDivision` for a signed divisor
  with `|d| >= 2`, the most negative one included. With `x` signed and
  `mulhs` the signed high half:

      t = mulhs(x, magic)          (magic is signed)
      t = t + x                    if d > 0 and magic < 0
      t = t - x                    if d < 0 and magic > 0
      t = t >> shift               (arithmetic)
      q = t + (t >>> (width - 1))  (add one for a negative quotient)

  which truncates towards zero like `sdiv`. Powers of two have plans too,
  for a vector whose other lanes need them (LLVM's `BuildSDIV`); the
  tests check them and the most negative divisor exhaustively for 8 and
  16 bits.
- Powers of two need no magic otherwise: `x >> k` unsigned; signed, add `2^k - 1` to a
  negative dividend before the arithmetic shift, and negate for a negative
  divisor.
- `bounded_unsigned_division(d, largest)` returns a `BoundedDivision` for
  dividends known to be at most `largest`: `q = (x * magic) >> shift`, with
  the smallest shift, and so the smallest magic number, that works for them.
  A bound below `d - 1` counts as `d - 1`, as in `unsigned_division()`.
  Where the product fits the multiplier, that is a multiplication and a
  shift, without the high half of a wider product.
- The remainder is `x - q * d` in every case.
- `exact_division(d, width)` returns an `ExactDivision` for a division known
  to leave no remainder (LLVM's `exact` flag), any divisor but zero, signed
  or unsigned: `q = (x >> shift) * inverse` modulo `2^width`, the shift
  arithmetic for a signed division, and `inverse` the multiplicative inverse
  of the odd part of `d` (Hacker's Delight, 10-16; LLVM's `BuildExactUDIV`
  and `BuildExactSDIV`).
- `divisibility_test(d, width, signed=..., remainder=0)` returns a
  `DivisibilityTest` for an unsigned comparison of a modular product,
  optional bias and rotate against a limit. It answers whether the
  remainder is zero, or unsigned another constant below `d`, without
  computing the quotient or remainder. Its docstring derives the
  interval and the low-bit rejection for even divisors.
- `evaluate_unsigned()`, `evaluate_signed()` and `evaluate_exact()` run a
  sequence in Python, for tests and for anyone who wants to check a width
  exhaustively.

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
works rather than one a sufficient condition admits; both hold for any
largest dividend, not only `2^width - 1`, so a known bound can only shrink
the magic number. Rounding up is preferred: it needs no increment. Where it
fails for an even divisor `d = 2^t * o`, the dividend is shifted right by
`t` first and divided by `o`, as LLVM's `UnsignedDivisionByConstantInfo`
does with `AllowEvenDivisorOptimization`: the shifted dividend has `t`
leading zeros, and with `t >= 1` of them rounding up always finds a
`width`-bit magic number for `o` (its error `e < o < 2^s` with
`2^(s-1) < o` keeps `x * e` below `2^(width + s - 1)`). One shift in front
of the multiplication is cheaper than the increment, which on a 64-bit
target saturates in two instructions; only odd divisors are left for it.
LLVM uses its add-back (NPQ) sequence there, four instructions after the
multiplication where the increment is two before it.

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
    # Shift the dividend right by this much first (an even divisor).
    pre_shift: int = 0


@dataclass(slots=True, frozen=True)
class SignedDivision:
    # As a signed `width`-bit number.
    magic: int
    shift: int


def is_power_of_two(value: int) -> bool:
    return value > 0 and value & (value - 1) == 0


def unsigned_division(
    d: int, width: int, largest: int | None = None
) -> UnsignedDivision:
    top = (1 << width) - 1
    if largest is None:
        largest = top
    assert 2 <= d <= top and not is_power_of_two(d) and 0 <= largest <= top
    if (plan := _round_up(d, width, largest)) is not None:
        return plan
    if d & 1 == 0:
        pre_shift = (d & -d).bit_length() - 1
        plan = _round_up(d >> pre_shift, width, largest >> pre_shift)
        assert plan is not None, (d, width, largest)
        return UnsignedDivision(plan.magic, plan.shift, False, pre_shift)
    # Theorem 3: `c = floor(m / d)` with x + 1 is exact iff
    # `(1 - 1 / j) / d <= c / m`, j = largest - largest mod d + 1 (and
    # c / m < 1 / d, which holds since d is no power of two).
    largest = max(largest, d)
    j = largest - largest % d + 1
    for shift in range(d.bit_length() + 1):
        m = 1 << (width + shift)
        down = m // d
        if down <= top and down * d * j >= m * (j - 1):
            return UnsignedDivision(down, shift, increment=True)
    raise AssertionError(f"no magic number for {d} in {width} bits")


def _round_up(d: int, width: int, largest: int) -> UnsignedDivision | None:
    """The smallest `ceil(2^(width + shift) / d)` below `2^width` that divides
    every dividend up to `largest` (`d` an odd or any non-power of two)."""
    if is_power_of_two(d):
        return None
    # Theorem 1: a magic number `c = ceil(m / d)` with `m = 2^(width + s)` is
    # exact for every x up to `largest` iff `c / m < (1 + 1 / k) / d` with
    # k = largest - (largest + 1) mod d, the largest such x that leaves the
    # remainder d - 1. A smaller bound holds no such x: d - 1 stands in.
    largest = max(largest, d - 1)
    k = largest - (largest + 1) % d
    for shift in range(d.bit_length() + 1):
        m = 1 << (width + shift)
        up = -(-m // d)
        if up < 1 << width and up * d * k < m * (k + 1):
            return UnsignedDivision(up, shift, increment=False)
    return None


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
    assert d >= 2 and not is_power_of_two(d) and largest >= 0
    # As in _round_up(): a bound below d - 1 holds no dividend that leaves
    # the remainder d - 1, and d - 1 stands in. Without it k is -1 below
    # d - 1, the test below holds for any magic number, and the first
    # shift is taken, wrongly.
    largest = max(largest, d - 1)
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
    assert ad >= 2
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


@dataclass(slots=True, frozen=True)
class ExactDivision:
    """`q = (x >> shift) * inverse` modulo `2^width`, for an `x` that `d`
    divides; `inverse` as an unsigned `width`-bit number."""

    shift: int
    inverse: int


def exact_division(d: int, width: int) -> ExactDivision:
    """The trailing zero bits of `d` and the inverse modulo `2^width` of what
    is left, for unsigned and signed (`d < 0`) divisors alike."""
    modulus = 1 << width
    assert d % modulus != 0
    shift = (d & -d).bit_length() - 1
    odd = (d >> shift) % modulus
    return ExactDivision(shift, pow(odd, -1, modulus))


@dataclass(slots=True, frozen=True)
class DivisibilityTest:
    """`ror((x * inverse + bias) mod 2^width, rotate) <= limit`.

    The comparison is unsigned. Negative divisors have the same multiples
    as their positive magnitude; signed dividends need the bias below.
    """

    inverse: int
    bias: int
    rotate: int
    limit: int


def divisibility_test(
    d: int, width: int, *, signed: bool, remainder: int = 0
) -> DivisibilityTest:
    """A modular inverse and range test for divisibility by nonzero `d`, or,
    unsigned, for a remainder of `0 <= remainder < d`.

    Write |d| = odd * 2^k. Multiplication by inverse(odd) maps each multiple
    d*q to 2^k*q modulo 2^width. Unsigned q ranges from zero to MAX/|d|.
    Signed q ranges from -floor(2^(width-1)/|d|) to
    floor((2^(width-1)-1)/|d|); adding the lower bound's magnitude times
    2^k moves that interval to zero. Rotation then divides aligned values
    by 2^k and moves any nonzero low bits above the valid quotient range.

    An unsigned remainder `r` is `x - r` divisible where `x >= r`: the bias
    subtracts `r * inverse`, and the quotients of `x - r` go up to
    `(MAX - r) / d`. Where `x < r`, `x - r` wraps to above `MAX - r`, so
    a multiple there has a quotient beyond that limit.
    """
    magnitude = abs(d)
    assert 1 < magnitude < 1 << width and not is_power_of_two(magnitude)
    rotate = (magnitude & -magnitude).bit_length() - 1
    inverse = pow(magnitude >> rotate, -1, 1 << width)
    if signed:
        assert remainder == 0
        low = (1 << (width - 1)) // magnitude
        high = ((1 << (width - 1)) - 1) // magnitude
        return DivisibilityTest(inverse, low << rotate, rotate, low + high)
    assert 0 <= remainder < magnitude
    mask = (1 << width) - 1
    return DivisibilityTest(
        inverse, -remainder * inverse & mask, rotate, (mask - remainder) // magnitude
    )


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
    x >>= plan.pre_shift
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


def evaluate_exact(x: int, plan: ExactDivision, width: int, *, signed: bool) -> int:
    """The quotient the sequence of `plan` computes for `x`, which the divisor
    divides, as a signed or unsigned `width`-bit number."""
    shifted = (_signed(x, width) if signed else _unsigned(x, width)) >> plan.shift
    quotient = _unsigned(shifted * plan.inverse, width)
    return _signed(quotient, width) if signed else quotient
