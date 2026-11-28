"""Build replacements in generic MIR before legalization and selection.

These are the builders that rule bodies and expansion passes call. None of
them needs a rewrite context: a block says where the new operation goes,
the function where a new constant goes.

- `build()` makes an operation in a block, `build_value()` the one value of
  a pure operation; their operands are MIR values or operations.
  `build_value()` first asks the function's construction-time simplifier
  (`BuildSimplifier`, isel/generic_simplify.py): what InstSimplify's rules
  find is an existing value or an integer constant is returned instead of
  built, so `build_value(block, I_And, typ, (x, zero))` gives the constant.
- `build_iconst()`, `build_fconst()`, `build_splat()`, `build_undef()` and
  `build_poison()` make the constants of generic MIR, `build_constant()`
  that of any LLVM constant: a vector, an aggregate, a global.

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

Editing existing operations is isel/rewrite_utils.py's business. No raw LLVM
value enters the MIR graph or the selection queues: an LLVM constant becomes
an operand through its definition.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from typing import Any, Protocol, cast

from ir.ir import Block, Operation, OperationName, Value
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
    piece_properties,
)
from isel.rewrite_utils import append_operation
from llvm_ir.constants import Constant, ConstantInt, ConstantVector
from llvm_ir.types import (
    IntegerType,
    Type,
    VectorType,
    typ_void,
)
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state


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


def build_value(
    block: Block,
    name: OperationName,
    typ: Type | LegalizedScalarType,
    operands: Iterable[Value | Operation],
    **attributes: Any,
) -> Value:
    """The value of a pure operation made by `build()`, or what it computes
    if the function's simplifier finds that already there. Operations with
    state, calls and operations without a result are built as asked."""
    if (
        typ is typ_void
        or attributes.get("state") is not None
        or _makes_call_properties(name)
    ):
        return build(block, name, typ, operands, **attributes).results[0]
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


def _build_constant(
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


def build_constant(
    function: MIFunction,
    constant: Constant,
    carrier: LegalizedScalarType | None = None,
) -> Value:
    """The LLVM constant `constant`, by the opcode that defines it
    (`constant_operation_name()`): I_IConst, I_FConst, I_UndefValue,
    I_PoisonValue, I_Global, I_ThreadLocal or I_Constant; of its own type,
    or in `carrier` after scalar legalization."""
    return _build_constant(
        function,
        constant_operation_name(constant),
        constant.type if carrier is None else carrier,
        constant_properties(constant),
    )


def build_iconst(
    function: MIFunction, typ: IntegerType | LegalizedScalarType, value: int
) -> Value:
    """The integer `value` of type `typ`, or of a carrier of one."""
    return _build_constant(function, ops.I_IConst, typ, ops.IConstProperties(value))


def build_fconst(function: MIFunction, typ: Type, bits: int) -> Value:
    """The floating-point value of type `typ` that `bits` encode."""
    return _build_constant(function, ops.I_FConst, typ, ops.FConstProperties(bits))


def build_splat(
    function: MIFunction, typ: IntegerType | VectorType, value: int
) -> Value:
    """`value` in an integer type, or in every lane of an integer vector."""
    if isinstance(typ, IntegerType):
        return build_iconst(function, typ, value)
    lane = typ.element_type
    assert isinstance(lane, IntegerType)
    constant = ConstantVector(
        typ, [ConstantInt(type=lane, value=value)] * typ.num_elements
    )
    return _build_constant(
        function, ops.I_Constant, typ, LLVMSourceProperties(constant)
    )


def build_undef(function: MIFunction, typ: Type) -> Value:
    """An undefined value of type `typ`."""
    return _build_constant(function, ops.I_UndefValue, typ, MIOperationProperties())


def build_poison(function: MIFunction, typ: Type) -> Value:
    """A poison value of type `typ`."""
    return _build_constant(function, ops.I_PoisonValue, typ, MIOperationProperties())


def _makes_call_properties(name: OperationName) -> bool:
    return isinstance(name, MIOperationName) and issubclass(
        name.properties_type, ops.CallProperties
    )


def build(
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
    """An operation `name` for `block` with the properties `build()` gives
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
            else piece_properties(name, source, **attributes)
            if isinstance(source, Operation)
            else generic_properties(name, attributes)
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
