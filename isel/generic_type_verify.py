"""Check that the types of generic MIR operations agree as their opcodes say.

`check_generic_types(ctx, operation)` reports into the caller's operation
context, as `check_generic_properties()` does; `check_edge_type()` compares
a block argument with what an edge passes it. mir/verify.py calls both for
operations without machine operand specs. The rules are LLVM's for the
instruction an opcode stands for: `add` takes and gives one type, `icmp`
gives `i1` or a vector of `i1` as long as its operands, `trunc` narrows an
integer of as many lanes, `extract_value` gives the member its indices
name. For example

    %s:llvm<i32> = g.add %a, %b

needs `%a` and `%b` of type i32 too.

Types are logical: a legalized carrier (`i32<i8>`) counts as its source
type. Where scalar legalization chose the width of an operation
(`operation_bits` of its properties), the source types no longer have to
match, as the operands may have been extended or masked to the carrier,
and the operands and the result instead share one carrier at least that
wide. A value without a generic type, as on a boundary to machine MIR, is
not compared. Data operands are those that are not states: state
threading has its own check (mir/verify.py). doc/mir_verify.md, "Generic
types", has the reasons.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import cast

from ir.ir import Operation, Type, Value
from ir.verify import VerifyContext
from isel import generic_ext_ops as ext
from isel import generic_ops as ops
from isel.extensions import ExtensionKind
from isel.generic_ops import (
    CompareProperties,
    IndicesProperties,
    LegalizedScalarType,
    LLVMValueType,
    MemoryAccessProperties,
    value_extension,
)
from isel.generic_print import implied_operation_bits, type_text
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    ArrayType,
    IntegerType,
    PointerType,
    StructType,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_i1,
    typ_ppc_fp128,
    typ_x86_fp80,
)
from llvm_ir.types import Type as LLVMType
from mir.mistate import StateType

_FLOAT_BITS = {
    typ_half: 16,
    typ_bfloat: 16,
    typ_float: 32,
    typ_double: 64,
    typ_x86_fp80: 80,
    typ_fp128: 128,
    typ_ppc_fp128: 128,
}


def logical_type(typ: Type) -> LLVMType | None:
    """The LLVM type a generic value type stands for, or None for another."""
    if isinstance(typ, LLVMValueType):
        return typ.llvm_type
    if isinstance(typ, LegalizedScalarType):
        return typ.source_type
    return None


def _carrier_bits(typ: Type) -> int | None:
    if isinstance(typ, LegalizedScalarType):
        return typ.carrier_bits
    if isinstance(typ, LLVMValueType) and isinstance(typ.llvm_type, IntegerType):
        return typ.llvm_type.bits
    return None


def _scalar(typ: LLVMType) -> LLVMType:
    return typ.element_type if isinstance(typ, VectorType) else typ


def _lanes(typ: LLVMType) -> tuple[int, bool] | None:
    return (typ.num_elements, typ.scalable) if isinstance(typ, VectorType) else None


def _is_int(typ: LLVMType) -> bool:
    return isinstance(_scalar(typ), IntegerType)


def _is_float(typ: LLVMType) -> bool:
    return _scalar(typ) in _FLOAT_BITS


def _is_pointer(typ: LLVMType) -> bool:
    return isinstance(_scalar(typ), PointerType)


def _bits(typ: LLVMType) -> int | None:
    """The width of an integer or floating-point scalar or vector."""
    scalar = _scalar(typ)
    if isinstance(scalar, IntegerType):
        bits = scalar.bits
    elif scalar in _FLOAT_BITS:
        bits = _FLOAT_BITS[scalar]
    else:
        return None
    return bits * typ.num_elements if isinstance(typ, VectorType) else bits


def _is_condition(typ: LLVMType, like: LLVMType) -> bool:
    """`i1`, or a vector of `i1` with as many lanes as `like`."""
    lanes = _lanes(like)
    if lanes is None:
        return typ == typ_i1
    return (
        isinstance(typ, VectorType)
        and typ.element_type == typ_i1
        and (_lanes(typ) == lanes)
    )


def _member(typ: LLVMType, indices: tuple[int, ...]) -> LLVMType | None:
    for index in indices:
        if isinstance(typ, StructType):
            members = typ.element_types
            if index >= len(members):
                return None
            typ = members[index]
        elif isinstance(typ, ArrayType):
            if index >= typ.num_elements:
                return None
            typ = typ.element_type
        else:
            return None
    return typ


def _fmt(types: list[LLVMType | None]) -> str:
    return ", ".join(map(_type_name, types))


def _type_name(typ: LLVMType | None) -> str:
    return "?" if typ is None else type_text(typ)


class _Shape:
    """The data operands and results of one operation, with logical types;
    None where some value has no generic type."""

    __slots__ = ("operands", "operation", "results", "values")

    def __init__(self, operation: Operation) -> None:
        self.operation = operation
        self.values: list[Value] = [
            operand.value
            for operand in operation.operands
            if not isinstance(operand.value.type, StateType)
        ]
        self.operands = [logical_type(value.type) for value in self.values]
        self.results = [
            logical_type(result.type)
            for result in operation.results
            if not isinstance(result.type, StateType)
        ]


def _arity(
    ctx: VerifyContext, shape: _Shape, operands: int, results: int
) -> tuple[list[LLVMType], list[LLVMType]] | None:
    """The types of the data operands and results if there are that many
    and all have generic types, else None, reporting a wrong count."""
    if len(shape.operands) != operands or len(shape.results) != results:
        ctx.error(
            f"Expected {operands} data operands and {results} results, got "
            f"{len(shape.operands)} and {len(shape.results)}"
        )
        return None
    if None in shape.operands or None in shape.results:
        return None
    return cast(list[LLVMType], shape.operands), cast(list[LLVMType], shape.results)


def _widened(ctx: VerifyContext, shape: _Shape, *, result: bool) -> bool:
    """Once scalar legalization has given an integer operation carriers, its
    operands and, with `result`, its result share one carrier at least as
    wide as the operation computes, and one source width
    (`_check_source_widths()`). True if a value has a carrier, which then
    replaces the type checks: an extended i1 counts as an integer of the
    carrier's width."""
    operation = shape.operation
    values = list(shape.values)
    if result:
        values.append(operation.results[0])
    if not any(isinstance(value.type, LegalizedScalarType) for value in values):
        return False
    # g.umul_high and g.smul_high have no width of their own.
    width = getattr(
        operation.properties, "operation_bits", None
    ) or implied_operation_bits(operation)
    carriers = [_carrier_bits(value.type) for value in values]
    known = [bits for bits in carriers if bits is not None]
    if len(set(known)) > 1 or (width is not None and known and known[0] < width):
        ctx.error(
            f"Operands and result of a {width}-bit operation need one carrier "
            f"of at least {width} bits, got "
            + ", ".join("?" if bits is None else f"i{bits}" for bits in carriers)
        )
    else:
        _check_source_widths(ctx, operation, shape)
    return True


