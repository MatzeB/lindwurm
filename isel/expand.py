"""Generic expression builders used by MIR rewrites before legalization.

Return a replacement in the anchor's real block, or None when no rule applies.
The caller replaces data/state uses and erases the original operation.
Intrinsic builders require an I_BuiltinCall; the registered call dispatcher enforces
that precondition. Callee/type checks still select among the expansion families.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from fractions import Fraction

from ir.ir import Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_fconst,
    build_iconst,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    GetElementPtrProperties,
    IndicesProperties,
    SelectProperties,
)
from isel.rewrite_utils import declare_function
from isel.simplify.floating import FC_NAN, FC_NEG_ZERO, FC_POS_ZERO, fp_class
from isel.simplify.icmp import boolean_type
from llvm_ir.constants import (
    Constant,
    ConstantExpr,
    ConstantExprOpcode,
    GetElementPtrConstantExpr,
    PoisonValue,
)
from llvm_ir.float_format import FORMATS, encode
from llvm_ir.instructions import FLAG_NSW, FLAG_NSZ, FLAG_NUW, Predicate
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    StructType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_i1,
    typ_x86_fp80,
)
from mir.arbitrary import arbitrary_state
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state

_SATURATING = ("llvm.uadd.sat", "llvm.usub.sat", "llvm.sadd.sat", "llvm.ssub.sat")


def expand_odd_bit_count(operation: Operation) -> Value | None:
    """Promote ctlz/cttz to a supported width and preserve the zero case."""
    props = operation.props(BuiltinCallProperties)
    typ = props.function_type.return_type
    widths = (8, 16, 32, 64, 128)
    if not isinstance(typ, IntegerType) or typ.bits in widths or typ.bits > widths[-1]:
        return None
    stem = props.callee_name.rsplit(".", 1)[0]
    arguments = g.call_arguments(operation)
    if (
        props.function_type != FunctionType(typ, (typ, typ_i1), False)
        or len(arguments) != 2
    ):
        raise ValueError(f"Invalid signature for {props.callee_name}")
    source, zero_poison = arguments
    poison = g.int_constant(zero_poison)
    if poison is None:
        raise ValueError(f"{props.callee_name} requires an immediate zero-poison flag")
    block = operation.block
    function = function_of(block)
    wide = IntegerType(next(bits for bits in widths if bits >= typ.bits))
    operand = build_value(block, generic_ops.I_ZExt, wide, (source,), CastProperties())
    leading = stem == "llvm.ctlz"
    if not leading and not poison:
        # The first bit above the input makes cttz(0) equal the old width.
        operand = _binary(block, generic_ops.I_Or, operand, 1 << typ.bits, wide)
        zero_poison = build_iconst(function, typ_i1, 1)
    signature = FunctionType(wide, (wide, typ_i1), False)
    callee = declare_function(function, f"{stem}.i{wide.bits}", signature)
    counted = build_call(
        block,
        wide,
        (build_constant(function, callee), operand, zero_poison),
        build_call_properties(
            generic_ops.I_Call, {"function_type": signature, "num_arguments": 2}
        ),
    ).results[0]
    if leading:
        counted = _binary(block, generic_ops.I_Sub, counted, wide.bits - typ.bits, wide)
    return build_value(block, generic_ops.I_Trunc, typ, (counted,), CastProperties())


def expand_odd_reversal(value: Operation) -> Value | None:
    """Reverse the bits or bytes of an odd-width integer of up to 128 bits
    through the next supported width, as llc promotes them.

    Zero-extension puts the input in the low bits. Reversal moves it to the
    high bits, so shift right by the added width before truncation. Keep the
    widened intrinsic intact for target-specific selection.
    """
    block = value.block
    function = function_of(block)
    signature = g.call_properties(value).function_type
    typ = signature.return_type
    widths = (8, 16, 32, 64, 128)
    if not isinstance(typ, IntegerType) or typ.bits in widths:
        return None
    name = value.props(BuiltinCallProperties).callee_name
    stem = name.rsplit(".", 1)[0]
    if (
        stem not in ("llvm.bitreverse", "llvm.bswap")
        or name != f"{stem}.i{typ.bits}"
        or typ.bits > widths[-1]
    ):
        return None
    arguments = g.call_arguments(value)
    if (
        len(arguments) != 1
        or g.value_type(arguments[0]) != typ
        or signature.variable_arguments
        or (stem == "llvm.bswap" and typ.bits % 16)
    ):
        raise ValueError(f"Unsupported integer intrinsic {name}")
    width = next(bits for bits in widths if bits >= typ.bits)
    wide = IntegerType(width)
    operand = build_value(block, generic_ops.I_ZExt, wide, arguments, CastProperties())
    signature = FunctionType(wide, (wide,), False)
    callee = declare_function(function, f"{stem}.i{width}", signature)
    reversed_ = build_call(
        block,
        wide,
        (build_constant(function, callee), operand),
        build_call_properties(
            generic_ops.I_Call,
            {
                "function_type": signature,
                "num_arguments": 1,
                "argument_attributes": ((),),
            },
        ),
    )
    shifted = build_value(
        block,
        generic_ops.I_LShr,
        wide,
        (reversed_.results[0], build_iconst(function, wide, width - typ.bits)),
        BinOpProperties(),
    )
    return build_value(block, generic_ops.I_Trunc, typ, (shifted,), CastProperties())


def expand_integer_intrinsic(
    value: Operation, *, use_signed_overflow: bool = True
) -> Value | None:
    """Baseline expansions for saturating addition and subtraction and for
    population count, of integers up to 64 bits.

    A population count of an odd width counts the zero-extended value at
    the next byte width. Saturating arithmetic wraps and then selects the
    bound where it overflowed: the unsigned forms compare the result with an
    operand; the signed ones of 8 to 64 bits take the overflow bit of
    `{s}{add,sub}.with.overflow` and the bound from the wrapped result's
    sign, as LLVM's expandAddSubSat() does where SADDO/SSUBO are legal,
    and those of other widths derive overflow from the signs. By default
    `use_signed_overflow` is true. Set it to false to use signs at all
    widths when the target cannot lower signed overflow intrinsics.
    Operands read twice are frozen.
    """
    block = value.block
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
        build_value(
            block,
            generic_ops.I_Freeze,
            typ,
            (argument,),
            MIOperationProperties(),
        )
        for argument in arguments
    ]
    if stem == "llvm.ctpop":
        return _population_count(block, operands[0], typ)
    return _saturating(block, stem, operands[0], operands[1], typ, use_signed_overflow)


def _population_count(block: Block, operand: Value, typ: IntegerType) -> Value:
    function = function_of(block)
    width = next(bits for bits in (8, 16, 32, 64) if bits >= typ.bits)
    if width != typ.bits:
        wide = IntegerType(width)
        operand = build_value(
            block,
            generic_ops.I_ZExt,
            wide,
            (operand,),
            CastProperties(),
        )
        counted = _population_count(block, operand, wide)
        return build_value(
            block,
            generic_ops.I_Trunc,
            typ,
            (counted,),
            CastProperties(),
        )
    result = operand
    shift = 1
    while shift < typ.bits:
        mask = sum(((1 << shift) - 1) << i for i in range(0, typ.bits, 2 * shift))
        upper = build_value(
            block,
            generic_ops.I_LShr,
            typ,
            (result, build_iconst(function, typ, shift)),
            BinOpProperties(),
        )
        lower = build_value(
            block,
            generic_ops.I_And,
            typ,
            (result, build_iconst(function, typ, mask)),
            BinOpProperties(),
        )
        upper = build_value(
            block,
            generic_ops.I_And,
            typ,
            (upper, build_iconst(function, typ, mask)),
            BinOpProperties(),
        )
        result = build_value(
            block,
            generic_ops.I_Add,
            typ,
            (lower, upper),
            BinOpProperties(),
        )
        shift *= 2
    return result


def expand_deposit_extract(value: Operation) -> Value | None:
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
    block = value.block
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
        build_value(
            block,
            generic_ops.I_Freeze,
            typ,
            (argument,),
            MIOperationProperties(),
        )
        for argument in arguments
    )
    if stem == "llvm.pext":
        return _extract_bits(block, source, mask, typ)
    return _deposit_bits(block, source, mask, typ)


def _not(block: Block, operand: Value, typ: IntegerType) -> Value:
    return build_value(
        block,
        generic_ops.I_Xor,
        typ,
        (operand, build_iconst(function_of(block), typ, -1)),
        BinOpProperties(),
    )


def _binary(
    block: Block,
    name: MIOperationName,
    lhs: Value,
    rhs: Value | int,
    typ: IntegerType,
) -> Value:
    operand = (
        build_iconst(function_of(block), typ, rhs) if isinstance(rhs, int) else rhs
    )
    return build_value(block, name, typ, (lhs, operand), BinOpProperties())


def _parallel_suffix(block: Block, operand: Value, typ: IntegerType) -> Value:
    """Each bit the XOR of itself and all bits below it."""
    result = operand
    shift = 1
    while shift < typ.bits:
        shifted = _binary(block, generic_ops.I_Shl, result, shift, typ)
        result = _binary(block, generic_ops.I_Xor, result, shifted, typ)
        shift *= 2
    return result


def _move_masks(
    block: Block, mask: Value, typ: IntegerType, shifts: list[int]
) -> list[Value]:
    """The bits of `mask` that move by each of `shifts`, the powers of two
    below the width, in compression towards bit 0."""
    marks = _binary(
        block, generic_ops.I_Shl, _not(block, mask, typ), 1, typ
    )  # the zeros of the mask, counted at the bit above each
    moves = []
    for i, shift in enumerate(shifts):
        prefix = _parallel_suffix(block, marks, typ)
        move = _binary(block, generic_ops.I_And, prefix, mask, typ)
        moves.append(move)
        if i + 1 < len(shifts):
            kept = _binary(block, generic_ops.I_Xor, mask, move, typ)
            moved = _binary(block, generic_ops.I_LShr, move, shift, typ)
            mask = _binary(block, generic_ops.I_Or, kept, moved, typ)
            marks = _binary(
                block, generic_ops.I_And, marks, _not(block, prefix, typ), typ
            )
    return moves


def _shifts(typ: IntegerType) -> list[int]:
    return [1 << i for i in range((typ.bits - 1).bit_length())]


def _extract_bits(block: Block, source: Value, mask: Value, typ: IntegerType) -> Value:
    result = _binary(block, generic_ops.I_And, source, mask, typ)
    shifts = _shifts(typ)
    for shift, move in zip(shifts, _move_masks(block, mask, typ, shifts), strict=True):
        moving = _binary(block, generic_ops.I_And, result, move, typ)
        kept = _binary(block, generic_ops.I_Xor, result, moving, typ)
        moved = _binary(block, generic_ops.I_LShr, moving, shift, typ)
        result = _binary(block, generic_ops.I_Or, kept, moved, typ)
    return result


def _deposit_bits(block: Block, source: Value, mask: Value, typ: IntegerType) -> Value:
    shifts = _shifts(typ)
    moves = _move_masks(block, mask, typ, shifts)
    result = source
    for shift, move in reversed(list(zip(shifts, moves, strict=True))):
        shifted = _binary(block, generic_ops.I_Shl, result, shift, typ)
        kept = _binary(block, generic_ops.I_And, result, _not(block, move, typ), typ)
        moved = _binary(block, generic_ops.I_And, shifted, move, typ)
        result = _binary(block, generic_ops.I_Or, kept, moved, typ)
    return _binary(block, generic_ops.I_And, result, mask, typ)


def _select(
    block: Block,
    predicate: Predicate,
    lhs: Value,
    rhs: Value,
    chosen: Value,
    other: Value,
    typ: IntegerType,
) -> Value:
    """`lhs predicate rhs ? chosen : other`."""
    condition = build_value(
        block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (lhs, rhs),
        CompareProperties(pred=predicate),
    )
    return build_value(
        block,
        generic_ops.I_Select,
        typ,
        (condition, chosen, other),
        SelectProperties(),
    )


def _signed_saturating_by_overflow(
    block: Block, adding: bool, lhs: Value, rhs: Value, typ: IntegerType
) -> Value:
    """`sadd.sat`/`ssub.sat` as the overflowing arithmetic and a select on its
    overflow flag: where it overflowed, the wrapped result's sign is the
    opposite of the true one, so its sign smeared and flipped by the
    minimum is the bound, `(s >> (n - 1)) ^ MIN`. x86 makes the arithmetic
    one instruction whose overflow flag a CMOVO reads, as LLVM's
    expandAddSubSat() does where SADDO/SSUBO are legal (GSM's GSM_ADD in
    its filters)."""
    function = function_of(block)
    bits = typ.bits
    kind = "sadd" if adding else "ssub"
    pair = StructType((typ, IntegerType(1)))
    signature = FunctionType(pair, (typ, typ), False)
    callee = declare_function(function, f"llvm.{kind}.with.overflow.i{bits}", signature)
    call = build_call(
        block,
        pair,
        (build_constant(function, callee), lhs, rhs),
        build_call_properties(
            generic_ops.I_Call,
            {
                "function_type": signature,
                "num_arguments": 2,
                "argument_attributes": ((), ()),
            },
        ),
    )
    aggregate = call.results[0]
    result = build_value(
        block, generic_ops.I_ExtractValue, typ, (aggregate,), IndicesProperties((0,))
    )
    overflow = build_value(
        block,
        generic_ops.I_ExtractValue,
        IntegerType(1),
        (aggregate,),
        IndicesProperties((1,)),
    )
    sign = build_value(
        block,
        generic_ops.I_AShr,
        typ,
        (result, build_iconst(function, typ, bits - 1)),
        BinOpProperties(),
    )
    bound = build_value(
        block,
        generic_ops.I_Xor,
        typ,
        (sign, build_iconst(function, typ, -(1 << (bits - 1)))),
        BinOpProperties(),
    )
    return build_value(
        block, generic_ops.I_Select, typ, (overflow, bound, result), SelectProperties()
    )


def _saturating(
    block: Block,
    stem: str,
    lhs: Value,
    rhs: Value,
    typ: IntegerType,
    use_signed_overflow: bool,
) -> Value:
    function = function_of(block)
    signed = stem.startswith("llvm.s")
    adding = stem.endswith("add.sat")
    arithmetic = generic_ops.I_Add if adding else generic_ops.I_Sub
    bits = typ.bits
    if signed and use_signed_overflow and bits in (8, 16, 32, 64):
        return _signed_saturating_by_overflow(block, adding, lhs, rhs, typ)
    result = build_value(block, arithmetic, typ, (lhs, rhs), BinOpProperties())
    if not signed:
        # The sum wrapped if it is below an operand, the difference if the
        # subtrahend exceeds the minuend.
        if adding:
            minus_one = build_iconst(function, typ, -1)
            return _select(block, Predicate.ULT, result, lhs, minus_one, result, typ)
        zero = build_iconst(function, typ, 0)
        return _select(block, Predicate.ULT, lhs, rhs, zero, result, typ)
    # Overflow if the operands' signs agree (for a sum) or differ (for a
    # difference) and the result's sign differs from the first operand's.
    flipped = build_value(
        block,
        generic_ops.I_Xor,
        typ,
        (lhs, result),
        BinOpProperties(),
    )
    other = build_value(
        block,
        generic_ops.I_Xor,
        typ,
        (rhs, result) if adding else (lhs, rhs),
        BinOpProperties(),
    )
    overflow = build_value(
        block,
        generic_ops.I_And,
        typ,
        (flipped, other),
        BinOpProperties(),
    )
    # The bound on the first operand's side: its sign smeared, the largest
    # value flipped by it.
    sign = build_value(
        block,
        generic_ops.I_AShr,
        typ,
        (lhs, build_iconst(function, typ, bits - 1)),
        BinOpProperties(),
    )
    bound = build_value(
        block,
        generic_ops.I_Xor,
        typ,
        (sign, build_iconst(function, typ, (1 << (bits - 1)) - 1)),
        BinOpProperties(),
    )
    zero = build_iconst(function, typ, 0)
    return _select(block, Predicate.SLT, overflow, zero, bound, result, typ)


_CONSTANT_CASTS = {
    ConstantExprOpcode.INTTOPTR: generic_ops.I_IntToPtr,
    ConstantExprOpcode.PTRTOINT: generic_ops.I_PtrToInt,
    ConstantExprOpcode.PTRTOADDR: generic_ops.I_PtrToInt,
    ConstantExprOpcode.BITCAST: generic_ops.I_BitCast,
    ConstantExprOpcode.ADDRSPACECAST: generic_ops.I_AddrSpaceCast,
    ConstantExprOpcode.TRUNC: generic_ops.I_Trunc,
}
_CONSTANT_BINARY = {
    ConstantExprOpcode.ADD: generic_ops.I_Add,
    ConstantExprOpcode.SUB: generic_ops.I_Sub,
    ConstantExprOpcode.XOR: generic_ops.I_Xor,
}
_CONSTANT_LANES = {
    ConstantExprOpcode.EXTRACTELEMENT: generic_ops.I_ExtractElement,
    ConstantExprOpcode.INSERTELEMENT: generic_ops.I_InsertElement,
    ConstantExprOpcode.SHUFFLEVECTOR: generic_ops.I_ShuffleVector,
}


def expand_constant_expression(value: Operation) -> Value | None:
    """Select scalar constant casts/arithmetic using ordinary instruction rules.

    Keep global initializers intact; only expand an I_Constant in this function.
    Child constants become ordinary MIR definitions and are expanded in turn.
    """
    constant = g.payload(value.results[0])
    if not isinstance(constant, ConstantExpr) or isinstance(
        g.value_type(value.results[0]), VectorType
    ):
        return None
    if constant.opcode not in _CONSTANT_CASTS and (
        constant.opcode not in _CONSTANT_BINARY
    ):
        return None
    operands: list[Value] = []
    for operand in constant.operands:
        assert isinstance(operand, Constant)
        operands.append(build_constant(function_of(value), operand))
    return build_constant_operation(value.block, constant, operands)


def build_constant_operation(
    block: Block, constant: ConstantExpr, operands: list[Value]
) -> Value:
    """The operation a constant expression stands for, on `operands`."""
    flags = (FLAG_NSW if constant.nsw else 0) | (FLAG_NUW if constant.nuw else 0)
    opcode = constant.opcode
    properties: MIOperationProperties
    if isinstance(constant, GetElementPtrConstantExpr):
        assert constant.source_element_type is not None
        name = generic_ops.I_GetElementPtr
        properties = GetElementPtrProperties(
            source_element_type=constant.source_element_type,
            inbounds=constant.inbounds,
            nusw=constant.nusw,
            nuw=constant.nuw,
        )
    elif opcode in _CONSTANT_CASTS:
        name = _CONSTANT_CASTS[opcode]
        properties = CastProperties(flags=flags)
    elif opcode in _CONSTANT_BINARY:
        name = _CONSTANT_BINARY[opcode]
        properties = BinOpProperties(flags=flags)
    else:
        name = _CONSTANT_LANES[opcode]
        properties = MIOperationProperties()
    return build_value(block, name, constant.type, operands, properties)


def expand_fmuladd(value: Operation) -> Value:
    """Expand fmuladd when the target chooses separate mul/add.

    This is invalid for llvm.fma, which requires a single rounding.
    """
    call = value.props(BuiltinCallProperties)
    typ = call.function_type.return_type
    if isinstance(typ, VectorType):
        width = {typ_float: 32, typ_double: 64}.get(typ.element_type)
        suffix = f"v{typ.num_elements}f{width}"
    else:
        width = {typ_float: 32, typ_double: 64, typ_x86_fp80: 80}.get(typ)
        suffix = f"f{width}"
    arguments = g.call_arguments(value)
    if (
        width is None
        or call.callee_name != f"llvm.fmuladd.{suffix}"
        or len(arguments) != 3
        or any(g.value_type(argument) != typ for argument in arguments)
        or call.function_type.variable_arguments
    ):
        raise ValueError(f"Invalid floating-point intrinsic {call.callee_name}")
    a, b, c = arguments
    # The call's fast-math flags hold for both halves, as LLVM's expansion.
    flags = value.props(generic_ops.CallProperties).flags or 0
    product = build_value(
        value.block,
        generic_ops.I_FMul,
        typ,
        (a, b),
        BinOpProperties(flags=flags),
    )
    return build_value(
        value.block,
        generic_ops.I_FAdd,
        typ,
        (product, c),
        BinOpProperties(flags=flags),
    )


def expand_minmax(value: Operation) -> Value | None:
    """Expand scalar integer min/max to a comparison and select.

    Width legalization follows this expansion.
    Malformed recognized intrinsics are rejected before allocating expressions.
    """
    block = value.block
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
    operands: list[Value] = []
    for argument in arguments:
        # The comparison and select must see the same choice for undef.
        # Keep integer constants visible to immediate-operand matching.
        if g.int_constant(argument) is None:
            argument = build_value(
                block,
                generic_ops.I_Freeze,
                typ,
                (argument,),
                MIOperationProperties(),
            )

        operands.append(argument)
    lhs, rhs = operands
    condition = build_value(
        block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (
            lhs,
            rhs,
        ),
        CompareProperties(pred=predicates[stem]),
    )

    result = build_value(
        block,
        generic_ops.I_Select,
        typ,
        (
            condition,
            lhs,
            rhs,
        ),
        SelectProperties(),
    )

    return result


def expand_shift_saturating(value: Operation) -> Value | None:
    """`llvm.ushl.sat` and `llvm.sshl.sat` of a scalar integer, as LLVM's
    expandShlSat(): the left shift, and where shifting it back does not give
    the first operand, the bound, all ones unsigned and the minimum or the
    maximum by the first operand's sign signed. A count of at least the
    width is poison, as for `shl`. Both operands are read more than once,
    so a non-constant one is frozen; wider integers go on to wide integer
    lowering."""
    name = value.props(BuiltinCallProperties).callee_name
    signed = name.startswith("llvm.sshl.sat.")
    typ = g.call_properties(value).function_type.return_type
    arguments = g.call_arguments(value)
    if (
        not isinstance(typ, IntegerType)
        or name != f"llvm.{'s' if signed else 'u'}shl.sat.i{typ.bits}"
        or len(arguments) != 2
    ):
        return None
    block = value.block
    function = function_of(block)
    first, count = (
        argument
        if g.int_constant(argument) is not None
        else build_value(
            block, generic_ops.I_Freeze, typ, (argument,), MIOperationProperties()
        )
        for argument in arguments
    )
    shifted = build_value(
        block, generic_ops.I_Shl, typ, (first, count), BinOpProperties()
    )
    back = build_value(
        block,
        generic_ops.I_AShr if signed else generic_ops.I_LShr,
        typ,
        (shifted, count),
        BinOpProperties(),
    )
    kept = build_value(
        block,
        generic_ops.I_ICmp,
        boolean_type(typ),
        (back, first),
        CompareProperties(pred=Predicate.EQ),
    )
    if signed:
        negative = build_value(
            block,
            generic_ops.I_ICmp,
            boolean_type(typ),
            (first, build_iconst(function, typ, 0)),
            CompareProperties(pred=Predicate.SLT),
        )
        bound = build_value(
            block,
            generic_ops.I_Select,
            typ,
            (
                negative,
                build_iconst(function, typ, -(1 << (typ.bits - 1))),
                build_iconst(function, typ, (1 << (typ.bits - 1)) - 1),
            ),
            SelectProperties(),
        )
    else:
        bound = build_iconst(function, typ, -1)
    return build_value(
        block, generic_ops.I_Select, typ, (kept, shifted, bound), SelectProperties()
    )


def expand_three_way_compare(value: Operation) -> Value | None:
    """Expand scalar `llvm.scmp`/`llvm.ucmp` to `zext(a > b) - zext(a < b)`:
    1, 0 or -1 in the result type, as LLVM's expandCMP() does.

    Both comparisons must see the same choice for undef, so non-constant
    operands are frozen. Width legalization follows this expansion. Vector
    forms are not its (None).
    """
    block = value.block
    name = value.props(BuiltinCallProperties).callee_name
    if not name.startswith(("llvm.scmp.", "llvm.ucmp.")):
        return None
    signed = name.startswith("llvm.scmp.")
    typ = g.call_properties(value).function_type.return_type
    arguments = g.call_arguments(value)
    if isinstance(typ, VectorType):
        # A rule of vectors takes it (isel/vector_intrinsics.py), or the
        # target refuses the call.
        return None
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
    operands: list[Value] = []
    for argument in arguments:
        if g.int_constant(argument) is None:
            argument = build_value(
                block,
                generic_ops.I_Freeze,
                operand_type,
                (argument,),
                MIOperationProperties(),
            )
        operands.append(argument)
    lhs, rhs = operands
    flags = []
    for predicate in (
        (Predicate.SGT, Predicate.SLT) if signed else (Predicate.UGT, Predicate.ULT)
    ):
        condition = build_value(
            block,
            generic_ops.I_ICmp,
            IntegerType(1),
            (lhs, rhs),
            CompareProperties(pred=predicate),
        )
        flags.append(
            build_value(
                block,
                generic_ops.I_ZExt,
                typ,
                (condition,),
                CastProperties(),
            )
        )
    return build_value(
        block,
        generic_ops.I_Sub,
        typ,
        (flags[0], flags[1]),
        BinOpProperties(),
    )


def build_overflow_result(value: Operation, product: Value, overflow: Value) -> Value:
    """Put a product and its overflow bit into the intrinsic's struct result."""
    typ = g.call_properties(value).function_type.return_type
    block = value.block
    empty = build_constant(function_of(block), PoisonValue(typ))
    low = build_value(
        block, generic_ops.I_InsertValue, typ, (empty, product), IndicesProperties((0,))
    )
    return build_value(
        block, generic_ops.I_InsertValue, typ, (low, overflow), IndicesProperties((1,))
    )


