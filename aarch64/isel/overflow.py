"""`llvm.{s,u}{add,sub,mul}.with.overflow` for AArch64, before legalization.

Of 32 or 64 bits, the result becomes the plain `add`, `sub` or `mul`, and
the overflow bit a builtin of its own, `aarch64.overflow.<kind>`, with the
same operands and an i1 result (`OVERFLOW_BIT`). Selection makes that bit
NZCV at its reader, as compares are made (aarch64/isel/conditions.py), and
reuse_aarch64_flags() lets the ADDS or SUBS of the bit set the result too,
as llc's single ADDS does. Narrower and odd widths compute in a wider
integer, and those of 65 to 128 bits in i128 limbs (isel/overflow.py).
"""

from __future__ import annotations

from ir.ir import Block, Operation, OpOperand, Value
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import callee_name
from isel.generic_build import build_iconst, build_value, function_of
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_BuiltinCall,
    I_ICmp,
    I_Mul,
    I_Or,
    I_SExt,
    I_Trunc,
    I_ZExt,
    IndicesProperties,
)
from isel.overflow import (
    OVERFLOW_OPERATIONS,
    OVERFLOW_PREFIXES,
    expand_wide_overflow,
    overflow_extracts,
    replace_extracts,
    widened_overflow,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, StructType

# The callee of an overflow bit; its kind follows, as in `aarch64.overflow.sadd`.
OVERFLOW_BIT = "aarch64.overflow."

# ADDS, SUBS and the products checked by UMULH, SMULH, UMULL or SMULL.
_WIDTHS = {"add": (32, 64), "sub": (32, 64), "smul": (32, 64), "umul": (32, 64)}


def _parts(operation: Operation) -> tuple[str, IntegerType] | None:
    """The kind and the integer type of an overflow intrinsic."""
    kind = callee_name(operation).removeprefix("llvm.").split(".")[0]
    pair = g.call_properties(operation).function_type.return_type
    if (
        kind[1:] not in OVERFLOW_OPERATIONS
        or not isinstance(pair, StructType)
        or len(pair.contained_types) != 2
        or not isinstance(typ := pair.contained_types[0], IntegerType)
    ):
        return None
    return kind, typ


def _wide_overflow(_ctx: RewriteContext, operation: Operation) -> bool:
    parts = _parts(operation)
    if parts is None or not 64 < parts[1].bits <= 128:
        return False
    return expand_wide_overflow(operation, *parts)


def _widen_overflow(_ctx: RewriteContext, operation: Operation) -> bool:
    parts = _parts(operation)
    if parts is None or parts[1].bits > 64:
        return False
    extracts = overflow_extracts(operation)
    if extracts is None:
        return False
    widened = widened_overflow(operation, _WIDTHS, (32, 64))
    if widened is None:
        return False
    replace_extracts(operation, extracts, widened)
    return True


def _long_product(
    block: Block, kind: str, first: Value, second: Value
) -> tuple[Value, Value]:
    """A 32-bit product and its overflow bit from the 64-bit product, which
    SMULL or UMULL computes: the low half is the result, and it overflowed
    if extending that low half does not give the whole, or, unsigned, if
    the high half is not zero (TST)."""
    signed = kind == "smul"
    extend = I_SExt if signed else I_ZExt
    wide, word, flag = IntegerType(64), IntegerType(32), IntegerType(1)
    factors = [
        build_value(block, extend, wide, (value,), CastProperties())
        for value in (first, second)
    ]
    product = build_value(block, I_Mul, wide, factors, BinOpProperties())
    low = build_value(block, I_Trunc, word, (product,), CastProperties())
    if signed:
        whole = build_value(block, I_SExt, wide, (low,), CastProperties())
    else:
        mask = build_iconst(function_of(block), wide, -(1 << 32))
        product = build_value(block, I_And, wide, (product, mask), BinOpProperties())
        whole = build_iconst(function_of(block), wide, 0)
    overflow = build_value(
        block,
        I_ICmp,
        flag,
        (product, whole),
        CompareProperties(pred=Predicate.NE),
    )
    return low, overflow


def _flag_bit(block: Block, kind: str, first: Value, second: Value) -> Value:
    flag = IntegerType(1)
    typ = g.value_type(first)
    return build_value(
        block,
        I_BuiltinCall,
        flag,
        (first, second),
        BuiltinCallProperties(
            callee_name=OVERFLOW_BIT + kind,
            function_type=FunctionType(flag, (typ, typ), False),
            num_arguments=2,
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )


def _native_overflow(_ctx: RewriteContext, operation: Operation) -> bool:
    """The result as plain arithmetic, the overflow bit as `OVERFLOW_BIT`;
    only where `extractvalue` reads the pair."""
    parts = _parts(operation)
    if parts is None or parts[1].bits not in (32, 64):
        return False
    kind, typ = parts
    extracts = overflow_extracts(operation)
    if extracts is None:
        return False
    block = operation.block
    first, second = g.call_arguments(operation)
    if kind in ("smul", "umul") and typ.bits == 32:
        replace_extracts(operation, extracts, _long_product(block, kind, first, second))
        return True
    for extract in extracts:
        (index,) = extract.props(IndicesProperties).indices
        if index == 0:
            value = build_value(
                block,
                OVERFLOW_OPERATIONS[kind[1:]],
                typ,
                (first, second),
                BinOpProperties(),
            )
        else:
            value = _flag_bit(block, kind, first, second)
        replace_pure(extract, value)
    # Nothing reads the pair any more.
    replace_pure(operation, first)
    return True


# Which side of an unsigned compare of a sum with one of its addends is
# the sum, and whether the compare holds where the sum carried.
_CARRY_PREDICATES = {
    Predicate.ULT: (0, True),
    Predicate.UGE: (0, False),
    Predicate.UGT: (1, True),
    Predicate.ULE: (1, False),
}


def _carry_compare(_ctx: RewriteContext, operation: Operation) -> bool:
    """`s = a + b` compared unsigned with `a` or `b` in its block as the
    carry of the sum, `uadd` or its inverse `uaddnc`: the ADDS that
    computes `s` sets it, as llc. A difference and the compare of its
    operands share SUBS already (reuse_aarch64_flags())."""
    pred = operation.props(CompareProperties).pred
    lhs, rhs = g.data_inputs(operation)
    typ = g.value_type(lhs)
    if not isinstance(typ, IntegerType) or typ.bits not in (32, 64):
        return False
    block = operation.block
    # A compare joined with others is the first of a CCMP chain, which an
    # overflow bit cannot head without CSET and TST.
    if any(
        isinstance(use, OpOperand) and use.owner.name in (I_And, I_Or)
        for use in operation.results[0].uses
    ):
        return False
    if pred in _CARRY_PREDICATES:
        side, carry = _CARRY_PREDICATES[pred]
        total, addend = (lhs, rhs) if side == 0 else (rhs, lhs)
        if g.matches(total, I_Add) and g.operation(total).block is block:
            first, second = g.data_inputs(g.operation(total))
            constant = g.int_constant(first) is not None
            if (addend is first or addend is second) and not (
                constant or g.int_constant(second) is not None
            ):
                kind = "uadd" if carry else "uaddnc"
                replace_pure(operation, _flag_bit(block, kind, first, second))
                return True
    return False


# In this order: the first that applies rewrites the intrinsic, and what the
# widening builds for a 64-bit product comes back to the native rule.
OVERFLOW_REWRITES = (
    RewriteRule(_wide_overflow, callee_prefixes=OVERFLOW_PREFIXES),
    RewriteRule(_widen_overflow, callee_prefixes=OVERFLOW_PREFIXES),
    RewriteRule(_native_overflow, callee_prefixes=OVERFLOW_PREFIXES),
    RewriteRule(_carry_compare, operations=(I_ICmp,)),
)
