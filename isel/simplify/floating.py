"""Floating point constants and classes for the simplifier.

LLVM's APFloat arithmetic on the exact encodings of `llvm_ir.float_format`
(`fp_binary()`, rounding to nearest even), the lane rules of its constant
folder (`fold_fp_binary()`, `fold_fneg()`), the floating constant matchers
(cstfp_pred_ty: every lane matches, poison lanes aside, undef lanes do not)
and as much of computeKnownFPClass as the rules ask (`fp_class()`).
`ppc_fp128` has no format here; nothing about it folds.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, replace
from fractions import Fraction

from ir.ir import Operation, OperationName
from isel.generic_ops import (
    I_FAdd,
    I_FDiv,
    I_FMul,
    I_FNeg,
    I_FPExt,
    I_FRem,
    I_FSub,
    I_Select,
    I_SIToFP,
    I_UIToFP,
)
from llvm_ir.constants import Constant, ConstantFP, PoisonValue, UndefValue
from llvm_ir.float_format import (
    FORMATS,
    FloatClass,
    FloatFormat,
    FloatValue,
    decode,
    encode,
    encode_infinity,
    encode_nan,
)
from llvm_ir.instructions import FLAG_NINF, FLAG_NNAN
from llvm_ir.types import IntegerType, VectorType
from llvm_ir.types import Type as LLVMType

from .context import (
    Term,
    as_constant,
    constant_elements,
    intrinsic,
    property_flags,
    scalar,
    term_type,
    vector_constant,
)


def float_format(typ: LLVMType | None) -> FloatFormat | None:
    """The format of a floating scalar or vector type."""
    return None if typ is None else FORMATS.get(scalar(typ))


# Encodings


def sign_bit(fmt: FloatFormat) -> int:
    return 1 << (fmt.bits - 1)


def canonical_nan(fmt: FloatFormat) -> int:
    """APFloat::getNaN: positive, quiet, no payload."""
    return encode_nan(fmt, False, 0, False)


def make_quiet(fmt: FloatFormat, bits: int) -> int:
    """A NaN with its quiet bit set, sign and payload kept."""
    return bits | 1 << (fmt.fraction_bits - 1)


def is_nan_bits(fmt: FloatFormat, bits: int) -> bool:
    return decode(fmt, bits).float_class is FloatClass.NAN


def _encode_value(fmt: FloatFormat, negative: bool, value: Fraction) -> int:
    return encode(fmt, negative, abs(value))[0]


def _signed(value: FloatValue) -> Fraction:
    return -value.magnitude if value.negative else value.magnitude


def _sum(fmt: FloatFormat, left: FloatValue, right: FloatValue) -> int:
    """The rounded sum of two finite values; an exact zero is negative only
    if both addends are negative zeros."""
    total = _signed(left) + _signed(right)
    if total == 0:
        negative = left.negative and right.negative and left.magnitude == 0
        return _encode_value(fmt, negative, Fraction(0))
    return _encode_value(fmt, total < 0, total)


def fp_binary(name: OperationName, fmt: FloatFormat, left: int, right: int) -> int:
    """The encoding of `left OP right`, as APFloat computes it: the first
    NaN operand quieted, a canonical NaN for invalid operations."""
    a, b = decode(fmt, left), decode(fmt, right)
    if a.float_class is FloatClass.NAN:
        return make_quiet(fmt, left)
    if b.float_class is FloatClass.NAN:
        return make_quiet(fmt, right)
    nan = canonical_nan(fmt)
    a_inf = a.float_class is FloatClass.INFINITY
    b_inf = b.float_class is FloatClass.INFINITY
    if name is I_FSub:
        b = replace(b, negative=not b.negative)
        name = I_FAdd
    if name is I_FAdd:
        if a_inf and b_inf:
            return nan if a.negative != b.negative else encode_infinity(fmt, a.negative)
        if a_inf or b_inf:
            return encode_infinity(fmt, (a if a_inf else b).negative)
        return _sum(fmt, a, b)
    negative = a.negative != b.negative
    if name is I_FMul:
        if a_inf or b_inf:
            if (a_inf and b.magnitude == 0 and not b_inf) or (
                b_inf and a.magnitude == 0 and not a_inf
            ):
                return nan
            return encode_infinity(fmt, negative)
        return _encode_value(fmt, negative, a.magnitude * b.magnitude)
    if name is I_FDiv:
        if a_inf:
            return nan if b_inf else encode_infinity(fmt, negative)
        if b_inf:
            return _encode_value(fmt, negative, Fraction(0))
        if b.magnitude == 0:
            return nan if a.magnitude == 0 else encode_infinity(fmt, negative)
        return _encode_value(fmt, negative, a.magnitude / b.magnitude)
    assert name is I_FRem
    if a_inf or (not b_inf and b.magnitude == 0):
        return nan
    if b_inf:
        return left
    quotient = a.magnitude / b.magnitude
    remainder = a.magnitude - (quotient.numerator // quotient.denominator) * b.magnitude
    return _encode_value(fmt, a.negative, remainder)


def fp_constant(typ: LLVMType, bits: int) -> Constant:
    """The splat of the encoding `bits` of `typ`'s floating format."""
    element = scalar(typ)
    lane = ConstantFP(type=element, bits=bits)
    if not isinstance(typ, VectorType):
        return lane
    return vector_constant([lane] * typ.num_elements, typ)


