"""mul_div_mod.md: the rules of `mul`, `udiv`, `sdiv`, `urem` and `srem`.

The functions follow LLVM 23's simplifyMulInst, simplifyDiv, simplifyRem
and their shared simplifyDivRem and isDivZero, branch by branch. Whether a
comparison is true is asked of the `icmp` rules (`_icmp_true()`, LLVM's
isICmpTrue).
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import OperationName
from isel.generic_analysis.demanded_bits import signed_low_bits
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ops import (
    I_Add,
    I_And,
    I_ICmp,
    I_Mul,
    I_SDiv,
    I_SExt,
    I_Shl,
    I_SRem,
    I_UDiv,
    I_URem,
)
from llvm_ir.constants import PoisonValue
from llvm_ir.instructions import FLAG_EXACT, FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType

from .binary import (
    expand_commutative,
    fold_or_commute,
    is_known_negation,
    simplify_associative,
    thread_over_phi,
    thread_over_select,
)
from .conditions import dominating_equal
from .context import (
    IntLane,
    QueryProperties,
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    int_constant,
    int_lanes,
    is_all_ones,
    is_poison,
    is_zero,
    one,
    phi_block,
    producer,
    property_flags,
    query,
    same,
    scalar,
    splat,
    term_type,
    undef,
    zero,
)

_SIGNED = frozenset((I_SDiv, I_SRem))
_DIVISIONS = frozenset((I_UDiv, I_SDiv))


def _bits(typ: LLVMType) -> int:
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    return element.bits


def _exact_division_of(term: Term, divisor: Term) -> Term | None:
    """X if `term` is `div exact X, divisor`, signed or unsigned."""
    for name in _DIVISIONS:
        division = producer(term, name)
        if (
            division is not None
            and property_flags(division) & FLAG_EXACT
            and same(division.operands[1].value, divisor)
        ):
            return division.operands[0].value
    return None


def simplify_mul(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """`mul_div_mod.constant`, `mul.basic`, `mul.exact-div`, `mul.boolean`,
    `mul.reassociate`, `mul.distribute`, `mul_div_mod.select-thread` and
    `mul_div_mod.phi-thread` for MUL."""
    folded, left, right = fold_or_commute(I_Mul, operands, typ)
    if folded is not None:
        return folded
    # mul.basic: X * poison, X * undef, X * 0, X * 1
    if is_poison(right):
        return right
    if undef(ctx, right) or is_zero(right):
        return zero(typ)
    if splat(right) == 1:
        return left
    # mul.exact-div: (X / Y) * Y
    for this, other in ((left, right), (right, left)):
        x = _exact_division_of(this, other)
        if x is not None:
            return x
    # mul.boolean: i1 multiplication is AND, without signed overflow 0
    if _bits(typ) == 1:
        if property_flags(properties) & FLAG_NSW:
            return zero(typ)
        if ctx.recurse:
            result = query(ctx, I_And, (left, right), typ, ctx.recurse - 1)
            if result is not None:
                return result
    result = simplify_associative(ctx, I_Mul, left, right, typ)
    if result is not None:
        return result
    result = expand_commutative(ctx, I_Mul, left, right, I_Add, typ)
    if result is not None:
        return result
    result = thread_over_select(ctx, I_Mul, left, right, typ)
    if result is not None:
        return result
    if phi_block(left) is not None or phi_block(right) is not None:
        return thread_over_phi(ctx, I_Mul, left, right, typ)
    return None


def _icmp_true(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    recurse: int,
) -> bool:
    """LLVM's isICmpTrue: the comparison simplifies to true."""
    typ = term_type(left)
    if typ is None:
        return False
    boolean = IntegerType(1)
    result_type = (
        VectorType(boolean, typ.num_elements, typ.scalable)
        if isinstance(typ, VectorType)
        else boolean
    )
    result = query(
        ctx,
        I_ICmp,
        (left, right),
        result_type,
        recurse,
        QueryProperties(predicate=predicate),
    )
    return result is not None and is_all_ones(result)