_SHIFTS = frozenset((ops.I_Shl, ops.I_LShr, ops.I_AShr))


def _check_binary(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 2, 1)
    if typed is None:
        return
    if _widened(ctx, shape, result=True):
        return
    (left, right), (result,) = typed[0], typed[1]
    if not left == right == result:
        ctx.error(
            f"Operands and result need one type, got {_fmt([left, right])} -> "
            f"{_type_name(result)}"
        )
    elif operation.name in _FLOAT_BINARY:
        if not _is_float(result):
            ctx.error(f"Expected a floating-point type, got {_type_name(result)}")
    elif not _is_int(result):
        ctx.error(f"Expected an integer type, got {_type_name(result)}")


def _check_source_widths(
    ctx: VerifyContext, operation: Operation, shape: _Shape
) -> None:
    """The integers an operation combines in carriers have one source width
    nevertheless: simplification reads values at that width, and takes a
    constant -64 of an i7 for 64 beside an i32. Shift amounts are numbers of
    their own. The mask that clears the bits above a value's source width is
    a constant of the carrier: its result declares the zero extension."""
    result = operation.results[0].type
    if operation.name is ops.I_And and (
        isinstance(result, LegalizedScalarType) and result.extension is not None
    ):
        return
    types = shape.operands[:1] if operation.name in _SHIFTS else shape.operands
    if operation.name is not ops.I_ICmp:
        types = types + shape.results
    widths = {typ.bits for typ in types if isinstance(typ, IntegerType)}
    if len(widths) > 1:
        ctx.error(
            f"Integers of different widths: {_fmt(shape.operands)} -> "
            f"{_fmt(shape.results)}"
        )