def fp_value(typ: LLVMType, value: int) -> Constant | None:
    """The splat of the small integer `value` as a floating constant."""
    fmt = float_format(typ)
    if fmt is None:
        return None
    return fp_constant(typ, _encode_value(fmt, value < 0, Fraction(value)))


def fp_zero(typ: LLVMType, negative: bool = False) -> Constant | None:
    fmt = float_format(typ)
    if fmt is None:
        return None
    return fp_constant(typ, sign_bit(fmt) if negative else 0)


def fp_nan(typ: LLVMType) -> Constant | None:
    fmt = float_format(typ)
    return None if fmt is None else fp_constant(typ, canonical_nan(fmt))


# Constant folding


# getBinOpIdentity without nsz: on both sides, then on the right only.
_IDENTITY: dict[OperationName, tuple[bool, int]] = {
    I_FAdd: (True, -1),
    I_FMul: (True, 1),
    I_FSub: (False, 0),
    I_FDiv: (False, 1),
}


def _identity_bits(fmt: FloatFormat, value: int) -> int:
    if value == -1:  # -0.0
        return sign_bit(fmt)
    return _encode_value(fmt, False, Fraction(value))


def _is_identity(constant: Constant, bits: int) -> bool:
    lanes = constant_elements(constant)
    return bool(lanes) and all(
        isinstance(lane, ConstantFP) and lane.bits == bits for lane in lanes
    )


def _fold_lane(
    name: OperationName, fmt: FloatFormat, left: Constant, right: Constant
) -> Constant | None:
    """ConstantFoldBinaryInstruction of two scalars."""
    identity = _IDENTITY.get(name)
    if identity is not None:
        both, value = identity
        bits = _identity_bits(fmt, value)
        if both and isinstance(left, ConstantFP) and left.bits == bits:
            return right
        if isinstance(right, ConstantFP) and right.bits == bits:
            return left
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=left.type)
    if isinstance(left, UndefValue) or isinstance(right, UndefValue):
        if isinstance(left, UndefValue) and isinstance(right, UndefValue):
            return left
        return ConstantFP(type=left.type, bits=canonical_nan(fmt))
    if isinstance(left, ConstantFP) and isinstance(right, ConstantFP):
        return ConstantFP(
            type=left.type, bits=fp_binary(name, fmt, left.bits, right.bits)
        )
    return None


