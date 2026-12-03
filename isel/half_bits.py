"""`half` and `bfloat` in and out of `float`, computed on their bits in
generic MIR, for operations on 16-bit floating-point values of a target
that has no arithmetic of them: the operation is done in `float` and
rounded back, as LLVM promotes them. For `fadd`, `fsub`, the minimums and
the maximums this is exact, as `float` has more than twice the precision
plus two bits of either type, so rounding twice gives the result of
rounding once.

    %f = to_float(%bits)            ; i16 -> float
    %sum = fadd float %f, %g
    %back = from_float(%sum)        ; float -> i16, to nearest, ties to even

`bfloat` is the upper half of a `float`: it is widened by a shift and
narrowed by rounding the lower half away; a NaN keeps its sign and upper
payload and is made quiet. `half` follows Fabian Giesen's conversions
(`half_to_float_fast5`, `float_to_half_fast3_rtne`): normal numbers move
their exponent, and subnormal ones go through a `float` addition or
subtraction of a power of two, which shifts the mantissa and rounds it.
A `half` NaN made from a `float` is the quiet 0x7e00 with the sign.
"""

from __future__ import annotations

from ir.ir import Block, Value
from isel.generic_build import build_fconst, build_iconst, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    CastProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_BitCast,
    I_FAdd,
    I_FSub,
    I_ICmp,
    I_LShr,
    I_Or,
    I_Select,
    I_Shl,
    I_Sub,
    I_Trunc,
    I_ZExt,
    SelectProperties,
)
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, Type, typ_bfloat, typ_float, typ_half, typ_i1
from mir.mioperation import MIOperationName

_I16 = IntegerType(16)
_I32 = IntegerType(32)
# The 16-bit floating-point types this module converts.
HALF_TYPES: frozenset[Type] = frozenset((typ_half, typ_bfloat))


def _binary(
    block: Block, name: MIOperationName, typ: Type, a: Value, b: Value
) -> Value:
    return build_value(block, name, typ, (a, b), BinOpProperties())


def _constant(block: Block, value: int) -> Value:
    return build_iconst(
        function_of(block), _I32, value - (1 << 32) if value >> 31 else value
    )


def _cast(block: Block, name: MIOperationName, typ: Type, value: Value) -> Value:
    return build_value(block, name, typ, (value,), CastProperties())


def _compare(block: Block, predicate: Predicate, a: Value, b: Value) -> Value:
    return build_value(block, I_ICmp, typ_i1, (a, b), CompareProperties(pred=predicate))


def _select(block: Block, condition: Value, a: Value, b: Value) -> Value:
    return build_value(block, I_Select, _I32, (condition, a, b), SelectProperties())


def _float_of(block: Block, bits: Value) -> Value:
    return _cast(block, I_BitCast, typ_float, bits)


def _bits_of(block: Block, value: Value) -> Value:
    return _cast(block, I_BitCast, _I32, value)


def _float_constant(block: Block, bits: int) -> Value:
    return build_fconst(function_of(block), typ_float, bits)


def to_float(block: Block, typ: Type, bits: Value) -> Value:
    """The `float` of the `half` or `bfloat` whose i16 bits are `bits`."""
    wide = _cast(block, I_ZExt, _I32, bits)
    if typ is typ_bfloat:
        return _float_of(block, _binary(block, I_Shl, _I32, wide, _constant(block, 16)))
    assert typ is typ_half
    # Exponent and mantissa in place: the exponent bias moves from 15 to 127.
    magnitude = _binary(
        block,
        I_Shl,
        _I32,
        _binary(block, I_And, _I32, wide, _constant(block, 0x7FFF)),
        _constant(block, 13),
    )
    exponent = _binary(block, I_And, _I32, magnitude, _constant(block, 0x0F800000))
    rebiased = _binary(block, I_Add, _I32, magnitude, _constant(block, 112 << 23))
    # Infinity and NaN: the largest exponent of `float`.
    special = _binary(block, I_Add, _I32, rebiased, _constant(block, 112 << 23))
    # Zero and subnormals: 2^-14 * (1 + m / 1024) - 2^-14 = m * 2^-24.
    shifted = _float_of(
        block, _binary(block, I_Add, _I32, rebiased, _constant(block, 1 << 23))
    )
    renormalized = _bits_of(
        block,
        _binary(block, I_FSub, typ_float, shifted, _float_constant(block, 113 << 23)),
    )
    result = _select(
        block,
        _compare(block, Predicate.EQ, exponent, _constant(block, 0x0F800000)),
        special,
        rebiased,
    )
    result = _select(
        block,
        _compare(block, Predicate.EQ, exponent, _constant(block, 0)),
        renormalized,
        result,
    )
    sign = _binary(
        block,
        I_Shl,
        _I32,
        _binary(block, I_And, _I32, wide, _constant(block, 0x8000)),
        _constant(block, 16),
    )
    return _float_of(block, _binary(block, I_Or, _I32, result, sign))