def _signed_constant(term: Term, typ: LLVMType) -> int | None:
    """The signed value of a scalar or splat constant."""
    value = splat(term)
    return None if value is None else signed_low_bits(value, _bits(typ))


def _constant_of(value: int, typ: LLVMType) -> Term:
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([value & ((1 << _bits(typ)) - 1)] * lanes, typ)


def _is_div_zero(
    ctx: SimplifyContext, x: Term, y: Term, typ: LLVMType, signed: bool
) -> bool:
    """LLVM's isDivZero: the quotient is 0, the remainder the dividend."""
    if not ctx.recurse:
        return False
    recurse = ctx.recurse - 1
    bits = _bits(typ)
    minimum = -(1 << (bits - 1))
    if signed:
        # (X srem Y) / Y
        remainder = producer(x, I_SRem)
        if remainder is not None and same(remainder.operands[1].value, y):
            return True
        # |X| < |Y| with one of them a constant
        dividend = _signed_constant(x, typ)
        if dividend is not None and dividend != minimum:
            magnitude = abs(dividend)
            if _icmp_true(
                ctx, Predicate.SLT, y, _constant_of(-magnitude, typ), recurse
            ) or _icmp_true(
                ctx, Predicate.SGT, y, _constant_of(magnitude, typ), recurse
            ):
                return True
        divisor = _signed_constant(y, typ)
        if divisor is not None:
            if divisor == minimum:
                return _icmp_true(ctx, Predicate.NE, x, y, recurse)
            magnitude = abs(divisor)
            if _icmp_true(
                ctx, Predicate.SGT, x, _constant_of(-magnitude, typ), recurse
            ) and _icmp_true(
                ctx, Predicate.SLT, x, _constant_of(magnitude, typ), recurse
            ):
                return True
        return False
    divisor_value = splat(y)
    if divisor_value is not None:
        known = known_bits(x)
        if known is not None and known.maximum < divisor_value:
            return True
    return _icmp_true(ctx, Predicate.ULT, x, y, recurse)


def _simplify_div_rem(
    ctx: SimplifyContext,
    name: OperationName,
    x: Term,
    y: Term,
    typ: LLVMType,
) -> Simplified | None:
    """LLVM's simplifyDivRem: what division and remainder share."""
    is_div = name in _DIVISIONS
    signed = name in _SIGNED
    # div_rem.basic
    if undef(ctx, y) or is_poison(y) or is_zero(y):
        return PoisonValue(type=typ)
    if is_poison(x):
        return x
    if undef(ctx, x) or is_zero(x):
        return zero(typ)
    if same(x, y):
        return one(typ) if is_div else zero(typ)
    if dominating_equal(ctx, x, y):
        return one(typ) if is_div else zero(typ)
    known = known_bits(y)
    if known is not None:
        if known.zero == known.mask:
            return PoisonValue(type=typ)
        # div_rem.unit-divisor: the divisor is 0 or 1, so 1
        if known.zero | 1 == known.mask:
            return x if is_div else zero(typ)
    # div_rem.cancel-mul: (X * Y) / Y without overflow
    multiplication = producer(x, I_Mul)
    if multiplication is not None:
        first, second = (operand.value for operand in multiplication.operands)
        factor = first if same(second, y) else second if same(first, y) else None
        if factor is not None:
            flags = property_flags(multiplication)
            quotient = producer(factor, I_SDiv if signed else I_UDiv)
            if flags & (FLAG_NSW if signed else FLAG_NUW) or (
                quotient is not None and same(quotient.operands[1].value, y)
            ):
                return factor if is_div else zero(typ)
    # div_rem.small-dividend
    if _is_div_zero(ctx, x, y, typ, signed):
        return zero(typ) if is_div else x
    result = thread_over_select(ctx, name, x, y, typ)
    if result is not None:
        return result
    if phi_block(x) is not None or phi_block(y) is not None:
        return thread_over_phi(ctx, name, x, y, typ)
    return None


