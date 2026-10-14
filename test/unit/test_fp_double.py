"""Doubling by addition preserves IEEE encodings without fast-math flags."""

from __future__ import annotations

from fractions import Fraction

import pytest

from isel.generic_ops import I_FAdd, I_FMul
from isel.simplify.floating import fp_binary
from llvm_ir.float_format import (
    FORMATS,
    FloatFormat,
    encode,
    encode_infinity,
    encode_nan,
)


@pytest.mark.parametrize(
    "fmt", list(FORMATS.values()), ids=[fmt.name for fmt in FORMATS.values()]
)
def test_double_by_addition(fmt: FloatFormat) -> None:
    two, _ = encode(fmt, False, Fraction(2))
    infinity = encode_infinity(fmt, False)
    # Zero, subnormal boundaries, rounding/overflow boundaries, infinities,
    # and both kinds of NaN, including their signs and payloads.
    values = [
        0,
        1,
        (1 << fmt.fraction_bits) - 1,
        1 << fmt.significand_field_bits,
        ((fmt.max_biased_exponent - 1) << fmt.significand_field_bits)
        | ((1 << fmt.significand_field_bits) - 1),
        infinity,
        encode_nan(fmt, False, 17, signaling=False),
        encode_nan(fmt, False, 17, signaling=True),
    ]
    if fmt.explicit_integer_bit:
        # Canonical x87 normals store their integer bit explicitly.
        values[3] |= 1 << fmt.fraction_bits
    sign = 1 << (fmt.bits - 1)
    for bits in values + [bits | sign for bits in values]:
        assert fp_binary(I_FMul, fmt, bits, two) == fp_binary(I_FAdd, fmt, bits, bits)