def expand_narrow_umul_overflow(value: Operation) -> Value | None:
    """Compute the full unsigned product in a register wider than the operands."""
    first, second = g.call_arguments(value)
    typ = g.value_type(first)
    if not isinstance(typ, IntegerType) or typ.bits >= 32:
        return None
    block = value.block
    function = function_of(block)
    wide = IntegerType(32 if typ.bits <= 16 else 64)
    inputs = tuple(
        build_value(block, generic_ops.I_ZExt, wide, (arg,), CastProperties())
        for arg in (first, second)
    )
    product = build_value(block, generic_ops.I_Mul, wide, inputs, BinOpProperties())
    low = build_value(block, generic_ops.I_Trunc, typ, (product,), CastProperties())
    max_value = build_iconst(function, wide, (1 << typ.bits) - 1)
    overflow = build_value(
        block,
        generic_ops.I_ICmp,
        typ_i1,
        (product, max_value),
        CompareProperties(pred=Predicate.UGT),
    )
    return build_overflow_result(value, low, overflow)


def _unsigned_remainder(block: Block, value: Value, divisor: int) -> Value:
    """`value` modulo a constant, which cannot trap."""
    function = function_of(block)
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return build_values(
        block,
        generic_ops.I_URem,
        (typ, type_state),
        (value, build_iconst(function, typ, divisor), arbitrary_state(function)),
        BinOpProperties(),
    )[0]


