"""bitshifts.md: the rules of `shl`, `lshr` and `ashr`.

`_simplify_shift()` and `_simplify_right_shift()` are LLVM 23's
simplifyShift and simplifyRightShift, shared by the three entry points
below them, branch by branch in LLVM's order.
"""

from __future__ import annotations

from collections.abc import Sequence

from ir.ir import OperationName
from isel.generic_ops import I_AShr, I_LShr, I_Or, I_SExt, I_Shl
from llvm_ir.constants import ConstantVector, PoisonValue, UndefValue
from llvm_ir.instructions import FLAG_EXACT, FLAG_NSW, FLAG_NUW
from llvm_ir.types import IntegerType
from llvm_ir.types import Type as LLVMType

from .binary import fold_or_commute, thread_over_phi, thread_over_select
from .context import (
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    binary_operands,
    int_lanes,
    is_all_ones,
    is_poison,
    is_zero,
    phi_block,
    producer,
    property_flags,
    same,
    scalar,
    splat,
    term_type,
    undef,
    zero,
)
from .known_bits import KnownBits, known_bits, num_sign_bits, shift_known


def _is_poison_shift(ctx: SimplifyContext, amount: Term, bits: int) -> bool:
    """LLVM's isPoisonShift: an undefined amount, one of at least the
    width, or a vector constant all of whose lanes are such."""
    constant = as_constant(amount)
    if constant is None:
        return False
    if undef(ctx, constant):
        return True
    value = splat(constant)
    if value is not None:
        return value >= bits
    if isinstance(constant, ConstantVector):
        lanes = int_lanes(constant)
        return lanes is not None and all(
            (isinstance(lane, UndefValue) and ctx.use_undef)
            or (isinstance(lane, int) and lane >= bits)
            for lane in lanes
        )
    return False


def _simplify_shift(
    ctx: SimplifyContext,
    name: OperationName,
    value: Term,
    amount: Term,
    typ: LLVMType,
    nsw: bool,
) -> Simplified | None:
    folded, _value, _amount = fold_or_commute(name, (value, amount), typ)
    if folded is not None:
        return folded
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    bits = element.bits
    # shift.basic: poison value, zero value, zero amount
    if is_poison(value):
        return value
    if is_zero(value):
        return zero(typ)
    if is_zero(amount):
        return value
    # shift.sext-bool: an amount that is 0 or all ones is 0
    extension = producer(amount, I_SExt)
    if extension is not None:
        source = term_type(extension.operands[0].value)
        source_element = None if source is None else scalar(source)
        if isinstance(source_element, IntegerType) and source_element.bits == 1:
            return value
    # shift.poison-amount
    if _is_poison_shift(ctx, amount, bits):
        return PoisonValue(type=typ)
    # shift.select-thread, shift.phi-thread
    result = thread_over_select(ctx, name, value, amount, typ)
    if result is not None:
        return result
    if phi_block(value) is not None or phi_block(amount) is not None:
        result = thread_over_phi(ctx, name, value, amount, typ)
        if result is not None:
            return result
    # shift.known-amount
    known_amount = known_bits(amount) or KnownBits(bits)
    if known_amount.minimum >= bits:
        return PoisonValue(type=typ)
    valid_bits = (bits - 1).bit_length()
    if known_amount.zero & ((1 << valid_bits) - 1) == (1 << valid_bits) - 1:
        return value
    # shl.nsw-poison: shifting must keep a known sign bit
    if nsw:
        known_value = known_bits(value) or KnownBits(bits)
        shifted = shift_known(I_Shl, known_value, known_amount)
        sign = 1 << (bits - 1)
        zero_bits, one_bits = shifted.zero, shifted.one
        if known_value.zero & sign:
            zero_bits |= sign
        if known_value.one & sign:
            one_bits |= sign
        if zero_bits & one_bits:
            return PoisonValue(type=typ)
    return None