def _check_fma(ctx: VerifyContext, operation: Operation) -> None:
    typed = _arity(ctx, _Shape(operation), 3, 1)
    if typed is None:
        return
    operands, (result,) = typed
    if not _is_float(result) or any(operand != result for operand in operands):
        ctx.error("FMA requires one floating-point type for the operands and result")


def _check_unary(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 1, 1)
    if typed is None:
        return
    if typed[0][0] != typed[1][0]:
        ctx.error(
            f"Operand and result need one type, got {_type_name(typed[0][0])}"
            f" -> {_type_name(typed[1][0])}"
        )


def _check_select(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 3, 1)
    if typed is None:
        return
    (condition, if_true, if_false), (result,) = typed[0], typed[1]
    if not if_true == if_false == result:
        ctx.error(
            f"Both choices and the result need one type, got "
            f"{_fmt([if_true, if_false])} -> {_type_name(result)}"
        )
    elif condition != typ_i1 and not _is_condition(condition, result):
        ctx.error(
            f"Expected an i1 condition or one lane each, got {_type_name(condition)}"
        )


def _check_compare(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 2, 1)
    if typed is None:
        return
    (left, right), (result,) = typed[0], typed[1]
    if _widened(ctx, shape, result=False):
        if result != typ_i1:
            ctx.error(f"Expected an i1 result, got {_type_name(result)}")
        _check_compared_extensions(ctx, operation, shape)
        return
    if left != right:
        ctx.error(f"Operands need one type, got {_fmt([left, right])}")
    elif not _is_condition(result, left):
        ctx.error(
            f"Expected i1 or a vector of i1 as long as the operands, got "
            f"{_type_name(result)}"
        )


_SIGNED = frozenset((Predicate.SLT, Predicate.SLE, Predicate.SGT, Predicate.SGE))


def _narrow(value: Value, width: int) -> int | None:
    """The source bits of an integer carrier narrower than `width`."""
    typ = value.type
    if (
        isinstance(typ, LegalizedScalarType)
        and isinstance(typ.source_type, IntegerType)
        and typ.source_type.bits < width
    ):
        return typ.source_type.bits
    return None


def _check_compared_extensions(
    ctx: VerifyContext, operation: Operation, shape: _Shape
) -> None:
    """A comparison wider than an operand's source bits reads the carrier
    above them, which must hold that operand extended: by sign for a signed
    predicate, else the same way for both, as either extension keeps
    equality and unsigned order (isel/extensions.py)."""
    width = operation.props(CompareProperties).operation_bits or (
        implied_operation_bits(operation)
    )
    if width is None:
        return
    narrow = [value for value in shape.values if _narrow(value, width) is not None]
    if not narrow:
        return
    kinds = (
        (ExtensionKind.SIGN,)
        if operation.props(CompareProperties).pred in _SIGNED
        else (ExtensionKind.ZERO, ExtensionKind.SIGN)
    )
    for kind in kinds:
        if all(_covers(value, kind, width) for value in narrow):
            return
    alike = "all sign-extended" if len(kinds) == 1 else "zero- or sign-extended alike"
    ctx.error(
        f"A {width}-bit comparison reads its operands above their source "
        f"bits, where they are not {alike}"
    )


