"""Which low bits of an integer value its users can tell apart.

`demanded_low_bits()` follows a value's users in generic MIR through
arithmetic and logic whose low result bits depend on the low operand bits
alone, up to a mask, a truncation or a constant shift that bounds the input
bits, as a narrow form of LLVM's SimplifyDemandedBits. A byte swap or bit
reversal shifted right reads no more than the low bits the shift keeps. Rewrites use it
to choose cheaper operations that agree on those bits: a multiplication by
255 of which only 8 bits are read is one by -1 (`signed_low_bits()`).

A user with poison flags (`trunc nuw`, `add nsw`, `lshr exact`, `or
disjoint`) can observe the bits above: by default it reads them all. A
rewrite that passes a `flagged` list walks through such users as through
unflagged ones and receives them in the list; if it then changes the
value, it has to clear their flags with `drop_poison_flags()`, as LLVM's
SimplifyDemandedBits drops the poison-generating flags of the instructions
it simplifies through (combinespec: combine.demanded-bits.trunc,
combine.demanded-bits.add, combine.demanded-bits.sub and
combine.demanded-bits.low-operands).
"""

from __future__ import annotations

from collections.abc import Iterable

from ir.ir import Operation, OpOperand, Value
from llvm_ir.instructions import FLAG_DISJOINT, FLAG_EXACT, FLAG_NSW, FLAG_NUW
from llvm_ir.types import IntegerType

from .. import generic_ops as ops
from .. import matchers as g
from ..generic_ops import LegalizedScalarType

# How far demanded_low_bits() follows a value's users.
DEMAND_DEPTH = 4

# The integer flags that make a result poison where they do not hold.
POISON_FLAGS = FLAG_NSW | FLAG_NUW | FLAG_EXACT | FLAG_DISJOINT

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


def _reverses(operation: Operation) -> bool:
    """A scalar byte swap or bit reversal: the low bits of its result are
    the high bits of its operand."""
    if operation.name is ops.I_BSwap:
        return True
    return operation.name is ops.I_BuiltinCall and operation.props(
        ops.BuiltinCallProperties
    ).callee_name.startswith(("llvm.bswap.i", "llvm.bitreverse.i"))


def _discarded_low_bits(value: Value) -> int:
    """How many low bits of `value`, in whole bytes, every user shifts out
    to the right."""
    width = value_bits(value)
    discarded = width
    for use in value.uses:
        if (
            not isinstance(use, OpOperand)
            or use.number != 0
            or use.owner.name is not ops.I_LShr
            or use.owner.props(ops.BinOpProperties).flags & POISON_FLAGS
        ):
            return 0
        count = _constant(g.data_inputs(use.owner)[1])
        if count is None or not 0 <= count < width:
            return 0
        discarded = min(discarded, count & ~7)
    return discarded


def demanded_low_bits(
    value: Value, depth: int = DEMAND_DEPTH, flagged: list[Operation] | None = None
) -> int:
    """How many low bits of integer `value` its users can tell apart, at
    most its width. Any user but those of the module docstring reads all.

    Without `flagged`, a user with poison flags reads all bits too. With it,
    such users count by their operation alone and are appended to the
    list, which a rewrite that changes the bits above the result has to
    pass to `drop_poison_flags()`. Its contents mean nothing when the
    result is the full width."""
    width = value_bits(value)
    demanded = 0
    for use in value.uses:
        if depth == 0 or not isinstance(use, OpOperand):
            return width
        user = use.owner
        name = user.name
        if (
            isinstance(user.properties, (ops.BinOpProperties, ops.CastProperties))
            and user.properties.flags & POISON_FLAGS
        ):
            # Poison promises can observe discarded bits: trunc nsw observes
            # sign-extension bits and sub nuw observes unsigned underflow.
            if flagged is None:
                return width
            flagged.append(user)
        if name is ops.I_Trunc:
            read = value_bits(user.results[0])
        elif name in LOW_BITS_OPERATIONS:
            read = demanded_low_bits(user.results[0], depth - 1, flagged)
            if name is ops.I_And:
                first, second = g.data_inputs(user)
                mask = _constant(second if first is value else first)
                if mask is not None:
                    read = min(read, (mask & ((1 << width) - 1)).bit_length())
        elif name in (ops.I_Shl, ops.I_LShr) and use.number == 0:
            count = _constant(g.data_inputs(user)[1])
            if count is None or not 0 <= count < width:
                return width
            output = demanded_low_bits(user.results[0], depth - 1, flagged)
            read = (
                max(0, output - count)
                if name is ops.I_Shl
                else min(width, output + count)
            )
        elif _reverses(user):
            read = width - _discarded_low_bits(user.results[0])
        else:
            return width
        demanded = max(demanded, read)
        if demanded >= width:
            return width
    return demanded


def drop_poison_flags(users: Iterable[Operation]) -> None:
    """Clear the poison flags of the users `demanded_low_bits()` walked
    through: the value they read changes above the bits they pass on, and
    `trunc nuw` of `x - q * 255` rewritten to `x + q` would be poison."""
    for user in users:
        properties = user.properties
        assert isinstance(properties, (ops.BinOpProperties, ops.CastProperties))
        properties.flags &= ~POISON_FLAGS


def signed_low_bits(constant: int, bits: int) -> int:
    """`constant` as a signed number of `bits` bits: what a multiplication
    by it does to the low `bits` bits of a product. 255 is -1 in 8 bits."""
    constant &= (1 << bits) - 1
    return constant - (1 << bits) if constant >= 1 << (bits - 1) else constant
