"""The encoder is checked against the host's IEEE arithmetic where the host has
the format, and against known bit patterns where it does not."""

from __future__ import annotations

import math
import random
import struct
from fractions import Fraction

import pytest

from llvm_ir.float_format import (
    BFLOAT,
    DOUBLE,
    HALF,
    QUAD,
    SINGLE,
    X87_EXTENDED,
    FloatClass,
    FloatFormat,
    FloatLiteralError,
    convert,
    decode,
    encode,
    format_float_literal,
    parse_double_double_literal,
    parse_float_literal,
)
from llvm_ir.types import (
    Type,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_ppc_fp128,
    typ_x86_fp80,
)


def _double_bits(value: float) -> int:
    return int.from_bytes(struct.pack("<d", value), "little")


def _host_bits(code: str, value: float) -> int | None:
    try:
        return int.from_bytes(struct.pack(code, value), "little")
    except OverflowError:
        return None


def test_conversion_rounds_like_the_host() -> None:
    rng = random.Random(1)  # noqa: S311
    for _ in range(5000):
        bits = rng.getrandbits(64)
        value = struct.unpack("<d", bits.to_bytes(8, "little"))[0]
        if math.isnan(value) or math.isinf(value):
            continue
        decoded = decode(DOUBLE, bits)
        assert encode(DOUBLE, decoded.negative, decoded.magnitude) == (bits, True)
        assert parse_float_literal(DOUBLE, f"{value:.17e}") == bits
        for fmt, code in ((SINGLE, "<f"), (HALF, "<e")):
            expected = _host_bits(code, value)
            if expected is not None:
                assert convert(bits, DOUBLE, fmt)[0] == expected


@pytest.mark.parametrize(
    "fmt, text, bits",
    [
        (HALF, "1.0", 0x3C00),
        (HALF, "65504.0", 0x7BFF),
        (HALF, "0.00000005960464477539", 0x0001),  # Smallest subnormal.
        (BFLOAT, "1.0", 0x3F80),
        (SINGLE, "-0.0", 0x80000000),
        (SINGLE, "0x1.8p+1", 0x40400000),
        (DOUBLE, "+inf", 0x7FF0000000000000),
        (DOUBLE, "-inf", 0xFFF0000000000000),
        (DOUBLE, "+qnan", 0x7FF8000000000000),
        (DOUBLE, "-nan(0xDEAD)", 0xFFF800000000DEAD),
        (SINGLE, "+snan(0x1)", 0x7F800001),
        (SINGLE, "+snan(0x0)", 0x7FA00000),  # Must not collapse into infinity.
        (X87_EXTENDED, "1.0", 0x3FFF8000000000000000),
        (X87_EXTENDED, "+inf", 0x7FFF8000000000000000),
        (QUAD, "2.0", 0x40000000000000000000000000000000),
        (QUAD, "0.1", 0x3FFB999999999999999999999999999A),
    ],
)
def test_literals(fmt: FloatFormat, text: str, bits: int) -> None:
    assert parse_float_literal(fmt, text) == bits


def test_ties_round_to_even() -> None:
    # Halfway between two halves: 2049 has the odd neighbour 2050 above and the
    # even one 2048 below.
    assert encode(HALF, False, Fraction(2049)) == (
        encode(HALF, False, Fraction(2048))[0],
        False,
    )
    assert encode(HALF, False, Fraction(2051)) == (
        encode(HALF, False, Fraction(2052))[0],
        False,
    )


def test_x87_keeps_its_integer_bit() -> None:
    value = decode(X87_EXTENDED, 0x4000C90FDAA22168C235)
    assert value.float_class is FloatClass.FINITE
    assert float(value.magnitude) == math.pi
    assert encode(X87_EXTENDED, False, value.magnitude) == (
        0x4000C90FDAA22168C235,
        True,
    )


@pytest.mark.parametrize(
    "text, message",
    [("1.0e+100", "overflowed"), ("1.0e-100", "underflowed"), ("1.0.0", "malformed")],
)
def test_literals_that_do_not_fit(text: str, message: str) -> None:
    with pytest.raises(FloatLiteralError, match=message):
        parse_float_literal(SINGLE, text)


@pytest.mark.parametrize(
    "type, bits, text",
    [
        (typ_double, _double_bits(1.0), "1.000000e+00"),
        (typ_double, _double_bits(-2.5e10), "-2.500000e+10"),
        (typ_double, _double_bits(math.pi), "0x400921FB54442D18"),
        (typ_double, _double_bits(math.inf), "0x7FF0000000000000"),
        # A float prints as the double of the same value, in decimal only if
        # six digits give back that double: released LLVM versions read a
        # decimal as a double and refuse to narrow it inexactly.
        (typ_float, 0x3DCCCCCD, "0x3FB99999A0000000"),
        (typ_float, 0x3E800000, "2.500000e-01"),
        (typ_float, 0x7F800001, "0x7FF0000020000000"),
        (typ_half, 0x3C00, "1.000000e+00"),
        (typ_x86_fp80, 0x3FFF8000000000000000, "0xK3FFF8000000000000000"),
        # The low 64 bits come first.
        (typ_fp128, 0x4000 << 112, "0xL00000000000000004000000000000000"),
        (typ_ppc_fp128, 0x3FF0 << 48, "0xM3FF00000000000000000000000000000"),
    ],
)
def test_formatting(type: Type, bits: int, text: str) -> None:
    assert format_float_literal(type, bits) == text


@pytest.mark.parametrize(
    "text, bits",
    [
        ("1.0", 0x3FF0000000000000),
        ("-inf", 0xFFF0000000000000),
        # The nearest double is above a tenth, so the second one is negative.
        ("0.1", (0xBC5999999999999A << 64) | 0x3FB999999999999A),
    ],
)
def test_double_double_literals(text: str, bits: int) -> None:
    assert parse_double_double_literal(text) == bits
