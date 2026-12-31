"""Struct and array values as one value for each scalar or vector in them.

`split_aggregates()` takes the values of structs and arrays apart, as LLVM's
SelectionDAGBuilder does for the value types of every instruction
(ComputeValueVTs), so that no later pass has to handle an operation on a
whole one:

    %v = load { i64, [2 x i32] }, ptr %p     three loads, at 0, 8 and 12
    %s = select i1 %c, {...} %v, {...} %w    three selects
    store {...} %s, ptr %q                   three stores

A leaf is a member that is no struct or array itself, named by its path of
indices: the three above are (0,), (1, 0) and (1, 1). Loads, stores, selects,
freezes and block arguments are split; an `extractvalue` of a leaf becomes the
leaf. Whole values are left where something takes or makes one, for selection
to place leaf by leaf (x86/isel/_isel_eh.py): the arguments and results of
calls and of the function, and the exception value of a landing pad. An
`insertvalue` for each leaf builds one, an `extractvalue` takes one apart.

Memory is accessed as LLVM does it: each leaf at its offset with the alignment
known there, never the padding between them. The accesses of a volatile load
or store are volatile and in the order of their offsets. LLVM has no atomic
access of a struct or array; one is refused.
"""

from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass, field
from math import gcd

from ir.ir import INVALID_BLOCK, Block, Operation, Value
from ir.mutate import (
    invalidate_operation,
    remove_block_argument,
    replace_uses_with,
)
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    build_values,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import (
    IndicesProperties,
    LLVMValueType,
    MemoryAccessProperties,
    piece_properties,
)
from isel.phases import GenericPhase
from isel.rewrite_utils import replace_pure
from isel.simplify.insert_extract_value import extract_constant
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import ArrayType, IntegerType, StructType, Type
from mir.definition_order import sort_into_definition_order
from mir.mifunction import (
    MIFunction,
    inherit_value_name,
    is_abnormal_entry,
    is_landing_pad,
)
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import input_state, join_states, type_state
from mir.returns_twice import is_dispatch

type Path = tuple[int, ...]

_DEFINITIONS = (ops.I_Load, ops.I_Select, ops.I_Freeze)
# From how many uses on all leaves of a value are traced for the extractions
# that read it, rather than one for each of them.
_TRACED_USES = 8
_REMOVABLE = (
    ops.I_InsertValue,
    ops.I_ExtractValue,
    ops.I_Constant,
    ops.I_UndefValue,
    ops.I_PoisonValue,
)


@dataclass(slots=True, frozen=True)
class Leaf:
    """A scalar or vector in a struct or array: its type, its indices and
    its offset in bytes."""

    typ: Type
    path: Path
    offset: int


def aggregate_leaves(typ: Type) -> tuple[Type, ...]:
    """The scalars and vectors in a struct or array in memory order, those of
    members that are aggregates too; anything else is itself."""
    if isinstance(typ, StructType):
        return tuple(
            leaf for member in typ.element_types for leaf in aggregate_leaves(member)
        )
    if isinstance(typ, ArrayType):
        return aggregate_leaves(typ.element_type) * typ.num_elements
    return (typ,)


def leaves(typ: Type, layout: DataLayout) -> Iterator[Leaf]:
    """The leaves of `typ` in the order of `aggregate_leaves()`."""
    members: Iterator[tuple[Type, int]]
    if isinstance(typ, StructType):
        members = zip(
            typ.element_types, layout.struct_layout(typ).field_offsets, strict=True
        )
    elif isinstance(typ, ArrayType):
        element, stride = typ.element_type, layout.alloc_size(typ.element_type)
        members = ((element, index * stride) for index in range(typ.num_elements))
    else:
        yield Leaf(typ, (), 0)
        return
    for index, (member, offset) in enumerate(members):
        for leaf in leaves(member, layout):
            yield Leaf(leaf.typ, (index, *leaf.path), offset + leaf.offset)


def _is_aggregate(value: Value) -> bool:
    return isinstance(value.type, LLVMValueType) and isinstance(
        value.type.llvm_type, (StructType, ArrayType)
    )


