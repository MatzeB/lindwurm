"""Bit-exact floating point encodings for the LLVM floating point types.

A `ConstantFP` stores the encoding of its value in its own type's format, so
nothing is lost to the host's `float`: that would neither hold an `fp128` nor
keep a NaN payload. The functions here convert between those encodings, exact
rationals and the literal spellings of the textual IR.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from enum import Enum, auto
from fractions import Fraction

from .types import (
    Type,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_ppc_fp128,
    typ_x86_fp80,
)


@dataclass(frozen=True, slots=True)
class FloatFormat:
    name: str
    exponent_bits: int
    #: Significand bits, counting the integer bit whether it is stored or not.
    precision: int
    #: x87 extended precision stores the integer bit; IEEE formats imply it.
    explicit_integer_bit: bool = False

    @property
    def bits(self) -> int:
        stored = self.precision if self.explicit_integer_bit else self.precision - 1
        return 1 + self.exponent_bits + stored

    @property
    def bias(self) -> int:
        return (1 << (self.exponent_bits - 1)) - 1

    @property
    def fraction_bits(self) -> int:
        return self.precision - 1

    @property
    def significand_field_bits(self) -> int:
        return self.bits - 1 - self.exponent_bits

    @property
    def max_biased_exponent(self) -> int:
        return (1 << self.exponent_bits) - 1


HALF = FloatFormat("half", 5, 11)
BFLOAT = FloatFormat("bfloat", 8, 8)
SINGLE = FloatFormat("float", 8, 24)
DOUBLE = FloatFormat("double", 11, 53)
X87_EXTENDED = FloatFormat("x86_fp80", 15, 64, explicit_integer_bit=True)
QUAD = FloatFormat("fp128", 15, 113)

# `ppc_fp128` is a pair of doubles rather than one of these formats. Only its
# bit pattern is kept; see `PPC_DOUBLE_DOUBLE_BITS`.
FORMATS: dict[Type, FloatFormat] = {
    typ_half: HALF,
    typ_bfloat: BFLOAT,
    typ_float: SINGLE,
    typ_double: DOUBLE,
    typ_x86_fp80: X87_EXTENDED,
    typ_fp128: QUAD,
}
PPC_DOUBLE_DOUBLE_BITS = 128


def float_type_bits(type: Type) -> int:
    if type is typ_ppc_fp128:
        return PPC_DOUBLE_DOUBLE_BITS
    return FORMATS[type].bits


class FloatClass(Enum):
    FINITE = auto()
    INFINITY = auto()
    NAN = auto()


@dataclass(frozen=True, slots=True)
class FloatValue:
    """What an encoding stands for. `magnitude` is exact for a finite value;
    `payload` and `signaling` describe a NaN."""

    float_class: FloatClass
    negative: bool
    magnitude: Fraction = Fraction(0)
    payload: int = 0
    signaling: bool = False


def _pack(fmt: FloatFormat, negative: bool, biased_exponent: int, field: int) -> int:
    field_bits = fmt.significand_field_bits
    assert 0 <= field < (1 << field_bits)
    return (int(negative) << (fmt.bits - 1)) | (biased_exponent << field_bits) | field


def encode_infinity(fmt: FloatFormat, negative: bool) -> int:
    field = 1 << fmt.fraction_bits if fmt.explicit_integer_bit else 0
    return _pack(fmt, negative, fmt.max_biased_exponent, field)


def encode_nan(fmt: FloatFormat, negative: bool, payload: int, signaling: bool) -> int:
    """A NaN carrying `payload` in the fraction bits below the quiet bit."""
    quiet_bit = 1 << (fmt.fraction_bits - 1)
    fraction = payload & (quiet_bit - 1)
    if signaling:
        if fraction == 0:
            # All zero fraction bits would read as infinity.
            fraction = quiet_bit >> 1
    else:
        fraction |= quiet_bit
    if fmt.explicit_integer_bit:
        fraction |= 1 << fmt.fraction_bits
    return _pack(fmt, negative, fmt.max_biased_exponent, fraction)


def _round_half_even(value: Fraction) -> int:
    floor = value.numerator // value.denominator
    remainder = value - floor
    if remainder > Fraction(1, 2) or (remainder == Fraction(1, 2) and floor & 1):
        return floor + 1
    return floor


def encode(fmt: FloatFormat, negative: bool, magnitude: Fraction) -> tuple[int, bool]:
    """Encode a finite value, rounding to nearest even.

    Returns the encoding and whether it is exact. A value too large for the
    format becomes infinity and one too small zero, both inexact.
    """
    assert magnitude >= 0
    if magnitude == 0:
        return _pack(fmt, negative, 0, 0), True

    precision = fmt.precision
    min_exponent = 1 - fmt.bias
    # The exponent e with 2**e <= magnitude < 2**(e+1).
    exponent = magnitude.numerator.bit_length() - magnitude.denominator.bit_length()
    if Fraction(2) ** exponent > magnitude:
        exponent -= 1
    exponent = max(exponent, min_exponent)

    scaled = magnitude / Fraction(2) ** (exponent - (precision - 1))
    significand = _round_half_even(scaled)
    exact = significand == scaled
    if significand == 1 << precision:
        significand >>= 1
        exponent += 1
    if exponent > fmt.bias:
        return encode_infinity(fmt, negative), False

    if significand < 1 << (precision - 1):
        biased_exponent = 0  # Subnormal, or rounded all the way down to zero.
    else:
        biased_exponent = exponent + fmt.bias
    if not fmt.explicit_integer_bit:
        significand &= (1 << (precision - 1)) - 1
    return _pack(fmt, negative, biased_exponent, significand), exact


def decode(fmt: FloatFormat, bits: int) -> FloatValue:
    assert 0 <= bits < (1 << fmt.bits)
    field_bits = fmt.significand_field_bits
    negative = bool(bits >> (fmt.bits - 1))
    biased_exponent = (bits >> field_bits) & fmt.max_biased_exponent
    field = bits & ((1 << field_bits) - 1)
    fraction = field & ((1 << fmt.fraction_bits) - 1)

    if biased_exponent == fmt.max_biased_exponent:
        if fraction == 0:
            return FloatValue(FloatClass.INFINITY, negative)
        quiet_bit = 1 << (fmt.fraction_bits - 1)
        return FloatValue(
            FloatClass.NAN,
            negative,
            payload=fraction & (quiet_bit - 1),
            signaling=not fraction & quiet_bit,
        )

    if fmt.explicit_integer_bit:
        significand = field
        exponent = max(biased_exponent, 1) - fmt.bias
    elif biased_exponent == 0:
        significand = fraction
        exponent = 1 - fmt.bias
    else:
        significand = fraction | (1 << fmt.fraction_bits)
        exponent = biased_exponent - fmt.bias
    magnitude = Fraction(significand) * Fraction(2) ** (exponent - fmt.fraction_bits)
    return FloatValue(FloatClass.FINITE, negative, magnitude)


def convert(bits: int, source: FloatFormat, target: FloatFormat) -> tuple[int, bool]:
    """Re-encode `bits` in `target`. Returns the encoding and whether the value
    survived unchanged."""
    if source is target:
        return bits, True
    value = decode(source, bits)
    if value.float_class is FloatClass.INFINITY:
        return encode_infinity(target, value.negative), True
    if value.float_class is FloatClass.NAN:
        # The payload keeps its distance from the quiet bit, as hardware does;
        # as for LLVM's APFloat, the NaN changes if payload bits are lost.
        shift = (target.fraction_bits - 1) - (source.fraction_bits - 1)
        if shift >= 0:
            payload, exact = value.payload << shift, True
        else:
            payload = value.payload >> -shift
            exact = value.payload & ((1 << -shift) - 1) == 0
        return encode_nan(target, value.negative, payload, value.signaling), exact
    return encode(target, value.negative, value.magnitude)


_DECIMAL = re.compile(r"[-+]?[0-9]+\.[0-9]*(?:[eE][-+]?[0-9]+)?")
_HEX = re.compile(r"[-+]?0x([0-9a-fA-F]+)\.([0-9a-fA-F]*)[pP]([-+]?[0-9]+)")
_NAN = re.compile(r"[-+]?(s?)nan\(0x([0-9a-fA-F]+)\)")


class FloatLiteralError(Exception):
    pass


def _parse_literal_value(text: str) -> FloatValue:
    """What a `FloatLiteral` token says, before any format limits it."""
    negative = text.startswith("-")
    unsigned = text.lstrip("+-")
    if unsigned == "inf":
        return FloatValue(FloatClass.INFINITY, negative)
    if unsigned == "qnan":
        return FloatValue(FloatClass.NAN, negative)
    if (match := _NAN.fullmatch(text)) is not None:
        return FloatValue(
            FloatClass.NAN,
            negative,
            payload=int(match.group(2), 16),
            signaling=match.group(1) == "s",
        )

    if (match := _HEX.fullmatch(text)) is not None:
        integer_digits, fraction_digits, exponent = match.groups()
        mantissa = Fraction(int(integer_digits + fraction_digits, 16))
        mantissa /= Fraction(16) ** len(fraction_digits)
        magnitude = mantissa * Fraction(2) ** int(exponent)
    elif _DECIMAL.fullmatch(text) is not None:
        magnitude = Fraction(unsigned)
    else:
        raise FloatLiteralError(f"malformed floating-point literal '{text}'")
    return FloatValue(FloatClass.FINITE, negative, magnitude)


def _encode_value(fmt: FloatFormat, value: FloatValue) -> int:
    if value.float_class is FloatClass.INFINITY:
        return encode_infinity(fmt, value.negative)
    if value.float_class is FloatClass.NAN:
        return encode_nan(fmt, value.negative, value.payload, value.signaling)

    bits, _exact = encode(fmt, value.negative, value.magnitude)
    encoded = decode(fmt, bits)
    if encoded.float_class is FloatClass.INFINITY:
        raise FloatLiteralError("floating-point constant overflowed type")
    if value.magnitude != 0 and encoded.magnitude == 0:
        raise FloatLiteralError("floating-point constant underflowed type")
    return bits


def parse_float_literal(fmt: FloatFormat, text: str) -> int:
    """Encode a `FloatLiteral` token: decimal, C style hexadecimal, `inf`,
    `qnan` or `nan(0x...)`, each with an optional sign."""
    return _encode_value(fmt, _parse_literal_value(text))


def parse_double_double_literal(text: str) -> int:
    """Encode a `FloatLiteral` token as a `ppc_fp128`: the nearest double in
    the low 64 bits, and in the high ones the double nearest to what that
    leaves over."""
    value = _parse_literal_value(text)
    high_bits = _encode_value(DOUBLE, value)
    if value.float_class is not FloatClass.FINITE:
        return high_bits
    high = decode(DOUBLE, high_bits)
    sign = -1 if value.negative else 1
    rest = sign * (value.magnitude - high.magnitude)
    low_bits, _exact = encode(DOUBLE, rest < 0, abs(rest))
    return high_bits | (low_bits << 64)


def format_float_literal(type: Type, bits: int) -> str:
    """Spell an encoding the way every LLVM version reads it back.

    `half`, `bfloat`, `float` and `double` print in decimal when six digits
    reproduce the value exactly, and as the bits of the equivalent double
    otherwise. The wider types always print their own bits, behind the prefix
    naming the type.

    "Exactly" means as a double, whatever the type: released LLVM versions read
    a decimal literal as a double and refuse to narrow it if that loses
    anything, so `float 1.000000e-01` is an error there although it names the
    float nearest to a tenth. A decimal that is exact as a double reads the
    same under both rules.
    """
    if type is typ_x86_fp80:
        return f"0xK{bits:020X}"
    if type is typ_fp128 or type is typ_ppc_fp128:
        # Low 64 bits first.
        low, high = bits & ((1 << 64) - 1), bits >> 64
        prefix = "0xL" if type is typ_fp128 else "0xM"
        return f"{prefix}{low:016X}{high:016X}"

    fmt = FORMATS[type]
    # Exact: every one of these formats fits a double.
    double_bits, exact = convert(bits, fmt, DOUBLE)
    assert exact
    value = decode(fmt, bits)
    if value.float_class is FloatClass.FINITE:
        decimal = f"{float(value.magnitude):.6e}"
        if value.negative:
            decimal = f"-{decimal}"
        try:
            if parse_float_literal(DOUBLE, decimal) == double_bits:
                return decimal
        except FloatLiteralError:
            pass
    return f"0x{double_bits:016X}"


def with_hex_point(text: str) -> str:
    """`0x1p+3` as `0x1.p+3`: C allows a hexadecimal literal without a
    point, which `parse_float_literal()` requires."""
    return re.sub(r"^([-+]?0x[0-9a-fA-F]+)([pP])", r"\1.\2", text)


def _hex_magnitude(magnitude: Fraction) -> str:
    """A positive dyadic rational as `0x1.<hex digits>p<exponent>`."""
    if magnitude == 0:
        return "0x0p+0"
    exponent = magnitude.numerator.bit_length() - magnitude.denominator.bit_length()
    if magnitude < Fraction(2) ** exponent:
        exponent -= 1
    fraction = magnitude / Fraction(2) ** exponent - 1
    digits = ""
    while fraction:
        fraction *= 16
        digit = int(fraction)
        digits += "0123456789abcdef"[digit]
        fraction -= digit
    point = f".{digits}" if digits else ""
    return f"0x1{point}p{exponent:+d}"


def format_value_literal(fmt: FloatFormat, bits: int) -> str | None:
    """Spell an encoding as its value: C style hexadecimal such as `0x1.8p+3`
    or `-0x1p-1074`, `inf`, `qnan`, `nan(0x...)` or `snan(0x...)`.

    None when no value spells it, which is the case for the non-canonical
    `x86_fp80` encodings: the spelling has to encode back to `bits`.
    """
    value = decode(fmt, bits)
    sign = "-" if value.negative else ""
    if value.float_class is FloatClass.INFINITY:
        text = f"{sign}inf"
    elif value.float_class is FloatClass.NAN:
        if not value.signaling and value.payload == 0:
            text = f"{sign}qnan"
        else:
            kind = "snan" if value.signaling else "nan"
            text = f"{sign}{kind}(0x{value.payload:x})"
    else:
        text = sign + _hex_magnitude(value.magnitude)
    try:
        if parse_float_literal(fmt, with_hex_point(text)) == bits:
            return text
    except FloatLiteralError:
        pass
    return None
