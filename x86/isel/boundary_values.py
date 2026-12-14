"""Vectors and struct members in the form a function boundary gives them.

LLVM passes and returns each scalar or vector of an argument or a result on
its own, and one that no register holds as it is in another form
(`boundary_members()` in x86/calling_convention.py):

    <2 x float>             the low lanes of a <4 x float>
    <4 x i1>                a <4 x i32>, whose lowest bits count
    <3 x i8>, <1 x i64>     each lane as a scalar
    <8 x float>             two <4 x float> without AVX

A result whose members do not all find a register returns in memory instead,
where each member has the bytes a store of it writes, no more
(`memory_pieces()`):

    half                    an i16
    i1, i24                 an i8, zero-extended, an i16 and an i8
    <3 x float>             a double and a float

`legalize_boundary_values()` gives the arguments and results of the function
and of its calls the types of these members and pieces, a struct where there
are several, and converts between them and the program's values next to the
boundary. Values whose form is their own stay as they are. It runs before
`split_aggregates()`, which connects the conversions to the members
themselves, and selection finds only members it can place: in a register, or
with one load or store.
"""

from __future__ import annotations

from collections.abc import Iterator, Sequence
from dataclasses import dataclass

from ir.ir import Block, BlockEdgeOperand, Operand, Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.aggregates import Leaf, leaves
from isel.generic_build import (
    build,
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BranchProperties,
    CastProperties,
    IndicesProperties,
    LLVMValueType,
)
from llvm_ir.constants import ConstantInt, ConstantVector, PoisonValue
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_half,
    typ_void,
)
from mir.critical_edges import split_edge
from mir.mifunction import MIFunction, is_abnormal_entry
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state

from ..calling_convention import (
    boundary_members,
    memory_pieces,
    returns_in_memory,
)
from ..gen.features import X86Feature
from ..policy import X86Policy
from .vector import element_bits, vector_register_bits

_I64 = IntegerType(64)
_FLOATS = {2: typ_half, 4: typ_float, 8: typ_double}


def _cast(block: Block, name: MIOperationName, typ: Type, value: Value) -> Value:
    if g.value_type(value) == typ:
        return value
    return build_value(block, name, typ, (value,), CastProperties())


def _is_mask(typ: Type) -> bool:
    return isinstance(typ, VectorType) and typ.element_type == IntegerType(1)


def _lanes(typ: Type) -> int:
    assert isinstance(typ, VectorType)
    return typ.num_elements


def _shuffle(
    block: Block, first: Value, second: Value | None, lanes: Sequence[int | None]
) -> Value:
    """The `lanes` of `first` and `second`, None for one that does not
    matter."""
    function = function_of(block)
    typ = g.value_type(first)
    assert isinstance(typ, VectorType)
    if second is None and list(lanes) == list(range(typ.num_elements)):
        return first
    i32 = IntegerType(32)
    mask = ConstantVector(
        VectorType(i32, len(lanes)),
        [
            PoisonValue(i32) if lane is None else ConstantInt(i32, lane)
            for lane in lanes
        ],
    )
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, len(lanes)),
        (
            first,
            build_poison(function, typ) if second is None else second,
            build_constant(function, mask),
        ),
        MIOperationProperties(),
    )


def _slice(block: Block, value: Value, start: int, count: int) -> Value:
    """A vector of `count` lanes, from `start` on those of `value` there are."""
    lanes = _lanes(g.value_type(value))
    return _shuffle(
        block,
        value,
        None,
        [lane if lane < lanes else None for lane in range(start, start + count)],
    )


def _join(block: Block, parts: Sequence[Value], lanes: int) -> Value:
    """The first `lanes` lanes of the vectors `parts` of one type, one after
    the other."""
    parts = list(parts)
    while len(parts) > 1:
        width = _lanes(g.value_type(parts[0]))
        parts = [
            _slice(block, pair[0], 0, 2 * width)
            if len(pair) == 1
            else _shuffle(block, pair[0], pair[1], range(2 * width))
            for pair in (parts[i : i + 2] for i in range(0, len(parts), 2))
        ]
    return _slice(block, parts[0], 0, lanes)


def _extract(block: Block, value: Value, lane: int) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    return build_value(
        block,
        ops.I_ExtractElement,
        typ.element_type,
        (value, build_iconst(function_of(block), _I64, lane)),
        MIOperationProperties(),
    )


def _insert(block: Block, vector: Value, value: Value, lane: int) -> Value:
    return build_value(
        block,
        ops.I_InsertElement,
        g.value_type(vector),
        (vector, value, build_iconst(function_of(block), _I64, lane)),
        MIOperationProperties(),
    )