@dataclass(slots=True)
class _Splitter:
    function: MIFunction
    layout: DataLayout
    parallel_loads: bool
    # Where the leaves of a value come from, for values that `trace()` went
    # through or `build_whole()` made: a value and the path in it, which may
    # come from elsewhere in turn.
    origins: dict[Value, dict[Path, tuple[Value, Path]]] = field(default_factory=dict)
    # What took the place of a value that `origins` may still name.
    replaced: dict[Value, Value] = field(default_factory=dict)

    def leaves_of(self, value: Value) -> list[Leaf]:
        return list(leaves(g.value_type(value), self.layout))

    def build_whole(self, block: Block, typ: Type, parts: list[Value]) -> Value:
        """The value of type `typ` with the leaves `parts`."""
        paths = [leaf.path for leaf in leaves(typ, self.layout)]
        whole = build_poison(self.function, typ)
        for path, part in zip(paths, parts, strict=True):
            whole = build_value(
                block,
                ops.I_InsertValue,
                typ,
                (whole, part),
                IndicesProperties(indices=path),
            )
        if paths:
            self.origins[whole] = {
                path: (part, ()) for path, part in zip(paths, parts, strict=True)
            }
        return whole

    def trace(self, value: Value) -> None:
        """Find out where every leaf of `value` comes from in one walk over
        the insertions that made it. `origin()` goes over them again for each
        leaf it is asked for, unless they were traced."""
        value = self.current(value)
        if value in self.origins:
            return
        origins: dict[Path, tuple[Value, Path]] = {}
        left = dict.fromkeys(leaf.path for leaf in self.leaves_of(value))
        at = value
        while left and g.matches(at, ops.I_InsertValue) and at not in self.origins:
            insertion = g.operation(at)
            whole, member = g.data_inputs(insertion)
            inserted = insertion.props(IndicesProperties).indices
            if not _is_aggregate(member):
                if inserted in left:
                    del left[inserted]
                    origins[inserted] = member, ()
            else:
                self.trace(member)
                for leaf in self.leaves_of(member):
                    path = (*inserted, *leaf.path)
                    if path in left:
                        del left[path]
                        origins[path] = member, leaf.path
            at = self.current(whole)
        if left and g.matches(at, ops.I_ExtractValue):
            self.trace(g.data_inputs(g.operation(at))[0])
        for path in left:
            origins[path] = at, path
        self.origins[value] = origins

    def current(self, value: Value) -> Value:
        """What `value` was replaced by, if it was."""
        while (replacement := self.replaced.get(value)) is not None:
            value = replacement
        return value

    def origin(self, value: Value, path: Path) -> tuple[Value, Path]:
        """The value that has the leaf at `path` of `value`, and where: the
        leaf itself, with no path, if an insertion put it there."""
        value = self.current(value)
        while path:
            known = self.origins.get(value)
            if known is not None and known[path] != (value, path):
                value, path = known[path]
            elif g.matches(value, ops.I_InsertValue):
                insertion = g.operation(value)
                whole, member = g.data_inputs(insertion)
                inserted = insertion.props(IndicesProperties).indices
                if path[: len(inserted)] == inserted:
                    value, path = member, path[len(inserted) :]
                else:
                    value = whole
            elif g.matches(value, ops.I_ExtractValue):
                extraction = g.operation(value)
                (value,) = g.data_inputs(extraction)
                path = (*extraction.props(IndicesProperties).indices, *path)
            else:
                break
            value = self.current(value)
        return value, path

    def leaf(self, block: Block, value: Value, typ: Type, path: Path) -> Value:
        """The leaf of `value` at `path`, for a use in `block`."""
        value, path = self.origin(value, path)
        if not path:
            return value
        constant: Constant | None = None
        if g.matches(value, ops.I_PoisonValue):
            constant = PoisonValue(typ)
        elif g.is_undef_or_poison(value):
            constant = UndefValue(typ)
        elif isinstance(payload := g.payload(value), Constant):
            constant = extract_constant(payload, path)
        if constant is not None:
            return build_constant(self.function, constant)
        return build_value(
            block, ops.I_ExtractValue, typ, (value,), IndicesProperties(indices=path)
        )

    def parts(self, block: Block, value: Value) -> list[Value]:
        """All leaves of `value`, for uses in `block`."""
        self.trace(value)
        return [
            self.leaf(block, value, leaf.typ, leaf.path)
            for leaf in self.leaves_of(value)
        ]

    def split_definition(self, operation: Operation) -> None:
        """Replace a load, select or freeze by one of each leaf."""
        result = operation.results[0]
        block = operation.block
        if operation.name is ops.I_Load:
            parts = self.load(operation)
        else:
            name = operation.name
            assert isinstance(name, MIOperationName)
            # A select's condition and hints are those of every leaf.
            inputs = g.data_inputs(operation)
            split = inputs[1:] if operation.name is ops.I_Select else inputs
            condition = inputs[: len(inputs) - len(split)]
            parts = [
                build_value(
                    block,
                    name,
                    g.value_type(members[0]),
                    (*condition, *members),
                    piece_properties(name, operation),
                )
                for members in zip(
                    *(self.parts(block, value) for value in split), strict=True
                )
            ]
        whole = self.build_whole(block, g.value_type(result), parts)
        inherit_value_name(result, whole)
        self.replace(result, whole)
        invalidate_operation(operation)

    def replace(self, value: Value, replacement: Value) -> None:
        replace_uses_with(value, replacement)
        self.replaced[value] = replacement

    def address(self, block: Block, pointer: Value, offset: int) -> Value:
        if not offset:
            return pointer
        return build_value(
            block,
            I_PtrAdd,
            g.value_type(pointer),
            (pointer, build_iconst(self.function, IntegerType(64), offset)),
            MIOperationProperties(),
        )

    def access(
        self, operation: Operation, typ: Type, offset: int
    ) -> MIOperationProperties:
        """The properties of the access of a leaf at `offset` of `typ`. It is
        in the alias scopes of the whole one; the type tag is of the whole."""
        properties = operation.props(MemoryAccessProperties)
        if properties.ordering is not None:
            raise ValueError(f"Unsupported atomic access of a struct or array: {typ}")
        align = properties.align or self.layout.abi_alignment(typ)
        return piece_properties(
            operation.name,
            operation,
            align=gcd(align, offset),
            min_object_offset=properties.piece_offset(offset),
            alias_scopes=properties.alias_scopes,
            noalias_scopes=properties.noalias_scopes,
        )

    def load(self, operation: Operation) -> list[Value]:
        """Load the leaves: from the same state, or in order if volatile."""
        block = operation.block
        (pointer,) = g.data_inputs(operation)
        typ = g.value_type(operation.results[0])
        parallel = (
            self.parallel_loads and not operation.props(MemoryAccessProperties).volatile
        )
        incoming = state = input_state(operation)
        states = [incoming]
        parts = []
        for leaf in leaves(typ, self.layout):
            part, state = build_values(
                block,
                ops.I_Load,
                (leaf.typ, type_state),
                (
                    self.address(block, pointer, leaf.offset),
                    incoming if parallel else state,
                ),
                self.access(operation, typ, leaf.offset),
            )
            parts.append(part)
            states.append(state)
        if parallel and parts:
            state = join_states(block, states[1:])
        replace_uses_with(operation.results[1], state)
        return parts

    def store(self, operation: Operation) -> None:
        """Store the leaves in the order of their offsets."""
        block = operation.block
        value, pointer = g.data_inputs(operation)
        typ = g.value_type(value)
        state = input_state(operation)
        for leaf, part in zip(
            self.leaves_of(value), self.parts(block, value), strict=True
        ):
            (state,) = build_values(
                block,
                ops.I_Store,
                (type_state,),
                (
                    part,
                    self.address(block, pointer, leaf.offset),
                    state,
                ),
                self.access(operation, typ, leaf.offset),
            )
        replace_uses_with(operation.results[0], state)
        invalidate_operation(operation)

    def add_arguments(self, argument: Value) -> list[Value]:
        """Arguments for the leaves of a block's `argument`, which gives way
        to the value they make; `feed_arguments()` connects them."""
        block = argument.owner
        assert isinstance(block, Block)
        typ = g.value_type(argument)
        parts = [
            block.add_argument(LLVMValueType(leaf.typ))
            for leaf in leaves(typ, self.layout)
        ]
        self.replace(argument, self.build_whole(block, typ, parts))
        return parts

    def feed_arguments(self, argument: Value, parts: list[Value]) -> None:
        """Pass the leaves of what each edge passes to `argument`, and
        remove that."""
        block = argument.owner
        assert isinstance(block, Block)
        for edge in block.ins:
            value = edge.operands[argument.number].value
            for part, passed in zip(parts, self.parts(edge.source, value), strict=True):
                operand = edge.add_operand(passed)
                assert operand.number == part.number
        remove_block_argument(argument)

    def fold_extraction(self, extraction: Operation) -> None:
        """Read a leaf where it comes from."""
        result = extraction.results[0]
        if _is_aggregate(result) or not result.uses:
            return
        (source,) = g.data_inputs(extraction)
        path = extraction.props(IndicesProperties).indices
        if len(source.uses) > _TRACED_USES:
            self.trace(source)
        value, _ = self.origin(source, path)
        if value is not source or isinstance(g.payload(source), Constant):
            part = self.leaf(extraction.block, source, g.value_type(result), path)
            replace_pure(extraction, part)
            self.replaced[result] = part


