"""NEON choices for the shared fixed-vector legalizer.

Pieces use one D or Q register. Padding belongs only to the
register representation. The memory and ABI boundaries keep their own
widths. The caller checks the NEON feature and excludes scalable types
before asking the shared pass to split a graph.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, Value
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.generic_build import build_constant, build_splat, build_value, function_of
from isel.generic_ext_ops import I_FMA
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    I_Add,
    I_And,
    I_AShr,
    I_BitCast,
    I_BuiltinCall,
    I_Call,
    I_Constant,
    I_ExtractElement,
    I_FAdd,
    I_FCmp,
    I_FDiv,
    I_FMul,
    I_FNeg,
    I_FPExt,
    I_FPToSI,
    I_FPToUI,
    I_FPTrunc,
    I_Freeze,
    I_FSub,
    I_ICmp,
    I_InsertElement,
    I_IntToPtr,
    I_Invoke,
    I_Load,
    I_LShr,
    I_Mul,
    I_Or,
    I_PtrToAddr,
    I_PtrToInt,
    I_SDiv,
    I_Select,
    I_SExt,
    I_Shl,
    I_ShuffleVector,
    I_SIToFP,
    I_SRem,
    I_Store,
    I_Sub,
    I_Trunc,
    I_UDiv,
    I_UIToFP,
    I_URem,
    I_Xor,
    I_ZExt,
    LLVMValueType,
)
from isel.magic_division import (
    UnsignedDivision,
    is_power_of_two,
    signed_division,
    unsigned_division,
)
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import (
    OperationAction,
    TypeAction,
    VectorLegalizationPolicy,
)
from llvm_ir.constants import ConstantInt, ConstantVector, PoisonValue, UndefValue
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
)
from mir.mioperation import MIOperationName, MIOperationProperties

VECTOR_BINARY: dict[OperationName, str] = {
    I_Add: "add",
    I_Sub: "sub",
    I_Mul: "mul",
    I_And: "and",
    I_Or: "orr",
    I_Xor: "eor",
    I_Shl: "shl",
    I_LShr: "ushr",
    I_AShr: "sshr",
}
FLOAT_VECTOR_OPS: dict[OperationName, str] = {
    I_FAdd: "fadd",
    I_FSub: "fsub",
    I_FDiv: "fdiv",
    I_FMul: "fmul",
    I_FNeg: "fneg",
    I_FMA: "fmla",
}
FP_CONVERSIONS: dict[OperationName, str] = {
    I_FPExt: "fcvtl",
    I_FPTrunc: "fcvtn",
    I_FPToSI: "fcvtzs",
    I_FPToUI: "fcvtzu",
    I_SIToFP: "scvtf",
    I_UIToFP: "ucvtf",
}


def lane_conversion(op: Operation) -> bool:
    """NEON converts S or D lanes. Keep i64 to float on the scalar
    path since an intermediate double could round twice."""
    if op.name not in FP_CONVERSIONS:
        return False
    src, dst = g.value_type(op.operands[0].value), g.value_type(op.results[0])
    if not isinstance(src, VectorType) or not isinstance(dst, VectorType):
        return False
    if src.num_elements == 1:
        return {src.element_type, dst.element_type} == {typ_double, IntegerType(64)}
    if op.name in (I_FPExt, I_FPTrunc):
        return bool(float_lane(src) and float_lane(dst))
    to_float = op.name in (I_SIToFP, I_UIToFP)
    number, integer = (dst, src) if to_float else (src, dst)
    lane = integer.element_type
    # An odd i64 result would leave one float in a sub-D piece.
    if (
        not to_float
        and lane == IntegerType(64)
        and float_lane(number) == 32
        and src.num_elements % 2
    ):
        return False
    return (
        isinstance(lane, IntegerType)
        and lane.bits in (32, 64)
        and float_lane(number) in (32, 64)
        and not (to_float and lane.bits > float_lane(number))
    )


VECTOR_TRANSFERS = frozenset(
    (
        I_BitCast,
        I_Freeze,
        I_Load,
        I_Store,
        I_ShuffleVector,
        I_InsertElement,
        I_ExtractElement,
        I_PtrToAddr,
        I_PtrToInt,
        I_IntToPtr,
    )
)


def native_integer_vector(typ: VectorType) -> bool:
    """One integer D or Q value, including the one-lane D view."""
    lane = typ.element_type
    return (
        not typ.scalable
        and isinstance(lane, IntegerType)
        and lane.bits in (8, 16, 32, 64)
        and lane.bits * typ.num_elements in (64, 128)
    )


def float_lane(typ: VectorType) -> int:
    if typ.element_type is typ_float:
        return 32
    if typ.element_type is typ_double:
        return 64
    return 0


def pointer_pair(typ: VectorType) -> bool:
    """Two integral addresses in a Q register, in address space zero."""
    return (
        not typ.scalable
        and typ.num_elements == 2
        and isinstance(typ.element_type, PointerType)
        and typ.element_type.address_space_id == 0
    )


def _address_lanes(typ: VectorType) -> bool:
    """Integral addresses in address space zero, an even number of them."""
    return (
        not typ.scalable
        and typ.num_elements % 2 == 0
        and isinstance(typ.element_type, PointerType)
        and typ.element_type.address_space_id == 0
    )


def _short_bits(typ: VectorType) -> int:
    if (
        not typ.scalable
        and typ.num_elements in (2, 4)
        and isinstance(typ.element_type, IntegerType)
        and typ.element_type.bits in (8, 16)
    ):
        bits = typ.num_elements * typ.element_type.bits
        return bits if bits < 64 else 0
    return 0


def short_bits(value: Value) -> int:
    typ = value.type
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, VectorType):
        return _short_bits(typ.llvm_type)
    return 0


def _whole_cast(src: VectorType, dst: VectorType, short: bool) -> bool:
    """Use whole registers, or their low H and S lanes for short casts."""
    a, b = src.element_type, dst.element_type
    return (
        isinstance(a, IntegerType)
        and a.bits in (8, 16, 32, 64)
        and isinstance(b, IntegerType)
        and b.bits in (8, 16, 32, 64)
        and (
            min(a.bits, b.bits) * src.num_elements % 64 == 0
            or (
                short
                and min(a.bits, b.bits) * src.num_elements in (16, 32)
                and src.num_elements in (2, 4)
            )
        )
    )


def doubleword_minmax(op: Operation) -> bool:
    if op.name is not I_BuiltinCall:
        return False
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.smin.", "llvm.smax.", "llvm.umin.", "llvm.umax.")):
        return False
    props = g.call_properties(op)
    typ = props.function_type.return_type
    return (
        not props.bundles
        and isinstance(typ, VectorType)
        and not typ.scalable
        and typ.element_type == IntegerType(64)
    )


_DIVISIONS = frozenset((I_SDiv, I_UDiv, I_SRem, I_URem))


def _divisor_lanes(value: Value, bits: int) -> list[int] | None:
    """The lanes of a constant divisor as unsigned numbers of `bits` bits,
    undefined lanes (those of a widened vector's padding) taking the value
    of the first defined one; None for anything else."""
    payload = g.payload(value) if g.matches(value, I_Constant) else None
    if not isinstance(payload, ConstantVector):
        return None
    lanes: list[int | None] = []
    for c in payload.operands:
        if isinstance(c, (UndefValue, PoisonValue)):
            lanes.append(None)
        elif isinstance(c, ConstantInt):
            lanes.append(c.value & ((1 << bits) - 1))
        else:
            return None
    first = next((d for d in lanes if d is not None), None)
    if first is None:
        return None
    return [first if d is None else d for d in lanes]


def _divisors(op: Operation) -> list[int] | None:
    """The lanes of the constant divisor of a division that
    `divide_by_constant()` rewrites, as signed or unsigned numbers of the
    lanes' width; None for any other operation. Lanes of 8, 16 or 32 bits
    may hold any divisor but zero. NEON has no product of doublewords, so
    only a power of two in every lane divides them here; others stay
    scalar, as in llc."""
    if op.name not in _DIVISIONS:
        return None
    typ = g.value_type(op.results[0])
    if not isinstance(typ, VectorType) or typ.scalable:
        return None
    lane = typ.element_type
    if not isinstance(lane, IntegerType) or lane.bits not in (8, 16, 32, 64):
        return None
    bits = lane.bits
    divisors = _divisor_lanes(op.operands[1].value, bits)
    if divisors is None or 0 in divisors:
        return None
    signed = op.name in (I_SDiv, I_SRem)
    if signed:
        divisors = [d - (1 << bits) if d >> (bits - 1) else d for d in divisors]
    if bits == 64:
        divisor = divisors[0]
        if len(set(divisors)) != 1 or not is_power_of_two(abs(divisor)):
            return None
        if signed and divisor == -(1 << 63):
            return None
    return divisors


def constant_division(op: Operation) -> bool:
    """A division whose native pieces `divide_by_constant()` rewrites, so
    that legalization splits or widens it rather than going lane by lane."""
    return _divisors(op) is not None


def _binary(op: Operation, name: MIOperationName, a: Value, b: Value) -> Value:
    typ = g.value_type(a)
    return build_value(op.block, name, typ, [a, b], BinOpProperties())


def _splat(op: Operation, typ: VectorType, value: int) -> Value:
    return build_splat(function_of(op), typ, value)


def _lanes(op: Operation, typ: VectorType, values: list[int]) -> Value:
    """A constant of `typ` with lanes `values`, a splat if they are equal."""
    if len(set(values)) == 1:
        return _splat(op, typ, values[0])
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    top = 1 << lane.bits
    constant = ConstantVector(
        typ,
        [
            ConstantInt(lane, v % top - (top if v % top >= top >> 1 else 0))
            for v in values
        ],
    )
    return build_constant(function_of(op), constant)


def _shuffle(
    op: Operation, typ: VectorType, a: Value, b: Value, lanes: list[int]
) -> Value:
    function = function_of(op)
    indices = ConstantVector(
        VectorType(IntegerType(32), len(lanes)),
        [ConstantInt(IntegerType(32), lane) for lane in lanes],
    )
    return build_value(
        op.block,
        I_ShuffleVector,
        typ,
        [a, b, build_constant(function, indices)],
        MIOperationProperties(),
    )


def _widening_product(op: Operation, x: Value, magic: Value, *, signed: bool) -> Value:
    """`llvm.aarch64.neon.smull` or `umull` of two D vectors."""
    typ = g.value_type(x)
    assert isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType)
    wide = VectorType(IntegerType(2 * typ.element_type.bits), typ.num_elements)
    name = f"llvm.aarch64.neon.{'s' if signed else 'u'}mull.v{wide.num_elements}i"
    name += str(wide.element_type.bits)  # ty: ignore[unresolved-attribute]
    return build_value(
        op.block,
        I_BuiltinCall,
        wide,
        [x, magic],
        BuiltinCallProperties(
            function_type=FunctionType(wide, (typ, typ), False),
            callee_name=name,
            num_arguments=2,
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )


def _multiply_high(op: Operation, x: Value, magic: list[int], *, signed: bool) -> Value:
    """The high half of each lane's product with `magic`, as llc forms it:
    SMULL or UMULL of the D halves (SMULL2 for the high one), and UZP2 of
    the odd lanes of the products."""
    typ = g.value_type(x)
    assert isinstance(typ, VectorType)
    n = typ.num_elements
    lanes = list(range(1, 2 * n, 2))
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    if n * lane.bits == 64:
        product = _widening_product(op, x, _lanes(op, typ, magic), signed=signed)
        parts = _bitcast(op, product, VectorType(typ.element_type, 2 * n))
        return _shuffle(op, typ, parts, parts, lanes[:n])
    half = VectorType(typ.element_type, n // 2)
    # Halves of a Q splat, so that the high product is SMULL2 of two Q
    # registers.
    factor = _lanes(op, typ, magic)
    pieces = []
    for first in (0, n // 2):
        indices = list(range(first, first + n // 2))
        piece = _shuffle(op, half, x, x, indices)
        piece_factor = _shuffle(op, half, factor, factor, indices)
        product = _widening_product(op, piece, piece_factor, signed=signed)
        pieces.append(_bitcast(op, product, typ))
    return _shuffle(op, typ, pieces[0], pieces[1], lanes)


def _bitcast(op: Operation, value: Value, typ: VectorType) -> Value:
    return build_value(op.block, I_BitCast, typ, [value], CastProperties())


def divide_by_constant(op: Operation) -> bool:
    """A division or remainder of native integer lanes by a constant, after
    LLVM's `BuildSDIVPow2`, `BuildSDIV` and `BuildUDIV` with the numbers of
    isel/magic_division.py. A splat power of two is shifts: the sign's bias
    added below the shift for a signed one (`cmlt`, `usra`, `sshr`), the
    remainder what the shifted-out bits leave; a splat of the most negative
    number is a compare. Other divisors, the same in every lane or not, are
    the high half of a product with each lane's magic number
    (`_multiply_high()`), the plans' corrections and shifts, and the
    remainder `x - q * d`."""
    divisors = _divisors(op)
    if divisors is None:
        return False
    typ = g.value_type(op.results[0])
    assert isinstance(typ, VectorType)
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    signed = op.name in (I_SDiv, I_SRem)
    if len(set(divisors)) == 1 and divisors[0] == -(1 << (bits - 1)):
        # Before splitting, so that the compare's mask is legalized.
        replace_pure(op, _divide_by_smallest(op, typ, op.operands[0].value))
        return True
    if _short_bits(typ):
        # Lanes of a short vector sit in wider ones already: divide them
        # extended, as llc promotes them, and keep the low halves.
        wide = VectorType(IntegerType(2 * bits), typ.num_elements)
        extend = I_SExt if signed else I_ZExt
        x = build_value(
            op.block, extend, wide, [op.operands[0].value], CastProperties()
        )
        assert isinstance(op.name, MIOperationName)
        division = build_value(
            op.block,
            op.name,
            wide,
            [x, _lanes(op, wide, divisors)],
            op.props(BinOpProperties),
        )
        replace_pure(
            op, build_value(op.block, I_Trunc, typ, [division], CastProperties())
        )
        divide_by_constant(g.operation(division))
        return True
    if not native_integer_vector(typ):
        return False
    x = op.operands[0].value
    divisor = divisors[0]
    splat = len(set(divisors)) == 1
    if splat and abs(divisor) == 1:
        # The dividend, its negation, or no remainder.
        if op.name in (I_SRem, I_URem):
            result = _splat(op, typ, 0)
        elif divisor == 1:
            result = x
        else:
            result = _binary(op, I_Sub, _splat(op, typ, 0), x)
    elif not signed and all(is_power_of_two(d) for d in divisors) and not splat:
        # Different powers of two: USHL by the negated counts, or AND.
        if op.name is I_UDiv:
            counts = [d.bit_length() - 1 for d in divisors]
            result = _shift_right(op, typ, x, counts, signed=False)
        else:
            result = _binary(op, I_And, x, _lanes(op, typ, [d - 1 for d in divisors]))
    elif splat and is_power_of_two(abs(divisor)):
        result = _divide_by_power_of_two(op, typ, x, divisor)
    else:
        if signed:
            q = _signed_quotient(op, typ, x, divisors)
        else:
            q = _unsigned_quotient(op, typ, x, divisors)
        if op.name in (I_SRem, I_URem):
            product = _binary(op, I_Mul, q, _lanes(op, typ, divisors))
            q = _binary(op, I_Sub, x, product)
        result = q
    replace_pure(op, result)
    return True


def _divide_by_smallest(op: Operation, typ: VectorType, x: Value) -> Value:
    """Division by the most negative number: one where the dividend is that
    number, else zero (CMEQ, USHR); the remainder the dividend but there
    (CMEQ, BIC). The compare's lanes are full width already, as
    `lower_masks()` leaves them."""
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    mask_type = VectorType(IntegerType(1), typ.num_elements)
    equal = build_value(
        op.block,
        I_ICmp,
        mask_type,
        [x, _splat(op, typ, -(1 << (bits - 1)))],
        CompareProperties(pred=Predicate.EQ),
    )
    lanes = build_value(op.block, I_SExt, typ, [equal], CastProperties())
    if op.name is I_SDiv:
        return _binary(op, I_LShr, lanes, _splat(op, typ, bits - 1))
    return _binary(op, I_And, x, _binary(op, I_Xor, lanes, _splat(op, typ, -1)))


def _divide_by_power_of_two(
    op: Operation, typ: VectorType, x: Value, divisor: int
) -> Value:
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    magnitude = abs(divisor)
    shift = magnitude.bit_length() - 1
    if op.name is I_UDiv:
        return _binary(op, I_LShr, x, _splat(op, typ, shift))
    if op.name is I_URem:
        return _binary(op, I_And, x, _splat(op, typ, magnitude - 1))
    sign = _binary(op, I_AShr, x, _splat(op, typ, bits - 1))
    bias = _binary(op, I_LShr, sign, _splat(op, typ, bits - shift))
    biased = _binary(op, I_Add, x, bias)
    if op.name is I_SDiv:
        result = _binary(op, I_AShr, biased, _splat(op, typ, shift))
        if divisor < 0:
            result = _binary(op, I_Sub, _splat(op, typ, 0), result)
        return result
    rounded = _binary(op, I_And, biased, _splat(op, typ, -magnitude))
    return _binary(op, I_Sub, x, rounded)


def _signed_quotient(
    op: Operation, typ: VectorType, x: Value, divisors: list[int]
) -> Value:
    """`BuildSDIV`: per lane the magic number, a factor of the dividend to
    add (-1, 0 or 1), the shift, and whether the sign's bit is added; a
    divisor of 1 or -1 has magic number 0 and the dividend as factor."""
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    magic, factor, shift, sign = [], [], [], []
    for d in divisors:
        if d in (1, -1):
            magic.append(0)
            factor.append(d)
            shift.append(0)
            sign.append(0)
            continue
        plan = signed_division(d, bits)
        magic.append(plan.magic)
        factor.append(
            1 if d > 0 and plan.magic < 0 else -1 if d < 0 < plan.magic else 0
        )
        shift.append(plan.shift)
        sign.append(-1)
    q = _multiply_high(op, x, magic, signed=True)
    if set(factor) == {1}:
        q = _binary(op, I_Add, q, x)
    elif set(factor) == {-1}:
        q = _binary(op, I_Sub, q, x)
    elif any(factor):
        q = _binary(op, I_Add, q, _binary(op, I_Mul, x, _lanes(op, typ, factor)))
    if any(shift):
        q = _shift_right(op, typ, q, shift, signed=True)
    if any(sign):
        top = _binary(op, I_LShr, q, _splat(op, typ, bits - 1))
        if not all(sign):
            top = _binary(op, I_And, top, _lanes(op, typ, sign))
        q = _binary(op, I_Add, q, top)
    return q


def _shift_right(
    op: Operation, typ: VectorType, x: Value, counts: list[int], *, signed: bool
) -> Value:
    """`x` shifted right by `counts`: a shift by a splat, or by different
    counts SSHL or USHL by their negations, as llc folds the negation into
    the constant."""
    if len(set(counts)) == 1:
        return _binary(op, I_AShr if signed else I_LShr, x, _splat(op, typ, counts[0]))
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    kind = "sshl" if signed else "ushl"
    return build_value(
        op.block,
        I_BuiltinCall,
        typ,
        [x, _lanes(op, typ, [-c for c in counts])],
        BuiltinCallProperties(
            function_type=FunctionType(typ, (typ, typ), False),
            callee_name=f"llvm.aarch64.neon.{kind}.v{typ.num_elements}i{lane.bits}",
            num_arguments=2,
            attributes=UNORDERED_ATTRIBUTES,
        ),
    )


def _unsigned_quotient(
    op: Operation, typ: VectorType, x: Value, divisors: list[int]
) -> Value:
    """`BuildUDIV` with the plans of `unsigned_division()`: per lane a first
    shift, the saturating increment (UQADD), the magic number and the last
    shift. A power of two `2^k` is the high half of the product with
    `2^(width-k)`; a divisor of 1 takes the dividend's lane at the end."""
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    bits = lane.bits
    pre, increment, magic, shift = [], [], [], []
    for d in divisors:
        if d == 1:
            plan = UnsignedDivision(0, 0, False)
        elif is_power_of_two(d):
            plan = UnsignedDivision(1 << (bits - d.bit_length() + 1), 0, False)
        else:
            plan = unsigned_division(d, bits)
        pre.append(plan.pre_shift)
        increment.append(int(plan.increment))
        magic.append(plan.magic)
        shift.append(plan.shift)
    dividend = x
    if any(pre):
        dividend = _shift_right(op, typ, dividend, pre, signed=False)
    if any(increment):
        # x + 1, saturating at the largest dividend, which the magic
        # number divides as well (UQADD).
        dividend = build_value(
            op.block,
            I_BuiltinCall,
            typ,
            [dividend, _lanes(op, typ, increment)],
            BuiltinCallProperties(
                function_type=FunctionType(typ, (typ, typ), False),
                callee_name=f"llvm.uadd.sat.v{typ.num_elements}i{bits}",
                num_arguments=2,
                attributes=UNORDERED_ATTRIBUTES,
            ),
        )
    q = _multiply_high(op, dividend, magic, signed=False)
    if any(shift):
        q = _shift_right(op, typ, q, shift, signed=False)
    if 1 in divisors:
        n = typ.num_elements
        q = _shuffle(
            op, typ, x, q, [i if d == 1 else n + i for i, d in enumerate(divisors)]
        )
    return q


def variable_lane(op: Operation) -> bool:
    """A lane read or written at a variable index, which goes through a
    stack slot, as llc's lowering leaves it."""
    return (
        op.name in (I_ExtractElement, I_InsertElement)
        and g.int_constant(op.operands[-1].value) is None
    )


def must_unroll(op: Operation) -> bool:
    """Operations that need scalar lanes even at a legal register width:
    NEON has no integer division and no product of doublewords."""
    if constant_division(op):
        return False
    if op.name is I_Mul or op.name in _DIVISIONS:
        typ = g.value_type(op.results[0])
        return isinstance(typ, VectorType) and (
            op.name is not I_Mul or typ.element_type == IntegerType(64)
        )
    return _scalar_saturation(op)


def _scalar_saturation(op: Operation) -> bool:
    """Use the scalar saturating conversion for unequal lane widths.
    A plain truncation would wrap after saturating to the wider type."""
    if op.name is not I_BuiltinCall or not op.results:
        return False
    name = op.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.fptosi.sat.v", "llvm.fptoui.sat.v")):
        return False
    typ = g.value_type(op.results[0])
    args = g.call_arguments(op)
    if not isinstance(typ, VectorType) or typ.scalable or len(args) != 1:
        return False
    source = g.value_type(args[0])
    return (
        isinstance(source, VectorType)
        and float_lane(source) != 0
        and typ.element_type != IntegerType(float_lane(source))
    )


def _stage_narrow_conversion(op: Operation) -> None:
    """Make narrow int conversions through i32. The final truncation
    keeps every defined FP-to-int result. Extension to i32 is exact."""
    value = op.operands[0].value
    src, dst = g.value_type(value), g.value_type(op.results[0])
    if not isinstance(src, VectorType) or not isinstance(dst, VectorType):
        return
    to_float = op.name in (I_SIToFP, I_UIToFP)
    number, integer = (dst, src) if to_float else (src, dst)
    lane = integer.element_type
    if (
        not float_lane(number)
        or not isinstance(lane, IntegerType)
        or lane.bits not in (8, 16)
    ):
        return
    if to_float:
        extend = I_SExt if op.name is I_SIToFP else I_ZExt
        bits = lane.bits
        while bits < 32:
            bits *= 2
            typ = VectorType(IntegerType(bits), src.num_elements)
            value = build_value(op.block, extend, typ, [value], CastProperties())
        op.operands[0].set(value)
    else:
        assert isinstance(op.name, MIOperationName)
        typ = VectorType(IntegerType(32), src.num_elements)
        value = build_value(op.block, op.name, typ, [value], op.props(CastProperties))
        op.name = I_Trunc
        op.properties = CastProperties()
        op.operands[0].set(value)


def stage_cast(op: Operation) -> None:
    """Make one doubling or halving per cast. The shared splitter then
    takes a D half of each Q or joins two narrowed halves with a shuffle."""
    if op.name in (I_SIToFP, I_UIToFP, I_FPToSI, I_FPToUI):
        _stage_narrow_conversion(op)
    name = op.name
    if name not in (I_SExt, I_ZExt, I_Trunc):
        return
    assert isinstance(name, MIOperationName)
    value = op.operands[0].value
    src = g.value_type(value)
    dst = g.value_type(op.results[0])
    if (
        not isinstance(src, VectorType)
        or not isinstance(dst, VectorType)
        or not _whole_cast(src, dst, True)
    ):
        return
    assert isinstance(src.element_type, IntegerType) and isinstance(
        dst.element_type, IntegerType
    )
    bits, end = src.element_type.bits, dst.element_type.bits
    while max(bits, end) > 2 * min(bits, end):
        bits = bits // 2 if name is I_Trunc else bits * 2
        typ = VectorType(IntegerType(bits), src.num_elements)
        value = build_value(op.block, name, typ, [value], CastProperties())
    op.operands[0].set(value)


class NeonPolicy(VectorLegalizationPolicy):
    """Use independent Q pieces and the smallest register for a tail."""

    __slots__ = ("short",)

    def memory_piece(self, size: int) -> Type | None:
        # LDR or STR of a D, S or H register, as llc loads a short vector;
        # a lane 0 of a float is the register itself.
        return {8: typ_double, 4: typ_float, 2: IntegerType(16)}.get(size)

    def __init__(self, *, short: bool = False) -> None:
        self.short = short

    def for_component(
        self, component: list[Operation], arguments: list[Value], layout: DataLayout
    ) -> NeonPolicy:
        """Only loads, stores and casts understand the partial D view.
        Leave graphs with other short users to the normal lane legalizer."""
        if any(short_bits(arg) for arg in arguments):
            return self
        # Widening a different tail may create short temporaries of its
        # own. They need the normal legalization, even in a graph which
        # also contains a short cast.
        found = False
        for op in component:
            for value in (*op.results, *g.data_inputs(op)):
                if not short_bits(value):
                    typ = value.type
                    if (
                        isinstance(typ, LLVMValueType)
                        and isinstance(typ.llvm_type, VectorType)
                        and self.type_action(typ.llvm_type, layout) is TypeAction.WIDEN
                    ):
                        return self
                    continue
                found = True
                if value.owner.name not in (
                    I_Load,
                    I_ZExt,
                    I_SExt,
                    I_Trunc,
                ) or op.name not in (I_Load, I_Store, I_Trunc, I_SExt, I_ZExt):
                    return self
        return _SHORT if found else self

    def type_action(self, typ: VectorType, layout: DataLayout) -> TypeAction:
        if (
            (self.short and _short_bits(typ))
            or pointer_pair(typ)
            or (not typ.scalable and typ.element_type == IntegerType(1))
        ):
            return TypeAction.LEGAL
        if not typ.scalable and (bits := float_lane(typ)):
            if typ.num_elements == 1:
                return TypeAction.SCALARIZE
            width = typ.num_elements * bits
            if width in (64, 128):
                return TypeAction.LEGAL
            return TypeAction.SPLIT if width % 128 == 0 else TypeAction.WIDEN
        lane = typ.element_type
        if _address_lanes(typ):
            # Pairs of addresses, as llc takes them as doublewords. An odd
            # count stays scalar: doublewords split into a pair and a D
            # register, which no address piece matches.
            return TypeAction.SPLIT

        if (
            typ.scalable
            or not isinstance(lane, IntegerType)
            or lane.bits not in (8, 16, 32, 64)
        ):
            return TypeAction.SCALARIZE
        if native_integer_vector(typ):
            return TypeAction.LEGAL
        if typ.num_elements * lane.bits % 64 == 0:
            return TypeAction.SPLIT
        return TypeAction.WIDEN

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[VectorType, ...]:
        if self.type_action(typ, layout) is TypeAction.LEGAL:
            return (typ,)
        lane = typ.element_type
        bits = 64 if _address_lanes(typ) else float_lane(typ)
        if not bits:
            assert isinstance(lane, IntegerType) and lane.bits in (8, 16, 32, 64)
            bits = lane.bits
        lanes = 128 // bits
        whole, rest = divmod(typ.num_elements, lanes)
        parts = (VectorType(lane, lanes),) * whole
        if rest:
            parts += (
                VectorType(
                    lane,
                    lanes // 2
                    if lane is not typ_double and rest <= lanes // 2
                    else lanes,
                ),
            )
        return parts

    def operation_action(
        self, operation: Operation, layout: DataLayout
    ) -> OperationAction:
        if operation.name in (I_SExt, I_ZExt, I_Trunc):
            src = g.value_type(operation.operands[0].value)
            dst = g.value_type(operation.results[0])
            if (
                isinstance(src, VectorType)
                and isinstance(dst, VectorType)
                and (
                    src.element_type == IntegerType(1)
                    or _whole_cast(src, dst, self.short)
                )
            ):
                return OperationAction.LEGAL
            return OperationAction.UNROLL
        if variable_lane(operation):
            return OperationAction.STACK
        if doubleword_minmax(operation):
            return OperationAction.EXPAND
        if constant_division(operation):
            return OperationAction.LEGAL
        if must_unroll(operation):
            return OperationAction.UNROLL
        if lane_conversion(operation):
            return OperationAction.LEGAL
        if operation.name in FLOAT_VECTOR_OPS or operation.name in (
            I_ICmp,
            I_FCmp,
            I_Select,
            I_BuiltinCall,
        ):
            return OperationAction.LEGAL
        if operation.name in VECTOR_TRANSFERS or operation.name in VECTOR_BINARY:
            return OperationAction.LEGAL
        if operation.name in (I_Call, I_Invoke):
            # Its vectors are in D and Q registers (aarch64/isel/boundary.py).
            return OperationAction.LEGAL
        return OperationAction.UNROLL


NEON = NeonPolicy()
_SHORT = NeonPolicy(short=True)