def fold_fp_binary(
    name: OperationName, left: Constant, right: Constant, typ: LLVMType
) -> Constant | None:
    """The constant folder on a floating binary operation of constants."""
    fmt = float_format(typ)
    if fmt is None:
        return None
    if not isinstance(typ, VectorType):
        return _fold_lane(name, fmt, left, right)
    identity = _IDENTITY.get(name)
    if identity is not None:
        both, value = identity
        bits = _identity_bits(fmt, value)
        if both and _is_identity(left, bits):
            return right
        if _is_identity(right, bits):
            return left
    if isinstance(left, PoisonValue) or isinstance(right, PoisonValue):
        return PoisonValue(type=typ)
    if typ.scalable:
        return None
    left_lanes, right_lanes = constant_elements(left), constant_elements(right)
    if left_lanes is None or right_lanes is None:
        return None
    lanes: list[Constant] = []
    for a, b in zip(left_lanes, right_lanes, strict=True):
        lane = _fold_lane(name, fmt, a, b)
        if lane is None:
            return None
        lanes.append(lane)
    return vector_constant(lanes, typ)


def fold_fneg(constant: Constant, typ: LLVMType) -> Constant | None:
    """The constant folder on `fneg`: the sign bit flipped, undef kept."""
    fmt = float_format(typ)
    if fmt is None:
        return None
    if isinstance(constant, UndefValue):
        return constant
    lanes = constant_elements(constant)
    if lanes is None:
        return None
    result: list[Constant] = []
    for lane in lanes:
        if isinstance(lane, UndefValue):
            result.append(lane)
        elif isinstance(lane, ConstantFP):
            result.append(ConstantFP(type=lane.type, bits=lane.bits ^ sign_bit(fmt)))
        else:
            return None
    return vector_constant(result, typ)


def propagate_nan(constant: Constant, typ: LLVMType) -> Constant | None:
    """LLVM's propagateNaN: NaN lanes quieted, poison lanes kept, a
    canonical NaN for the rest."""
    fmt = float_format(typ)
    if fmt is None:
        return None
    element = scalar(typ)
    lanes = constant_elements(constant)
    if lanes is None:
        return None
    result: list[Constant] = []
    for lane in lanes:
        if isinstance(lane, PoisonValue) and isinstance(typ, VectorType):
            result.append(lane)
        elif isinstance(lane, ConstantFP) and is_nan_bits(fmt, lane.bits):
            result.append(ConstantFP(type=element, bits=make_quiet(fmt, lane.bits)))
        else:
            result.append(ConstantFP(type=element, bits=canonical_nan(fmt)))
    return vector_constant(result, typ)


# Matchers


def fp_matches(term: Term, predicate: Callable[[FloatValue], bool]) -> bool:
    """cstfp_pred_ty: every lane a floating constant `predicate` holds for,
    poison lanes aside, and at least one such lane."""
    constant = as_constant(term)
    fmt = float_format(term_type(term))
    if constant is None or fmt is None:
        return False
    lanes = constant_elements(constant)
    if lanes is None:
        return False
    found = False
    for lane in lanes:
        if isinstance(lane, PoisonValue):
            continue
        if not isinstance(lane, ConstantFP) or not predicate(decode(fmt, lane.bits)):
            return False
        found = True
    return found


def _is_nan(value: FloatValue) -> bool:
    return value.float_class is FloatClass.NAN


def _is_inf(value: FloatValue) -> bool:
    return value.float_class is FloatClass.INFINITY


def _is_zero(value: FloatValue) -> bool:
    return value.float_class is FloatClass.FINITE and value.magnitude == 0


def _is_positive_zero(value: FloatValue) -> bool:
    return _is_zero(value) and not value.negative


def _is_negative_zero(value: FloatValue) -> bool:
    return _is_zero(value) and value.negative


def is_nan(term: Term) -> bool:
    return fp_matches(term, _is_nan)


def is_inf(term: Term) -> bool:
    return fp_matches(term, _is_inf)


def is_any_zero(term: Term) -> bool:
    return fp_matches(term, _is_zero)


def is_positive_zero(term: Term) -> bool:
    return fp_matches(term, _is_positive_zero)


def is_negative_zero(term: Term) -> bool:
    return fp_matches(term, _is_negative_zero)


def fp_splat(term: Term) -> int | None:
    """The encoding of a fully specified floating splat (getSplatValue)."""
    constant = as_constant(term)
    lanes = None if constant is None else constant_elements(constant)
    if not lanes or not all(isinstance(lane, ConstantFP) for lane in lanes):
        return None
    values = {lane.bits for lane in lanes}  # ty: ignore[unresolved-attribute]
    return values.pop() if len(values) == 1 else None