def splits_argument(function: MIFunction, argument: Value) -> bool:
    """Whether a block argument is an aggregate the program may split
    (`program_argument()`)."""
    return _is_aggregate(argument) and program_argument(function, argument)


def program_argument(function: MIFunction, argument: Value) -> bool:
    """Whether a block argument is the program's to split: not one that the
    function's callers, its returns, the unwinder or a second return set."""
    block = argument.owner
    assert isinstance(block, Block)
    return (
        block is not function.entry()
        and block is not function.exit()
        and not is_landing_pad(block)
        and not is_abnormal_entry(block)
        and not is_dispatch(block)
        # The leaves of a terminator's result could only be taken out behind
        # it, on the edge: selection does that (`invoke`, `callbr`).
        and not any(
            edge.operands[argument.number].value.owner is edge.source.terminator()
            for edge in block.ins
        )
    )


def splits_operation(operation: Operation) -> bool:
    """The whole-aggregate operations this pass replaces with leaf operations."""
    if operation.name in _DEFINITIONS:
        return _is_aggregate(operation.results[0])
    return operation.name is ops.I_Store and _is_aggregate(g.data_inputs(operation)[0])


def split_aggregates(function: MIFunction, *, parallel_loads: bool = True) -> bool:
    """Split the struct and array values of `function`; return whether there
    was one. `parallel_loads` as for llvm2mir: whether the loads of the
    leaves read from the same state."""
    GenericPhase.AGGREGATES_SPLIT.enter(function)
    if not any(
        _is_aggregate(value)
        for block in function.blocks
        for value in (
            *block.arguments,
            *(result for operation in block for result in operation.results),
        )
    ):
        return False
    sort_into_definition_order(function.blocks)
    splitter = _Splitter(function, function.data_layout, parallel_loads)
    operations = [operation for block in function.blocks for operation in block]
    arguments = [
        (argument, splitter.add_arguments(argument))
        for block in function.blocks
        for argument in tuple(block.arguments)
        if splits_argument(function, argument)
    ]
    for operation in operations:
        if splits_operation(operation):
            if operation.name is ops.I_Store:
                splitter.store(operation)
            else:
                splitter.split_definition(operation)
    for argument, parts in arguments:
        splitter.feed_arguments(argument, parts)
    for block in function.blocks:
        for operation in tuple(block.operations):
            if operation.name is ops.I_ExtractValue:
                splitter.fold_extraction(operation)
    _remove_unread(function)
    return True


def _remove_unread(function: MIFunction) -> None:
    """Remove the members and constants that nothing reads any more."""
    pending = [operation for block in function.blocks for operation in block]
    while pending:
        operation = pending.pop()
        if operation.name not in _REMOVABLE or any(
            result.uses for result in operation.results
        ):
            continue
        if operation.block is INVALID_BLOCK:
            continue
        producers = [operand.value.owner for operand in operation.operands]
        invalidate_operation(operation)
        pending.extend(
            producer for producer in producers if isinstance(producer, Operation)
        )