def _simplify_div(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    # The data operands; a division that may trap also takes state.
    folded, x, y = fold_or_commute(name, operands[:2], typ)
    if folded is not None:
        return folded
    result = _simplify_div_rem(ctx, name, x, y, typ)
    if result is not None:
        return result
    divisor = splat(y)
    if property_flags(properties) & FLAG_EXACT and divisor is not None and divisor:
        # div.exact-trailing: too few factors of two in the dividend
        trailing = (divisor & -divisor).bit_length() - 1
        if trailing:
            known = known_bits(x)
            if known is not None:
                most = (
                    (known.one & -known.one).bit_length() - 1
                    if known.one
                    else _bits(typ)
                )
                if most < trailing:
                    return PoisonValue(type=typ)
        # div.exact-opposite-nowrap
        if divisor & (divisor - 1):
            multiplication = producer(x, I_Mul)
            flag = FLAG_NSW if name is I_UDiv else FLAG_NUW
            if (
                multiplication is not None
                and property_flags(multiplication) & flag
                and same(multiplication.operands[1].value, y)
            ):
                return multiplication.operands[0].value
    return None


def simplify_udiv(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    """mul_div_mod.md for UDIV."""
    return _simplify_div(ctx, I_UDiv, operands, typ, properties)


def simplify_sdiv(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    """mul_div_mod.md for SDIV, first `sdiv.negation`."""
    left, right = operands[0], operands[1]
    if is_known_negation(left, right, need_nsw=True):
        return all_ones(typ)
    return _simplify_div(ctx, I_SDiv, operands, typ, properties)


def _simplify_rem(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Term],
    typ: LLVMType,
) -> Simplified | None:
    folded, x, y = fold_or_commute(name, operands[:2], typ)
    if folded is not None:
        return folded
    result = _simplify_div_rem(ctx, name, x, y, typ)
    if result is not None:
        return result
    signed = name is I_SRem
    # +1 is already covered by div_rem.unit-divisor. Only signed -1
    # is also a unit. The overflowing INT_MIN case may refine to zero.
    if signed and is_all_ones(y):
        return zero(typ)
    flag = FLAG_NSW if signed else FLAG_NUW
    # rem.shift: (X << A) % X
    shift = producer(x, I_Shl)
    if (
        shift is not None
        and property_flags(shift) & flag
        and same(shift.operands[0].value, y)
    ):
        return zero(typ)
    # rem.constant-multiple: (X * C1) % C0 with C1 a multiple of C0
    divisor = splat(y)
    multiplication = producer(x, I_Mul)
    if (
        divisor is not None
        and multiplication is not None
        and property_flags(multiplication) & flag
    ):
        factor = as_constant(multiplication.operands[1].value)
        lanes = None if factor is None else int_lanes(factor)
        if lanes is not None and _all_multiples(lanes, divisor, _bits(typ), signed):
            return zero(typ)
    return None


def _all_multiples(lanes: list[IntLane], divisor: int, bits: int, signed: bool) -> bool:
    if divisor == 0:
        return False
    if signed:
        divisor = abs(signed_low_bits(divisor, bits))
    defined = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
    return bool(defined) and all(
        isinstance(lane, int)
        and (abs(signed_low_bits(lane, bits)) if signed else lane) % divisor == 0
        for lane in defined
    )


def simplify_urem(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, _properties: object
) -> Simplified | None:
    """mul_div_mod.md for UREM."""
    return _simplify_rem(ctx, I_URem, operands, typ)


def simplify_srem(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, _properties: object
) -> Simplified | None:
    """mul_div_mod.md for SREM, first `srem.sext-bool` and
    `srem.negation`."""
    left, right = operands[0], operands[1]
    extension = producer(right, I_SExt)
    if extension is not None:
        source = term_type(extension.operands[0].value)
        if source is not None and _bits(source) == 1:
            return zero(typ)
    if is_known_negation(left, right):
        return zero(typ)
    return _simplify_rem(ctx, I_SRem, operands, typ)
