"""Build replacements in generic MIR before legalization and selection.

These are the builders that rule bodies and expansion passes call. None of
them needs a rewrite context: an anchor or a block says where the new
operation goes, and the function is found from there.

- `emit()` makes an operation in a block, `emit_value()` the one value of
  a pure operation; `emit_iconst()` and `emit_splat()` make integer
  constants.
- `replace_pure()` and `replace_call()` retire the old operation.

Which rule runs on what is isel/rewrite.py's business; the queries of state
edges are in mir/mistate.py.

Generic MIR has no schedule, and nothing here needs one: an operation is
correct wherever it stands in its block, a dump shows the definition order
(mir/definition_order.py), and the passes that follow an order take that
one. A new operation therefore goes to the end of its block, in front of
the terminator, without a search for the place of what it replaces. A new
constant goes to the entry block, where it dominates every use and where
LLVM-to-MIR transfer puts the constants of the source; placement moves it
to its uses (doc/placement.md, "Constants").

Pure replacements forward state; replacement calls own ordinary state
inputs/results and enter ABI planning. Builders accept MIR values,
result-producing operations, or LLVM constants. `as_value()` wraps constants
in generic definitions before they become operands; no raw LLVM value enters
the MIR graph or the selection queues.
"""

from __future__ import annotations

from collections.abc import Iterable
from typing import Any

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
from mir.mifunction import MIFunction, inherit_value_name
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, type_state


def emit_value(
    block: Block,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    **attributes: Any,
) -> Value:
    """The value of a pure operation made by `emit()`."""
    return emit(block, name, typ, operands, **attributes).results[0]


def _constant_block(block: Block) -> Block:
    """Where a constant for an operation of `block` goes: the entry block
    of its function. Placement moves it to its uses (doc/placement.md,
    "Constants")."""
    function = block.parent
    assert isinstance(function, MIFunction)
    return function.entry()


def emit_iconst(block: Block, typ: IntegerType, value: int) -> Value:
    """The integer `value` of type `typ`, for operations of `block`."""
    entry = _constant_block(block)
    operation = Operation(ops.I_IConst, entry, ops.IConstProperties(value))
    result = operation.add_result(LLVMValueType(typ))
    append_operation(entry, operation)
    return result


def emit_splat(block: Block, typ: IntegerType | VectorType, value: int) -> Value:
    """`value` in an integer type, or in every lane of an integer vector,
    for operations of `block`."""
    if isinstance(typ, IntegerType):
        return emit_iconst(block, typ, value)
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    constant = ConstantVector(
        typ, [ConstantInt(type=lane, value=value)] * typ.num_elements
    )
    entry = _constant_block(block)
    operation = Operation(ops.I_Constant, entry, LLVMSourceProperties(constant))
    result = operation.add_result(LLVMValueType(typ))
    append_operation(entry, operation)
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
    entry = _constant_block(block)
    operation = Operation(
        constant_operation_name(value), entry, constant_properties(value)
    )
    result = operation.add_result(LLVMValueType(value.type))
    append_operation(entry, operation)
    return result


def emit(
    block: Block,
    name: OperationName,
    typ: Type,
    operands: Iterable[Value | Operation | Constant],
    *,
    state: Value | None = None,
    source: object = None,
    properties: MIOperationProperties | None = None,
    **attributes: Any,
) -> Operation:
    """Make an operation in `block`.

    `typ` is the LLVM type of the result; `typ_void` makes none. Its
    properties are `properties`, a record of its opcode's properties type,
    or else those `attributes` state and the defaults of its opcode.
    `source` is an operation whose record the new one starts from where
    both have the same opcode, `attributes` replacing its fields: for the
    pieces an operation is split into, and for a call of the builtin that
    `source` calls, which keeps the callee's attributes. Nothing is taken
    from the operation a new one replaces or stands next to: its flags,
    predicate, range or alignment describe its own value.
    """
    if properties is None:
        properties = (
            build_call_properties(
                name,
                attributes,
                source.properties if isinstance(source, Operation) else source,
            )
            if _makes_call_properties(name)
            else generic_properties(name, attributes, source)
        )
    else:
        assert source is None and not attributes, name.name
        assert isinstance(name, MIOperationName), name.name
        assert isinstance(properties, name.properties_type), name.name
    operation = Operation(name, block, properties)
    for value in operands:
        operation.add_operand(as_value(block, value))
    if typ is not typ_void:
        operation.add_result(LLVMValueType(typ))
    if state is not None:
        operation.add_operand(state)
        operation.add_result(type_state)
    append_operation(block, operation)

    specialize_call(operation)
    return operation


def set_operand(
    value: Value | Operation, index: int, operand: Value | Operation | Constant
) -> None:
    operation = g.defining_op(value)
    assert operation is not None
    operation.operands[index].set(as_value(operation.block, operand))


def append_operation(block: Block, operation: Operation) -> None:
    """Put `operation`, made for `block`, into its list: at the end, in
    front of the terminator if the block has one. The list of unscheduled
    MIR has no order besides the terminator standing last
    (mir/definition_order.py)."""
    operations = block.operations
    if operations and operations[-1].has_trait(TERMINATOR):
        operations.insert(len(operations) - 1, operation)
    else:
        operations.append(operation)


def move_operation(operation: Value | Operation, block: Block) -> None:
    """Move an operation, or the one that defines a value, to `block`."""
    moved = operation if isinstance(operation, Operation) else g.operation(operation)
    if moved.block is block:
        return
    moved.block.operations.remove(moved)
    moved.block = block
    append_operation(block, moved)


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