def count_in_width(block: Block, count: Value, bits: int) -> Value:
    """`count`, an integer of `bits`, modulo `bits`: of the same width, or an
    i64 where that is wide. A wide count is the sum of its 64-bit words, each
    times a power of 2**64, and so is its remainder with the remainders of
    both, which stay far below 2**64. LLVM calls `__umodti3` up to i128."""
    if bits <= 64:
        typ = IntegerType(bits)
        if bits & (bits - 1) == 0:
            return _binary(block, generic_ops.I_And, count, bits - 1, typ)
        return _unsigned_remainder(block, count, bits)
    wide = IntegerType(bits)
    word = IntegerType(64)
    total: Value | None = None
    for low in range(0, bits, 64):
        part = count
        if low:
            part = _binary(block, generic_ops.I_LShr, part, low, wide)
        part = build_value(block, generic_ops.I_Trunc, word, (part,), CastProperties())
        if bits & (bits - 1) == 0:
            return _binary(block, generic_ops.I_And, part, bits - 1, word)
        part = _unsigned_remainder(block, part, bits)
        part = _binary(block, generic_ops.I_Mul, part, (1 << low) % bits, word)
        total = (
            part
            if total is None
            else build_value(
                block, generic_ops.I_Add, word, (total, part), BinOpProperties()
            )
        )
    assert total is not None
    return _unsigned_remainder(block, total, bits)


