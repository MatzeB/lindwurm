"""Vector constants that hold addresses, as operations.

LLVM spells the lanes of a vector constant as scalar constants, which may be
expressions on addresses, and has expressions on whole vectors besides:

    <2 x i64> <i64 sub (i64 ptrtoint (ptr @a to i64), ...), i64 5>
    add (<2 x i64> ptrtoint (<2 x ptr> <ptr @a, ptr @b> to <2 x i64>), ...)
    bitcast (<2 x i64> <i64 ptrtoint (ptr @a to i64), i64 7> to <4 x i32>)

No instruction makes such a vector in one step. `simplified_constant()` turns
expressions on vectors into vectors of scalar expressions and computes what
holds no address, so that the scalar lowering of constants does the rest for
each lane (`build_lanes()`). A bitcast keeps the bits and not the lanes, so a
lane of its result may be a part of an address, which no constant spells; it
becomes an operation on the vector below it, and with it every expression
that reads it (`build_vector_constant()`).

`expand_vector_constants()` does that for a whole function, before vector
legalization, which splits a vector of constant lanes and an operation but
knows no bitcast inside a constant. Target lowering uses the same functions
for the lanes. doc/vector_legalization.md, "Constants that hold addresses".
"""

from __future__ import annotations

from itertools import starmap

