"""Queries on generic MIR operations and values.

Patterns operate on Operation and Value directly. These helpers share opcode
tests, logical types, and typed property queries; LLVM constants are
inspected only as opaque operation payloads, except that `constant_source()`
asks llvm_ir/constant_bytes.py which constant global an address points into.
Construction helpers, including wrapping LLVM constants, live in
isel/generic_build.py. Value queries accept SSA values only. data_inputs()
takes an Operation and returns its non-state operands. Pass a specific
result to value queries; void operations have no data result.
"""

from __future__ import annotations

from typing import TypeGuard

from ir.ir import (
    Block,
    Operand,
    Operation,
    OperationName,
    Value,
    value_block,
)
from isel import generic_ops as ops
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    CallProperties,
    GetElementPtrProperties,
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
    SelectProperties,
)
from llvm_ir.constant_bytes import constant_global_address
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantByte,
    ConstantDataSequential,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import GetElementPtr, shuffle_mask
from llvm_ir.types import IntegerType, PointerType, Type
from llvm_ir.values import Value as LLVMValue
from mir.arbitrary import ARBITRARY
from mir.mifunction import MIFunction
from mir.mistate import type_state


def defining_op(value: Value | Operation | None) -> Operation | None:
    if isinstance(value, Operation):
        return value
    return (
        value.owner
        if value is not None and isinstance(value.owner, Operation)
        else None
    )


def matches(value: Value, *names: OperationName) -> bool:
    """Whether the value's producer has one of these opcodes, including BLOCK."""
    return value.owner.name in names


def payload(value: Value) -> object:
    """Unwrap an opaque constant/global definition; otherwise return the input."""
    owner = value.owner
    if owner.name is ops.I_Constant or owner.name is ops.I_Global:
        assert isinstance(owner, Operation)
        return owner.props(LLVMSourceProperties).value
    return value


def thread_local_variable(value: Value) -> GlobalValue | None:
    """The variable whose address an I_ThreadLocal definition is."""
    owner = value.owner
    if owner.name is not ops.I_ThreadLocal:
        return None
    assert isinstance(owner, Operation)
    variable = owner.props(LLVMSourceProperties).value
    assert isinstance(variable, GlobalValue)
    return variable


def is_undef_or_poison(value: Value) -> bool:
    """Selection may choose bits for either."""
    return matches(value, ops.I_UndefValue, ops.I_PoisonValue, ARBITRARY)


def int_constant(value: Value) -> int | None:
    """The value of an integer constant, an I_IConst."""
    operation = value.owner
    if operation.name is not ops.I_IConst:
        return None
    assert isinstance(operation, Operation)
    return operation.props(ops.IConstProperties).value


def float_constant_bits(value: Value) -> int | None:
    """The encoding of a floating-point constant, an I_FConst."""
    operation = value.owner
    if operation.name is not ops.I_FConst:
        return None
    assert isinstance(operation, Operation)
    return operation.props(ops.FConstProperties).bits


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
    if isinstance(value.owner, Block):
        function = value.owner.parent
        assert isinstance(function, MIFunction)
        return function_declaration(function).arguments[value.number - 1].type
    assert isinstance(value.owner, Operation)
    if isinstance(value.owner.properties, CallProperties):
        return value.owner.properties.function_type.return_type
    source = value.owner.props(LLVMSourceProperties)
    return source.value.type


def memory_access_size(operation: Operation, layout: DataLayout) -> int:
    """The number of bytes read by a load or written by a store."""
    width = operation.props(ops.MemoryAccessProperties).memory_bits
    if width is not None:
        return (width + 7) // 8
    assert operation.name in (ops.I_Load, ops.I_Store)
    value = (
        operation.results[0]
        if operation.name is ops.I_Load
        else operation.operands[0].value
    )
    return layout.store_size(value_type(value))


def range_bounds(operation: Operation) -> tuple[int, ...] | None:
    """Optional range-metadata bounds on the record families carrying value facts."""
    properties = operation.properties
    if isinstance(
        properties,
        (
            ops.BinOpProperties,
            ops.CastProperties,
            ops.CompareProperties,
            ops.LoadProperties,
            CallProperties,
        ),
    ):
        return properties.range
    return None


def data_inputs(operation: Operation) -> list[Value]:
    return [
        operand.value
        for operand in operation.operands
        if operand.value.type is not type_state
    ]


def input_value(value: Value, index: int) -> Value:
    assert isinstance(value.owner, Operation)
    return value.owner.operands[index].value


def data_uses(value: Value | Operation) -> list[Operand]:
    value = result_value(value)
    return value.uses


def call_properties(call: Value | Operation) -> CallProperties:
    call = operation(call) if isinstance(call, Value) else call
    return call.props(CallProperties)


def call_arguments(value: Value | Operation) -> list[Value]:
    call = value if isinstance(value, Operation) else operation(value)
    offset = 0 if call.name in ops.SPECIAL_CALLS else 1
    return [
        operand.value
        for operand in call.operands[
            offset : offset + call.props(CallProperties).num_arguments
        ]
    ]


def argument_alignment(call: Operation, index: int) -> int:
    """The argument's explicit alignment, or one byte without a promise."""
    attributes = call_properties(call).argument_attributes
    if index < len(attributes):
        for attribute in attributes[index]:
            if attribute.name == "align":
                assert isinstance(attribute.argument, int)
                return attribute.argument
    return 1