def expand_non_native_funnel_shift(value: Operation) -> Value | None:
    """Leave native widths of 8, 16, 32 and 64 bits to selection."""
    typ = g.call_properties(value).function_type.return_type
    if not isinstance(typ, IntegerType) or typ.bits in (8, 16, 32, 64):
        return None
    return expand_funnel_shift(value)


def expand_funnel_shift(value: Operation) -> Value | None:
    """Use two ordinary shifts for integers up to 64 bits or wider by a
    constant. Other widths need limb shifts in expand_wide_funnel_shift().
    Reduce the count modulo the width. At zero select one input because
    the other shift by the whole width produces poison.
    """
    typ = g.call_properties(value).function_type.return_type
    if not isinstance(typ, IntegerType):
        return None
    bits = typ.bits
    first, second, count = g.call_arguments(value)
    block = value.block
    function = function_of(block)
    left = value.props(BuiltinCallProperties).callee_name.startswith("llvm.fshl.")
    constant = g.int_constant(count)
    if constant is not None:
        steps = (constant & ((1 << bits) - 1)) % bits
        if steps == 0:
            return first if left else second
        amount = build_iconst(function, typ, steps)
        opposite = build_iconst(function, typ, bits - steps)
    elif bits > 64:
        return None
    else:
        # Read by both shifts and the test for zero.
        count = build_value(
            block, generic_ops.I_Freeze, typ, (count,), MIOperationProperties()
        )
        amount = count_in_width(block, count, bits)
        opposite = build_value(
            block,
            generic_ops.I_Sub,
            typ,
            (build_iconst(function, typ, bits), amount),
            BinOpProperties(),
        )
    shifted_left = build_value(
        block,
        generic_ops.I_Shl,
        typ,
        (first, amount if left else opposite),
        BinOpProperties(),
    )
    shifted_right = build_value(
        block,
        generic_ops.I_LShr,
        typ,
        (second, opposite if left else amount),
        BinOpProperties(),
    )
    joined = build_value(
        block,
        generic_ops.I_Or,
        typ,
        (shifted_left, shifted_right),
        BinOpProperties(),
    )
    if constant is not None:
        return joined
    nonzero = build_value(
        block,
        generic_ops.I_ICmp,
        typ_i1,
        (amount, build_iconst(function, typ, 0)),
        CompareProperties(pred=Predicate.NE),
    )
    return build_value(
        block,
        generic_ops.I_Select,
        typ,
        (nonzero, joined, first if left else second),
        SelectProperties(),
    )


