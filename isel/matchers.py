"""Queries on generic MIR operations and values.

Patterns operate on Operation, OpResult, and BlockArgument directly. These
helpers share opcode tests, logical types, and retained non-SSA attributes;
LLVM constants are inspected only as opaque operation payloads. Construction
helpers, including wrapping LLVM constants, live in isel/rewrite.py.
Value queries accept SSA values only. data_inputs() takes an Operation and
returns its non-state operands. Pass a specific result to value queries;
void operations have no data result.
"""

from __future__ import annotations

from typing import Any, TypeGuard

from ir.ir import (
    Block,
    BlockArgument,
    IROperand,
    Operation,
    OperationName,
    OpResult,
    Value,
)
from isel import generic_ops as ops
from isel.generic_ops import DEFAULT_ATTRIBUTES as _DEFAULT_ATTRIBUTES
from isel.generic_ops import (
    GeneratedSource,
    GenericAttributes,
    LegalizedScalarType,
    LLVMSource,
    LLVMValueType,
)
from llvm_ir.constants import Constant, ConstantFP, ConstantInt, UndefValue
from llvm_ir.function import Function
from llvm_ir.instructions import shuffle_mask
from llvm_ir.types import IntegerType, PointerType, Type
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mistate import type_state


def defining_op(value: Value | Operation | None) -> Operation | None:
    if isinstance(value, Operation):
        return value
    return value.owner if isinstance(value, OpResult) else None


def matches(value: Value, *names: OperationName) -> bool:
    """Whether an SSA value is a result of one of these operations.

    Block arguments have no defining opcode. When the caller already has an
    Operation, compare its name directly instead.
    """
    return isinstance(value, OpResult) and value.owner.name in names


def payload(value: Value) -> object:
    """Unwrap an opaque constant/global definition; otherwise return the input."""
    if isinstance(value, OpResult) and value.owner.name in (
        ops.I_Constant,
        ops.I_Global,
    ):
        assert isinstance(value.owner.properties, LLVMSource)
        return value.owner.properties.value
    return value


def is_undef_or_poison(value: Value) -> bool:
    """Selection may choose bits for either, including opaque aggregate lanes."""
    return matches(value, ops.I_UndefValue, ops.I_PoisonValue, ARBITRARY) or isinstance(
        payload(value), UndefValue
    )


def int_constant(value: Value) -> int | None:
    """Read a native integer constant or an opaque LLVM integer payload."""
    if not isinstance(value, OpResult):
        return None
    operation = value.owner
    if operation.name is ops.I_IntConstant:
        assert isinstance(operation.properties, ops.IntConstant)
        return operation.properties.value
    constant = payload(value)
    return constant.value if isinstance(constant, ConstantInt) else None


def float_constant_bits(value: Value) -> int | None:
    """Read exact floating-point bits from native or opaque constants."""
    if not isinstance(value, OpResult):
        return None
    operation = value.owner
    if operation.name is ops.I_FloatConstant:
        assert isinstance(operation.properties, ops.FloatConstant)
        return operation.properties.bits
    constant = payload(value)
    return constant.bits if isinstance(constant, ConstantFP) else None


def result_value(value: Value | Operation) -> Value:
    if isinstance(value, Operation):
        assert value.results and value.results[0].type is not type_state
        return value.results[0]
    return value


def value_type(value: Value) -> Type:
    typ = value.type
    if isinstance(typ, LLVMValueType):
        return typ.llvm_type
    if isinstance(typ, LegalizedScalarType):
        return typ.source_type
    if isinstance(value, BlockArgument):
        function = value.owner.parent
        assert isinstance(function, MIFunction)
        return source_function(function).arguments[value.index - 1].type
    assert isinstance(value, OpResult)
    if value.owner.name in (ops.I_Call, ops.I_Invoke):
        return attr(value.owner, "function_type").return_type
    source = value.owner.properties
    assert isinstance(source, LLVMSource)
    return source.value.type


def attr(value: Value | Operation, name: str, default: Any = None) -> Any:
    """Read non-SSA properties only; operands and control flow live in MIR."""
    assert name not in ("operands", "uses", "parent", "arguments")
    if isinstance(value, BlockArgument):
        if name == "attributes":
            function = value.owner.parent
            assert isinstance(function, MIFunction)
            if value.owner is function.entry():
                return source_function(function).arguments[value.index - 1].attributes
            return ()
        return getattr(value, name, default)
    operation = defining_op(value)
    assert operation is not None
    source = operation.properties
    while isinstance(source, GenericAttributes):
        if name in source.attributes:
            return source.attributes[name]
        source = source.source
    if isinstance(source, GeneratedSource):
        if name in ("pred", "predicate"):
            return source.predicate
        if name in ("flags", "operation_bits", "memory_bits"):
            return getattr(source, name)
        source = source.origin
    elif isinstance(source, LLVMSource):
        source = source.value
    return getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))


def data_inputs(operation: Operation) -> list[Value]:
    return [
        operand.value
        for operand in operation.operands
        if operand.value.type is not type_state
    ]


def input_value(value: Value, index: int) -> Value:
    assert isinstance(value, OpResult)
    return value.owner.operands[index].value


def data_uses(value: Value | Operation) -> list[IROperand]:
    value = result_value(value)
    return value.uses


def value_block(value: Value | Operation) -> Block:
    if isinstance(value, BlockArgument):
        return value.owner
    operation = defining_op(value)
    assert operation is not None
    return operation.block


def call_arguments(value: Value | Operation) -> list[Value]:
    call = value if isinstance(value, Operation) else operation(value)
    return [
        operand.value for operand in call.operands[1 : 1 + attr(call, "num_arguments")]
    ]


def incoming_value(argument: BlockArgument, predecessor: Block) -> Value:
    matches = [
        edge.operands[argument.index].value
        for edge in argument.owner.ins
        if edge.source is predecessor
    ]
    assert matches and all(value is matches[0] for value in matches)
    return matches[0]


def operation(value: Value) -> Operation:
    assert isinstance(value, OpResult)
    return value.owner


def source_function(function: MIFunction) -> Function:
    source = getattr(function.abi_plan, "source", None)
    assert isinstance(source, Function)
    return source


def is_selected(value: object, function: MIFunction) -> TypeGuard[Value]:
    return isinstance(value, (OpResult, BlockArgument)) and (
        value.owner.block.parent is function
        if isinstance(value, OpResult)
        else value.owner.parent is function
    )


def integer_bits(value: Value) -> int:
    typ = value_type(value)
    assert isinstance(typ, IntegerType)
    return typ.bits


def pointer_address_space(value: Value) -> int | None:
    """The logical pointer address space, or None for a non-pointer value."""
    typ = value_type(value)
    return typ.address_space_id if isinstance(typ, PointerType) else None


def checked_value(value: object) -> Value:
    assert isinstance(value, Value)
    return value


def vector_mask(value: Value) -> tuple[int | None, ...] | None:
    mask = payload(input_value(value, 2))
    assert isinstance(mask, Constant)
    return shuffle_mask(mask)