def _simplify_right_shift(
    ctx: SimplifyContext,
    name: OperationName,
    value: Term,
    amount: Term,
    typ: LLVMType,
    exact: bool,
) -> Simplified | None:
    result = _simplify_shift(ctx, name, value, amount, typ, nsw=False)
    if result is not None:
        return result
    # shift.right-self: X >> X
    if same(value, amount):
        return zero(typ)
    # shift.undef-value
    if undef(ctx, value):
        return value if exact else zero(typ)
    # shift.exact-odd: an exact shift cannot drop a set low bit
    if exact:
        known = known_bits(value)
        if known is not None and known.one & 1:
            return value
    return None


def simplify_shl(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """shift rules for `shl`, then `shift.undef-value`, `shift.reverse`,
    `shl.nuw-negative` and `shl.maximum-nowrap`."""
    value, amount = operands
    flags = property_flags(properties)
    nsw, nuw = bool(flags & FLAG_NSW), bool(flags & FLAG_NUW)
    result = _simplify_shift(ctx, I_Shl, value, amount, typ, nsw)
    if result is not None:
        return result
    # shift.undef-value: undef << X
    if undef(ctx, value):
        return value if nsw or nuw else zero(typ)
    # shift.reverse: (X >> A) << A with an exact right shift
    for right in (I_LShr, I_AShr):
        inner = producer(value, right)
        if (
            inner is not None
            and property_flags(inner.properties) & FLAG_EXACT
            and same(inner.operands[1].value, amount)
        ):
            return inner.operands[0].value
    # shl.nuw-negative: the sign bit of C would be shifted out
    if nuw and _is_negative(value):
        return value
    # shl.maximum-nowrap: shl nuw nsw X, W - 1
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    if nsw and nuw and splat(amount) == element.bits - 1:
        return zero(typ)
    return None


def _is_negative(term: Term) -> bool:
    """A constant whose every lane, poison aside, has the sign bit set."""
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    element = None if constant is None else scalar(constant.type)
    if lanes is None or not isinstance(element, IntegerType):
        return False
    sign = 1 << (element.bits - 1)
    defined = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
    return bool(defined) and all(
        isinstance(lane, int) and lane & sign for lane in defined
    )


def simplify_lshr(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """shift rules for `lshr`, then `shift.reverse` and
    `lshr.extract-field`."""
    value, amount = operands
    exact = bool(property_flags(properties) & FLAG_EXACT)
    result = _simplify_right_shift(ctx, I_LShr, value, amount, typ, exact)
    if result is not None:
        return result
    # shift.reverse: (shl nuw X, A) >> A
    inner = producer(value, I_Shl)
    if (
        inner is not None
        and property_flags(inner.properties) & FLAG_NUW
        and same(inner.operands[1].value, amount)
    ):
        return inner.operands[0].value
    # lshr.extract-field: ((shl nuw X, C) | Y) >> C, Y narrower than C
    count = splat(amount)
    disjunction = binary_operands(value, I_Or)
    if count is not None and disjunction is not None:
        for shifted, other in (disjunction, disjunction[::-1]):
            shl = producer(shifted, I_Shl)
            if (
                shl is not None
                and property_flags(shl.properties) & FLAG_NUW
                and splat(shl.operands[1].value) == count
            ):
                known = known_bits(other)
                if known is not None and count >= known.count_max_active_bits():
                    return shl.operands[0].value
    return None


def simplify_ashr(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    """shift rules for `ashr`, then `ashr.allones`, `shift.reverse` and
    `ashr.signbits`."""
    value, amount = operands
    exact = bool(property_flags(properties) & FLAG_EXACT)
    result = _simplify_right_shift(ctx, I_AShr, value, amount, typ, exact)
    if result is not None:
        return result
    # ashr.allones: -1 >> A, (-1 << A) >> A
    shl = producer(value, I_Shl)
    if is_all_ones(value) or (
        shl is not None
        and is_all_ones(shl.operands[0].value)
        and same(shl.operands[1].value, amount)
    ):
        return all_ones(typ)
    # shift.reverse: (shl nsw X, A) >> A
    if (
        shl is not None
        and property_flags(shl.properties) & FLAG_NSW
        and same(shl.operands[1].value, amount)
    ):
        return shl.operands[0].value
    # ashr.signbits: every bit a copy of the sign
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    if num_sign_bits(value) == element.bits:
        return value
    return None
