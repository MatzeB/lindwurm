"""Build replacements in generic MIR before legalization and selection.

Emitted operations belong to the anchor's real block. Pure replacements forward
state; replacement calls own ordinary state inputs/results and enter ABI planning.
Builders accept MIR values, result-producing operations, or LLVM constants.
`as_value()` wraps constants in generic definitions before they become operands;
no raw LLVM value enters the MIR graph or the selection queues.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any, TypedDict

from ir.ir import TERMINATOR, Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call_properties, specialize_call
from isel.generic_ops import (
    AllocaProperties,
    AtomicAccessProperties,
    BinOpProperties,
    BranchProperties,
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
    LLVMValueType,
    MemoryAccessProperties,
    SelectProperties,
    constant_operation_name,
    constant_properties,
    generic_properties,
)
from llvm_ir.constant_bytes import constant_global_address
from llvm_ir.constants import Constant
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, PointerType, Type, typ_void
from mir.mioperation import MIOperationProperties
from mir.mistate import StateType, type_state


def emit_before(
    anchor: Operation,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    **attributes: Any,
) -> Operation:
    return emit(
        anchor.block,
        name,
        typ,
        operands,
        before=anchor,
        source=anchor,
        **attributes,
    )


def replace_pure(operation: Operation, replacement: Value | Operation) -> None:
    """Replace one data result and bypass any state on the old operation."""
    result = g.result_value(replacement)
    assert isinstance(result, Value)
    for old in operation.results:
        if old.type is type_state:
            replace_uses_with(old, input_state(operation))
        else:
            replace_uses_with(old, result)
    invalidate_operation(operation)


def input_state(operation: Operation) -> Value:
    return state_operand(operation).value


def replace_call(original: Operation, call: Operation) -> None:
    """Attach a real call to the old state position, including unused results."""
    call.add_operand(input_state(original))
    state = call.add_result(type_state)
    for old in original.results:
        replace_uses_with(old, state if old.type is type_state else call.results[0])
    invalidate_operation(original)


def as_value(block: Block, value: Value | Operation | Constant) -> Value:
    """Get a MIR result, creating a definition for an LLVM constant if needed."""
    if isinstance(value, (Value, Operation)):
        return g.result_value(value)
    assert isinstance(value, Constant)
    operation = Operation(
        constant_operation_name(value), block, constant_properties(value)
    )
    result = operation.add_result(LLVMValueType(value.type))
    _append_operation(block, operation)
    return result


def emit(
    block: Block,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    *,
    state: Value | None = None,
    before: Operation | None = None,
    source: object = None,
    **attributes: Any,
) -> Operation:
    properties = (
        build_call_properties(
            name,
            attributes,
            source.properties if isinstance(source, Operation) else source,
        )
        if name in ops.CALL_OPERATIONS
        else generic_properties(name, attributes, source)
    )
    operation = Operation(name, block, properties)
    for value in operands:
        operation.add_operand(as_value(block, value))
    if typ is not typ_void:
        operation.add_result(LLVMValueType(typ))
    if state is not None:
        operation.add_operand(state)
        operation.add_result(type_state)
    if before is None:
        _append_operation(block, operation)
    else:
        block.operations.insert(block.operations.index(before), operation)

    specialize_call(operation)
    return operation


def set_operand(
    value: Value | Operation, index: int, operand: Value | Operation | Constant
) -> None:
    operation = g.defining_op(value)
    assert operation is not None
    operation.operands[index].set(as_value(operation.block, operand))


def insert_before(anchor: Value | Operation, new: Value | Operation) -> None:
    anchor_op = anchor if isinstance(anchor, Operation) else g.operation(anchor)
    new_op = new if isinstance(new, Operation) else g.operation(new)
    new_op.block.operations.remove(new_op)
    new_op.block = anchor_op.block
    anchor_op.block.operations.insert(
        anchor_op.block.operations.index(anchor_op), new_op
    )


def _append_operation(block: Block, operation: Operation) -> None:
    if block.operations and block.operations[-1].has_trait(TERMINATOR):
        block.operations.insert(len(block.operations) - 1, operation)
    else:
        block.operations.append(operation)


def set_attribute(value: Value | Operation, name: str, item: Any) -> None:
    operation = g.defining_op(value)
    assert operation is not None
    properties = operation.properties
    if type(properties) is MIOperationProperties:
        setattr(properties, name, item)
        return
    if isinstance(
        properties,
        (
            GetElementPtrProperties,
            IndicesProperties,
            LandingPadProperties,
            AllocaProperties,
            AtomicAccessProperties,
            FenceProperties,
            GatherProperties,
            CallProperties,
            CastProperties,
            BinOpProperties,
            BranchProperties,
            CatchSwitchProperties,
            CompareProperties,
            FNegProperties,
            SelectProperties,
            MemoryAccessProperties,
        ),
    ):
        setattr(properties, name, item)
        return
    if not isinstance(properties, GenericAttributes):
        properties = GenericAttributes(source=properties)
        operation.properties = properties
    properties.attributes[name] = item


def declare_function(
    anchor: Operation,
    name: str,
    function_type: FunctionType,
    pointer_type: PointerType | None = None,
) -> Function:
    """The external function `name` that a call made at `anchor` targets.

    It is the declaration in the data of the module that holds the
    function, which gets one if it has none, so that the call names it in
    MIR text as it names any other (doc/mir_self_contained.md). Without
    such data, or where the data declares the name otherwise, it is a
    declaration of its own.
    """
    function = anchor.block.parent
    module = getattr(function, "module", None)
    data = module.data if module is not None else None
    existing = data.symbols.get(name) if data is not None else None
    if isinstance(existing, Function) and existing.value_type == function_type:
        return existing
    declaration = Function(
        type=pointer_type if pointer_type is not None else PointerType(0),
        name=name,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    if data is not None and existing is None:
        data.add_global(declaration)
    return declaration


def constant_source(
    source: Value, layout: DataLayout, depth: int = 0
) -> tuple[GlobalVariable, int] | None:
    """The constant global and offset a copy reads from, if known."""
    target = g.payload(source)
    if isinstance(target, Constant):
        return constant_global_address(target, layout)
    if depth < 8 and g.matches(source, ops.I_PtrAdd):
        operands = g.defining_op(source)
        assert operands is not None
        base, amount = (operand.value for operand in operands.operands[:2])
        offset = g.int_constant(amount)
        if offset is None:
            return None
        address = constant_source(base, layout, depth + 1)
        if address is not None:
            return address[0], address[1] + offset
    return None


def state_operand(operation: Operation) -> OpOperand:
    """The unique input state operand, including its mutable use."""
    (operand,) = (o for o in operation.operands if isinstance(o.value.type, StateType))
    return operand


def state_result(operation: Operation) -> Value:
    """The unique state result of an effectful operation."""
    (result,) = (r for r in operation.results if isinstance(r.type, StateType))
    return result


def argument_alignment(call: Operation, index: int) -> int:
    """The argument's explicit alignment, or one byte without a promise."""
    attributes = g.call_properties(call).argument_attributes
    if index < len(attributes):
        for attribute in attributes[index]:
            if attribute.name == "align":
                assert isinstance(attribute.argument, int)
                return attribute.argument
    return 1


class MemoryAttributes(TypedDict, total=False):
    align: int
    volatile: bool
    ordering: None


def memory_attributes(align: int | None) -> MemoryAttributes:
    """Attributes of an ordinary memory access, empty for a pure operation."""
    return (
        {} if align is None else {"align": align, "volatile": False, "ordering": None}
    )