def _to_members(block: Block, value: Value, members: Sequence[Type]) -> list[Value]:
    """A vector as its `vector_members()`."""
    if not isinstance(members[0], VectorType):
        return [_extract(block, value, lane) for lane in range(len(members))]
    if _is_mask(g.value_type(value)):
        # The comparison that makes most masks gives such lanes.
        return [_cast(block, ops.I_SExt, members[0], value)]
    width = _lanes(members[0])
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if width > typ.num_elements and width > (chunk := _chunk_lanes(typ)):
        # 16 bytes at a time, as such a vector is loaded or computed.
        chunks = [_slice(block, value, at, chunk) for at in range(0, width, chunk)]
        return [_join(block, chunks, width)]
    return [_slice(block, value, index * width, width) for index in range(len(members))]


def _from_members(block: Block, parts: Sequence[Value], typ: VectorType) -> Value:
    """The vector of type `typ` whose `vector_members()` are `parts`."""
    if not isinstance(g.value_type(parts[0]), VectorType):
        vector = build_poison(function_of(block), typ)
        for lane, part in enumerate(parts):
            vector = _insert(block, vector, part, lane)
        return vector
    if _is_mask(typ):
        return _cast(block, ops.I_Trunc, typ, parts[0])
    return _join(block, parts, typ.num_elements)


def _shifted(block: Block, name: MIOperationName, value: Value, bits: int) -> Value:
    if not bits:
        return value
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return build_value(
        block,
        name,
        typ,
        (value, build_iconst(function_of(block), typ, bits)),
        BinOpProperties(),
    )