def incoming_value(argument: Value, predecessor: Block) -> Value:
    assert isinstance(argument.owner, Block)
    matches = [
        edge.operands[argument.number].value
        for edge in argument.owner.ins
        if edge.source is predecessor
    ]
    assert matches and all(value is matches[0] for value in matches)
    return matches[0]


def constant_source(
    source: Value, layout: DataLayout, depth: int = 0
) -> tuple[GlobalVariable, int] | None:
    """The constant global and offset a copy reads from, if known."""
    target = payload(source)
    if isinstance(target, Constant):
        return constant_global_address(target, layout)
    if depth < 8 and matches(source, I_PtrAdd):
        operands = defining_op(source)
        assert operands is not None
        base, amount = (operand.value for operand in operands.operands[:2])
        offset = int_constant(amount)
        if offset is None:
            return None
        address = constant_source(base, layout, depth + 1)
        if address is not None:
            return address[0], address[1] + offset
    return None


def operation(value: Value) -> Operation:
    assert isinstance(value.owner, Operation)
    return value.owner


def noundef_argument(value: object) -> bool:
    """Whether `value` is an argument of its function that the function's
    declaration marks `noundef`: neither undef nor poison."""
    if not isinstance(value, Value) or not isinstance(value.owner, Block):
        return False
    function = value.owner.parent
    if not isinstance(function, MIFunction) or value.owner is not function.entry():
        return False
    declaration = function.declaration
    index = value.number - 1
    if declaration is None or not 0 <= index < len(declaration.arguments):
        return False
    return any(
        a.name == "noundef" and not a.is_string
        for a in declaration.arguments[index].attributes
    )


def known_defined(value: Value) -> bool:
    """Whether `value` is neither undef nor poison by how it is made: a
    `freeze`, a global address, a scalar integer or floating-point constant,
    a constant without undef or poison in it, a `noundef` argument
    (`noundef_argument()`) or the result of a call whose return attributes
    say `noundef`. Nothing is derived through operations."""
    if noundef_argument(value):
        return True
    producer = value.owner
    name = producer.name
    if name in (ops.I_Freeze, ops.I_Global, ops.I_IConst, ops.I_FConst):
        return True
    if name is not ops.I_Constant and name not in ops.NONTERMINATING_CALLS:
        return False
    assert isinstance(producer, Operation)
    source = producer.properties
    if name is ops.I_Constant and isinstance(source, LLVMSourceProperties):
        return isinstance(
            source.value,
            (
                ConstantInt,
                ConstantByte,
                ConstantFP,
                ConstantPointerNull,
                ConstantAggregateZero,
                ConstantDataSequential,
            ),
        )
    if name in ops.NONTERMINATING_CALLS:
        attributes = call_properties(producer).return_attributes or ()
        if name is ops.I_Call:
            target = payload(producer.operands[0].value)
            if isinstance(target, Function):
                attributes = (*attributes, *target.return_attributes)
        else:
            attributes = (
                *attributes,
                *(call_properties(producer).callee_return_attributes or ()),
            )
        return any(
            attribute.name == "noundef" and not attribute.is_string
            for attribute in attributes
        )
    return False


def select_probabilities(operation: Operation) -> tuple[int, ...] | None:
    """Probabilities of a future branch on this select's condition."""
    return operation.props(SelectProperties).probabilities


def gep_of(operation: Operation) -> GetElementPtr:
    """A GetElementPtr that stands for a `g.gep` in LLVM's terms, made from
    MIR: the operands of constants as those constants, the others as values
    of their types, and the operation's attributes. It belongs to no
    function, and an operand's position is its position in `operation`."""
    operands: list[LLVMValue] = []
    for operand in operation.operands:
        value = operand.value
        typ = value_type(value)
        constant = int_constant(value)
        if isinstance(typ, IntegerType) and constant is not None:
            operands.append(ConstantInt(type=typ, value=constant))
        elif value.owner.name is ops.I_Constant:
            payload_value = payload(value)
            assert isinstance(payload_value, LLVMValue)
            operands.append(payload_value)
        else:
            operands.append(LLVMValue(type=typ))
    properties = operation.props(GetElementPtrProperties)
    return GetElementPtr(
        type=value_type(operation.results[0]),
        _parent=None,
        operands=operands,
        source_element_type=properties.source_element_type,
        inbounds=properties.inbounds,
        nusw=properties.nusw,
        nuw=properties.nuw,
    )


def function_declaration(function: MIFunction) -> Function:
    """The function's declaration in the module's data: its signature and
    calling convention, linkage and visibility."""
    declaration = function.declaration
    assert isinstance(declaration, Function), f"@{function.name} has no declaration"
    return declaration


def is_selected(value: object, function: MIFunction) -> TypeGuard[Value]:
    return isinstance(value, Value) and value_block(value).parent is function


def integer_bits(value: Value) -> int:
    typ = value_type(value)
    assert isinstance(typ, IntegerType)
    return typ.bits


def pointer_address_space(value: Value) -> int | None:
    """The logical pointer address space, or None for a non-pointer value."""
    typ = value_type(value)
    return typ.address_space_id if isinstance(typ, PointerType) else None


def vector_mask(value: Value) -> tuple[int | None, ...] | None:
    mask = payload(input_value(value, 2))
    assert isinstance(mask, Constant)
    return shuffle_mask(mask)
