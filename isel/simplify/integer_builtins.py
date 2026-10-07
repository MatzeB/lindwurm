"""integer_builtins.md: the rules of integer intrinsic calls.

`simplify_call()` handles a call of an intrinsic as LLVM 23's simplifyCall
does: constant folding of the call (`fold_intrinsic()`, ConstantFoldCall
for the integer intrinsics, lane by lane for vectors), poison propagation,
then simplifyUnaryIntrinsic, simplifyBinaryIntrinsic and the funnel-shift
and fixed-point cases of simplifyIntrinsic. The operands of a call are the
callee, the arguments and, mostly, a state; other calls are left alone.
"""

from __future__ import annotations

from collections.abc import Sequence

from isel.generic_ops import I_AShr, I_Global, I_ICmp, I_LShr, I_Shl, LLVMSource
from llvm_ir.constants import (
    Constant,
    PoisonValue,
    UndefValue,
)
from llvm_ir.function import Function
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, StructType, VectorType
from llvm_ir.types import Type as LLVMType
from mir.mistate import type_state

from .binary import signed_value
from .context import (
    RECURSION_LIMIT,
    QueryProperties,
    Simplified,
    SimplifyContext,
    Term,
    all_ones,
    as_constant,
    binary_operands,
    int_constant,
    int_lanes,
    intrinsic,
    intrinsic_base,
    is_all_ones,
    is_poison,
    is_zero,
    one,
    producer,
    query,
    same,
    scalar,
    splat,
    term_type,
    undef,
    zero,
)
from .icmp import boolean_type
from .insert_extract_value import aggregate_constant
from .known_bits import known_bits
from .predicates import compare
from .value_tracking import is_known_power_of_two

# Intrinsics that are poison if an argument is (intrinsicPropagatesPoison).
POISON_PROPAGATING = frozenset(
    (
        "llvm.sadd.with.overflow",
        "llvm.uadd.with.overflow",
        "llvm.ssub.with.overflow",
        "llvm.usub.with.overflow",
        "llvm.smul.with.overflow",
        "llvm.umul.with.overflow",
        "llvm.sadd.sat",
        "llvm.uadd.sat",
        "llvm.ssub.sat",
        "llvm.usub.sat",
        "llvm.sshl.sat",
        "llvm.ushl.sat",
        "llvm.smul.fix",
        "llvm.smul.fix.sat",
        "llvm.umul.fix",
        "llvm.umul.fix.sat",
        "llvm.ctpop",
        "llvm.ctlz",
        "llvm.cttz",
        "llvm.abs",
        "llvm.smax",
        "llvm.smin",
        "llvm.umax",
        "llvm.umin",
        "llvm.scmp",
        "llvm.ucmp",
        "llvm.bitreverse",
        "llvm.bswap",
        "llvm.fshl",
        "llvm.fshr",
        "llvm.pext",
    )
)

_MIN_MAX = ("llvm.smax", "llvm.smin", "llvm.umax", "llvm.umin")
_INVERSE = {
    "llvm.smax": "llvm.smin",
    "llvm.smin": "llvm.smax",
    "llvm.umax": "llvm.umin",
    "llvm.umin": "llvm.umax",
}
_STRICT = {
    "llvm.smax": Predicate.SGT,
    "llvm.smin": Predicate.SLT,
    "llvm.umax": Predicate.UGT,
    "llvm.umin": Predicate.ULT,
}
_NON_STRICT = {
    "llvm.smax": Predicate.SGE,
    "llvm.smin": Predicate.SLE,
    "llvm.umax": Predicate.UGE,
    "llvm.umin": Predicate.ULE,
}


def saturation_point(name: str, bits: int) -> int:
    """MinMaxIntrinsic::getSaturationPoint, modulo 2**bits."""
    return {
        "llvm.smax": (1 << (bits - 1)) - 1,
        "llvm.smin": 1 << (bits - 1),
        "llvm.umax": (1 << bits) - 1,
        "llvm.umin": 0,
    }[name]


# Constant folding


def _count_leading_zeros(value: int, bits: int) -> int:
    return bits - value.bit_length()


def _count_trailing_zeros(value: int, bits: int) -> int:
    return (value & -value).bit_length() - 1 if value else bits


def _deposit(value: int, mask: int, bits: int) -> int:
    result, position = 0, 0
    for bit in range(bits):
        if mask >> bit & 1:
            if value >> position & 1:
                result |= 1 << bit
            position += 1
    return result


