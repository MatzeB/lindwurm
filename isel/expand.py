"""Generic expression builders used by MIR rewrites before legalization.

Return a replacement in the anchor's real block, or None when no rule applies.
The caller replaces data/state uses and erases the original operation.
Intrinsic builders require an I_BuiltinCall; the registered call dispatcher enforces
that precondition. Callee/type checks still select among the expansion families.
"""

from __future__ import annotations

from ir.ir import Operation, OperationName, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties
from isel.rewrite_utils import (
    declare_function,
    emit,
    emit_constant,
    emit_iconst,
    function_of,
)
from llvm_ir.constants import Constant, ConstantExpr, ConstantExprOpcode
from llvm_ir.instructions import FLAG_NSW, FLAG_NUW, Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    VectorType,
    typ_double,
    typ_float,
    typ_x86_fp80,
)

_SATURATING = ("llvm.uadd.sat", "llvm.usub.sat", "llvm.sadd.sat", "llvm.ssub.sat")


def expand_odd_bitreverse(value: Operation) -> Operation | None:
    """Reverse an odd-width scalar through the next supported byte width.

    Zero-extension puts the input in the low bits. Reversal moves it to the
    high bits, so shift right by the added width before truncation. Keep the
    widened intrinsic intact for target-specific bitreverse selection.
    """
    signature = g.call_properties(value).function_type
    typ = signature.return_type
    if not isinstance(typ, IntegerType) or typ.bits in (8, 16, 32, 64):
        return None
    name = value.props(BuiltinCallProperties).callee_name
    if name != f"llvm.bitreverse.i{typ.bits}":
        return None
    arguments = g.call_arguments(value)
    if (
        not 1 <= typ.bits <= 64
        or len(arguments) != 1
        or g.value_type(arguments[0]) != typ
        or signature.variable_arguments
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    width = next(bits for bits in (8, 16, 32, 64) if bits >= typ.bits)
    wide = IntegerType(width)
    operand = emit(value.block, generic_ops.I_ZExt, wide, arguments)
    signature = FunctionType(wide, (wide,), False)
    callee = declare_function(value, f"llvm.bitreverse.i{width}", signature)
    reversed_ = emit(
        value.block,
        generic_ops.I_Call,
        wide,
        (emit_constant(function_of(value), callee), operand),
        function_type=signature,
        num_arguments=1,
        argument_attributes=((),),
    )
    shifted = emit(
        value.block,
        generic_ops.I_LShr,
        wide,
        (reversed_, emit_iconst(function_of(value), wide, width - typ.bits)),
    )
    return emit(value.block, generic_ops.I_Trunc, typ, (shifted,))


def expand_integer_intrinsic(value: Operation) -> Operation | None:
    """Baseline expansions for saturating addition and subtraction and for
    population count, of integers up to 64 bits.

    A population count of an odd width counts the zero-extended value at
    the next byte width. Saturating arithmetic wraps and then selects the
    bound where it overflowed: the unsigned forms compare the result with an
    operand, the signed ones derive overflow from the signs, as LLVM's
    expandAddSubSat() does. Operands read twice are frozen.
    """
    if not isinstance(g.call_properties(value).function_type.return_type, IntegerType):
        return None
    typ = g.call_properties(value).function_type.return_type
    assert isinstance(typ, IntegerType)
    name = value.props(BuiltinCallProperties).callee_name
    stem = name.rsplit(".", 1)[0]
    if name != f"{stem}.i{typ.bits}" or stem not in ("llvm.ctpop", *_SATURATING):
        return None
    count = 1 if stem == "llvm.ctpop" else 2
    arguments = g.call_arguments(value)
    if (
        not 1 <= typ.bits <= 64
        or len(arguments) != count
        or any(g.value_type(v) != typ for v in arguments)
        or g.call_properties(value).function_type.variable_arguments
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    operands = [
        emit(value.block, generic_ops.I_Freeze, typ, (argument,))
        for argument in arguments
    ]
    if stem == "llvm.ctpop":
        return _population_count(value, operands[0], typ)
    return _saturating(value, stem, operands[0], operands[1], typ)


def _population_count(
    anchor: Operation, operand: Operation, typ: IntegerType
) -> Operation:
    width = next(bits for bits in (8, 16, 32, 64) if bits >= typ.bits)
    if width != typ.bits:
        wide = IntegerType(width)
        operand = emit(anchor.block, generic_ops.I_ZExt, wide, (operand,))
        counted = _population_count(anchor, operand, wide)
        return emit(anchor.block, generic_ops.I_Trunc, typ, (counted,))
    result = operand
    shift = 1
    while shift < typ.bits:
        mask = sum(((1 << shift) - 1) << i for i in range(0, typ.bits, 2 * shift))
        upper = emit(
            anchor.block,
            generic_ops.I_LShr,
            typ,
            (result, emit_iconst(function_of(anchor), typ, shift)),
        )
        lower = emit(
            anchor.block,
            generic_ops.I_And,
            typ,
            (result, emit_iconst(function_of(anchor), typ, mask)),
        )
        upper = emit(
            anchor.block,
            generic_ops.I_And,
            typ,
            (upper, emit_iconst(function_of(anchor), typ, mask)),
        )
        result = emit(anchor.block, generic_ops.I_Add, typ, (lower, upper))
        shift *= 2
    return result


def expand_deposit_extract(value: Operation) -> Operation | None:
    """`llvm.pdep` and `llvm.pext` of a scalar integer up to 64 bits in
    shifts, ANDs and XORs, as LLVM's expandPDEP() and expandPEXT() do
    (Hacker's Delight 7-4 and 7-5).

    `pext` compresses the selected bits towards bit 0 in log2(width)
    rounds, moving the bits that have to go an odd multiple of the round's
    distance; `pdep` computes the same move masks first, then runs the
    rounds backwards, from the farthest distance down, moving bits up. A
    move mask comes from the parallel suffix of the mask's complement, the
    XOR of all bits below each bit (LLVM's `clmul(x, -1)`), which takes
    log2(width) shifts and XORs. Operands read more than once are frozen.
    """
    typ = g.call_properties(value).function_type.return_type
    if not isinstance(typ, IntegerType):
        return None
    name = value.props(BuiltinCallProperties).callee_name
    stem = name.rsplit(".", 1)[0]
    if name != f"{stem}.i{typ.bits}" or stem not in ("llvm.pdep", "llvm.pext"):
        return None
    arguments = g.call_arguments(value)
    if (
        not 1 <= typ.bits <= 64
        or len(arguments) != 2
        or any(g.value_type(v) != typ for v in arguments)
        or g.call_properties(value).function_type.variable_arguments
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    source, mask = (
        emit(value.block, generic_ops.I_Freeze, typ, (argument,))
        for argument in arguments
    )
    if stem == "llvm.pext":
        return _extract_bits(value, source, mask, typ)
    return _deposit_bits(value, source, mask, typ)


def _not(anchor: Operation, operand: Operation, typ: IntegerType) -> Operation:
    return emit(
        anchor.block,
        generic_ops.I_Xor,
        typ,
        (operand, emit_iconst(function_of(anchor), typ, -1)),
    )


def _binary(
    anchor: Operation,
    name: OperationName,
    lhs: Operation,
    rhs: Operation | int,
    typ: IntegerType,
) -> Operation:
    operand = (
        emit_iconst(function_of(anchor), typ, rhs) if isinstance(rhs, int) else rhs
    )
    return emit(anchor.block, name, typ, (lhs, operand))


def _parallel_suffix(
    anchor: Operation, operand: Operation, typ: IntegerType
) -> Operation:
    """Each bit the XOR of itself and all bits below it."""
    result = operand
    shift = 1
    while shift < typ.bits:
        shifted = _binary(anchor, generic_ops.I_Shl, result, shift, typ)
        result = _binary(anchor, generic_ops.I_Xor, result, shifted, typ)
        shift *= 2
    return result


def _move_masks(
    anchor: Operation, mask: Operation, typ: IntegerType, shifts: list[int]
) -> list[Operation]:
    """The bits of `mask` that move by each of `shifts`, the powers of two
    below the width, in compression towards bit 0."""
    marks = _binary(
        anchor, generic_ops.I_Shl, _not(anchor, mask, typ), 1, typ
    )  # the zeros of the mask, counted at the bit above each
    moves = []
    for i, shift in enumerate(shifts):
        prefix = _parallel_suffix(anchor, marks, typ)
        move = _binary(anchor, generic_ops.I_And, prefix, mask, typ)
        moves.append(move)
        if i + 1 < len(shifts):
            kept = _binary(anchor, generic_ops.I_Xor, mask, move, typ)
            moved = _binary(anchor, generic_ops.I_LShr, move, shift, typ)
            mask = _binary(anchor, generic_ops.I_Or, kept, moved, typ)
            marks = _binary(
                anchor, generic_ops.I_And, marks, _not(anchor, prefix, typ), typ
            )
    return moves


def _shifts(typ: IntegerType) -> list[int]:
    return [1 << i for i in range((typ.bits - 1).bit_length())]


def _extract_bits(
    anchor: Operation, source: Operation, mask: Operation, typ: IntegerType
) -> Operation:
    result = _binary(anchor, generic_ops.I_And, source, mask, typ)
    shifts = _shifts(typ)
    for shift, move in zip(shifts, _move_masks(anchor, mask, typ, shifts), strict=True):
        moving = _binary(anchor, generic_ops.I_And, result, move, typ)
        kept = _binary(anchor, generic_ops.I_Xor, result, moving, typ)
        moved = _binary(anchor, generic_ops.I_LShr, moving, shift, typ)
        result = _binary(anchor, generic_ops.I_Or, kept, moved, typ)
    return result


def _deposit_bits(
    anchor: Operation, source: Operation, mask: Operation, typ: IntegerType
) -> Operation:
    shifts = _shifts(typ)
    moves = _move_masks(anchor, mask, typ, shifts)
    result = source
    for shift, move in reversed(list(zip(shifts, moves, strict=True))):
        shifted = _binary(anchor, generic_ops.I_Shl, result, shift, typ)
        kept = _binary(anchor, generic_ops.I_And, result, _not(anchor, move, typ), typ)
        moved = _binary(anchor, generic_ops.I_And, shifted, move, typ)
        result = _binary(anchor, generic_ops.I_Or, kept, moved, typ)
    return _binary(anchor, generic_ops.I_And, result, mask, typ)


def _select(
    anchor: Operation,
    predicate: Predicate,
    lhs: Operation | Value,
    rhs: Operation | Value,
    chosen: Operation | Value,
    other: Operation | Value,
    typ: IntegerType,
) -> Operation:
    """`lhs predicate rhs ? chosen : other`."""
    condition = emit(
        anchor.block, generic_ops.I_ICmp, IntegerType(1), (lhs, rhs), pred=predicate
    )
    return emit(anchor.block, generic_ops.I_Select, typ, (condition, chosen, other))


def _saturating(
    anchor: Operation, stem: str, lhs: Operation, rhs: Operation, typ: IntegerType
) -> Operation:
    signed = stem.startswith("llvm.s")
    adding = stem.endswith("add.sat")
    arithmetic = generic_ops.I_Add if adding else generic_ops.I_Sub
    bits = typ.bits
    result = emit(anchor.block, arithmetic, typ, (lhs, rhs))
    if not signed:
        # The sum wrapped if it is below an operand, the difference if the
        # subtrahend exceeds the minuend.
        if adding:
            minus_one = emit_iconst(function_of(anchor), typ, -1)
            return _select(anchor, Predicate.ULT, result, lhs, minus_one, result, typ)
        zero = emit_iconst(function_of(anchor), typ, 0)
        return _select(anchor, Predicate.ULT, lhs, rhs, zero, result, typ)
    # Overflow if the operands' signs agree (for a sum) or differ (for a
    # difference) and the result's sign differs from the first operand's.
    flipped = emit(anchor.block, generic_ops.I_Xor, typ, (lhs, result))
    other = emit(
        anchor.block,
        generic_ops.I_Xor,
        typ,
        (rhs, result) if adding else (lhs, rhs),
    )
    overflow = emit(anchor.block, generic_ops.I_And, typ, (flipped, other))
    # The bound on the first operand's side: its sign smeared, the largest
    # value flipped by it.
    sign = emit(
        anchor.block,
        generic_ops.I_AShr,
        typ,
        (lhs, emit_iconst(function_of(anchor), typ, bits - 1)),
    )
    bound = emit(
        anchor.block,
        generic_ops.I_Xor,
        typ,
        (sign, emit_iconst(function_of(anchor), typ, (1 << (bits - 1)) - 1)),
    )
    zero = emit_iconst(function_of(anchor), typ, 0)
    return _select(anchor, Predicate.SLT, overflow, zero, bound, result, typ)


def expand_constant_expression(value: Operation) -> Operation | None:
    """Select scalar constant casts/arithmetic using ordinary instruction rules.

    Keep global initializers intact; only expand an I_Constant in this function.
    Child constants become ordinary MIR definitions and are expanded in turn.
    """
    constant = g.payload(value.results[0])
    if not isinstance(constant, ConstantExpr) or isinstance(
        g.value_type(value.results[0]), VectorType
    ):
        return None
    casts = {
        ConstantExprOpcode.INTTOPTR: generic_ops.I_IntToPtr,
        ConstantExprOpcode.PTRTOINT: generic_ops.I_PtrToInt,
        ConstantExprOpcode.PTRTOADDR: generic_ops.I_PtrToInt,
        ConstantExprOpcode.BITCAST: generic_ops.I_BitCast,
        ConstantExprOpcode.ADDRSPACECAST: generic_ops.I_AddrSpaceCast,
        ConstantExprOpcode.TRUNC: generic_ops.I_Trunc,
    }
    binary = {
        ConstantExprOpcode.ADD: generic_ops.I_Add,
        ConstantExprOpcode.SUB: generic_ops.I_Sub,
        ConstantExprOpcode.XOR: generic_ops.I_Xor,
    }
    if constant.opcode not in casts and constant.opcode not in binary:
        return None
    operands: list[Constant] = []
    for operand in constant.operands:
        assert isinstance(operand, Constant)
        operands.append(operand)
    flags = (FLAG_NSW if constant.nsw else 0) | (FLAG_NUW if constant.nuw else 0)
    if constant.opcode in casts:
        return emit(
            value.block,
            casts[constant.opcode],
            g.value_type(value.results[0]),
            (emit_constant(function_of(value), operands[0]),),
            flags=flags,
        )
    return emit(
        value.block,
        binary[constant.opcode],
        g.value_type(value.results[0]),
        [emit_constant(function_of(value), operand) for operand in operands],
        flags=flags,
    )


def expand_fmuladd(value: Operation) -> Operation | None:
    """Expand scalar fmuladd when the target chooses separate mul/add.

    The caller selects llvm.fmuladd.f32/f64/f80. This is not valid for
    llvm.fma, which requires a single rounding.
    """
    name = value.props(BuiltinCallProperties).callee_name
    typ = {
        "llvm.fmuladd.f32": typ_float,
        "llvm.fmuladd.f64": typ_double,
        "llvm.fmuladd.f80": typ_x86_fp80,
    }[name]
    if (
        g.call_properties(value).function_type.return_type is not typ
        or len(g.call_arguments(value)) != 3
        or any(
            g.value_type(argument) is not typ for argument in g.call_arguments(value)
        )
        or g.call_properties(value).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {name}")
    a, b, c = g.call_arguments(value)
    # The call's fast-math flags hold for both halves, as LLVM's expansion.
    flags = value.props(generic_ops.CallProperties).flags or 0
    product = emit(value.block, generic_ops.I_FMul, typ, (a, b), flags=flags)
    return emit(value.block, generic_ops.I_FAdd, typ, (product, c), flags=flags)


def expand_minmax(value: Operation) -> Operation | None:
    """Expand scalar integer min/max to a comparison and select.

    Width legalization follows this expansion.
    Malformed recognized intrinsics are rejected before allocating expressions.
    """
    name = value.props(BuiltinCallProperties).callee_name
    stem = name.rsplit(".", 1)[0]
    predicates = {
        "llvm.smin": Predicate.SLT,
        "llvm.smax": Predicate.SGT,
        "llvm.umin": Predicate.ULT,
        "llvm.umax": Predicate.UGT,
    }
    if stem not in predicates:
        return None
    typ = g.call_properties(value).function_type.return_type
    arguments = g.call_arguments(value)
    if (
        not isinstance(typ, IntegerType)
        or name != f"{stem}.i{typ.bits}"
        or len(arguments) != 2
        or any(g.value_type(argument) != typ for argument in arguments)
        or g.call_properties(value).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid integer min/max intrinsic {name}")
    operands: list[Value | Operation] = []
    for argument in arguments:
        # The comparison and select must see the same choice for undef.
        # Keep integer constants visible to immediate-operand matching.
        if g.int_constant(argument) is None:
            argument = emit(value.block, generic_ops.I_Freeze, typ, (argument,))

        operands.append(argument)
    lhs, rhs = operands
    condition = emit(
        value.block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (
            lhs,
            rhs,
        ),
        pred=predicates[stem],
    )

    result = emit(
        value.block,
        generic_ops.I_Select,
        typ,
        (
            condition,
            lhs,
            rhs,
        ),
    )

    return result


def expand_three_way_compare(value: Operation) -> Operation | None:
    """Expand scalar `llvm.scmp`/`llvm.ucmp` to `zext(a > b) - zext(a < b)`:
    1, 0 or -1 in the result type, as LLVM's expandCMP() does.

    Both comparisons must see the same choice for undef, so non-constant
    operands are frozen. Width legalization follows this expansion.
    """
    name = value.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.scmp.", "llvm.ucmp.")):
        return None
    signed = name.startswith("llvm.scmp.")
    typ = g.call_properties(value).function_type.return_type
    arguments = g.call_arguments(value)
    if not isinstance(typ, IntegerType) or len(arguments) != 2:
        raise ValueError(f"Invalid three-way comparison {name}")
    operand_type = g.value_type(arguments[0])
    if (
        not isinstance(operand_type, IntegerType)
        or typ.bits < 2
        or name != f"{name.rsplit('.', 2)[0]}.i{typ.bits}.i{operand_type.bits}"
        or g.value_type(arguments[1]) != operand_type
        or g.call_properties(value).function_type.variable_arguments
    ):
        raise ValueError(f"Invalid three-way comparison {name}")
    operands: list[Value | Operation] = []
    for argument in arguments:
        if g.int_constant(argument) is None:
            argument = emit(
                value.block, generic_ops.I_Freeze, operand_type, (argument,)
            )
        operands.append(argument)
    lhs, rhs = operands
    flags = []
    for predicate in (
        (Predicate.SGT, Predicate.SLT) if signed else (Predicate.UGT, Predicate.ULT)
    ):
        condition = emit(
            value.block, generic_ops.I_ICmp, IntegerType(1), (lhs, rhs), pred=predicate
        )
        flags.append(emit(value.block, generic_ops.I_ZExt, typ, (condition,)))
    return emit(value.block, generic_ops.I_Sub, typ, (flags[0], flags[1]))


def expand_byte_funnel_shift(value: Operation) -> Operation | None:
    """Expand `llvm.fshl.i8`/`llvm.fshr.i8` of two different values, which
    x86 has no instruction for, as LLVM does: the two bytes side by side in
    a 32-bit value, shifted by the count modulo 8; a left funnel takes the
    second byte from the bottom. A rotate, of the same value twice, stays
    for `rol`/`ror`."""
    name = value.props(BuiltinCallProperties).callee_name
    if name not in ("llvm.fshl.i8", "llvm.fshr.i8"):
        return None
    arguments = g.call_arguments(value)
    if len(arguments) != 3 or any(
        g.value_type(argument) != IntegerType(8) for argument in arguments
    ):
        raise ValueError(f"Invalid funnel shift intrinsic {name}")
    first, second, count = arguments
    if first is second:
        return None
    wide = IntegerType(32)
    high = emit(value.block, generic_ops.I_ZExt, wide, (first,))
    high = emit(
        value.block,
        generic_ops.I_Shl,
        wide,
        (high, emit_iconst(function_of(value), wide, 8)),
    )
    low = emit(value.block, generic_ops.I_ZExt, wide, (second,))
    both = emit(value.block, generic_ops.I_Or, wide, (high, low))
    constant = g.int_constant(count)
    amount: Operation | Value
    if constant is not None:
        amount = emit_iconst(function_of(value), wide, constant & 7)
    else:
        amount = emit(value.block, generic_ops.I_ZExt, wide, (count,))
        amount = emit(
            value.block,
            generic_ops.I_And,
            wide,
            (amount, emit_iconst(function_of(value), wide, 7)),
        )
    if name == "llvm.fshl.i8":
        shifted = emit(value.block, generic_ops.I_Shl, wide, (both, amount))
        shifted = emit(
            value.block,
            generic_ops.I_LShr,
            wide,
            (shifted, emit_iconst(function_of(value), wide, 8)),
        )
    else:
        shifted = emit(value.block, generic_ops.I_LShr, wide, (both, amount))
    return emit(value.block, generic_ops.I_Trunc, IntegerType(8), (shifted,))


# llvm.is.fpclass's test bits.
_SIGNALING_NAN, _QUIET_NAN = 1 << 0, 1 << 1
# The other classes, each a pair of its negative and its positive test bit.
_SIGNED_CLASSES = ((2, 9), (3, 8), (4, 7), (5, 6))  # inf, normal, subnormal, zero


def _compare(
    anchor: Operation, predicate: Predicate, lhs: Operation, bound: int
) -> Operation:
    typ = g.value_type(lhs.results[0])
    assert isinstance(typ, IntegerType)
    return emit(
        anchor.block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (lhs, emit_iconst(function_of(anchor), typ, bound)),
        pred=predicate,
    )


def _in_range(anchor: Operation, value: Operation, low: int, high: int) -> Operation:
    """`low <= value < high`, unsigned, as one comparison."""
    typ = g.value_type(value.results[0])
    assert isinstance(typ, IntegerType)
    shifted = emit(
        anchor.block,
        generic_ops.I_Sub,
        typ,
        (value, emit_iconst(function_of(anchor), typ, low)),
    )
    return _compare(anchor, Predicate.ULT, shifted, high - low)


def expand_is_fpclass(value: Operation) -> Operation | None:
    """Expand scalar `llvm.is.fpclass` of a `float` or `double` into integer
    tests of its bits, as LLVM's expandIS_FPCLASS() does: the magnitude
    compared with the bit patterns that bound zero, the subnormals, the
    normals, infinity and the NaNs, quiet ones from the quiet bit on, and the
    sign bit where a class is tested for one sign only."""
    name = value.props(BuiltinCallProperties).callee_name
    if name not in ("llvm.is.fpclass.f32", "llvm.is.fpclass.f64"):
        return None
    arguments = g.call_arguments(value)
    typ = typ_float if name.endswith("f32") else typ_double
    mask = g.int_constant(arguments[1]) if len(arguments) == 2 else None
    if mask is None or g.value_type(arguments[0]) is not typ:
        raise ValueError(f"Invalid {name}")
    bits = 32 if typ is typ_float else 64
    mantissa = 23 if bits == 32 else 52
    integer = IntegerType(bits)
    boolean = IntegerType(1)
    infinity = ((1 << (bits - mantissa - 1)) - 1) << mantissa
    quiet = 1 << (mantissa - 1)
    smallest_normal = 1 << mantissa
    pattern = emit(value.block, generic_ops.I_BitCast, integer, (arguments[0],))
    magnitude = emit(
        value.block,
        generic_ops.I_And,
        integer,
        (pattern, emit_iconst(function_of(value), integer, (1 << (bits - 1)) - 1)),
    )

    tests: list[Operation] = []
    nans = mask & (_SIGNALING_NAN | _QUIET_NAN)
    if nans == _SIGNALING_NAN | _QUIET_NAN:
        tests.append(_compare(value, Predicate.UGT, magnitude, infinity))
    elif nans == _QUIET_NAN:
        tests.append(_compare(value, Predicate.UGE, magnitude, infinity | quiet))
    elif nans == _SIGNALING_NAN:
        tests.append(_in_range(value, magnitude, infinity + 1, infinity | quiet))
    for (negative, positive), (low, high) in zip(
        _SIGNED_CLASSES,
        (
            (infinity, infinity + 1),
            (smallest_normal, infinity),
            (1, smallest_normal),
            (0, 1),
        ),
        strict=True,
    ):
        wanted = (mask >> negative & 1, mask >> positive & 1)
        if wanted == (0, 0):
            continue
        test = (
            _compare(value, Predicate.EQ, magnitude, low)
            if high == low + 1
            else _in_range(value, magnitude, low, high)
        )
        if wanted != (1, 1):
            sign = _compare(
                value, Predicate.SLT if wanted[0] else Predicate.SGE, pattern, 0
            )
            test = emit(value.block, generic_ops.I_And, boolean, (test, sign))
        tests.append(test)
    if not tests:
        return emit(
            value.block,
            generic_ops.I_Freeze,
            boolean,
            (emit_iconst(function_of(value), boolean, 0),),
        )
    result = tests[0]
    for test in tests[1:]:
        result = emit(value.block, generic_ops.I_Or, boolean, (result, test))
    return result


def expand_abs_difference(value: Operation) -> Operation | None:
    """Expand abs(sub nsw a, b) into a signed absolute-difference expression."""
    typ = g.call_properties(value).function_type.return_type
    if not isinstance(typ, IntegerType):
        return None
    if value.props(BuiltinCallProperties).callee_name != f"llvm.abs.i{typ.bits}":
        return None
    arguments = g.call_arguments(value)
    if len(arguments) != 2:
        return None
    difference = arguments[0]
    if (
        not g.matches(difference, generic_ops.I_Sub)
        or not g.operation(difference).props(generic_ops.BinOpProperties).flags
        & FLAG_NSW
    ):
        return None
    lhs, rhs = g.data_inputs(g.operation(difference))
    # Duplicated operands must have consistent values even if they are undef.
    lhs = emit(value.block, generic_ops.I_Freeze, typ, (lhs,))

    rhs = emit(value.block, generic_ops.I_Freeze, typ, (rhs,))

    forward = emit(
        value.block,
        generic_ops.I_Sub,
        typ,
        (
            lhs,
            rhs,
        ),
    )

    # The reverse subtraction must wrap: even a non-overflowing a-b may be
    # INT_MIN, whose negation is INT_MIN when abs's poison flag is false.
    reverse = emit(
        value.block,
        generic_ops.I_Sub,
        typ,
        (
            rhs,
            lhs,
        ),
    )

    # Test the result's sign so selection can reuse the subtraction's flags.
    # For INT_MIN both differences are equal, so either arm is correct.
    condition = emit(
        value.block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (
            reverse,
            emit_iconst(function_of(value), typ, 0),
        ),
        pred=Predicate.SLT,
    )

    result = emit(
        value.block,
        generic_ops.I_Select,
        g.value_type(forward.results[0]),
        (
            condition,
            forward,
            reverse,
        ),
    )

    return result
