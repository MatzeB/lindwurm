"""Edit existing generic MIR operations and declare replacement callees.

`replace_pure()` forwards state and retires a one-result operation;
`replace_call()` attaches a replacement call at the original state position.
`set_operand()`, `append_operation()` and `move_operation()` edit the graph
without imposing a schedule. `declare_function()` resolves an external
function in the owning module. Builders live in isel/generic_build.py.
"""

from __future__ import annotations

from ir.ir import TERMINATOR, Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import matchers as g
from llvm_ir.function import Function
from llvm_ir.linkage import Linkage
from llvm_ir.types import (
    FunctionType,
    PointerType,
)
from mir.mifunction import MIFunction, inherit_value_name
from mir.mistate import input_state, type_state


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


def set_operand(
    value: Value | Operation, index: int, operand: Value | Operation
) -> None:
    operation = g.defining_op(value)
    assert operation is not None
    operation.operands[index].set(g.result_value(operand))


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
    function: MIFunction,
    name: str,
    function_type: FunctionType,
    pointer_type: PointerType | None = None,
) -> Function:
    """The external function `name` that a call made in `function` targets.

    It is the declaration in the data of the module that holds the
    function, which gets one if it has none, so that the call names it in
    MIR text as it names any other (doc/mir_self_contained.md). Without
    such data, or where the data declares the name otherwise, it is a
    declaration of its own.
    """
    module = function.module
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