def expand_byte_funnel_shift(value: Operation) -> Value | None:
    """Expand `llvm.fshl.i8`/`llvm.fshr.i8` of two different values, which
    x86 has no instruction for, as LLVM does: the two bytes side by side in
    a 32-bit value, shifted by the count modulo 8; a left funnel takes the
    second byte from the bottom. A rotate, of the same value twice, stays
    for `rol`/`ror`."""
    block = value.block
    function = function_of(block)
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
    high = build_value(block, generic_ops.I_ZExt, wide, (first,), CastProperties())
    high = build_value(
        block,
        generic_ops.I_Shl,
        wide,
        (high, build_iconst(function, wide, 8)),
        BinOpProperties(),
    )
    low = build_value(block, generic_ops.I_ZExt, wide, (second,), CastProperties())
    both = build_value(
        block,
        generic_ops.I_Or,
        wide,
        (high, low),
        BinOpProperties(),
    )
    constant = g.int_constant(count)
    if constant is not None:
        amount = build_iconst(function, wide, constant & 7)
    else:
        amount = build_value(
            block, generic_ops.I_ZExt, wide, (count,), CastProperties()
        )
        amount = build_value(
            block,
            generic_ops.I_And,
            wide,
            (amount, build_iconst(function, wide, 7)),
            BinOpProperties(),
        )
    if name == "llvm.fshl.i8":
        shifted = build_value(
            block,
            generic_ops.I_Shl,
            wide,
            (both, amount),
            BinOpProperties(),
        )
        shifted = build_value(
            block,
            generic_ops.I_LShr,
            wide,
            (shifted, build_iconst(function, wide, 8)),
            BinOpProperties(),
        )
    else:
        shifted = build_value(
            block,
            generic_ops.I_LShr,
            wide,
            (both, amount),
            BinOpProperties(),
        )
    return build_value(
        block,
        generic_ops.I_Trunc,
        IntegerType(8),
        (shifted,),
        CastProperties(),
    )


# llvm.is.fpclass's test bits.
_SIGNALING_NAN, _QUIET_NAN = 1 << 0, 1 << 1
# The other classes, each a pair of its negative and its positive test bit.
_SIGNED_CLASSES = ((2, 9), (3, 8), (4, 7), (5, 6))  # inf, normal, subnormal, zero


def _compare(block: Block, predicate: Predicate, lhs: Value, bound: int) -> Value:
    typ = g.value_type(lhs)
    assert isinstance(typ, IntegerType)
    return build_value(
        block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (lhs, build_iconst(function_of(block), typ, bound)),
        CompareProperties(pred=predicate),
    )


def _in_range(block: Block, value: Value, low: int, high: int) -> Value:
    """`low <= value < high`, unsigned, as one comparison."""
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    shifted = build_value(
        block,
        generic_ops.I_Sub,
        typ,
        (value, build_iconst(function_of(block), typ, low)),
        BinOpProperties(),
    )
    return _compare(block, Predicate.ULT, shifted, high - low)


_CLASS_TEST_TYPES: dict[str, Type] = {
    "llvm.is.fpclass.f16": typ_half,
    "llvm.is.fpclass.bf16": typ_bfloat,
    "llvm.is.fpclass.f32": typ_float,
    "llvm.is.fpclass.f64": typ_double,
    "llvm.is.fpclass.f128": typ_fp128,
}


