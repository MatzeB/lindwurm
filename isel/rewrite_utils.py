"""Build replacements in generic MIR before legalization and selection.

These are the builders that rule bodies and expansion passes call. None of
them needs a rewrite context: a block says where the new operation goes,
the function where a new constant goes.

- `emit()` makes an operation in a block, `emit_value()` the one value of
  a pure operation; their operands are MIR values or operations.
  `emit_value()` first asks the function's construction-time simplifier
  (`BuildSimplifier`, isel/generic_simplify.py): what InstSimplify's rules
  find is an existing value or an integer constant is returned instead of
  built, so `emit_value(block, I_And, typ, (x, zero))` gives the constant.
- `emit_iconst()`, `emit_fconst()`, `emit_splat()`, `emit_undef()` and
  `emit_poison()` make the constants of generic MIR, `emit_constant()`
  that of any LLVM constant: a vector, an aggregate, a global.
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
inputs/results and enter ABI planning. No raw LLVM value enters the MIR
graph or the selection queues: an LLVM constant becomes an operand through
its definition.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from typing import Any, Protocol, cast

from ir.ir import TERMINATOR, Block, Operation, OperationName, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call_properties, specialize_call
from isel.generic_ops import (
    LegalizedScalarType,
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


def _result_type(
    typ: Type | LegalizedScalarType,
) -> LLVMValueType | LegalizedScalarType:
    """The MIR type of a result of LLVM type `typ`; a carrier that scalar
    legalization chose is one already."""
    return typ if isinstance(typ, LegalizedScalarType) else LLVMValueType(typ)


class BuildSimplifier(Protocol):
    """What an operation about to be built computes, if that is a value
    already there or one the simplifier defines (isel/generic_simplify.py,
    ConstructionSimplifier)."""

    def simplified(
        self,
        function: MIFunction,
        operation: Operation,
        operands: Sequence[Value],
        result_type: LLVMValueType | LegalizedScalarType,
    ) -> Value | None: ...


def _simplifier(function: MIFunction) -> BuildSimplifier | None:
    """The function's simplifier, made on first use: `simplification` holds
    it, or False where the function cannot have one."""
    simplifier = function.simplification
    if simplifier is None:
        # isel/generic_simplify.py imports this module.
        from isel.generic_simplify import construction_simplifier  # noqa: PLC0415

        simplifier = construction_simplifier(function) or False
        function.simplification = simplifier
    return cast(BuildSimplifier, simplifier) if simplifier is not False else None


def emit_value(
    block: Block,
    name: OperationName,
    typ: Type | LegalizedScalarType,
    operands: Iterable[Value | Operation],
    **attributes: Any,
) -> Value:
    """The value of a pure operation made by `emit()`, or what it computes
    if the function's simplifier finds that already there. Operations with
    state, calls and operations without a result are built as asked."""
    if (
        typ is typ_void
        or attributes.get("state") is not None
        or _makes_call_properties(name)
    ):
        return emit(block, name, typ, operands, **attributes).results[0]
    function = function_of(block)
    simplifier = _simplifier(function)
    values = [g.result_value(value) for value in operands]
    operation = _new_operation(block, name, attributes)
    if simplifier is not None:
        found = simplifier.simplified(function, operation, values, _result_type(typ))
        if found is not None:
            return found
    return _finish(operation, values, typ, None).results[0]


def function_of(where: Block | Operation) -> MIFunction:
    """The function that holds a block or an operation."""
    function = (where if isinstance(where, Block) else where.block).parent
    assert isinstance(function, MIFunction)
    return function


def _emit_constant(
    function: MIFunction,
    name: OperationName,
    typ: Type | LegalizedScalarType,
    properties: object,
) -> Value:
    """A constant of `function`, in its entry block: the constants of the
    source are there too, it dominates every use, and placement moves it
    to its uses (doc/placement.md, "Constants")."""
    entry = function.entry()
    operation = Operation(name, entry, properties)
    result = operation.add_result(_result_type(typ))
    append_operation(entry, operation)
    return result


def emit_constant(
    function: MIFunction,
    constant: Constant,
    carrier: LegalizedScalarType | None = None,
) -> Value:
    """The LLVM constant `constant`, by the opcode that defines it
    (`constant_operation_name()`): I_IConst, I_FConst, I_UndefValue,
    I_PoisonValue, I_Global, I_ThreadLocal or I_Constant; of its own type,
    or in `carrier` after scalar legalization."""
    return _emit_constant(
        function,
        constant_operation_name(constant),
        constant.type if carrier is None else carrier,
        constant_properties(constant),
    )


def emit_iconst(
    function: MIFunction, typ: IntegerType | LegalizedScalarType, value: int
) -> Value:
    """The integer `value` of type `typ`, or of a carrier of one."""
    return _emit_constant(function, ops.I_IConst, typ, ops.IConstProperties(value))


def emit_fconst(function: MIFunction, typ: Type, bits: int) -> Value:
    """The floating-point value of type `typ` that `bits` encode."""
    return _emit_constant(function, ops.I_FConst, typ, ops.FConstProperties(bits))


def emit_splat(
    function: MIFunction, typ: IntegerType | VectorType, value: int
) -> Value:
    """`value` in an integer type, or in every lane of an integer vector."""
    if isinstance(typ, IntegerType):
        return emit_iconst(function, typ, value)
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    constant = ConstantVector(
        typ, [ConstantInt(type=lane, value=value)] * typ.num_elements
    )
    return _emit_constant(function, ops.I_Constant, typ, LLVMSourceProperties(constant))


def emit_undef(function: MIFunction, typ: Type) -> Value:
    """An undefined value of type `typ`."""
    return _emit_constant(function, ops.I_UndefValue, typ, MIOperationProperties())


def emit_poison(function: MIFunction, typ: Type) -> Value:
    """A poison value of type `typ`."""
    return _emit_constant(function, ops.I_PoisonValue, typ, MIOperationProperties())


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


def emit(
    block: Block,
    name: OperationName,
    typ: Type | LegalizedScalarType,
    operands: Iterable[Value | Operation],
    *,
    state: Value | None = None,
    source: object = None,
    properties: MIOperationProperties | None = None,
    **attributes: Any,
) -> Operation:
    """Make an operation in `block`.

    `typ` is the LLVM type of the result, or after scalar legalization the
    carrier of one (LegalizedScalarType); `typ_void` makes none. Its
    properties are `properties`, a record of its opcode's properties type,
    or else those `attributes` state and the defaults of its opcode.
    `source` is an operation whose record the new one starts from where
    both have the same opcode, `attributes` replacing its fields: for the
    pieces an operation is split into, and for a call of the builtin that
    `source` calls, which keeps the callee's attributes. Nothing is taken
    from the operation a new one replaces or stands next to: its flags,
    predicate, range or alignment describe its own value.
    """
    operation = _new_operation(
        block, name, {"source": source, "properties": properties, **attributes}
    )
    return _finish(operation, [g.result_value(value) for value in operands], typ, state)


def _new_operation(
    block: Block, name: OperationName, attributes: dict[str, Any]
) -> Operation:
    """An operation `name` for `block` with the properties `emit()` gives
    it, not yet in the block and without operands or results."""
    source = attributes.pop("source", None)
    properties = attributes.pop("properties", None)
    attributes.pop("state", None)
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
    return Operation(name, block, properties)


def _finish(
    operation: Operation,
    operands: Sequence[Value],
    typ: Type | LegalizedScalarType,
    state: Value | None,
) -> Operation:
    """Give `operation` its operands, result and state and put it into its
    block."""
    for value in operands:
        operation.add_operand(value)
    if typ is not typ_void:
        operation.add_result(_result_type(typ))
    if state is not None:
        operation.add_operand(state)
        operation.add_result(type_state)
    append_operation(operation.block, operation)
    specialize_call(operation)
    return operation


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