from ir.ir import Block, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.expand import build_constant_operation
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_undef,
    build_value,
    function_of,
)
from isel.generic_ops import CastProperties, IndicesProperties
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import constant_lane
from llvm_ir.constant_pool import signed_integer
from llvm_ir.constants import (
    BINARY_OPCODES,
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantStruct,
    ConstantVector,
    GetElementPtrConstantExpr,
    PoisonValue,
    PtrAddConstantExpr,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.gep import decompose_gep, signed_index
from llvm_ir.types import IntegerType, PointerType, Type, VectorType
from llvm_ir.values import Value as LLVMValue
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties

_INTEGER_CASTS = (
    ConstantExprOpcode.TRUNC,
    ConstantExprOpcode.PTRTOINT,
    ConstantExprOpcode.PTRTOADDR,
    ConstantExprOpcode.INTTOPTR,
    ConstantExprOpcode.BITCAST,
)


def expand_vector_constants(function: MIFunction) -> bool:
    """Simplify the vector constants of `function`, those in aggregates too,
    and build the ones no constant of scalar lanes can spell."""
    layout = function.data_layout
    changed = False
    for operation in [op for block in function for op in block]:
        if operation.name is not ops.I_Constant:
            continue
        constant = g.payload(operation.results[0])
        assert isinstance(constant, Constant)
        simplified = simplified_constant(constant, layout)
        if needs_operations(simplified):
            result = build_vector_constant(operation.block, simplified)
        elif simplified is not constant:
            result = build_constant(function, simplified)
        else:
            continue
        replace_pure(operation, result)
        changed = True
    return changed


def needs_operations(constant: LLVMValue) -> bool:
    """Whether a simplified constant holds an expression that has to become
    an operation before vectors are legalized: one on a whole vector, or a
    mask lane, as masks are legalized from the operations that make them."""
    if isinstance(constant, ConstantExpr):
        if not isinstance(constant, GetElementPtrConstantExpr) and (
            isinstance(constant.type, VectorType)
            or any(isinstance(v.type, VectorType) for v in constant.operands)
        ):
            return True
    elif isinstance(constant, ConstantVector):
        typ = constant.type
        assert isinstance(typ, VectorType)
        if typ.element_type == IntegerType(1) and any(
            isinstance(lane, ConstantExpr) for lane in constant.operands
        ):
            return True
    elif not isinstance(constant, (ConstantArray, ConstantStruct)):
        return False
    return any(needs_operations(operand) for operand in constant.operands)


def constant_number(constant: LLVMValue, layout: DataLayout) -> int | None:
    """The bits of a scalar constant, undefined ones zero; None where they
    depend on an address."""
    if isinstance(constant, (UndefValue, ConstantPointerNull)):
        return 0
    if isinstance(constant, ConstantInt):
        return constant.value & ((1 << layout.size_in_bits(constant.type)) - 1)
    if isinstance(constant, ConstantFP):
        return constant.bits
    if not isinstance(constant, ConstantExpr) or isinstance(constant.type, VectorType):
        return None
    if any(isinstance(operand.type, VectorType) for operand in constant.operands):
        return None
    if constant.opcode is ConstantExprOpcode.GETELEMENTPTR:
        return _gep_number(constant, layout)
    if constant.opcode not in (*_INTEGER_CASTS, *BINARY_OPCODES):
        # The target says what an address space cast does.
        return None
    numbers: list[int] = []
    for operand in constant.operands:
        number = constant_number(operand, layout)
        if number is None:
            return None
        numbers.append(number)
    if constant.opcode is ConstantExprOpcode.ADD:
        number = numbers[0] + numbers[1]
    elif constant.opcode is ConstantExprOpcode.SUB:
        number = numbers[0] - numbers[1]
    elif constant.opcode is ConstantExprOpcode.XOR:
        number = numbers[0] ^ numbers[1]
    else:
        number = numbers[0]
    return number & ((1 << layout.size_in_bits(constant.type)) - 1)


def _gep_number(constant: ConstantExpr, layout: DataLayout) -> int | None:
    base = constant_number(constant.operands[0], layout)
    typ = constant.type
    assert isinstance(typ, PointerType)
    if base is None:
        return None
    bits = layout.index_size_bits(typ.address_space_id)
    if isinstance(constant, GetElementPtrConstantExpr):
        plan = decompose_gep(constant, layout)
        if plan.terms:
            return None
        offset = plan.constant
    else:
        assert isinstance(constant, PtrAddConstantExpr)
        amount = constant.operands[1]
        assert isinstance(amount, ConstantInt)
        offset = signed_index(amount.value, layout.size_in_bits(amount.type))
    # An index narrower than the pointer leaves the bits above it alone.
    low = (1 << bits) - 1
    return (base & ~low) | ((base + offset) & low)


def _of_number(typ: Type, number: int, layout: DataLayout) -> Constant:
    """The scalar of type `typ` with the bits `number`."""
    if isinstance(typ, IntegerType):
        return ConstantInt(typ, signed_integer(number, typ.bits))
    if not isinstance(typ, PointerType):
        return ConstantFP(typ, number)
    if number == 0:
        return ConstantPointerNull(typ)
    integer = IntegerType(layout.size_in_bits(typ))
    return ConstantExpr(
        type=typ,
        operands=[ConstantInt(integer, signed_integer(number, integer.bits))],
        opcode=ConstantExprOpcode.INTTOPTR,
    )


def _folded(constant: Constant, layout: DataLayout) -> Constant:
    """The scalar `constant`, as a number if it is one."""
    if not isinstance(constant, ConstantExpr):
        return constant
    number = constant_number(constant, layout)
    if number is None:
        return constant
    result = _of_number(constant.type, number, layout)
    if isinstance(result, ConstantExpr) and isinstance(
        constant.operands[0], ConstantInt
    ):
        return constant  # An inttoptr of a number already.
    return result


def _lanes(constant: Constant) -> list[Constant] | None:
    """The lanes of a simplified vector constant; None if it is no constant
    of scalar lanes."""
    typ = constant.type
    assert isinstance(typ, VectorType)
    if isinstance(constant, ConstantExpr) and not isinstance(
        constant, GetElementPtrConstantExpr
    ):
        return None
    if needs_operations(constant) and isinstance(constant, ConstantExpr):
        return None
    return [constant_lane(constant, n) for n in range(typ.num_elements)]


def _index(constant: Constant) -> int | None:
    """A lane index, None where it is undefined."""
    return (
        constant.value & ((1 << constant.type.bits) - 1)
        if isinstance(constant, ConstantInt) and isinstance(constant.type, IntegerType)
        else None
    )


def _regrouped(constant: ConstantExpr, layout: DataLayout) -> Constant | None:
    """The bitcast `constant` from or to a vector, if its bits are numbers:
    the first lane holds the lowest ones on a little-endian target, the
    highest ones on a big-endian one."""
    source = constant.operands[0]
    assert isinstance(source, Constant)
    lanes = _lanes(source) if isinstance(source.type, VectorType) else [source]
    if lanes is None:
        return None
    if all(isinstance(lane, UndefValue) for lane in lanes):
        return UndefValue(constant.type)
    step = 1 if layout.little_endian else -1
    bits = shift = 0
    for lane in lanes[::step]:
        number = constant_number(lane, layout)
        if number is None:
            return None
        bits |= number << shift
        shift += layout.size_in_bits(lane.type)
    typ = constant.type
    if not isinstance(typ, VectorType):
        return _of_number(typ, bits, layout)
    width = layout.size_in_bits(typ.element_type)
    low = (1 << width) - 1
    parts = [
        _of_number(typ.element_type, (bits >> (n * width)) & low, layout)
        for n in range(typ.num_elements)
    ]
    return ConstantVector(typ, [*parts[::step]])


def simplified_constant(constant: Constant, layout: DataLayout) -> Constant:
    """`constant` with its vector expressions as vectors of scalar ones, and
    those that hold no address as numbers; itself if nothing changes. What
    reads a bitcast of an address between vectors stays an expression. So
    does a GEP, whose base and indices gathers match."""
    if not isinstance(
        constant, (ConstantExpr, ConstantArray, ConstantStruct, ConstantVector)
    ):
        return constant
    operands: list[Constant] = []
    changed = False
    for operand in constant.operands:
        assert isinstance(operand, Constant)
        simple = simplified_constant(operand, layout)
        if isinstance(constant, ConstantVector):
            simple = _folded(simple, layout)
        changed = changed or simple is not operand
        operands.append(simple)
    if not isinstance(constant, ConstantExpr):
        return type(constant)(constant.type, [*operands]) if changed else constant
    if changed:
        constant = _with_operands(constant, operands)
    typ = constant.type
    opcode = constant.opcode
    first = operands[0]
    if opcode is ConstantExprOpcode.GETELEMENTPTR:
        return constant
    if opcode is ConstantExprOpcode.EXTRACTELEMENT:
        lanes, index = _lanes(first), _index(operands[1])
        if lanes is None:
            return constant
        return (
            lanes[index]
            if index is not None and index < len(lanes)
            else PoisonValue(typ)
        )
    if opcode is ConstantExprOpcode.INSERTELEMENT:
        lanes, index = _lanes(first), _index(operands[2])
        if lanes is None:
            return constant
        if index is None or index >= len(lanes):
            return PoisonValue(typ)
        lanes[index] = _folded(operands[1], layout)
        return ConstantVector(typ, [*lanes])
    if opcode is ConstantExprOpcode.SHUFFLEVECTOR:
        assert isinstance(typ, VectorType)
        left, right, mask = (_lanes(operand) for operand in operands)
        if left is None or right is None or mask is None:
            return constant
        sources = left + right
        picks = [_index(lane) for lane in mask]
        return ConstantVector(
            typ,
            [
                PoisonValue(typ.element_type)
                if pick is None or pick >= len(sources)
                else sources[pick]
                for pick in picks
            ],
        )
    if opcode is ConstantExprOpcode.BITCAST and (
        isinstance(typ, VectorType) or isinstance(first.type, VectorType)
    ):
        if first.type == typ:
            return first
        return _regrouped(constant, layout) or constant
    if not isinstance(typ, VectorType) or any(
        isinstance(operand.type, VectorType) and _lanes(operand) is None
        for operand in operands
    ):
        return constant
    return ConstantVector(
        typ,
        [_folded(constant_lane(constant, n), layout) for n in range(typ.num_elements)],
    )


def _with_operands(constant: ConstantExpr, operands: list[Constant]) -> ConstantExpr:
    if isinstance(constant, PtrAddConstantExpr):
        base, offset = operands
        assert isinstance(offset, ConstantInt)
        return PtrAddConstantExpr(base, offset)
    if isinstance(constant, GetElementPtrConstantExpr):
        return GetElementPtrConstantExpr(
            type=constant.type,
            operands=[*operands],
            opcode=constant.opcode,
            nuw=constant.nuw,
            nsw=constant.nsw,
            source_element_type=constant.source_element_type,
            inbounds=constant.inbounds,
            nusw=constant.nusw,
            in_range=constant.in_range,
        )
    return ConstantExpr(
        type=constant.type,
        operands=[*operands],
        opcode=constant.opcode,
        nuw=constant.nuw,
        nsw=constant.nsw,
    )


def build_vector_constant(block: Block, constant: LLVMValue) -> Value:
    """The simplified `constant` as operations in `block`, down to constants
    that need none (`needs_operations()`)."""
    assert isinstance(constant, Constant)
    function = function_of(block)
    if not needs_operations(constant):
        return build_constant(function, constant)
    if isinstance(constant, ConstantExpr):
        return build_constant_operation(
            block,
            constant,
            [build_vector_constant(block, operand) for operand in constant.operands],
        )
    if isinstance(constant, ConstantVector):
        return build_lanes(block, constant)
    result = build_undef(function, constant.type)
    for index, member in enumerate(constant.operands):
        result = build_value(
            block,
            ops.I_InsertValue,
            constant.type,
            (result, build_vector_constant(block, member)),
            IndicesProperties(indices=(index,)),
        )
    return result


def build_lanes(block: Block, constant: Constant) -> Value:
    """A vector constant by inserting the lanes that hold addresses into the
    vector of its numbers."""
    function = function_of(block)
    layout = function.data_layout
    typ = constant.type
    assert isinstance(typ, VectorType)
    lanes = [constant_lane(constant, n) for n in range(typ.num_elements)]
    numbers = [constant_number(lane, layout) for lane in lanes]
    if isinstance(typ.element_type, PointerType) and all(
        number is not None for number in numbers
    ):
        integer = IntegerType(layout.size_in_bits(typ.element_type))
        integers = VectorType(integer, typ.num_elements)
        values = [_of_number(integer, number or 0, layout) for number in numbers]
        return build_value(
            block,
            ops.I_IntToPtr,
            typ,
            (build_constant(function, ConstantVector(integers, [*values])),),
            CastProperties(),
        )
    if len(lanes) > 1 and all(same_constant(lane, lanes[0]) for lane in lanes[1:]):
        # A splat: one lane for all.
        first = build_value(
            block,
            ops.I_InsertElement,
            typ,
            (
                build_undef(function, typ),
                build_vector_constant(block, lanes[0]),
                build_iconst(function, IntegerType(32), 0),
            ),
            MIOperationProperties(),
        )
        mask = ConstantAggregateZero(VectorType(IntegerType(32), len(lanes)))
        return build_value(
            block,
            ops.I_ShuffleVector,
            typ,
            (first, build_undef(function, typ), build_constant(function, mask)),
            MIOperationProperties(),
        )
    if isinstance(typ.element_type, PointerType) or not any(
        number is not None and not isinstance(lane, UndefValue)
        for number, lane in zip(numbers, lanes, strict=True)
    ):
        result = build_undef(function, typ)
        inserted = [not isinstance(lane, UndefValue) for lane in lanes]
    else:
        inserted = [number is None for number in numbers]
        result = build_constant(
            function,
            ConstantVector(
                typ,
                [
                    UndefValue(typ.element_type) if insert else lane
                    for insert, lane in zip(inserted, lanes, strict=True)
                ],
            ),
        )
    for index, lane in enumerate(lanes):
        if inserted[index]:
            result = build_value(
                block,
                ops.I_InsertElement,
                typ,
                (
                    result,
                    build_vector_constant(block, lane),
                    build_iconst(function, IntegerType(32), index),
                ),
                MIOperationProperties(),
            )
    return result


def same_constant(left: LLVMValue, right: LLVMValue) -> bool:
    """Whether two constants are the same expression; False is always safe.
    Taking lanes makes new objects, so identity does not tell."""
    if left is right:
        return True
    if type(left) is not type(right) or left.type != right.type:
        return False
    if isinstance(left, ConstantInt) and isinstance(right, ConstantInt):
        return left.value == right.value
    if not isinstance(left, ConstantExpr) or not isinstance(right, ConstantExpr):
        return False
    if isinstance(left, GetElementPtrConstantExpr) and (
        not isinstance(right, GetElementPtrConstantExpr)
        or left.source_element_type != right.source_element_type
    ):
        return False
    return (
        left.opcode is right.opcode
        and left.nuw == right.nuw
        and left.nsw == right.nsw
        and len(left.operands) == len(right.operands)
        and all(starmap(same_constant, zip(left.operands, right.operands, strict=True)))
    )


def is_number_vector(constant: Constant, layout: DataLayout) -> bool:
    """Whether no lane of a vector constant holds an address."""
    if isinstance(constant, (ConstantAggregateZero, UndefValue)):
        return True
    return isinstance(constant, ConstantVector) and all(
        constant_number(lane, layout) is not None for lane in constant.operands
    )