def _integer_to_pieces(
    block: Block, value: Value, pieces: Sequence[tuple[int, Type]]
) -> list[Value]:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    value = _cast(block, ops.I_ZExt, IntegerType(-(-typ.bits // 8) * 8), value)
    return [
        _cast(block, ops.I_Trunc, piece, _shifted(block, ops.I_LShr, value, 8 * offset))
        for offset, piece in pieces
    ]


def _integer_from_pieces(
    block: Block,
    parts: Sequence[Value],
    pieces: Sequence[tuple[int, Type]],
    typ: IntegerType,
) -> Value:
    whole = IntegerType(-(-typ.bits // 8) * 8)
    result: Value | None = None
    for part, (offset, _) in zip(parts, pieces, strict=True):
        part = _cast(block, ops.I_ZExt, whole, part)
        part = _shifted(block, ops.I_Shl, part, 8 * offset)
        result = (
            part
            if result is None
            else build_value(block, ops.I_Or, whole, (result, part), BinOpProperties())
        )
    assert result is not None
    return _cast(block, ops.I_Trunc, typ, result)


def _piece_vector(piece: Type) -> VectorType:
    """The vector of 16 bytes with lanes of the type of a piece."""
    if isinstance(piece, PointerType):
        return VectorType(piece, 2)
    size = (
        piece.bits // 8
        if isinstance(piece, IntegerType)
        else next(size for size, typ in _FLOATS.items() if typ is piece)
    )
    return VectorType(piece, 16 // size)


def _to_pieces(
    block: Block, value: Value, pieces: Sequence[tuple[int, Type]]
) -> list[Value]:
    """A member of a result as its `memory_pieces()`."""
    typ = g.value_type(value)
    if isinstance(typ, VectorType) and typ.num_elements == 1:
        return _to_pieces(block, _extract(block, value, 0), pieces)
    if _is_mask(typ):
        value = _cast(block, ops.I_BitCast, IntegerType(_lanes(typ)), value)
        typ = g.value_type(value)
    if isinstance(typ, IntegerType):
        return _integer_to_pieces(block, value, pieces)
    if not isinstance(typ, VectorType):
        ((_, piece),) = pieces
        return [_cast(block, ops.I_BitCast, piece, value)]
    result = []
    rest: Value | None = None
    whole = len([piece for _, piece in pieces if isinstance(piece, VectorType)])
    chunk = _chunk_lanes(typ)
    for offset, piece in pieces:
        if isinstance(piece, VectorType):
            start = offset // 16 * chunk
            result.append(_slice(block, value, start, chunk))
            continue
        if rest is None:
            rest = _slice(block, value, whole * chunk, chunk)
        lanes = _piece_vector(piece)
        result.append(
            _extract(
                block,
                _cast(block, ops.I_BitCast, lanes, rest),
                (offset - 16 * whole) * lanes.num_elements // 16,
            )
        )
    return result


def _chunk_lanes(typ: VectorType) -> int:
    """The lanes of `typ` in 16 bytes."""
    return 128 // element_bits(typ)


def _from_pieces(
    block: Block, parts: Sequence[Value], pieces: Sequence[tuple[int, Type]], typ: Type
) -> Value:
    """The member of type `typ` whose `memory_pieces()` are `parts`."""
    function = function_of(block)
    if isinstance(typ, VectorType) and typ.num_elements == 1:
        lane = _from_pieces(block, parts, pieces, typ.element_type)
        return _insert(block, build_poison(function, typ), lane, 0)
    if _is_mask(typ):
        bits = _integer_from_pieces(block, parts, pieces, IntegerType(_lanes(typ)))
        return _cast(block, ops.I_BitCast, typ, bits)
    if isinstance(typ, IntegerType):
        return _integer_from_pieces(block, parts, pieces, typ)
    if not isinstance(typ, VectorType):
        (part,) = parts
        return _cast(block, ops.I_BitCast, typ, part)
    whole = [part for part in parts if isinstance(g.value_type(part), VectorType)]
    rest: Value | None = None
    for part, (offset, piece) in zip(parts, pieces, strict=True):
        if isinstance(piece, VectorType):
            continue
        lanes = _piece_vector(piece)
        rest = (
            build_poison(function, lanes)
            if rest is None
            else _cast(block, ops.I_BitCast, lanes, rest)
        )
        lane = (offset - 16 * len(whole)) * lanes.num_elements // 16
        rest = _insert(block, rest, part, lane)
    if rest is not None:
        chunk = VectorType(typ.element_type, _chunk_lanes(typ))
        whole.append(_cast(block, ops.I_BitCast, chunk, rest))
    return _join(block, whole, typ.num_elements)


@dataclass(slots=True, frozen=True)
class _Member:
    """A scalar or vector of a value and what it crosses as: offsets count
    only in memory."""

    leaf: Leaf
    pieces: tuple[tuple[int, Type], ...]
    in_memory: bool

    def own(self) -> bool:
        """Whether it crosses as it is; selection has the words of an i128."""
        return self.pieces == ((0, self.leaf.typ),) or (
            self.leaf.typ == IntegerType(128)
        )

    def types(self) -> tuple[Type, ...]:
        return (self.leaf.typ,) if self.own() else tuple(t for _, t in self.pieces)

    def take_apart(self, block: Block, value: Value) -> list[Value]:
        if self.own():
            return [value]
        if self.in_memory:
            return _to_pieces(block, value, self.pieces)
        return _to_members(block, value, self.types())

    def put_together(self, block: Block, parts: Sequence[Value]) -> Value:
        if self.own():
            (part,) = parts
            return part
        if self.in_memory:
            return _from_pieces(block, parts, self.pieces, self.leaf.typ)
        assert isinstance(self.leaf.typ, VectorType)
        return _from_members(block, parts, self.leaf.typ)


@dataclass(slots=True, frozen=True)
class _Form:
    """How a value of type `source` crosses a boundary: as one of `typ`, a
    struct unless there is a single part, in a register, and `source` is no
    struct."""

    source: Type
    typ: Type
    members: tuple[_Member, ...]

    def send(self, block: Block, value: Value) -> Value:
        parts = [
            part
            for member in self.members
            for part in member.take_apart(
                block, _member(block, value, member.leaf.path, member.leaf.typ)
            )
        ]
        if not self._is_struct():
            return parts[0]
        return _build_struct(
            block, self.typ, [((i,), part) for i, part in enumerate(parts)]
        )

    def receive(self, block: Block, value: Value) -> None:
        """Retype `value`, an argument or the result of a call, and give its
        uses what it stands for, converted in `block`."""
        uses = list(value.uses)
        value.type = LLVMValueType(self.typ)
        if not uses:
            return
        index = 0
        members = []
        for member in self.members:
            parts = []
            for typ in member.types():
                path = (index,) if self._is_struct() else ()
                parts.append(_member(block, value, path, typ))
                index += 1
            members.append((member.leaf.path, member.put_together(block, parts)))
        if members[0][0]:
            whole = _build_struct(block, self.source, members)
        else:
            ((_, whole),) = members
        for use in uses:
            use.set(whole)

    def _is_struct(self) -> bool:
        return isinstance(self.typ, StructType)


def _member(block: Block, value: Value, path: tuple[int, ...], typ: Type) -> Value:
    if not path:
        return value
    return build_value(
        block, ops.I_ExtractValue, typ, (value,), IndicesProperties(indices=path)
    )


def _build_struct(
    block: Block, typ: Type, members: Sequence[tuple[tuple[int, ...], Value]]
) -> Value:
    whole = build_poison(function_of(block), typ)
    for path, member in members:
        whole = build_value(
            block,
            ops.I_InsertValue,
            typ,
            (whole, member),
            IndicesProperties(indices=path),
        )
    return whole


@dataclass(slots=True)
class _Boundaries:
    function: MIFunction
    policy: X86Policy
    vector_bits: int

    def form(self, typ: Type, *, in_memory: bool = False) -> _Form | None:
        """How a value of type `typ` crosses, or None for one that does as
        it is."""
        if isinstance(typ, IntegerType):
            return None
        members = tuple(
            _Member(leaf, self._pieces(leaf.typ, in_memory), in_memory)
            for leaf in leaves(typ, self.function.data_layout)
        )
        if all(member.own() for member in members):
            return None
        types = [part for member in members for part in member.types()]
        # A result in memory is a struct always, for selection to load.
        single = len(types) == 1 and isinstance(typ, VectorType) and not in_memory
        return _Form(typ, types[0] if single else StructType(types), members)

    def _pieces(self, typ: Type, in_memory: bool) -> tuple[tuple[int, Type], ...]:
        if in_memory:
            return memory_pieces(typ, self.function.data_layout)
        if not isinstance(typ, VectorType):
            return ((0, typ),)
        members = boundary_members(typ, self.vector_bits)
        if (
            _is_mask(typ)
            and typ.num_elements == 64
            and self.vector_bits >= 512
            and X86Feature.FeatureBWI not in self.policy.features
        ):
            raise ValueError(
                "Unsupported argument or result type <64 x i1>: without "
                "avx512bw it takes 64 scalars"
            )
        return tuple((0, member) for member in members)

    def result_form(
        self, value: Value, declared: Type, convention: int
    ) -> _Form | None:
        """How a result declared as `declared` returns. `value` may have
        another type already, as vectors for `fp128` (isel/quad.py)."""
        return self.form(
            g.value_type(value),
            in_memory=returns_in_memory(declared, self.vector_bits, convention),
        )

    def call_result(self, call: Operation, returned: Type | None) -> bool:
        """Convert the result of `call`, unless the function returns just
        that, `returned` being what it returns as."""
        properties = g.call_properties(call)
        declared = properties.function_type.return_type
        if declared is typ_void:
            return False
        result = g.result_value(call)
        form = self.result_form(result, declared, properties.calling_convention)
        if form is None:
            return False
        uses = list(result.uses)
        if (
            len(uses) == 1
            and isinstance(uses[0], BlockEdgeOperand)
            and uses[0].owner.dest is self.function.exit()
            and form.typ == returned
        ):
            # Nothing between the call and the return, for a tail call.
            result.type = LLVMValueType(form.typ)
            return True
        form.receive(self._receiver(call, result), result)
        return True

    def _receiver(self, call: Operation, result: Value) -> Block:
        """The block that has the result of `call` to itself: that of an
        invoke exists past the normal edge only."""
        if call.name is not ops.I_Invoke:
            return call.block
        edge = call.block.outs[0]
        if is_abnormal_entry(edge.dest):
            raise ValueError(
                "Unsupported result type of a returns-twice call: "
                f"{g.value_type(result)}"
            )
        if len(edge.dest.ins) == 1 and not any(
            isinstance(use, BlockEdgeOperand) and use.owner is edge
            for use in result.uses
        ):
            return edge.dest
        receiver = split_edge(self.function, edge)
        build(receiver, ops.I_Br, (), BranchProperties())
        return receiver


def legalize_boundary_values(function: MIFunction, policy: X86Policy) -> bool:
    """Give the arguments and results of `function` and of its calls the
    types they cross the boundary in; return whether one changed."""
    boundaries = _Boundaries(function, policy, vector_register_bits(policy))
    declaration = g.function_declaration(function)
    function_type = declaration.value_type
    assert isinstance(function_type, FunctionType)
    result = next(
        (value for value in function.exit().arguments if value.type is not type_state),
        None,
    )
    returned = None
    if result is not None:
        returned = boundaries.result_form(
            result, function_type.return_type, declaration.calling_convention
        )
        if returned is not None:
            result.type = LLVMValueType(returned.typ)
    changed = returned is not None
    for argument in function.entry().arguments:
        if argument.type is not type_state and (
            form := boundaries.form(g.value_type(argument))
        ):
            form.receive(function.blocks[0], argument)
            changed = True
    returned_type = None if returned is None else returned.typ
    for block in list(function.blocks):
        for operation in list(block.operations):
            if operation.name in (ops.I_Call, ops.I_Invoke):
                for argument in _call_operands(operation):
                    if form := boundaries.form(g.value_type(argument.value)):
                        argument.set(form.send(block, argument.value))
                        changed = True
                if boundaries.call_result(operation, returned_type):
                    changed = True
    if returned is not None:
        for edge in function.exit().ins:
            for operand in edge.operands:
                value = operand.value
                # A tail call's result has the type by now.
                if value.type is not type_state and (
                    g.value_type(value) == returned.source
                ):
                    operand.set(returned.send(edge.source, value))
    return changed


def _call_operands(call: Operation) -> Iterator[Operand]:
    count = g.call_properties(call).num_arguments
    return iter(call.operands[1 : 1 + count])