def is_fp_one(term: Term) -> bool:
    """m_FPOne: a scalar or fully specified splat of +1.0."""
    fmt = float_format(term_type(term))
    bits = fp_splat(term)
    return fmt is not None and bits == _encode_value(fmt, False, Fraction(1))


# Classes


@dataclass(frozen=True, slots=True)
class FPClass:
    """What a floating value may be (KnownFPClass): NaN, infinite, a
    negative zero; `sign` is its sign bit if known."""

    nan: bool = True
    inf: bool = True
    negative_zero: bool = True
    sign: bool | None = None

    def negated(self) -> FPClass:
        sign = None if self.sign is None else not self.sign
        # A positive zero, possible unless the sign is set, becomes negative.
        return FPClass(self.nan, self.inf, self.sign is not True, sign)

    def union(self, other: FPClass) -> FPClass:
        return FPClass(
            self.nan or other.nan,
            self.inf or other.inf,
            self.negative_zero or other.negative_zero,
            self.sign if self.sign == other.sign else None,
        )


_UNKNOWN = FPClass()


def _constant_class(constant: Constant, fmt: FloatFormat) -> FPClass:
    lanes = constant_elements(constant)
    if lanes is None:
        return _UNKNOWN
    result: FPClass | None = None
    for lane in lanes:
        if isinstance(lane, PoisonValue):
            continue
        if not isinstance(lane, ConstantFP):
            return _UNKNOWN
        value = decode(fmt, lane.bits)
        lane_class = FPClass(
            _is_nan(value), _is_inf(value), _is_negative_zero(value), value.negative
        )
        result = lane_class if result is None else result.union(lane_class)
    return _UNKNOWN if result is None else result


def _fits(source: IntegerType, fmt: FloatFormat, signed: bool) -> bool:
    """Whether every integer of `source` is finite in `fmt`."""
    return fmt.bias >= source.bits - int(signed)


def fp_class(term: Term, flags: int = 0, depth: int = 0) -> FPClass:
    """computeKnownFPClass for constants, fneg, fabs, integer conversions,
    fpext, select and the nnan/ninf flags of the operation and of the
    query (`flags`)."""
    result = _fp_class(term, depth)
    if flags & FLAG_NNAN:
        result = replace(result, nan=False)
    if flags & FLAG_NINF:
        result = replace(result, inf=False)
    return result


def _fp_class(term: Term, depth: int) -> FPClass:
    typ = term_type(term)
    fmt = float_format(typ)
    if fmt is None:
        return _UNKNOWN
    constant = as_constant(term)
    if constant is not None:
        return _constant_class(constant, fmt)
    if isinstance(term, Constant) or depth >= 6:
        return _UNKNOWN
    operation = term.owner
    if not isinstance(operation, Operation):
        return _UNKNOWN
    name = operation.name
    own = property_flags(operation.properties)
    result = _UNKNOWN
    if name is I_FNeg:
        result = fp_class(operation.operands[0].value, 0, depth + 1).negated()
    elif name is I_FPExt:
        result = fp_class(operation.operands[0].value, 0, depth + 1)
    elif name is I_UIToFP or name is I_SIToFP:
        source = term_type(operation.operands[0].value)
        signed = name is I_SIToFP
        element = None if source is None else scalar(source)
        fits = isinstance(element, IntegerType) and _fits(element, fmt, signed)
        result = FPClass(False, not fits, False, None if signed else False)
    elif name is I_Select:
        result = fp_class(operation.operands[1].value, 0, depth + 1).union(
            fp_class(operation.operands[2].value, 0, depth + 1)
        )
    else:
        found = intrinsic(term)
        if found is not None and found[0] == "llvm.fabs":
            inner = fp_class(found[1][0], 0, depth + 1)
            result = FPClass(inner.nan, inner.inf, False, False)
    if own & FLAG_NNAN:
        result = replace(result, nan=False)
    if own & FLAG_NINF:
        result = replace(result, inf=False)
    return result


def cannot_be_negative_zero(term: Term, flags: int = 0) -> bool:
    return not fp_class(term, flags).negative_zero
