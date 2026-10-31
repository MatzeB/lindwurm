"""Queries on generic MIR operations and values.

Patterns operate on Operation and Value directly. These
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
    Operand,
    Operation,
    OperationName,
    Value,
    value_block,
)
from isel import generic_ops as ops
from isel.generic_ops import DEFAULT_ATTRIBUTES as _DEFAULT_ATTRIBUTES
from isel.generic_ops import (
    AllocaProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BinOpProperties,
    BranchProperties,
    BuiltinCallProperties,
    CallProperties,
    CastProperties,
    CatchSwitchProperties,
    CompareProperties,
    FenceProperties,
    FNegProperties,
    GatherProperties,
    GenericAttributes,
    GetElementPtrProperties,
    IndicesProperties,
    LandingPadProperties,
    LegalizedScalarType,
    LLVMSourceProperties,
    LLVMValueType,
    MemoryAccessProperties,
    SelectProperties,
)
from llvm_ir.constants import Constant, ConstantInt
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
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
    if value.owner.name in ops.CALL_OPERATIONS:
        return attr(value.owner, "function_type").return_type
    source = value.owner.props(LLVMSourceProperties)
    return source.value.type


def attr(value: Value | Operation, name: str, default: Any = None) -> Any:
    """Read non-SSA properties only; operands and control flow live in MIR."""
    assert name not in ("operands", "uses", "parent", "arguments")
    if isinstance(value, Value) and isinstance(value.owner, Block):
        if name == "attributes":
            function = value.owner.parent
            assert isinstance(function, MIFunction)
            if value.owner is function.entry():
                return (
                    function_declaration(function)
                    .arguments[value.number - 1]
                    .attributes
                )
            return ()
        return getattr(value, name, default)
    operation = defining_op(value)
    assert operation is not None
    source = operation.properties
    # As the printer: attributes kept for an operation of another kind, such
    # as those of the anchor a rewrite emitted an operation for, do not hold.
    kind = operation.name
    while isinstance(source, GenericAttributes):
        if (source.kind is None or source.kind is kind) and name in source.attributes:
            return source.attributes[name]
        source = source.source
    if isinstance(source, GatherProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_Gather
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, AtomicCmpXchgProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_AtomicCmpXchg
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, AtomicRMWProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_AtomicRMW
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, FenceProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_Fence
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, SelectProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_Select
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, FNegProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_FNeg
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, BranchProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.BRANCH_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, IndicesProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.INDICES_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, LandingPadProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_LandingPad
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, CatchSwitchProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_CatchSwitch
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, GetElementPtrProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_GetElementPtr
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, AllocaProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind is ops.I_Alloca
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, MemoryAccessProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.MEMORY_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, CompareProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.COMPARE_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, BinOpProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.BINOP_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, CastProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.CAST_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, CallProperties):
        return (
            getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))
            if kind in ops.CALL_OPERATIONS
            else _DEFAULT_ATTRIBUTES.get(name, default)
        )
    if isinstance(source, LLVMSourceProperties):
        # A payload: a constant, a global of the module's data, inline asm.
        source = source.value
    return getattr(source, name, _DEFAULT_ATTRIBUTES.get(name, default))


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
        for operand in call.operands[offset : offset + attr(call, "num_arguments")]
    ]


def incoming_value(argument: Value, predecessor: Block) -> Value:
    assert isinstance(argument.owner, Block)
    matches = [
        edge.operands[argument.number].value
        for edge in argument.owner.ins
        if edge.source is predecessor
    ]
    assert matches and all(value is matches[0] for value in matches)
    return matches[0]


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


def checked_value(value: object) -> Value:
    assert isinstance(value, Value)
    return value


def vector_mask(value: Value) -> tuple[int | None, ...] | None:
    mask = payload(input_value(value, 2))
    assert isinstance(mask, Constant)
    return shuffle_mask(mask)


def callee_name(value: Value | Operation) -> str:
    """A special call's stored name, or an ordinary direct function's name."""
    call = operation(value) if isinstance(value, Value) else value
    if call.name in (ops.I_BuiltinCall, ops.I_BuiltinCallBr):
        return call.props(BuiltinCallProperties).callee_name
    if call.name not in (ops.I_Call, ops.I_Invoke):
        return ""
    target = payload(call.operands[0].value)
    return target.name if isinstance(target, Function) else ""
