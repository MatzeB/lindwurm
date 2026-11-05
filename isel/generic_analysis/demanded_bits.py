"""Which low bits of an integer value its users can tell apart.

`demanded_low_bits()` follows a value's users in generic MIR through
arithmetic and logic whose low result bits depend on the low operand bits
alone, up to a mask, a truncation or a constant shift that bounds the input
bits, as a narrow form of LLVM's SimplifyDemandedBits. Rewrites use it
to choose cheaper operations that agree on those bits: a multiplication by
255 of which only 8 bits are read is one by -1 (`signed_low_bits()`).
"""

from __future__ import annotations

from ir.ir import OpOperand, Value
from llvm_ir.types import IntegerType

from .. import generic_ops as ops
from .. import matchers as g
from ..generic_ops import LegalizedScalarType

# How far demanded_low_bits() follows a value's users.
DEMAND_DEPTH = 4

# Operations whose low result bits depend on the low bits of their operands
# alone.
LOW_BITS_OPERATIONS = frozenset(
    (ops.I_Add, ops.I_Sub, ops.I_Mul, ops.I_And, ops.I_Or, ops.I_Xor)
)


def value_bits(value: Value) -> int:
    """Logical integer width, or the legalized carrier width for pointers."""
    source_type = g.value_type(value)
    if isinstance(source_type, IntegerType):
        return source_type.bits
    if isinstance(value.type, LegalizedScalarType):
        return value.type.carrier_bits
    raise ValueError("Expected an integer or legalized scalar value")


def _constant(value: Value) -> int | None:
    # Any value does for undef and poison.
    return 0 if g.is_undef_or_poison(value) else g.int_constant(value)


def demanded_low_bits(value: Value, depth: int = DEMAND_DEPTH) -> int:
    """How many low bits of integer `value` its users can tell apart, at
    most its width. Any user but those of the module docstring reads all."""
    width = value_bits(value)
    demanded = 0
    for use in value.uses:
        if depth == 0 or not isinstance(use, OpOperand):
            return width
        user = use.owner
        name = user.name
        if (
            isinstance(user.properties, (ops.BinOpProperties, ops.CastProperties))
            and user.properties.flags
        ):
            # Poison promises can observe discarded bits: trunc nsw observes
            # sign-extension bits and sub nuw observes unsigned underflow.
            return width
        if name is ops.I_Trunc:
            read = value_bits(user.results[0])
        elif name in LOW_BITS_OPERATIONS:
            read = demanded_low_bits(user.results[0], depth - 1)
            if name is ops.I_And:
                first, second = g.data_inputs(user)
                mask = _constant(second if first is value else first)
                if mask is not None:
                    read = min(read, (mask & ((1 << width) - 1)).bit_length())
        elif name in (ops.I_Shl, ops.I_LShr) and use.number == 0:
            count = _constant(g.data_inputs(user)[1])
            if count is None or not 0 <= count < width:
                return width
            output = demanded_low_bits(user.results[0], depth - 1)
            read = (
                max(0, output - count)
                if name is ops.I_Shl
                else min(width, output + count)
            )
        else:
            return width
        demanded = max(demanded, read)
        if demanded >= width:
            return width
    return demanded


def signed_low_bits(constant: int, bits: int) -> int:
    """`constant` as a signed number of `bits` bits: what a multiplication
    by it does to the low `bits` bits of a product. 255 is -1 in 8 bits."""
    constant &= (1 << bits) - 1
    return constant - (1 << bits) if constant >= 1 << (bits - 1) else constant
