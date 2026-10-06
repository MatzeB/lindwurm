"""Instruction simplification for generic MIR.

`simplify()` looks at an operation that is about to be built -- its name,
operands, result type and properties, but no Operation yet -- and returns
what it computes when that is already known: an existing SSA value, or an
LLVM constant the caller materializes. None means nothing simplified, and
the caller builds the operation as planned. Simplification never creates
operations; that is what combining does.

`SIMPLIFY_RULES` maps each operation name to the function simplifying it.
A rule knows the operand layout of its operation kind and reads operands by
position; `operands` includes any state operand. It folds constants before
trying anything else. It sees the logical LLVM type of the result and may
return a value only if it has that type; `simplify()` also rejects values
whose MIR type differs from the planned result's, such as one without its
register constraint. Constants carry their type. The rules follow
combinespec's `doc/combine/` specifications; see doc/generic_simplify.md.

`simplify_generic_mir()` applies the rules to every pure operation of a
function in place (`simplify_test.py`).
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass

from ir.ir import Operation, OperationName, OpResult, Value
from ir.ir import Type as IRType
from ir.mutate import invalidate_operation, replace_uses_with
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.float_format import FORMATS, float_type_bits
from llvm_ir.types import IntegerType, PointerType, VectorType, typ_ppc_fp128
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mioperation import RegisterValueType
from mir.mistate import type_state

from . import generic_ops as ops
from .generic_ops import LegalizedScalarType, LLVMSource, LLVMValueType
from .legalize import ScalarLegalizationPolicy, legalize_operation


@dataclass(slots=True)
class SimplifyContext:
    layout: DataLayout
    # Set once scalar operations are legalized: new constants then take the
    # forms the policy gives them (I_IntConstant, I_FloatConstant, ARBITRARY).
    legalization: ScalarLegalizationPolicy | None = None


Simplified = Value | Constant
SimplifyRule = Callable[
    [SimplifyContext, Sequence[Value], LLVMType, object], Simplified | None
]


def logical_type(typ: IRType) -> LLVMType | None:
    """The LLVM type of a generic MIR value type, legalized or not."""
    if isinstance(typ, LLVMValueType):
        return typ.llvm_type
    if isinstance(typ, LegalizedScalarType):
        return typ.source_type
    return None


def constant_value(value: Value) -> Constant | None:
    """The constant a generic MIR value is, or None if it is not one."""
    if not isinstance(value, OpResult):
        return None
    operation = value.owner
    name = operation.name
    typ = logical_type(value.type)
    if typ is None:
        return None
    if name is ops.I_PoisonValue:
        return PoisonValue(type=typ)
    if name is ops.I_UndefValue:
        return UndefValue(type=typ)
    if name is ARBITRARY:
        # Legalized undef and poison: no use may rely on its bits.
        return UndefValue(type=typ)
    if name is ops.I_IntConstant:
        assert isinstance(operation.properties, ops.IntConstant)
        value = operation.properties.value
        if isinstance(typ, PointerType):
            return ConstantPointerNull(type=typ) if value == 0 else None
        if not isinstance(typ, IntegerType):
            return None
        return ConstantInt(type=typ, value=value)
    if name is ops.I_FloatConstant:
        assert isinstance(operation.properties, ops.FloatConstant)
        return ConstantFP(type=typ, bits=operation.properties.bits)
    if name is ops.I_Constant:
        assert isinstance(operation.properties, LLVMSource)
        constant = operation.properties.value
        assert isinstance(constant, Constant)
        return constant
    return None


# A lane of a constant: its bits, or the undef or poison value it is.
type Lane = int | UndefValue


def _scalar_bits(typ: LLVMType) -> int | None:
    """The width of an integer or floating-point type."""
    if isinstance(typ, IntegerType):
        return typ.bits
    if typ in FORMATS or typ is typ_ppc_fp128:
        return float_type_bits(typ)
    return None


def _scalar_constant_bits(constant: Constant, typ: LLVMType) -> int | None:
    if isinstance(constant, ConstantInt) and isinstance(typ, IntegerType):
        return constant.value & ((1 << typ.bits) - 1)
    if isinstance(constant, ConstantFP):
        return constant.bits
    return None


def _lanes(constant: Constant, typ: LLVMType) -> tuple[list[Lane], int] | None:
    """The lanes of an integer, floating-point or fixed vector constant and
    their width; a scalar is a single lane."""
    if not isinstance(typ, VectorType):
        bits = _scalar_constant_bits(constant, typ)
        width = _scalar_bits(typ)
        return None if bits is None or width is None else ([bits], width)
    width = _scalar_bits(typ.element_type)
    if typ.scalable or width is None:
        return None
    if isinstance(constant, ConstantAggregateZero):
        return [0] * typ.num_elements, width
    if not isinstance(constant, ConstantVector):
        return None
    lanes: list[Lane] = []
    for lane in constant.operands:
        if isinstance(lane, UndefValue):
            lanes.append(lane)
            continue
        if not isinstance(lane, Constant):
            return None
        bits = _scalar_constant_bits(lane, typ.element_type)
        if bits is None:
            return None
        lanes.append(bits)
    return lanes, width


def _join(layout: DataLayout, lanes: list[Lane], width: int) -> Lane:
    """Lanes of `width` bits, in memory order, as one wider lane. As in LLVM,
    all poison is poison, all undefined is undef, and otherwise undefined
    lanes read as zero."""
    defined = [lane for lane in lanes if isinstance(lane, int)]
    if not defined:
        undef = [lane for lane in lanes if not isinstance(lane, PoisonValue)]
        return undef[0] if undef else lanes[0]
    # A bitcast is a store and a load: lane 0 is at the lowest address.
    ordered = lanes if layout.little_endian else lanes[::-1]
    result = 0
    for index, lane in enumerate(ordered):
        if isinstance(lane, int):
            result |= lane << (index * width)
    return result


def _split(layout: DataLayout, lane: Lane, width: int, count: int) -> list[Lane]:
    """A lane as `count` lanes of `width` bits, in memory order; undef and
    poison split into lanes of their own kind."""
    if isinstance(lane, UndefValue):
        return [lane] * count
    mask = (1 << width) - 1
    parts: list[Lane] = [(lane >> (index * width)) & mask for index in range(count)]
    if not layout.little_endian:
        parts.reverse()
    return parts


def _scalar_constant(lane: Lane, typ: LLVMType) -> Constant:
    if isinstance(lane, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(lane, UndefValue):
        return UndefValue(type=typ)
    if isinstance(typ, IntegerType):
        # An i1 constant holds 0 or 1, every other one its signed value.
        if typ.bits > 1 and lane >= 1 << (typ.bits - 1):
            lane -= 1 << typ.bits
        return ConstantInt(type=typ, value=lane)
    return ConstantFP(type=typ, bits=lane)


def _vector_constant(lanes: list[Lane], typ: VectorType) -> Constant:
    if all(isinstance(lane, PoisonValue) for lane in lanes):
        return PoisonValue(type=typ)
    if all(isinstance(lane, UndefValue) for lane in lanes):
        return UndefValue(type=typ)
    if all(lane == 0 for lane in lanes):
        return ConstantAggregateZero(type=typ)
    element = typ.element_type
    return ConstantVector(typ, [_scalar_constant(lane, element) for lane in lanes])


def _fold_bitcast(
    layout: DataLayout, constant: Constant, typ: LLVMType
) -> Constant | None:
    """`cast.constant` for bitcasts: the same bits as a constant of `typ`.

    Undefined lanes fold as LLVM's ConstantFolding does: lane by lane where
    lanes split or keep their width, read as zero where they merge with
    defined lanes or into a scalar."""
    if isinstance(constant, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(constant, UndefValue):
        return UndefValue(type=typ)
    if layout.size_in_bits(constant.type) != layout.size_in_bits(typ):
        return None
    source = _lanes(constant, constant.type)
    if source is None:
        return None
    lanes, width = source
    if not isinstance(typ, VectorType):
        if _scalar_bits(typ) is None:
            return None
        return _scalar_constant(_join(layout, lanes, width), typ)
    lane_width = _scalar_bits(typ.element_type)
    if typ.scalable or lane_width is None:
        return None
    if width % lane_width == 0:
        count = width // lane_width
        result = [
            part for lane in lanes for part in _split(layout, lane, lane_width, count)
        ]
    elif lane_width % width == 0:
        count = lane_width // width
        result = [
            _join(layout, lanes[index : index + count], width)
            for index in range(0, len(lanes), count)
        ]
    elif all(isinstance(lane, int) for lane in lanes):
        whole = _join(layout, lanes, width)
        result = _split(layout, whole, lane_width, typ.num_elements)
    else:
        return None
    return _vector_constant(result, typ)


def _simplify_bitcast(
    ctx: SimplifyContext,
    operands: Sequence[Value],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """casts.md: `cast.constant`, `cast.identity` and `cast.cancel`."""
    # A cast is pure: its only operand is the source, it takes no state.
    source = operands[0]
    # cast.constant
    constant = constant_value(source)
    if constant is not None:
        folded = _fold_bitcast(ctx.layout, constant, typ)
        if folded is not None:
            return folded
    # cast.identity: bitcast X : T to T -> X
    if logical_type(source.type) == typ:
        return source
    # cast.cancel: bitcast (bitcast X : T to U) to T -> X
    if isinstance(source, OpResult) and source.owner.name is ops.I_BitCast:
        inner = source.owner.operands[0].value
        if logical_type(inner.type) == typ:
            return inner
    return None


SIMPLIFY_RULES: dict[OperationName, SimplifyRule] = {
    ops.I_BitCast: _simplify_bitcast,
}


def simplify(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Value],
    result_type: RegisterValueType,
    properties: object,
) -> Simplified | None:
    """What an operation `name` of these operands and properties computes,
    if that is an existing value or a constant; None if it must be built.

    `operands` are those the operation would take, in order, and
    `result_type` the type of its single data result.
    """
    rule = SIMPLIFY_RULES.get(name)
    if rule is None:
        return None
    typ = logical_type(result_type)
    if typ is None:
        return None
    result = rule(ctx, operands, typ, properties)
    if isinstance(result, Value):
        found = result.type
        if (
            not isinstance(found, RegisterValueType)
            or found != result_type
            or found.register_constraint != result_type.register_constraint
        ):
            return None
    elif isinstance(result, Constant):
        assert result.type == typ, "simplified to a constant of another type"
    return result


def materialize_constant(
    ctx: SimplifyContext,
    function: MIFunction,
    constant: Constant,
    result_type: RegisterValueType,
) -> Value:
    """Define `constant` as a value of `result_type` at the start of the
    entry block, as LLVM-to-MIR transfer does; placement moves it later.
    Legalization turns it into the form a legalized constant has."""
    entry = function.entry()
    operation = Operation(
        ops.constant_operation_name(constant),
        entry,
        None if isinstance(constant, UndefValue) else LLVMSource(constant),
    )
    entry.operations.insert(0, operation)
    result = operation.add_result(result_type)
    if ctx.legalization is not None:
        legalize_operation(function, operation, ctx.legalization)
    return result


def _simplify_operation(
    ctx: SimplifyContext, function: MIFunction, operation: Operation
) -> bool:
    if len(operation.results) != 1:
        return False
    result_type = operation.results[0].type
    if result_type is type_state or not isinstance(result_type, RegisterValueType):
        return False
    operands = [operand.value for operand in operation.operands]
    if any(value.type is type_state for value in operands):
        return False
    simplified = simplify(
        ctx, operation.name, operands, result_type, operation.properties
    )
    if simplified is None:
        return False
    if isinstance(simplified, Constant):
        simplified = materialize_constant(ctx, function, simplified, result_type)
    replace_uses_with(operation.results[0], simplified)
    invalidate_operation(operation)
    return True


def simplify_generic_mir(
    function: MIFunction,
    layout: DataLayout,
    legalization: ScalarLegalizationPolicy | None = None,
) -> bool:
    """Simplify every pure operation of `function` until nothing changes;
    return whether anything did. What becomes unused stays in place. Pass
    the `legalization` policy once scalar operations are legalized."""
    ctx = SimplifyContext(layout, legalization)
    changed = False
    again = True
    while again:
        again = False
        for block in function:
            for operation in list(block.operations):
                if _simplify_operation(ctx, function, operation):
                    changed = again = True
    return changed