def expand_is_fpclass(value: Operation) -> Value | None:
    """Expand scalar `llvm.is.fpclass`, but for `x86_fp80`
    (`float_class_test()`)."""
    name = value.props(BuiltinCallProperties).callee_name
    typ = _CLASS_TEST_TYPES.get(name)
    if typ is None:
        return None
    arguments = g.call_arguments(value)
    mask = g.int_constant(arguments[1]) if len(arguments) == 2 else None
    if mask is None or g.value_type(arguments[0]) is not typ:
        raise ValueError(f"Invalid {name}")
    return float_class_test(value.block, typ, arguments[0], mask)


def float_class_test(block: Block, typ: Type, source: Value, mask: int) -> Value:
    """Whether `source` is in one of the classes of `mask`, in integer tests
    of its bits, as LLVM's expandIS_FPCLASS() does: the magnitude compared
    with the bit patterns that bound zero, the subnormals, the normals,
    infinity and the NaNs, quiet ones from the quiet bit on, and the sign bit
    where a class is tested for one sign only."""
    function = function_of(block)
    fmt = FORMATS[typ]
    bits, mantissa = fmt.bits, fmt.fraction_bits
    integer = IntegerType(bits)
    boolean = IntegerType(1)
    infinity = ((1 << (bits - mantissa - 1)) - 1) << mantissa
    quiet = 1 << (mantissa - 1)
    smallest_normal = 1 << mantissa
    pattern = build_value(
        block,
        generic_ops.I_BitCast,
        integer,
        (source,),
        CastProperties(),
    )
    magnitude = build_value(
        block,
        generic_ops.I_And,
        integer,
        (pattern, build_iconst(function, integer, (1 << (bits - 1)) - 1)),
        BinOpProperties(),
    )

    tests: list[Value] = []
    nans = mask & (_SIGNALING_NAN | _QUIET_NAN)
    if nans == _SIGNALING_NAN | _QUIET_NAN:
        tests.append(_compare(block, Predicate.UGT, magnitude, infinity))
    elif nans == _QUIET_NAN:
        tests.append(_compare(block, Predicate.UGE, magnitude, infinity | quiet))
    elif nans == _SIGNALING_NAN:
        tests.append(_in_range(block, magnitude, infinity + 1, infinity | quiet))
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
            _compare(block, Predicate.EQ, magnitude, low)
            if high == low + 1
            else _in_range(block, magnitude, low, high)
        )
        if wanted != (1, 1):
            sign = _compare(
                block, Predicate.SLT if wanted[0] else Predicate.SGE, pattern, 0
            )
            test = build_value(
                block,
                generic_ops.I_And,
                boolean,
                (test, sign),
                BinOpProperties(),
            )
        tests.append(test)
    if not tests:
        return build_value(
            block,
            generic_ops.I_Freeze,
            boolean,
            (build_iconst(function, boolean, 0),),
            MIOperationProperties(),
        )
    result = tests[0]
    for test in tests[1:]:
        result = build_value(
            block,
            generic_ops.I_Or,
            boolean,
            (result, test),
            BinOpProperties(),
        )
    return result


def _combine_tests(
    block: Block, name: MIOperationName, tests: Sequence[Value]
) -> Value:
    result = tests[0]
    for test in tests[1:]:
        result = build_value(
            block, name, IntegerType(1), (result, test), BinOpProperties()
        )
    return result


def _both(block: Block, first: Value, second: Value) -> Value:
    return _combine_tests(block, generic_ops.I_And, (first, second))


def expand_is_fpclass_f80(value: Operation) -> Value | None:
    """Expand `llvm.is.fpclass.f80` into integer tests of the value's sign and
    exponent, the upper 16 of its 80 bits, and its significand, the lower
    64, whose highest bit is the integer part: set for normal values,
    infinities and NaNs, clear for zeros and subnormals. It may disagree with
    the exponent in encodings the x87 reads but does not make. Set under an
    exponent of zero, the value is a subnormal, as the x87's FXAM has it
    (LLVM's answer depends on the classes asked for together). Clear under
    another exponent, the x87 refuses the operand: such a value is a NaN if
    both kinds are asked for, as for LLVM and glibc, and else in no class."""
    block = value.block
    function = function_of(block)
    if value.props(BuiltinCallProperties).callee_name != "llvm.is.fpclass.f80":
        return None
    arguments = g.call_arguments(value)
    mask = g.int_constant(arguments[1]) if len(arguments) == 2 else None
    if mask is None or g.value_type(arguments[0]) is not typ_x86_fp80:
        raise ValueError("Invalid llvm.is.fpclass.f80")
    i32, i64, i80 = IntegerType(32), IntegerType(64), IntegerType(80)
    pattern = build_value(
        block, generic_ops.I_BitCast, i80, (arguments[0],), CastProperties()
    )
    significand = build_value(
        block, generic_ops.I_Trunc, i64, (pattern,), CastProperties()
    )
    upper = build_value(
        block,
        generic_ops.I_Trunc,
        i32,
        (
            build_value(
                block,
                generic_ops.I_LShr,
                i80,
                (pattern, build_iconst(function, i80, 64)),
                BinOpProperties(),
            ),
        ),
        CastProperties(),
    )
    largest = 0x7FFF
    exponent = build_value(
        block,
        generic_ops.I_And,
        i32,
        (upper, build_iconst(function, i32, largest)),
        BinOpProperties(),
    )
    integer_bit, quiet = -1 << 63, -1 << 62

    tests: list[Value] = []
    nans = mask & (_SIGNALING_NAN | _QUIET_NAN)
    if nans == _SIGNALING_NAN | _QUIET_NAN:
        special = _compare(block, Predicate.EQ, exponent, largest)
        tests.append(
            _both(
                block, special, _compare(block, Predicate.NE, significand, integer_bit)
            )
        )
        tests.append(
            _both(
                block,
                _compare(block, Predicate.NE, exponent, 0),
                _compare(block, Predicate.SGE, significand, 0),
            )
        )
    elif nans:
        test = (
            _compare(block, Predicate.UGE, significand, quiet)
            if nans == _QUIET_NAN
            else _in_range(block, significand, integer_bit + 1, quiet)
        )
        tests.append(
            _both(block, _compare(block, Predicate.EQ, exponent, largest), test)
        )
    for (negative, positive), kind in zip(
        _SIGNED_CLASSES, ("infinity", "normal", "subnormal", "zero"), strict=True
    ):
        wanted = (mask >> negative & 1, mask >> positive & 1)
        if wanted == (0, 0):
            continue
        if kind == "infinity":
            test = _both(
                block,
                _compare(block, Predicate.EQ, exponent, largest),
                _compare(block, Predicate.EQ, significand, integer_bit),
            )
        elif kind == "normal":
            test = _both(
                block,
                _in_range(block, exponent, 1, largest),
                _compare(block, Predicate.SLT, significand, 0),
            )
        elif kind == "subnormal":
            test = _both(
                block,
                _compare(block, Predicate.EQ, exponent, 0),
                _compare(block, Predicate.NE, significand, 0),
            )
        else:
            test = _both(
                block,
                _compare(block, Predicate.EQ, exponent, 0),
                _compare(block, Predicate.EQ, significand, 0),
            )
        if wanted != (1, 1):
            sign = _compare(
                block, Predicate.UGT if wanted[0] else Predicate.ULE, upper, largest
            )
            test = _both(block, test, sign)
        tests.append(test)
    if not tests:
        return build_value(
            block,
            generic_ops.I_Freeze,
            IntegerType(1),
            (build_iconst(function, IntegerType(1), 0),),
            MIOperationProperties(),
        )
    return _combine_tests(block, generic_ops.I_Or, tests)


