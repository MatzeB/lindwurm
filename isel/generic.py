"""Queries on generic MIR and its opaque LLVM payloads.

Patterns operate on Operation, OpResult, and BlockArgument directly. These
helpers share opcode tests, logical types, and retained non-SSA attributes;
there are no graph, instruction, value, or use-list views.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from typing import Any, TypeGuard, overload

from ir.ir import (
    TERMINATOR,
    Block,
    BlockArgument,
    Operation,
    OperationName,
    OpResult,
    Value,
)
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel.llvm2mir import (
    GeneratedSource,
    LegalizedScalarType,
    LLVMSource,
    LLVMValueType,
    constant_operation_name,
)
from llvm_ir.constants import Constant, ConstantFP, ConstantInt, UndefValue
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import shuffle_mask
from llvm_ir.types import IntegerType, PointerType, Type, typ_void
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import type_state

# Use Value for SSA operands and Operation for instruction rules. SourceValue
# is for helpers shared with payload selection and generic rewrite builders.
# LLVM values here are exclusively opaque constant/global payloads, including
# the children of constant expressions. They never represent instruction SSA.
type SourceValue = Value | Operation | Constant | GlobalValue


@dataclass(slots=True)
class GenericAttributes(MIOperationProperties):
    attributes: dict[str, Any] = field(default_factory=dict)
    source: object = field(default=None, repr=False)


def defining_op(value: SourceValue | None) -> Operation | None:
    if isinstance(value, Operation):
        return value
    return value.owner if isinstance(value, OpResult) else None


def opcode(value: SourceValue) -> OperationName | None:
    operation = defining_op(value)
    return operation.name if operation is not None else None


@overload
def matches(value: Value, *names: OperationName) -> TypeGuard[Value]: ...


@overload
def matches(value: Operation | None, *names: OperationName) -> TypeGuard[Operation]: ...


@overload
def matches(value: object, *names: OperationName) -> TypeGuard[Value | Operation]: ...


def matches(value: object, *names: OperationName) -> TypeGuard[Value | Operation]:
    if not isinstance(value, (Value, Operation)):
        return False
    return opcode(value) in names


def payload(value: SourceValue | None) -> Any:
    operation = defining_op(value)
    if operation is not None and operation.name in (ops.I_Constant, ops.I_Global):
        assert isinstance(operation.properties, LLVMSource)
        return operation.properties.value
    return value


def is_undef_or_poison(value: SourceValue) -> bool:
    """Selection may choose bits for either, including opaque aggregate lanes."""
    return matches(value, ops.I_UndefValue, ops.I_PoisonValue, ARBITRARY) or isinstance(
        payload(value), UndefValue
    )


def int_constant(value: SourceValue) -> int | None:
    """Read a native integer constant or an opaque LLVM integer payload."""
    operation = defining_op(value)
    if operation is not None and operation.name is ops.I_IntConstant:
        assert isinstance(operation.properties, ops.IntConstant)
        return operation.properties.value
    constant = payload(value)
    return constant.value if isinstance(constant, ConstantInt) else None


def float_constant_bits(value: SourceValue) -> int | None:
    """Read exact floating-point bits from native or opaque constants."""
    operation = defining_op(value)
    if operation is not None and operation.name is ops.I_FloatConstant:
        assert isinstance(operation.properties, ops.FloatConstant)
        return operation.properties.bits
    constant = payload(value)
    return constant.bits if isinstance(constant, ConstantFP) else None


@overload
def result_value(value: Value | Operation) -> Value: ...


@overload
def result_value(value: SourceValue) -> Value | Constant | GlobalValue: ...


def result_value(value: SourceValue) -> Value | Constant | GlobalValue:
    if isinstance(value, Operation):
        assert value.results and value.results[0].type is not type_state
        return value.results[0]
    return value


def value_type(value: SourceValue) -> Type:
    if isinstance(value, (Constant, GlobalValue)):
        return value.type
    if isinstance(value, Operation):
        if not value.results or value.results[0].type is type_state:
            return typ_void
        value = value.results[0]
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


_DEFAULT_ATTRIBUTES = {
    "flags": 0,
    "metadata": (),
    "attributes": (),
    "attribute_groups": (),
    "align": None,
    "volatile": False,
    "ordering": None,
}


def attr(value: SourceValue, name: str, default: Any = None) -> Any:
    """Read non-SSA properties only; operands and control flow live in MIR."""
    assert name not in ("operands", "uses", "parent", "arguments")
    if isinstance(value, (Constant, GlobalValue)):
        return getattr(value, name, default)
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


@overload
def data_inputs(value: Value | Operation) -> list[Value]: ...


@overload
def data_inputs(value: SourceValue) -> Sequence[SourceValue]: ...


def data_inputs(value: SourceValue) -> Sequence[SourceValue]:
    if isinstance(value, (Constant, GlobalValue)):
        return [constant_operand(operand) for operand in value.operands]
    operation = defining_op(value)
    assert operation is not None
    return [
        operand.value
        for operand in operation.operands
        if operand.value.type is not type_state
    ]


@overload
def input_value(value: Value | Operation, index: int) -> Value: ...


@overload
def input_value(value: SourceValue, index: int) -> SourceValue: ...


def input_value(value: SourceValue, index: int) -> SourceValue:
    if isinstance(value, (Constant, GlobalValue)):
        return constant_operand(value.operands[index])
    operation = defining_op(value)
    assert operation is not None
    return operation.operands[index].value


def data_uses(value: SourceValue) -> Any:
    value = result_value(value)
    return () if isinstance(value, (Constant, GlobalValue)) else value.uses


def value_block(value: SourceValue) -> Block:
    if isinstance(value, BlockArgument):
        return value.owner
    operation = defining_op(value)
    assert operation is not None
    return operation.block


@overload
def call_arguments(value: Value | Operation) -> list[Value]: ...


@overload
def call_arguments(value: SourceValue) -> Sequence[SourceValue]: ...


def call_arguments(value: SourceValue) -> Sequence[SourceValue]:
    return data_inputs(value)[1 : 1 + attr(value, "num_arguments")]


def incoming_value(argument: BlockArgument, predecessor: Block) -> Value:
    matches = [
        edge.operands[argument.index].value
        for edge in argument.owner.ins
        if edge.source is predecessor
    ]
    assert matches and all(value is matches[0] for value in matches)
    return matches[0]


def source_blocks(function: MIFunction) -> list[Block]:
    return function.blocks[:-1]


def set_attribute(value: SourceValue, name: str, item: Any) -> None:
    operation = defining_op(value)
    assert operation is not None
    properties = operation.properties
    if not isinstance(properties, GenericAttributes):
        properties = GenericAttributes(source=properties)
        operation.properties = properties
    properties.attributes[name] = item


def as_value(block: Block, value: SourceValue) -> Value:
    value = result_value(value)
    if isinstance(value, Value):
        return value
    assert isinstance(value, (Constant, GlobalValue))
    operation = Operation(
        constant_operation_name(value),
        block,
        None if isinstance(value, UndefValue) else LLVMSource(value),
    )
    result = operation.add_result(LLVMValueType(value.type))
    _append_operation(block, operation)
    return result


def emit(
    block: Block,
    name: OperationName,
    typ: Type,
    operands: Iterable[SourceValue],
    **attributes: Any,
) -> Operation:
    operation = Operation(name, block, GenericAttributes(attributes))
    for value in operands:
        operation.add_operand(as_value(block, value))
    if typ is not typ_void:
        operation.add_result(LLVMValueType(typ))
    _append_operation(block, operation)
    return operation


def erase_instruction(value: SourceValue) -> None:
    operation = defining_op(value)
    assert operation is not None
    invalidate_operation(operation)


def set_operand(value: SourceValue, index: int, operand: SourceValue) -> None:
    operation = defining_op(value)
    assert operation is not None
    operation.operands[index].set(as_value(operation.block, operand))


def operation(value: SourceValue) -> Operation:
    result = defining_op(value)
    assert result is not None
    return result


def insert_before(anchor: SourceValue, new: SourceValue) -> None:
    anchor_op, new_op = operation(anchor), operation(new)
    new_op.block.operations.remove(new_op)
    new_op.block = anchor_op.block
    anchor_op.block.operations.insert(
        anchor_op.block.operations.index(anchor_op), new_op
    )


def source_function(function: MIFunction) -> Function:
    source = getattr(function.abi_plan, "source", None)
    assert isinstance(source, Function)
    return source


def constant_operand(value: object) -> Constant | GlobalValue:
    assert isinstance(value, (Constant, GlobalValue))
    return value


def is_selected(value: object, function: MIFunction) -> TypeGuard[Value]:
    return isinstance(value, (OpResult, BlockArgument)) and (
        value.owner.block.parent is function
        if isinstance(value, OpResult)
        else value.owner.parent is function
    )


def integer_bits(value: SourceValue) -> int:
    typ = value_type(value)
    assert isinstance(typ, IntegerType)
    return typ.bits


def pointer_address_space(value: SourceValue) -> int | None:
    """The logical pointer address space, or None for a non-pointer value."""
    typ = value_type(value)
    return typ.address_space_id if isinstance(typ, PointerType) else None


def checked_value(value: object) -> Value:
    assert isinstance(value, Value)
    return value


def vector_mask(value: SourceValue) -> tuple[int | None, ...] | None:
    mask = payload(input_value(value, 2))
    assert isinstance(mask, Constant)
    return shuffle_mask(mask)


def _append_operation(block: Block, operation: Operation) -> None:
    if block.operations and block.operations[-1].has_trait(TERMINATOR):
        block.operations.insert(len(block.operations) - 1, operation)
    else:
        block.operations.append(operation)