def _covers(value: Value, kind: ExtensionKind, width: int) -> bool:
    extension = value_extension(value)
    return extension is not None and extension.covers(kind, width)


def _check_store(ctx: VerifyContext, operation: Operation) -> None:
    """A store wider than its value's source bits writes the carrier above
    them, which must hold zeros, as LLVM stores the value zero-extended to
    its store size."""
    width = operation.props(MemoryAccessProperties).memory_bits
    if width is None or not operation.operands:
        return
    value = operation.operands[0].value
    if _narrow(value, width) is not None and not _covers(
        value, ExtensionKind.ZERO, width
    ):
        ctx.error(
            f"A {width}-bit store writes its value's carrier above its source "
            "bits, which hold no zero extension of it"
        )


def _check_resize(ctx: VerifyContext, operation: Operation) -> None:
    """trunc, zext, sext, fptrunc, fpext: as many lanes, narrower or wider."""
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 1, 1)
    if typed is None:
        return
    source, result = typed[0][0], typed[1][0]
    kind, direction = _RESIZES[operation.name]
    if not (kind(source) and kind(result)) or _lanes(source) != _lanes(result):
        ctx.error(f"Cannot convert {_type_name(source)} to {_type_name(result)}")
        return
    source_bits, result_bits = _bits(source), _bits(result)
    assert source_bits is not None and result_bits is not None
    if (result_bits - source_bits) * direction <= 0:
        ctx.error(
            f"Expected a {'wider' if direction > 0 else 'narrower'} result, got "
            f"{_type_name(source)} -> {_type_name(result)}"
        )


def _check_conversion(ctx: VerifyContext, operation: Operation) -> None:
    """Between integers, floating point and pointers, lane by lane."""
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 1, 1)
    if typed is None:
        return
    source, result = typed[0][0], typed[1][0]
    source_kind, result_kind = _CONVERSIONS[operation.name]
    if (
        not source_kind(source)
        or not result_kind(result)
        or _lanes(source) != _lanes(result)
    ):
        ctx.error(f"Cannot convert {_type_name(source)} to {_type_name(result)}")


def _check_bitcast(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 1, 1)
    if typed is None:
        return
    source, result = typed[0][0], typed[1][0]
    if _is_pointer(source) or _is_pointer(result):
        valid = (
            _is_pointer(source)
            and _is_pointer(result)
            and _lanes(source) == _lanes(result)
        )
    else:
        source_bits, result_bits = _bits(source), _bits(result)
        valid = source_bits is None or result_bits is None or source_bits == result_bits
    if not valid:
        ctx.error(f"Cannot convert {_type_name(source)} to {_type_name(result)}")


def _check_extract_element(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 2, 1)
    if typed is None:
        return
    (vector, index), (result,) = typed[0], typed[1]
    if not isinstance(vector, VectorType) or vector.element_type != result:
        ctx.error(f"Expected a lane of {_type_name(vector)}, got {_type_name(result)}")
    elif not isinstance(index, IntegerType):
        ctx.error(f"Expected an integer lane index, got {_type_name(index)}")


def _check_insert_element(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 3, 1)
    if typed is None:
        return
    (vector, element, index), (result,) = typed[0], typed[1]
    if (
        not isinstance(vector, VectorType)
        or vector != result
        or vector.element_type != element
    ):
        ctx.error(
            f"Expected a lane of the vector and the vector, got "
            f"{_fmt([vector, element])} -> {_type_name(result)}"
        )
    elif not isinstance(index, IntegerType):
        ctx.error(f"Expected an integer lane index, got {_type_name(index)}")


