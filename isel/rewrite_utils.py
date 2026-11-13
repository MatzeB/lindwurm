"""Build replacements in generic MIR before legalization and selection.

These are the builders that rule bodies and expansion passes call. None of
them needs a rewrite context: an anchor or a block says where the new
operation goes, and the function is found from there.

- `emit()` makes an operation at the end of a block, `emit_before()` in
  front of an anchor; `value_before()` is `emit_before()` for the one value
  a pure operation computes. `constant_before()` and `splat_before()` make
  integer constants.
- `replace_pure()` and `replace_call()` retire the old operation.

Which rule runs on what is isel/rewrite.py's business; the queries of state
edges are in mir/mistate.py.

Generic MIR has no schedule, and nothing here needs one: an operation is
correct wherever it stands in its block. The position in front of the
anchor is what later passes read as the order the source had. Selection's
`previous_effects()` (isel/mir_state.py) takes the effects in front of an
operation from the list, for tail calls and for loads folded into their
users, and the scheduler keeps the list's order between candidates it
rates the same. A replacement at the end of the block would stand behind a
call that the replaced operation was in front of.

Pure replacements forward state; replacement calls own ordinary state
inputs/results and enter ABI planning. Builders accept MIR values,
result-producing operations, or LLVM constants. `as_value()` wraps constants
in generic definitions before they become operands; no raw LLVM value enters
the MIR graph or the selection queues.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any, TypedDict

from ir.ir import TERMINATOR, Block, Operation, OperationName, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call_properties, specialize_call
from isel.generic_ops import (
    LLVMSourceProperties,
    LLVMValueType,
    constant_operation_name,
    constant_properties,
    generic_properties,
)
from llvm_ir.constants import Constant, ConstantInt, ConstantVector
from llvm_ir.function import Function
from llvm_ir.linkage import Linkage
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_void,
)
from mir.mifunction import inherit_value_name
from mir.mioperation import MIOperationName
from mir.mistate import input_state, type_state


def emit_before(
    anchor: Operation,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    **attributes: Any,
) -> Operation:
    """Make an operation in front of `anchor`, where what it replaces or
    feeds stands (see the module docstring for who reads the position).

    Its properties are those `attributes` state and the defaults of its
    opcode: flags, predicate, range or alignment of an anchor that happens
    to have the same opcode are not copied, as they describe the anchor's
    value. A caller that splits an operation into pieces of its own kind
    passes `source` to `emit()`. Only a call keeps the callee attributes of
    an anchor that calls the same builtin.
    """
    return emit(
        anchor.block,
        name,
        typ,
        operands,
        before=anchor,
        source=anchor if _makes_call_properties(name) else None,
        **attributes,
    )


def value_before(
    anchor: Operation,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    **attributes: Any,
) -> Value:
    """The value of a pure operation made by `emit_before()`."""
    return emit_before(anchor, name, typ, operands, **attributes).results[0]


def constant_before(anchor: Operation, typ: IntegerType, value: int) -> Value:
    """The integer `value` of type `typ`, defined in front of `anchor`."""
    operation = Operation(ops.I_IConst, anchor.block, ops.IConstProperties(value))
    result = operation.add_result(LLVMValueType(typ))
    block = anchor.block
    block.operations.insert(block.operations.index(anchor), operation)
    return result


def splat_before(anchor: Operation, typ: IntegerType | VectorType, value: int) -> Value:
    """`value` in an integer type, or in every lane of an integer vector,
    defined in front of `anchor`."""
    if isinstance(typ, IntegerType):
        return constant_before(anchor, typ, value)
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    constant = ConstantVector(
        typ, [ConstantInt(type=lane, value=value)] * typ.num_elements
    )
    operation = Operation(ops.I_Constant, anchor.block, LLVMSourceProperties(constant))
    result = operation.add_result(LLVMValueType(typ))
    block = anchor.block
    block.operations.insert(block.operations.index(anchor), operation)
    return result


def _makes_call_properties(name: OperationName) -> bool:
    return isinstance(name, MIOperationName) and issubclass(
        name.properties_type, ops.CallProperties
    )


def replace_pure(operation: Operation, replacement: Value | Operation) -> None:
    """Replace the one data result of `operation` by a value of its type
    and bypass any state on the old operation.

    The replacement takes the name of the value it replaces unless it has
    one of its own, so that a dump still tells what a value was. Where
    nothing reads the old value, the replacement may be of any type: the
    operation is retired and its state goes on.
    """
    result = g.result_value(replacement)
    assert isinstance(result, Value)
    replaced = 0
    for old in operation.results:
        if old.type is type_state:
            replace_uses_with(old, input_state(operation))
            continue
        replaced += 1
        if old.type == result.type or g.value_type(old) == g.value_type(result):
            replace_uses_with(old, result)
            inherit_value_name(old, result)
        else:
            assert not old.uses, (operation.name.name, old.type, result.type)
    assert replaced == 1, operation.name.name
    invalidate_operation(operation)


def replace_call(original: Operation, call: Operation) -> None:
    """Attach a real call to the old state position, including unused results.

    A call without a result replaces one whose result nothing reads.
    """
    data = [result for result in call.results if result.type is not type_state]
    assert len(data) <= 1, call.name.name
    call.add_operand(input_state(original))
    state = call.add_result(type_state)
    for old in original.results:
        if old.type is type_state:
            replace_uses_with(old, state)
        elif data:
            replace_uses_with(old, data[0])
        else:
            assert not old.uses, original.name.name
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
    """Make an operation in `block`, in front of `before` or at the end.

    `typ` is the LLVM type of the result; `typ_void` makes none. `source`
    is an operation whose record the new one starts from where both have
    the same opcode, `attributes` replacing its fields: for the pieces an
    operation is split into. Without it the record holds `attributes` and
    its class's defaults.
    """
    properties = (
        build_call_properties(
            name,
            attributes,
            source.properties if isinstance(source, Operation) else source,
        )
        if _makes_call_properties(name)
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
    setattr(operation.properties, name, item)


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


class MemoryAttributes(TypedDict, total=False):
    align: int
    volatile: bool
    ordering: None


def memory_attributes(align: int | None) -> MemoryAttributes:
    """Attributes of an ordinary memory access, empty for a pure operation."""
    return (
        {} if align is None else {"align": align, "volatile": False, "ordering": None}
    )