# What a comparison of a magnitude with +infinity becomes on its bits.
_INFINITY_TESTS = {
    Predicate.OEQ: Predicate.EQ,
    Predicate.UNE: Predicate.NE,
    Predicate.UEQ: Predicate.UGE,
    Predicate.ONE: Predicate.ULT,
}


def fabs_source(value: Value) -> Value | None:
    """x where `value` is `llvm.fabs(x)` of a `float` or `double`."""
    if not g.matches(value, generic_ops.I_BuiltinCall) or g.operation(value).props(
        BuiltinCallProperties
    ).callee_name not in ("llvm.fabs.f32", "llvm.fabs.f64"):
        return None
    return g.call_arguments(g.operation(value))[0]


def expand_infinity_compare(
    value: Operation, absolute_source: Callable[[Value], Value | None] = fabs_source
) -> Value | None:
    """`fcmp oeq/une/ueq/one (fabs x), +inf` of a `float` or `double` as an
    integer comparison of x's bits without the sign with those of infinity,
    as LLVM's SimplifySetCC() makes it an IS_FPCLASS test: `isinf(x)` is
    `(bits & 0x7fff...) == 0x7ff0...`, a NaN magnitude lies above infinity's.
    That spares the floating-point comparison its parity test and the
    `fabs` its constant. `absolute_source` gives the x of a magnitude, a
    target's form of `fabs` too."""
    predicate = _INFINITY_TESTS.get(value.props(CompareProperties).pred)
    magnitude, bound = g.data_inputs(value)
    typ = g.value_type(magnitude)
    if predicate is None or typ not in (typ_float, typ_double):
        return None
    bits = 32 if typ is typ_float else 64
    mantissa = 23 if bits == 32 else 52
    infinity = ((1 << (bits - mantissa - 1)) - 1) << mantissa
    if g.float_constant_bits(bound) != infinity:
        return None
    source = absolute_source(magnitude)
    if source is None:
        return None
    block = value.block
    integer = IntegerType(bits)
    pattern = build_value(
        block,
        generic_ops.I_BitCast,
        integer,
        (source,),
        CastProperties(),
    )
    masked = build_value(
        block,
        generic_ops.I_And,
        integer,
        (pattern, build_iconst(function_of(block), integer, (1 << (bits - 1)) - 1)),
        BinOpProperties(),
    )
    return _compare(block, predicate, masked, infinity)


def expand_abs_difference(value: Operation) -> Value | None:
    """Expand abs(sub nsw a, b) into a signed absolute-difference expression."""
    block = value.block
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
    lhs = build_value(
        block,
        generic_ops.I_Freeze,
        typ,
        (lhs,),
        MIOperationProperties(),
    )
    rhs = build_value(
        block,
        generic_ops.I_Freeze,
        typ,
        (rhs,),
        MIOperationProperties(),
    )
    forward = build_value(
        block,
        generic_ops.I_Sub,
        typ,
        (lhs, rhs),
        BinOpProperties(),
    )
    # The reverse subtraction must wrap: even a non-overflowing a-b may be
    # INT_MIN, whose negation is INT_MIN when abs's poison flag is false.
    reverse = build_value(
        block,
        generic_ops.I_Sub,
        typ,
        (rhs, lhs),
        BinOpProperties(),
    )
    # Test the result's sign so selection can reuse the subtraction's flags.
    # For INT_MIN both differences are equal, so either arm is correct.
    zero = build_iconst(function_of(block), typ, 0)
    condition = build_value(
        block,
        generic_ops.I_ICmp,
        IntegerType(1),
        (reverse, zero),
        CompareProperties(pred=Predicate.SLT),
    )
    return build_value(
        block,
        generic_ops.I_Select,
        typ,
        (condition, forward, reverse),
        SelectProperties(),
    )


# The floating-point minimum and maximum of each `atomicrmw` operation, by
# the stem of its intrinsic.
FLOAT_MINMAX_OPERATIONS = {
    "fmax": "maxnum",
    "fmin": "minnum",
    "fmaximum": "maximum",
    "fminimum": "minimum",
    "fmaximumnum": "maximumnum",
    "fminimumnum": "minimumnum",
}
FLOAT_MINMAX_INTRINSICS = tuple(
    f"llvm.{stem}.{suffix}"
    for stem in FLOAT_MINMAX_OPERATIONS.values()
    for suffix in ("f32", "f64")
) + tuple(
    # Lanes of `x86_fp80` vectors, made after isel/math_intrinsics.py has
    # expanded the scalars; `maxnum` and `minnum` call the C library.
    f"llvm.{stem}.f80"
    for stem in ("maximum", "minimum", "maximumnum", "minimumnum")
)
_MINMAX_TYPES = {"f32": typ_float, "f64": typ_double, "f80": typ_x86_fp80}


def _float_select(
    block: Block,
    predicate: Predicate,
    lhs: Value,
    rhs: Value,
    chosen: Value,
    other: Value,
) -> Value:
    """`fcmp predicate lhs, rhs ? chosen : other`."""
    condition = build_value(
        block,
        generic_ops.I_FCmp,
        boolean_type(g.value_type(lhs)),
        (lhs, rhs),
        CompareProperties(pred=predicate),
    )
    return build_value(
        block,
        generic_ops.I_Select,
        g.value_type(chosen),
        (condition, chosen, other),
        SelectProperties(),
    )