def _check_shuffle(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 3, 1)
    if typed is None:
        return
    (first, second, mask), (result,) = typed[0], typed[1]
    if (
        first != second
        or not isinstance(first, VectorType)
        or not isinstance(result, VectorType)
        or not isinstance(mask, VectorType)
        or result.element_type != first.element_type
        or mask.num_elements != result.num_elements
    ):
        ctx.error(
            f"Expected two vectors of one type and a mask as long as the "
            f"result, got {_fmt([first, second, mask])} -> {_type_name(result)}"
        )


def _check_extract_value(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 1, 1)
    if typed is None:
        return
    indices = operation.props(IndicesProperties).indices
    if not isinstance(indices, tuple) or not all(type(i) is int for i in indices):
        return  # check_generic_properties() reports it
    member = _member(typed[0][0], indices)
    if member != typed[1][0]:
        ctx.error(
            f"Member {list(indices)} of {_type_name(typed[0][0])} is not "
            f"{_type_name(typed[1][0])}"
        )


def _check_insert_value(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 2, 1)
    if typed is None:
        return
    (aggregate, value), (result,) = typed[0], typed[1]
    indices = operation.props(IndicesProperties).indices
    if not isinstance(indices, tuple) or not all(type(i) is int for i in indices):
        return  # check_generic_properties() reports it
    if aggregate != result or _member(aggregate, indices) != value:
        ctx.error(
            f"Expected {_type_name(aggregate)} and its member {list(indices)}, got "
            f"{_type_name(value)} -> {_type_name(result)}"
        )


def _check_pointer_add(ctx: VerifyContext, operation: Operation) -> None:
    shape = _Shape(operation)
    typed = _arity(ctx, shape, 2, 1)
    if typed is None:
        return
    (base, offset), (result,) = typed[0], typed[1]
    if base != result or not _is_pointer(result) or not _is_int(offset):
        ctx.error(
            f"Expected a pointer and an integer offset, got {_fmt([base, offset])}"
            f" -> {_type_name(result)}"
        )


_FLOAT_BINARY = frozenset((ops.I_FAdd, ops.I_FSub, ops.I_FMul, ops.I_FDiv, ops.I_FRem))
_RESIZES: dict[object, tuple[Callable[[LLVMType], bool], int]] = {
    ops.I_Trunc: (_is_int, -1),
    ops.I_ZExt: (_is_int, 1),
    ops.I_SExt: (_is_int, 1),
    ops.I_FPTrunc: (_is_float, -1),
    ops.I_FPExt: (_is_float, 1),
}
_CONVERSIONS: dict[
    object, tuple[Callable[[LLVMType], bool], Callable[[LLVMType], bool]]
] = {
    ops.I_UIToFP: (_is_int, _is_float),
    ops.I_SIToFP: (_is_int, _is_float),
    ops.I_FPToUI: (_is_float, _is_int),
    ops.I_FPToSI: (_is_float, _is_int),
    ops.I_IntToPtr: (_is_int, _is_pointer),
    ops.I_PtrToInt: (_is_pointer, _is_int),
    ops.I_PtrToAddr: (_is_pointer, _is_int),
    ops.I_AddrSpaceCast: (_is_pointer, _is_pointer),
}
_CHECKS: dict[object, Callable[[VerifyContext, Operation], None]] = {
    **dict.fromkeys(
        (
            ops.I_Add,
            ops.I_Sub,
            ops.I_Mul,
            ops.I_UDiv,
            ops.I_SDiv,
            ops.I_URem,
            ops.I_SRem,
            ops.I_Shl,
            ops.I_LShr,
            ops.I_AShr,
            ops.I_And,
            ops.I_Or,
            ops.I_Xor,
            ext.I_UMulHigh,
            ext.I_SMulHigh,
            *_FLOAT_BINARY,
        ),
        _check_binary,
    ),
    **dict.fromkeys((ops.I_FNeg, ops.I_Freeze, ops.I_BSwap), _check_unary),
    ext.I_FMA: _check_fma,
    ops.I_Select: _check_select,
    ops.I_ICmp: _check_compare,
    ops.I_FCmp: _check_compare,
    **dict.fromkeys(_RESIZES, _check_resize),
    **dict.fromkeys(_CONVERSIONS, _check_conversion),
    ops.I_BitCast: _check_bitcast,
    ops.I_ExtractElement: _check_extract_element,
    ops.I_InsertElement: _check_insert_element,
    ops.I_ShuffleVector: _check_shuffle,
    ops.I_ExtractValue: _check_extract_value,
    ops.I_InsertValue: _check_insert_value,
    ext.I_PtrAdd: _check_pointer_add,
    ops.I_Store: _check_store,
}