def _extract(value: int, mask: int, bits: int) -> int:
    result, position = 0, 0
    for bit in range(bits):
        if mask >> bit & 1:
            if value >> bit & 1:
                result |= 1 << position
            position += 1
    return result


def _saturate(value: int, bits: int, signed: bool) -> int:
    if signed:
        low, high = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    else:
        low, high = 0, (1 << bits) - 1
    return min(max(value, low), high) & ((1 << bits) - 1)


def _fold_lane(name: str, lanes: list[int], bits: int, extra: list[int]) -> int | None:
    """One lane of a call of defined integer constants; None for poison."""
    mask = (1 << bits) - 1
    a = lanes[0]
    b = lanes[1] if len(lanes) > 1 else 0
    sa, sb = signed_value(a, bits), signed_value(b, bits)
    if name == "llvm.ctpop":
        return a.bit_count()
    if name == "llvm.ctlz" or name == "llvm.cttz":
        if a == 0 and extra and extra[0]:
            return None
        if name == "llvm.ctlz":
            return _count_leading_zeros(a, bits)
        return _count_trailing_zeros(a, bits)
    if name == "llvm.bswap":
        if bits % 16:
            return None
        return int.from_bytes(a.to_bytes(bits // 8, "little"), "big")
    if name == "llvm.bitreverse":
        return int(f"{a:0{bits}b}"[::-1], 2)
    if name == "llvm.abs":
        if a == 1 << (bits - 1) and extra and extra[0]:
            return None
        return abs(sa) & mask
    if name == "llvm.smax":
        return max(sa, sb) & mask
    if name == "llvm.smin":
        return min(sa, sb) & mask
    if name == "llvm.umax":
        return max(a, b)
    if name == "llvm.umin":
        return min(a, b)
    if name == "llvm.uadd.sat":
        return _saturate(a + b, bits, False)
    if name == "llvm.sadd.sat":
        return _saturate(sa + sb, bits, True)
    if name == "llvm.usub.sat":
        return _saturate(a - b, bits, False)
    if name == "llvm.ssub.sat":
        return _saturate(sa - sb, bits, True)
    if name == "llvm.pdep":
        return _deposit(a, b, bits)
    if name == "llvm.pext":
        return _extract(a, b, bits)
    if name in ("llvm.fshl", "llvm.fshr"):
        c = lanes[2] % bits
        if c == 0:
            return a if name == "llvm.fshl" else b
        joined = (a << bits) | b
        if name == "llvm.fshl":
            return (joined << c >> bits) & mask
        return (joined >> c) & mask
    if name in ("llvm.smul.fix", "llvm.smul.fix.sat"):
        scale = extra[0] if extra else 0
        product = (sa * sb) >> scale
        if name == "llvm.smul.fix.sat":
            return _saturate(product, bits, True)
        return product & mask
    return None


def _overflow(name: str, a: int, b: int, bits: int) -> tuple[int, int]:
    mask = (1 << bits) - 1
    sa, sb = signed_value(a, bits), signed_value(b, bits)
    low, high = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    if name == "llvm.uadd.with.overflow":
        total = a + b
        return total & mask, int(total > mask)
    if name == "llvm.sadd.with.overflow":
        total = sa + sb
        return total & mask, int(not low <= total <= high)
    if name == "llvm.usub.with.overflow":
        return (a - b) & mask, int(a < b)
    if name == "llvm.ssub.with.overflow":
        total = sa - sb
        return total & mask, int(not low <= total <= high)
    if name == "llvm.umul.with.overflow":
        total = a * b
        return total & mask, int(total > mask)
    total = sa * sb
    return total & mask, int(not low <= total <= high)


def _operand_lanes(constant: Constant, count: int) -> list[int] | None:
    lanes = int_lanes(constant)
    if lanes is None or any(isinstance(lane, UndefValue) for lane in lanes):
        return None
    values = [lane for lane in lanes if isinstance(lane, int)]
    if len(values) == 1 and count > 1:
        values = values * count
    return values if len(values) == count else None


def fold_intrinsic(
    name: str, arguments: Sequence[Constant], typ: LLVMType
) -> Constant | None:
    """integer-builtin.constant: a call of the intrinsic `name` on constants,
    or None if it is not one of the integer intrinsics or does not fold."""
    if not arguments:
        return None
    first_type = arguments[0].type
    element = scalar(first_type)
    if not isinstance(element, IntegerType):
        return None
    bits = element.bits
    count = first_type.num_elements if isinstance(first_type, VectorType) else 1
    if name.endswith(".with.overflow") and len(arguments) == 2:
        if not isinstance(typ, StructType):
            return None
        a, b = (_operand_lanes(argument, count) for argument in arguments)
        if a is None or b is None:
            return None
        results = [_overflow(name, x, y, bits) for x, y in zip(a, b, strict=True)]
        value_type, flag_type = typ.element_types
        value = int_constant([r[0] for r in results], value_type)
        flag = int_constant([r[1] for r in results], flag_type)
        return aggregate_constant([value, flag], typ)
    vector_operands = 3 if name in ("llvm.fshl", "llvm.fshr") else 1
    if name in _MIN_MAX or name in (
        "llvm.uadd.sat",
        "llvm.sadd.sat",
        "llvm.usub.sat",
        "llvm.ssub.sat",
        "llvm.pdep",
        "llvm.pext",
        "llvm.smul.fix",
        "llvm.smul.fix.sat",
        "llvm.scmp",
        "llvm.ucmp",
    ):
        vector_operands = 2
    if len(arguments) < vector_operands:
        return None
    operand_lanes = [
        _operand_lanes(arguments[i], count) for i in range(vector_operands)
    ]
    if any(lanes is None for lanes in operand_lanes):
        return None
    extra = []
    for argument in arguments[vector_operands:]:
        value = splat(argument)
        if value is None:
            return None
        extra.append(value)
    result_element = scalar(typ)
    if not isinstance(result_element, IntegerType):
        return None
    results: list[int | PoisonValue] = []
    for index in range(count):
        lanes = [lanes[index] for lanes in operand_lanes]  # ty: ignore[not-subscriptable]
        if name in ("llvm.scmp", "llvm.ucmp"):
            a, b = lanes
            if name == "llvm.scmp":
                a, b = signed_value(a, bits), signed_value(b, bits)
            value = 0 if a == b else (1 if a > b else -1)
            results.append(value & ((1 << result_element.bits) - 1))
            continue
        folded = _fold_lane(name, lanes, bits, extra)
        if folded is None:
            if name in ("llvm.ctlz", "llvm.cttz", "llvm.abs"):
                results.append(PoisonValue(type=result_element))
                continue
            return None
        results.append(folded & ((1 << result_element.bits) - 1))
    return int_constant(results, typ)


# The rules


def _icmp_true(
    ctx: SimplifyContext,
    predicate: Predicate,
    left: Term,
    right: Term,
    *,
    use_undef: bool = True,
) -> bool:
    """isICmpTrue with a fresh recursion budget."""
    typ = term_type(left)
    if typ is None:
        return False
    result = query(
        ctx,
        I_ICmp,
        (left, right),
        boolean_type(typ),
        RECURSION_LIMIT,
        QueryProperties(predicate=predicate),
        use_undef=use_undef,
    )
    return result is not None and is_all_ones(result)


def _is_negative_constant(term: Term) -> bool:
    """m_Negative: every concrete lane negative, poison lanes aside."""
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    element = None if constant is None else scalar(constant.type)
    if lanes is None or not isinstance(element, IntegerType):
        return False
    concrete = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
    return bool(concrete) and all(
        isinstance(lane, int) and lane >> (element.bits - 1) for lane in concrete
    )


def int_constant_of(typ: LLVMType, value: int) -> Constant:
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    lanes = typ.num_elements if isinstance(typ, VectorType) else 1
    return int_constant([value & ((1 << element.bits) - 1)] * lanes, typ)


def _unary(
    ctx: SimplifyContext, name: str, x: Term, typ: LLVMType
) -> Simplified | None:
    """simplifyUnaryIntrinsic."""
    if name in ("llvm.bswap", "llvm.bitreverse"):
        inner = intrinsic(x)
        if inner is not None and inner[0] == name:
            return inner[1][0]
    if name == "llvm.ctpop":
        if is_known_power_of_two(ctx, x, or_zero=False):
            return one(typ)
        known = known_bits(x)
        if known is not None and known.zero | 1 == known.mask:
            return x
    return None


def _min_max_shared(name: str, first: Term, second: Term) -> Simplified | None:
    """foldMinMaxSharedOp."""
    inner = intrinsic(first)
    if inner is None or inner[0] not in _MIN_MAX:
        return None
    x, y = inner[1][0], inner[1][1]
    other = intrinsic(second)
    shares = same(second, x) or same(second, y)
    if not shares and other is not None and other[0] in _MIN_MAX:
        a, b = other[1][0], other[1][1]
        shares = (same(a, x) and same(b, y)) or (same(a, y) and same(b, x))
    if not shares:
        return None
    if inner[0] == name:
        return first
    if inner[0] == _INVERSE[name]:
        return second
    return None


def _min_max(
    ctx: SimplifyContext, name: str, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """integer-builtin.minmax-*."""
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    bits = element.bits
    if same(left, right):
        return left
    if as_constant(left) is not None:
        left, right = right, left
    if undef(ctx, right):
        return int_constant_of(typ, saturation_point(name, bits))
    constant = splat(right)
    if constant is not None:
        if constant == saturation_point(name, bits):
            return int_constant_of(typ, constant)
        if constant == saturation_point(_INVERSE[name], bits):
            return left
        inner = intrinsic(left)
        if inner is not None and inner[0] == name:
            for operand in inner[1][:2]:
                value = _complete(operand)
                if value is not None and compare(
                    _NON_STRICT[name], value, constant, bits
                ):
                    return left
    result = _min_max_shared(name, left, right) or _min_max_shared(name, right, left)
    if result is not None:
        return result
    predicate = _NON_STRICT[name]
    if _icmp_true(ctx, predicate, left, right, use_undef=False):
        return left
    if _icmp_true(ctx, predicate, right, left, use_undef=False):
        return right
    return None


def _complete(term: Term) -> int | None:
    constant = as_constant(term)
    lanes = None if constant is None else int_lanes(constant)
    if lanes is None or any(isinstance(lane, UndefValue) for lane in lanes):
        return None
    return splat(term)


def _binary(
    ctx: SimplifyContext, name: str, left: Term, right: Term, typ: LLVMType
) -> Simplified | None:
    """simplifyBinaryIntrinsic."""
    if name == "llvm.abs":
        inner = intrinsic(left)
        if inner is not None and inner[0] == "llvm.abs":
            return left
        return None
    if name == "llvm.cttz":
        shift = binary_operands(left, I_Shl)
        if shift is not None and splat(shift[0]) == 1:
            return shift[1]
        return None
    if name == "llvm.ctlz":
        shift = binary_operands(left, I_LShr)
        if shift is not None and _is_negative_constant(shift[0]):
            return shift[1]
        arithmetic = binary_operands(left, I_AShr)
        if arithmetic is not None and _is_negative_constant(arithmetic[0]):
            return zero(typ)
        return None
    if name in _MIN_MAX:
        return _min_max(ctx, name, left, right, typ)
    if name in ("llvm.scmp", "llvm.ucmp"):
        if _icmp_true(ctx, Predicate.EQ, left, right):
            return zero(typ)
        signed = name == "llvm.scmp"
        if _icmp_true(ctx, Predicate.SGT if signed else Predicate.UGT, left, right):
            return one(typ)
        if _icmp_true(ctx, Predicate.SLT if signed else Predicate.ULT, left, right):
            return int_constant_of(typ, -1)
        return None
    if name in ("llvm.usub.with.overflow", "llvm.ssub.with.overflow"):
        if same(left, right) or undef(ctx, left) or undef(ctx, right):
            return _overflow_tuple(typ, 0)
        return None
    if name in ("llvm.uadd.with.overflow", "llvm.sadd.with.overflow"):
        if undef(ctx, left) or undef(ctx, right):
            return _overflow_tuple(typ, -1)
        return None
    if name in ("llvm.umul.with.overflow", "llvm.smul.with.overflow"):
        if is_zero(left) or is_zero(right) or undef(ctx, left) or undef(ctx, right):
            return _overflow_tuple(typ, 0)
        return None
    if name in ("llvm.uadd.sat", "llvm.sadd.sat"):
        if name == "llvm.uadd.sat" and (is_all_ones(left) or is_all_ones(right)):
            return all_ones(typ)
        if undef(ctx, left) or undef(ctx, right):
            return all_ones(typ)
        if is_zero(right):
            return left
        if is_zero(left):
            return right
        return None
    if name in ("llvm.usub.sat", "llvm.ssub.sat"):
        if name == "llvm.usub.sat" and (is_zero(left) or is_all_ones(right)):
            return zero(typ)
        if same(left, right) or undef(ctx, left) or undef(ctx, right):
            return zero(typ)
        if is_zero(right):
            return left
        return None
    if name in ("llvm.pdep", "llvm.pext"):
        # integer-builtin.deposit-extract
        if is_zero(left) or is_zero(right):
            return zero(typ)
        if is_all_ones(right):
            return left
        return None
    return None


def _overflow_tuple(typ: LLVMType, value: int) -> Constant | None:
    """`{value, false}` of an overflow intrinsic's result type."""
    if not isinstance(typ, StructType):
        return None
    value_type, flag_type = typ.element_types
    return aggregate_constant(
        [int_constant_of(value_type, value), zero(flag_type)], typ
    )


def _funnel(
    ctx: SimplifyContext, name: str, arguments: Sequence[Term], typ: LLVMType
) -> Simplified | None:
    """integer-builtin.funnel-shift and integer-builtin.funnel-reconstruct."""
    a, b, amount = arguments[0], arguments[1], arguments[2]
    if undef(ctx, a) and undef(ctx, b):
        return UndefValue(type=typ)
    chosen = a if name == "llvm.fshl" else b
    if undef(ctx, amount):
        return chosen
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    bits = element.bits
    count = _complete(amount)
    if count is not None and count % bits == 0:
        return chosen
    if is_zero(a) and is_zero(b):
        return zero(typ)
    if is_all_ones(a) and is_all_ones(b):
        return all_ones(typ)
    # fshl/fshr (lshr X, C1), (shl X, C2), S with C1 + C2 == W
    low, high = binary_operands(a, I_LShr), binary_operands(b, I_Shl)
    if (
        low is not None
        and high is not None
        and same(low[0], high[0])
        and count is not None
    ):
        c1, c2 = _complete(low[1]), _complete(high[1])
        shift = c1 if name == "llvm.fshl" else c2
        if (
            c1 is not None
            and c2 is not None
            and c1 + c2 == bits
            and count % bits == shift
        ):
            return low[0]
    return None


def _fixed_point(
    ctx: SimplifyContext, arguments: Sequence[Term], typ: LLVMType
) -> Simplified | None:
    """integer-builtin.fixed-point-mul."""
    x, y, scale_term = arguments[0], arguments[1], arguments[2]
    if as_constant(x) is not None:
        x, y = y, x
    if is_zero(y) or undef(ctx, y):
        return zero(typ)
    scale = splat(scale_term)
    element = scalar(typ)
    assert isinstance(element, IntegerType)
    if scale is not None and scale < element.bits - 1 and splat(y) == 1 << scale:
        return x
    return None


def _callee_name(term: Term) -> str | None:
    """The base name of the intrinsic a call's callee operand names."""
    target = producer(term, I_Global)
    if target is None:
        return None
    source = target.properties
    if not isinstance(source, LLVMSource) or not isinstance(source.value, Function):
        return None
    name = source.value.name
    return intrinsic_base(name) if name.startswith("llvm.") else None


def simplify_call(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """integer_builtins.md for calls of integer intrinsics."""
    if not operands or typ is None:
        return None
    name = _callee_name(operands[0])
    if name is None:
        return None
    arguments = [
        operand
        for operand in operands[1:]
        if isinstance(operand, Constant) or operand.type is not type_state
    ]
    constants = [as_constant(argument) for argument in arguments]
    defined = [constant for constant in constants if constant is not None]
    if arguments and len(defined) == len(arguments):
        folded = fold_intrinsic(name, defined, typ)
        if folded is not None:
            return folded
    if name in POISON_PROPAGATING and any(is_poison(a) for a in arguments):
        return PoisonValue(type=typ)
    element = scalar(typ.element_types[0] if isinstance(typ, StructType) else typ)
    if not isinstance(element, IntegerType):
        return None
    if name in ("llvm.fshl", "llvm.fshr") and len(arguments) == 3:
        return _funnel(ctx, name, arguments, typ)
    if name in ("llvm.smul.fix", "llvm.smul.fix.sat") and len(arguments) == 3:
        return _fixed_point(ctx, arguments, typ)
    if name in ("llvm.ctpop", "llvm.bswap", "llvm.bitreverse") and arguments:
        return _unary(ctx, name, arguments[0], typ)
    if len(arguments) == 2:
        return _binary(ctx, name, arguments[0], arguments[1], typ)
    return None