def float_minmax(
    block: Block, stem: str, typ: Type, lhs: Value, rhs: Value, flags: int = 0
) -> Value:
    """`llvm.<stem>` of two floating-point values or vectors of them, in
    compares and selects, as LLVM's expandFMINNUM_FMAXNUM() and
    expandFMINIMUM_FMAXIMUM() compute it where nothing is known about NaNs
    and zeros:

    - `maxnum`/`minnum`: the greater or smaller operand, the other one where
      one is NaN; of equal ones, +0 and -0 included, the second. LangRef
      asks for -0 below +0 unless the call has `nsz`; llc gives the first
      and does not order them either (LLVM issue 174730). The step
      `maximum` takes for it would cost a compare, a logical operation and
      a blend on every `fmax()` and `fmin()` of C without fast math;
      AVX-512DQ's VRANGEPS orders the zeros in one instruction, should it
      ever be done (doc/x86_isel.md, "Signed zeros in minnum and maxnum").
    - `maximum`/`minimum`: NaN where either operand is, their sum quieting
      it; +0 is above -0, so equal operands give the AND (maximum) or the
      OR (minimum) of their bits, which is either one where they are equal
      bits.
    - `maximumnum`/`minimumnum`: a NaN operand first replaced by the other
      one, then `maximum`/`minimum`: NaN only where both are.

    The steps for NaNs and zeros are left out where the fast-math `flags` or
    what is known about the operands (`fp_class()`) rule them out. One
    comparison and its select is left then, `lhs > rhs ? lhs : rhs`, which
    gives `rhs` for a NaN on either side and for equal operands.
    """
    maximum = stem.startswith("max")
    numbers = stem in ("maxnum", "minnum")
    prefers_number = numbers or stem in ("maximumnum", "minimumnum")
    first, second = (fp_class(value, flags).classes for value in (lhs, rhs))
    if prefers_number and second & FC_NAN and not first & FC_NAN:
        lhs, rhs, first, second = rhs, lhs, second, first
    # The wrong one of two zeros is `rhs`.
    right, wrong = (FC_POS_ZERO, FC_NEG_ZERO) if maximum else (FC_NEG_ZERO, FC_POS_ZERO)
    orders_zeros = (
        not numbers and not flags & FLAG_NSZ and bool(first & right and second & wrong)
    )
    operands = [
        value
        if g.float_constant_bits(value) is not None
        else build_value(
            block, generic_ops.I_Freeze, typ, (value,), MIOperationProperties()
        )
        for value in (lhs, rhs)
    ]
    lhs, rhs = operands
    order = Predicate.OGT if maximum else Predicate.OLT
    if numbers or (prefers_number and not orders_zeros and not second & FC_NAN):
        chosen = _float_select(block, order, lhs, rhs, lhs, rhs)
        if not second & FC_NAN:
            return chosen
        return _float_select(block, Predicate.UNO, rhs, rhs, lhs, chosen)
    if prefers_number:
        if first & FC_NAN:
            lhs = _float_select(block, Predicate.UNO, lhs, lhs, rhs, lhs)
        if second & FC_NAN:
            rhs = _float_select(block, Predicate.UNO, rhs, rhs, lhs, rhs)
    chosen = _float_select(block, order, lhs, rhs, lhs, rhs)
    if orders_zeros:
        integer = _integer_lanes(typ)
        patterns = [
            build_value(
                block, generic_ops.I_BitCast, integer, (value,), CastProperties()
            )
            for value in (lhs, rhs)
        ]
        merged = build_value(
            block,
            generic_ops.I_And if maximum else generic_ops.I_Or,
            integer,
            patterns,
            BinOpProperties(),
        )
        signed_zero = build_value(
            block, generic_ops.I_BitCast, typ, (merged,), CastProperties()
        )
        chosen = _float_select(block, Predicate.OEQ, lhs, rhs, signed_zero, chosen)
    nans = first & second if prefers_number else first | second
    if not nans & FC_NAN:
        return chosen
    nan = build_value(block, generic_ops.I_FAdd, typ, (lhs, rhs), BinOpProperties())
    return _float_select(block, Predicate.UNO, lhs, rhs, nan, chosen)


def _integer_lanes(typ: Type) -> Type:
    """The integer type of a floating-point type's bits, lane by lane."""
    if isinstance(typ, VectorType):
        return VectorType(_integer_lanes(typ.element_type), typ.num_elements)
    return IntegerType(FORMATS[typ].bits)


def expand_float_minmax(value: Operation) -> Value | None:
    """Expand scalar `float` and `double` (and the `x86_fp80` ones of
    `FLOAT_MINMAX_INTRINSICS`) `llvm.maxnum`, `llvm.minnum`,
    `llvm.maximum`, `llvm.minimum`, `llvm.maximumnum` and
    `llvm.minimumnum` (`float_minmax()`)."""
    name = value.props(BuiltinCallProperties).callee_name
    if name not in FLOAT_MINMAX_INTRINSICS:
        return None
    stem, suffix = name.removeprefix("llvm.").rsplit(".", 1)
    typ = _MINMAX_TYPES[suffix]
    arguments = g.call_arguments(value)
    if (
        len(arguments) != 2
        or any(g.value_type(argument) is not typ for argument in arguments)
        or g.call_properties(value).function_type.return_type is not typ
    ):
        raise ValueError(f"Invalid {name}")
    flags = g.call_properties(value).flags
    return float_minmax(value.block, stem, typ, arguments[0], arguments[1], flags)


def expand_saturating_conversion(operation: Operation) -> Value | None:
    """Use a truncating conversion for in-range values and select endpoints.

    The exclusive upper bound is a power of two, so rounding an integer
    maximum to the source format cannot move the saturation boundary; one
    beyond the format is infinity, which nothing finite reaches.
    An ordered lower-bound test also selects zero for NaN.
    """
    signed = operation.props(BuiltinCallProperties).callee_name.startswith(
        "llvm.fptosi.sat."
    )
    typ = g.value_type(operation.results[0])
    (source,) = g.call_arguments(operation)
    source_type = g.value_type(source)
    if (
        not isinstance(typ, IntegerType)
        or not 1 <= typ.bits <= 128
        or source_type not in (typ_float, typ_double, typ_x86_fp80, typ_fp128)
    ):
        return None
    block = operation.block
    function = function_of(block)
    limit = 1 << (typ.bits - signed)
    fmt = FORMATS[source_type]
    upper_bits, _ = encode(fmt, False, Fraction(limit))
    lower_bits, _ = encode(fmt, signed, Fraction(limit if signed else 0))
    lower = build_fconst(function, source_type, lower_bits)
    upper = build_fconst(function, source_type, upper_bits)
    zero = build_iconst(function, typ, 0)
    maximum = build_iconst(function, typ, limit - 1)
    converted = build_value(
        block,
        generic_ops.I_FPToSI if signed else generic_ops.I_FPToUI,
        typ,
        (source,),
        CastProperties(),
    )
    high = build_value(
        block,
        generic_ops.I_FCmp,
        IntegerType(1),
        (source, upper),
        CompareProperties(pred=Predicate.OGE),
    )
    enough = build_value(
        block,
        generic_ops.I_FCmp,
        IntegerType(1),
        (source, lower),
        CompareProperties(pred=Predicate.OGE),
    )
    if signed:
        ordered = build_value(
            block,
            generic_ops.I_FCmp,
            IntegerType(1),
            (source, source),
            CompareProperties(pred=Predicate.ORD),
        )
        minimum = build_iconst(function, typ, -limit)
        below = build_value(
            block,
            generic_ops.I_Select,
            typ,
            (ordered, minimum, zero),
            SelectProperties(),
        )
    else:
        below = zero
    clamped = build_value(
        block, generic_ops.I_Select, typ, (high, maximum, converted), SelectProperties()
    )
    return build_value(
        block, generic_ops.I_Select, typ, (enough, clamped, below), SelectProperties()
    )
