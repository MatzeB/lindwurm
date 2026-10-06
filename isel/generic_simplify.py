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


def _scalar_bits(typ: LLVMType) -> int | None:
    """The width of an integer or floating-point type."""
    if isinstance(typ, IntegerType):
        return typ.bits
    if typ in FORMATS or typ is typ_ppc_fp128:
        return float_type_bits(typ)
    return None


def _constant_bits(layout: DataLayout, constant: Constant, typ: LLVMType) -> int | None:
    """The bits of a fully defined integer, floating-point or fixed vector
    constant, as an unsigned integer in the order bitcast sees them."""
    if isinstance(constant, ConstantInt) and isinstance(typ, IntegerType):
        return constant.value & ((1 << typ.bits) - 1)
    if isinstance(constant, ConstantFP):
        return constant.bits
    if not isinstance(typ, VectorType) or typ.scalable:
        return None
    if _scalar_bits(typ.element_type) is None:
        return None
    if isinstance(constant, ConstantAggregateZero):
        return 0
    if not isinstance(constant, ConstantVector):
        return None
    lanes = []
    for lane in constant.operands:
        if not isinstance(lane, Constant):
            return None
        bits = _constant_bits(layout, lane, typ.element_type)
        if bits is None:
            return None
        lanes.append(bits)
    return _pack_lanes(layout, lanes, _lane_bits(typ))


def _lane_bits(typ: VectorType) -> int:
    bits = _scalar_bits(typ.element_type)
    assert bits is not None
    return bits


def _pack_lanes(layout: DataLayout, lanes: list[int], lane_bits: int) -> int:
    # A bitcast is a store and a load: lane 0 is at the lowest address.
    if not layout.little_endian:
        lanes.reverse()
    result = 0
    for index, lane in enumerate(lanes):
        result |= lane << (index * lane_bits)
    return result


def _bits_constant(layout: DataLayout, bits: int, typ: LLVMType) -> Constant | None:
    """The constant of type `typ` whose bits `_constant_bits()` gives."""
    if isinstance(typ, IntegerType):
        # An i1 constant holds 0 or 1, every other one its signed value.
        if typ.bits > 1 and bits >= 1 << (typ.bits - 1):
            bits -= 1 << typ.bits
        return ConstantInt(type=typ, value=bits)
    if typ in FORMATS or typ is typ_ppc_fp128:
        return ConstantFP(type=typ, bits=bits)
    if not isinstance(typ, VectorType) or typ.scalable:
        return None
    lane_bits = _scalar_bits(typ.element_type)
    if lane_bits is None:
        return None
    if bits == 0:
        return ConstantAggregateZero(type=typ)
    mask = (1 << lane_bits) - 1
    lanes = [(bits >> (index * lane_bits)) & mask for index in range(typ.num_elements)]
    if not layout.little_endian:
        lanes.reverse()
    elements = []
    for lane in lanes:
        element = _bits_constant(layout, lane, typ.element_type)
        assert element is not None
        elements.append(element)
    return ConstantVector(typ, elements)


def _fold_bitcast(
    layout: DataLayout, constant: Constant, typ: LLVMType
) -> Constant | None:
    """`cast.constant` for bitcasts: the same bits as a constant of `typ`."""
    if isinstance(constant, PoisonValue):
        return PoisonValue(type=typ)
    if isinstance(constant, UndefValue):
        return UndefValue(type=typ)
    if layout.size_in_bits(constant.type) != layout.size_in_bits(typ):
        return None
    bits = _constant_bits(layout, constant, constant.type)
    if bits is None:
        return None
    return _bits_constant(layout, bits, typ)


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