def from_float(block: Block, typ: Type, value: Value) -> Value:
    """The i16 bits of the `half` or `bfloat` nearest to the `float`
    `value`, ties to even."""
    bits = _bits_of(block, value)
    if typ is typ_bfloat:
        magnitude = _binary(block, I_And, _I32, bits, _constant(block, 0x7FFFFFFF))
        nan = _compare(block, Predicate.UGT, magnitude, _constant(block, 0x7F800000))
        upper = _binary(block, I_LShr, _I32, bits, _constant(block, 16))
        odd = _binary(block, I_And, _I32, upper, _constant(block, 1))
        rounded = _binary(
            block,
            I_LShr,
            _I32,
            _binary(
                block,
                I_Add,
                _I32,
                _binary(block, I_Add, _I32, bits, _constant(block, 0x7FFF)),
                odd,
            ),
            _constant(block, 16),
        )
        quiet = _binary(block, I_Or, _I32, upper, _constant(block, 0x40))
        return _cast(block, I_Trunc, _I16, _select(block, nan, quiet, rounded))
    assert typ is typ_half
    sign = _binary(block, I_And, _I32, bits, _constant(block, 0x80000000))
    magnitude = _binary(block, I_And, _I32, bits, _constant(block, 0x7FFFFFFF))
    # Beyond the largest half: infinity, or the quiet NaN.
    nan = _compare(block, Predicate.UGT, magnitude, _constant(block, 0x7F800000))
    special = _select(block, nan, _constant(block, 0x7E00), _constant(block, 0x7C00))
    overflows = _compare(block, Predicate.UGE, magnitude, _constant(block, 143 << 23))
    # Below the smallest normal half: adding 0.5 shifts the mantissa into
    # the low bits and rounds it.
    small = _compare(block, Predicate.ULT, magnitude, _constant(block, 113 << 23))
    sum_ = _binary(
        block,
        I_FAdd,
        typ_float,
        _float_of(block, magnitude),
        _float_constant(block, 126 << 23),
    )
    subnormal = _binary(
        block, I_Sub, _I32, _bits_of(block, sum_), _constant(block, 126 << 23)
    )
    # Normal: rebias the exponent, round the 13 dropped bits to even.
    odd = _binary(
        block,
        I_And,
        _I32,
        _binary(block, I_LShr, _I32, magnitude, _constant(block, 13)),
        _constant(block, 1),
    )
    biased = _binary(
        block,
        I_Add,
        _I32,
        magnitude,
        _constant(block, ((15 - 127) << 23) + 0xFFF & 0xFFFFFFFF),
    )
    normal = _binary(
        block,
        I_LShr,
        _I32,
        _binary(block, I_Add, _I32, biased, odd),
        _constant(block, 13),
    )
    result = _select(block, small, subnormal, normal)
    result = _select(block, overflows, special, result)
    result = _binary(
        block,
        I_Or,
        _I32,
        result,
        _binary(block, I_LShr, _I32, sign, _constant(block, 16)),
    )
    return _cast(block, I_Trunc, _I16, result)