def check_generic_types(ctx: VerifyContext, operation: Operation) -> None:
    """Report types of `operation` that its opcode does not relate so."""
    check = _CHECKS.get(operation.name)
    if check is not None:
        check(ctx, operation)


def check_generic_branch(ctx: VerifyContext, operation: Operation) -> None:
    """`br` and `switch`, whose edges their operands count: an unconditional
    `br` has one edge and no operand, a conditional one an i1 condition and
    two edges; a `switch` has its selector and a case value of the same
    type for each edge past the first, the default."""
    name = operation.name
    if name is not ops.I_Br and name is not ops.I_Switch:
        return
    shape = _Shape(operation)
    edges = len(operation.block.outs)
    operands = len(shape.operands)
    if name is ops.I_Br:
        if operands > 1:
            ctx.error(f"A branch takes at most one condition, got {operands}")
        elif edges != operands + 1:
            kind = (
                "A conditional branch needs 2 edges"
                if operands
                else ("An unconditional branch needs 1 edge")
            )
            ctx.error(f"{kind}, got {edges}")
        elif operands and shape.operands[0] not in (None, typ_i1):
            ctx.error(f"Expected an i1 condition, got {_type_name(shape.operands[0])}")
        return
    if not operands or edges != operands:
        ctx.error(
            f"A switch needs a selector and one case per edge past the "
            f"default: {operands} operands for {edges} edges"
        )
    elif any(
        case is not None and shape.operands[0] is not None and case != shape.operands[0]
        for case in shape.operands[1:]
    ):
        ctx.error(f"Cases need the selector's type, got {_fmt(shape.operands)}")


def check_edge_type(ctx: VerifyContext, argument: Value, value: Value) -> None:
    """A block argument of a generic type takes values of its logical type,
    and of its carrier once both have one. An argument in a fixed register
    is an ABI boundary, where the value may come extended as the convention
    asks (a `zeroext i1` return passed as i8), so it is not compared."""
    typ = argument.type
    extension = (
        typ.extension if isinstance(typ, (LLVMValueType, LegalizedScalarType)) else None
    )
    if (
        extension is not None
        and _narrow(value, extension.extent_bits) is not None
        and not _covers(value, extension.kind, extension.extent_bits)
    ):
        ctx.error(
            f"Block argument {extension.kind.value}-extended to "
            f"{extension.extent_bits} bits is passed a value without that extension"
        )
    expected = logical_type(typ)
    if expected is None or (
        isinstance(typ, (LLVMValueType, LegalizedScalarType))
        and typ.register_constraint is not None
    ):
        return
    passed_type = value.type
    passed = logical_type(passed_type)
    if passed is None:
        return
    if passed != expected:
        ctx.error(
            f"Block argument of type {_type_name(expected)} is passed "
            f"{_type_name(passed)}"
        )
    elif (
        isinstance(typ, LegalizedScalarType)
        and isinstance(passed_type, LegalizedScalarType)
        and typ.carrier_bits != passed_type.carrier_bits
    ):
        ctx.error(
            f"Block argument carried in i{typ.carrier_bits} is passed one in "
            f"i{passed_type.carrier_bits}"
        )
