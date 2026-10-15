"""Legalize fixed vectors in unscheduled generic MIR using a target policy.

Run before scalar type/operation legalization and ABI materialization. Each
connected vector graph is decided on its own: legal packed operations stay
intact; a graph with an operation the policy rejects becomes scalar lanes,
while values wider than the target's vectors split into target-sized pieces,
lane-wise operations on them working on chunks of lanes that fit one piece of
every operand (doc/isel.md, "Vector legalization"). Block arguments and
edges carry the pieces through loops. Loads keep their incoming state and join
piece outputs; stores and potentially trapping lane operations remain serial.
The LLVM graph is retained only as provenance and is never modified.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from math import gcd

from ir.ir import INVALID_BLOCK, Block, Operation, OperationName, OpOperand, Value
from ir.mutate import (
    invalidate_operation,
    remove_block_argument,
    remove_operands,
    replace_uses_with,
)
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import GenericAttributes, LLVMValueType
from isel.rewrite import as_value, insert_before
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.gep import signed_index
from llvm_ir.instructions import Predicate
from llvm_ir.linkage import Linkage
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_void,
)
from mir.mifunction import MIFunction
from mir.mistate import type_state
from mir.state_join import join_states

_CONSTANTS = {ops.I_Constant, ops.I_UndefValue, ops.I_PoisonValue}
_LANEWISE = {
    ops.I_Add,
    ops.I_Sub,
    ops.I_Mul,
    ops.I_UDiv,
    ops.I_SDiv,
    ops.I_URem,
    ops.I_SRem,
    ops.I_And,
    ops.I_Or,
    ops.I_Xor,
    ops.I_Shl,
    ops.I_LShr,
    ops.I_AShr,
    ops.I_FAdd,
    ops.I_FSub,
    ops.I_FMul,
    ops.I_FDiv,
    ops.I_FRem,
    ops.I_FNeg,
    ops.I_Freeze,
    ops.I_ICmp,
    ops.I_FCmp,
    ops.I_Select,
    ops.I_Trunc,
    ops.I_ZExt,
    ops.I_SExt,
    ops.I_FPTrunc,
    ops.I_FPExt,
    ops.I_FPToSI,
    ops.I_FPToUI,
    ops.I_SIToFP,
    ops.I_UIToFP,
    ops.I_PtrToInt,
    ops.I_IntToPtr,
    ops.I_PtrToAddr,
    ops.I_AddrSpaceCast,
    ops.I_BitCast,
}
# Intrinsics that apply to each lane on its own (LangRef's "element-wise"):
# a vector call is the scalar intrinsic of each lane.
_ELEMENTWISE = frozenset(
    (
        "abs",
        "bitreverse",
        "bswap",
        "canonicalize",
        "ceil",
        "copysign",
        "cos",
        "ctlz",
        "ctpop",
        "cttz",
        "exp",
        "exp10",
        "exp2",
        "fabs",
        "floor",
        "fma",
        "fmuladd",
        "fptosi.sat",
        "fptoui.sat",
        "fshl",
        "fshr",
        "is.fpclass",
        "ldexp",
        "llrint",
        "llround",
        "log",
        "log10",
        "log2",
        "lrint",
        "lround",
        "maximum",
        "maximumnum",
        "maxnum",
        "minimum",
        "minimumnum",
        "minnum",
        "nearbyint",
        "pow",
        "powi",
        "rint",
        "round",
        "roundeven",
        "sadd.sat",
        "sin",
        "smax",
        "smin",
        "sqrt",
        "sshl.sat",
        "ssub.sat",
        "tan",
        "trunc",
        "uadd.sat",
        "umax",
        "umin",
        "ushl.sat",
        "usub.sat",
    )
)
# Reductions whose step is the scalar intrinsic of the same name.
_MINMAX_REDUCTIONS = frozenset(("smax", "smin", "umax", "umin"))
# Floating-point reductions take a start value before the vector and are
# reduced in lane order, which is right whatever their fast-math flags allow.
_ORDERED_REDUCTIONS = {"fadd": ops.I_FAdd, "fmul": ops.I_FMul}
_REDUCTIONS = {
    "add": ops.I_Add,
    "mul": ops.I_Mul,
    "and": ops.I_And,
    "or": ops.I_Or,
    "xor": ops.I_Xor,
}


class VectorLegalizationPolicy:
    """Target choices, separate from the scalar carrier/operation policy."""

    __slots__ = ()

    def scalarize(self, operation: Operation, layout: DataLayout) -> bool:
        """Whether this operation requires the scalar fallback for its graph."""
        raise NotImplementedError

    def pieces(self, typ: VectorType, layout: DataLayout) -> tuple[Type, ...]:
        """Legal packed pieces for ordinary memory/extract/shuffle graphs."""
        raise NotImplementedError

    def for_component(
        self, component: list[Operation], layout: DataLayout
    ) -> VectorLegalizationPolicy:
        """The policy for one connected vector graph: this one, or one with
        other pieces where every operation of the graph has a form for them
        (wider registers that only some operations can use)."""
        return self


def _inputs(operation: Operation) -> list[Value]:
    inputs = g.data_inputs(operation)
    return inputs[:2] if operation.name is ops.I_ShuffleVector else inputs


def _state_input(operation: Operation) -> Value | None:
    states = [v.value for v in operation.operands if v.value.type is type_state]
    assert len(states) <= 1
    return states[0] if states else None


def _index(value: Value) -> int:
    index = g.int_constant(value)
    if index is None:
        raise ValueError("Vector indices must be constant")
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return index & ((1 << typ.bits) - 1)


def _call_name(operation: Operation) -> str:
    return (
        g.attr(
            operation.operands[0].value,
            "name",
            "",
        )
        or ""
    )


def lane_intrinsic(name: str) -> str | None:
    """The scalar intrinsic one lane of the element-wise vector intrinsic
    `name` calls: each vector type in its name becomes its element type, as
    `llvm.fmuladd.v4f64` becomes `llvm.fmuladd.f64`. None for any other."""
    for stem in _ELEMENTWISE:
        prefix = f"llvm.{stem}."
        if not name.startswith(prefix):
            continue
        suffixes = name.removeprefix(prefix).split(".")
        lanes = [re.fullmatch(r"v\d+(.+)", suffix) for suffix in suffixes]
        if not any(lanes):
            return None
        return prefix + ".".join(
            match.group(1) if match else suffix
            for match, suffix in zip(lanes, suffixes, strict=True)
        )
    return None


@dataclass(slots=True)
class Context:
    function: MIFunction = field(repr=False)
    policy: VectorLegalizationPolicy
    layout: DataLayout
    scalar: bool
    parallel_loads: bool
    cache: dict[tuple[Value, int], Value] = field(default_factory=dict, repr=False)
    states: dict[Operation, list[Value]] = field(default_factory=dict, repr=False)


def _piece_types(ctx: Context, typ: VectorType) -> tuple[Type, ...]:
    if typ.scalable:
        raise ValueError("Cannot legalize scalable vectors")
    if ctx.scalar:
        return (typ.element_type,) * typ.num_elements
    return ctx.policy.pieces(typ, ctx.layout)


def _split(ctx: Context, value: Value) -> bool:
    if value.type is type_state:
        return False
    typ = g.value_type(value)
    return isinstance(typ, VectorType) and _piece_types(ctx, typ) != (typ,)


def _mask_compare(operation: Operation) -> bool:
    """A vector compare: its mask's users make its chunks (`_subvector()`)."""
    if operation.name not in (ops.I_ICmp, ops.I_FCmp):
        return False
    typ = g.value_type(operation.results[0])
    return isinstance(typ, VectorType)


def _affected(ctx: Context, operation: Operation) -> bool:
    if not ctx.scalar and _mask_compare(operation):
        return False
    return operation.name not in _CONSTANTS and any(
        _split(ctx, v)
        for v in (
            *[r for r in operation.results if r.type is not type_state],
            *_inputs(operation),
        )
    )


def _validate(ctx: Context, operation: Operation) -> None:
    name = operation.name
    if name in (ops.I_Load, ops.I_Store):
        if (
            g.attr(operation, "volatile")
            or g.attr(operation, "ordering") is not None
            or g.attr(operation, "elementwise", False)
        ):
            raise ValueError("Cannot split volatile or atomic vector memory")
        typ = (
            g.value_type(operation.results[0])
            if name is ops.I_Load
            else g.value_type(operation.operands[0].value)
        )
        assert isinstance(typ, VectorType)
        if sum(
            ctx.layout.store_size(t) for t in _piece_types(ctx, typ)
        ) != ctx.layout.store_size(typ):
            raise ValueError("Cannot scalarize packed vector memory")
    elif name is ops.I_ExtractElement and ctx.scalar:
        # A variable index selects among the lanes (_select_lane()).
        pass
    elif name in (ops.I_ExtractElement, ops.I_InsertElement):
        _index(g.data_inputs(operation)[-1])
    elif name is ops.I_ShuffleVector:
        assert g.vector_mask(operation.results[0]) is not None
    elif (ctx.scalar and name in _LANEWISE | {ops.I_GetElementPtr}) or (
        not ctx.scalar and _piece_rewritable(ctx, operation)
    ):
        pass
    elif ctx.scalar and name is ops.I_Call:
        target = _call_name(operation)
        args = g.call_arguments(operation)
        if target.startswith("llvm.masked.gather."):
            assert len(args) == 4
            mask = g.payload(args[2])
            if not isinstance(mask, ConstantVector) or not all(
                isinstance(v, ConstantInt) and v.value == 1 for v in mask.operands
            ):
                raise ValueError("Cannot scalarize a gather with inactive lanes")
            if g.int_constant(args[1]) is None:
                raise ValueError("Gather alignment must be constant")
        elif target.startswith("llvm.experimental.cttz.elts."):
            mask_type = g.value_type(args[0])
            if (
                len(args) != 2
                or not isinstance(mask_type, VectorType)
                or mask_type.element_type != IntegerType(1)
                or not isinstance(g.value_type(operation.results[0]), IntegerType)
            ):
                raise ValueError(f"Invalid {target}")
        elif target.startswith("llvm.vector.reduce.") and (
            target.split(".")[3] in _ORDERED_REDUCTIONS
        ):
            if len(args) != 2:
                raise ValueError(f"Invalid vector reduction {target}")
        elif target.startswith("llvm.vector.reduce."):
            if (
                target.split(".")[3] not in (*_REDUCTIONS, *_MINMAX_REDUCTIONS)
                or len(args) != 1
            ):
                raise ValueError(f"Cannot scalarize vector reduction {target}")
        elif lane_intrinsic(target) is not None:
            typ = g.value_type(operation.results[0])
            if (
                not isinstance(typ, VectorType)
                or g.attr(operation, "function_type").variable_arguments
                or any(
                    isinstance(t := g.value_type(arg), VectorType)
                    and t.num_elements != typ.num_elements
                    for arg in args
                )
            ):
                raise ValueError(f"Invalid element-wise vector intrinsic {target}")
        else:
            raise ValueError(f"Cannot scalarize vector call {target}")
    else:
        raise ValueError(f"Cannot legalize vector operation {name.name}")


def _constant(anchor: Operation, constant: Constant) -> Value:
    value = as_value(anchor.block, constant)
    insert_before(anchor, value)
    return value


def _integer(anchor: Operation, value: int, bits: int = 32) -> Value:
    return _constant(anchor, ConstantInt(IntegerType(bits), signed_index(value, bits)))


def _emit(
    ctx: Context,
    anchor: Operation,
    name: OperationName,
    typ: Type,
    inputs: list[Value],
    *,
    state: Value | None = None,
    align: int | None = None,
    attributes: dict[str, object] | None = None,
) -> Operation:
    # Attributes describe the new instruction; LLVM source is provenance.
    attrs: dict[str, object] = dict(attributes or {})
    if align is not None:
        attrs.update(align=align, volatile=False, ordering=None, elementwise=False)
    operation = Operation(
        name, anchor.block, GenericAttributes(attrs, anchor.properties)
    )
    for value in inputs:
        operation.add_operand(value)
    if typ is not typ_void:
        operation.add_result(LLVMValueType(typ))
    if state is not None:
        operation.add_operand(state)
        result = operation.add_result(type_state)
        ctx.states.setdefault(anchor, []).append(result)
    anchor.block.operations.insert(anchor.block.operations.index(anchor), operation)
    return operation


def _address(ctx: Context, anchor: Operation, base: Value, offset: int) -> Value:
    if offset == 0:
        return base
    typ = g.value_type(base)
    assert isinstance(typ, PointerType)
    index = _integer(anchor, offset, ctx.layout.index_size_bits(typ.address_space_id))
    return _emit(ctx, anchor, ops.I_PtrAdd, typ, [base, index]).results[0]


def _alignment(ctx: Context, operation: Operation, offset: int) -> int:
    align = g.attr(operation, "align")
    if not align:
        typ = (
            g.value_type(operation.results[0])
            if operation.name is ops.I_Load
            else g.value_type(operation.operands[0].value)
        )
        align = ctx.layout.abi_alignment(typ)
    assert isinstance(align, int) and align > 0
    return gcd(align, offset)


def _load_state(ctx: Context, operation: Operation) -> Value | None:
    previous = ctx.states.get(operation)
    if previous and not ctx.parallel_loads:
        return previous[-1]
    return _state_input(operation)


def _piece(ctx: Context, value: Value, number: int) -> Value:
    typ = g.value_type(value)
    if not isinstance(typ, VectorType) or not _split(ctx, value):
        assert number == 0 or ctx.scalar
        return value
    key = (value, number)
    if key in ctx.cache:
        return ctx.cache[key]
    assert isinstance(value.owner, Operation), (
        "Block argument pieces must be precreated"
    )
    anchor = value.owner
    if not 0 <= number < len(_piece_types(ctx, typ)):
        assert ctx.scalar
        return _constant(anchor, PoisonValue(typ.element_type))
    parts = _piece_types(ctx, typ)
    part_type = parts[number]
    offset = sum(ctx.layout.store_size(t) for t in parts[:number])
    start = (
        number
        if ctx.scalar
        else sum(t.num_elements for t in parts[:number] if isinstance(t, VectorType))
    )
    source = g.payload(value)
    inputs = g.data_inputs(anchor)
    name = anchor.name
    if isinstance(source, ConstantVector):
        if ctx.scalar:
            element = source.operands[number]
            assert isinstance(element, Constant)
            result = _constant(anchor, element)
        else:
            assert isinstance(part_type, VectorType)
            result = _constant(
                anchor,
                ConstantVector(
                    part_type,
                    source.operands[start : start + part_type.num_elements],
                ),
            )
    elif isinstance(source, ConstantAggregateZero):
        if isinstance(part_type, VectorType):
            zero: Constant = ConstantAggregateZero(part_type)
        elif isinstance(part_type, PointerType):
            zero = ConstantPointerNull(part_type)
        elif part_type in (typ_float, typ_double):
            zero = ConstantFP(part_type, bits=0)
        else:
            assert isinstance(part_type, IntegerType)
            zero = ConstantInt(part_type, 0)
        result = _constant(anchor, zero)
    elif name in (ops.I_UndefValue, ops.I_PoisonValue):
        result = _constant(
            anchor,
            (PoisonValue if name is ops.I_PoisonValue else UndefValue)(part_type),
        )
    elif name is ops.I_Load:
        result = _emit(
            ctx,
            anchor,
            name,
            part_type,
            [_address(ctx, anchor, inputs[0], offset)],
            state=_load_state(ctx, anchor),
            align=_alignment(ctx, anchor, offset),
        ).results[0]
    elif ctx.scalar and name is ops.I_InsertElement:
        index = _index(inputs[2])
        result = (
            _constant(anchor, PoisonValue(part_type))
            if index >= typ.num_elements
            else inputs[1]
            if number == index
            else _piece(ctx, inputs[0], number)
        )
    elif ctx.scalar and name is ops.I_ShuffleVector:
        mask = g.vector_mask(anchor.results[0])
        assert mask is not None
        index = mask[number]
        source_type = g.value_type(inputs[0])
        assert isinstance(source_type, VectorType)
        result = (
            _constant(anchor, PoisonValue(part_type))
            if index is None
            else _piece(
                ctx,
                inputs[index // source_type.num_elements],
                index % source_type.num_elements,
            )
        )
    elif ctx.scalar and name is ops.I_GetElementPtr:
        result = _gep(ctx, anchor, [_piece(ctx, v, number) for v in inputs], part_type)
    elif (
        ctx.scalar
        and name is ops.I_Call
        and (lane_name := lane_intrinsic(_call_name(anchor)))
    ):
        result = _lane_call(ctx, anchor, lane_name, part_type, number)
    elif ctx.scalar and name is ops.I_Call:
        args = g.call_arguments(anchor)
        align = g.int_constant(args[1])
        assert align is not None
        result = _emit(
            ctx,
            anchor,
            ops.I_Load,
            part_type,
            [_piece(ctx, args[0], number)],
            state=_load_state(ctx, anchor),
            align=align,
        ).results[0]
    elif ctx.scalar and name is ops.I_BitCast and _regroups(inputs[0], typ):
        result = _bitcast_lane(ctx, anchor, inputs[0], typ, number)
    elif not ctx.scalar and name is ops.I_ShuffleVector:
        assert isinstance(part_type, VectorType)
        result = _shuffle(ctx, anchor, range(start, start + part_type.num_elements))
    elif not ctx.scalar and name is ops.I_InsertElement:
        assert isinstance(part_type, VectorType)
        index = _index(inputs[2])
        source_piece = _piece(ctx, inputs[0], number)
        result = (
            _emit(
                ctx,
                anchor,
                name,
                part_type,
                [source_piece, inputs[1], _integer(anchor, index - start)],
            ).results[0]
            if start <= index < start + part_type.num_elements
            else source_piece
        )
    elif not ctx.scalar and name is ops.I_BitCast and _regroups(inputs[0], typ):
        result = _emit(
            ctx, anchor, name, part_type, [_piece(ctx, inputs[0], number)]
        ).results[0]
    elif not ctx.scalar and (
        name in _LANEWISE
        or (name is ops.I_Call and lane_intrinsic(_call_name(anchor)) is not None)
    ):
        assert isinstance(part_type, VectorType)
        result = _chunked(ctx, anchor, start, part_type)
    elif ctx.scalar and name in _LANEWISE:
        if any(
            isinstance(t := g.value_type(v), VectorType)
            and t.num_elements != typ.num_elements
            for v in inputs
        ):
            raise ValueError("Cannot scalarize a vector cast that changes lane count")
        state = _state_input(anchor)
        if state is not None and ctx.states.get(anchor):
            state = ctx.states[anchor][-1]
        result = _emit(
            ctx,
            anchor,
            name,
            part_type,
            [_piece(ctx, v, number) for v in inputs],
            state=state,
        ).results[0]
    else:
        raise ValueError(f"Cannot legalize vector source {name.name}")
    ctx.cache[key] = result
    return result


def _regroups(source: Value, typ: VectorType) -> bool:
    """Whether a bitcast of `source` to `typ` puts other bits in a lane than
    the source lane of the same number: lane counts differ, or the source
    is a scalar."""
    source_type = g.value_type(source)
    return (
        not isinstance(source_type, VectorType)
        or source_type.num_elements != typ.num_elements
    )


def chunk_lanes(
    policy: VectorLegalizationPolicy, layout: DataLayout, types: list[VectorType]
) -> int:
    """The lanes a lane-wise operation on vectors of `types` handles at once
    when split: the most that never cross a piece of any of them. Pieces
    hold a power of two lanes, the last one maybe fewer, so the smallest
    first piece divides the others."""
    return min(policy.pieces(typ, layout)[0].num_elements for typ in types)  # ty: ignore[unresolved-attribute]


def _vector_inputs(operation: Operation) -> list[Value]:
    inputs = (
        g.call_arguments(operation)
        if operation.name is ops.I_Call
        else g.data_inputs(operation)
    )
    return [v for v in inputs if isinstance(g.value_type(v), VectorType)]


def _subvector(
    ctx: Context, anchor: Operation, value: Value, start: int, lanes: int
) -> Value:
    """Lanes `start` to `start + lanes` of `value`, which lie in one of its
    pieces: that piece, or a shuffle that moves them to the bottom."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    part = VectorType(typ.element_type, lanes)
    source = g.payload(value)
    if isinstance(source, ConstantVector):
        return _constant(
            anchor, ConstantVector(part, source.operands[start : start + lanes])
        )
    if isinstance(source, ConstantAggregateZero):
        return _constant(anchor, ConstantAggregateZero(part))
    if isinstance(source, (UndefValue, PoisonValue)):
        return _constant(anchor, type(source)(part))
    owner = value.owner
    if isinstance(owner, Operation) and _mask_compare(owner):
        # A compare's mask, made chunk by chunk where its extension reads it.
        key = (value, -1 - start * 1024 - lanes)
        if key not in ctx.cache:
            a, b = g.data_inputs(owner)
            ctx.cache[key] = _emit(
                ctx,
                anchor,
                owner.name,
                part,
                [
                    _subvector(ctx, anchor, a, start, lanes),
                    _subvector(ctx, anchor, b, start, lanes),
                ],
                attributes={"pred": g.attr(owner, "pred")},
            ).results[0]
        return ctx.cache[key]
    piece, index = _lane(ctx, anchor, value, start)
    piece_type = g.value_type(piece)
    assert isinstance(piece_type, VectorType)
    assert index + lanes <= piece_type.num_elements, "chunk crosses a piece"
    if index == 0 and lanes == piece_type.num_elements:
        return piece
    mask = [ConstantInt(IntegerType(32), index + i) for i in range(lanes)]
    return _emit(
        ctx,
        anchor,
        ops.I_ShuffleVector,
        part,
        [
            piece,
            _constant(anchor, PoisonValue(piece_type)),
            _constant(anchor, ConstantVector(VectorType(IntegerType(32), lanes), mask)),
        ],
    ).results[0]


def _concat(ctx: Context, anchor: Operation, parts: list[Value]) -> Value:
    """`parts`, all of one type, one after the other in a vector."""
    while len(parts) > 1:
        joined = []
        for a, b in zip(parts[::2], parts[1::2], strict=True):
            typ = g.value_type(a)
            assert isinstance(typ, VectorType) and g.value_type(b) == typ
            lanes = 2 * typ.num_elements
            mask = [ConstantInt(IntegerType(32), i) for i in range(lanes)]
            joined.append(
                _emit(
                    ctx,
                    anchor,
                    ops.I_ShuffleVector,
                    VectorType(typ.element_type, lanes),
                    [
                        a,
                        b,
                        _constant(
                            anchor,
                            ConstantVector(VectorType(IntegerType(32), lanes), mask),
                        ),
                    ],
                ).results[0]
            )
        parts = joined
    return parts[0]


def _chunked(
    ctx: Context, anchor: Operation, start: int, part_type: VectorType
) -> Value:
    """The piece of lane-wise `anchor` from lane `start`: the operation on
    chunks of lanes that lie within one piece of every vector operand, put
    together where the piece has more lanes than a chunk."""
    result_type = g.value_type(anchor.results[0])
    assert isinstance(result_type, VectorType)
    vectors = _vector_inputs(anchor)
    lanes = min(
        part_type.num_elements,
        chunk_lanes(
            ctx.policy,
            ctx.layout,
            [
                result_type,
                *(t for v in vectors if isinstance(t := g.value_type(v), VectorType)),
            ],
        ),
    )
    assert part_type.num_elements % lanes == 0
    is_call = anchor.name is ops.I_Call
    inputs = g.call_arguments(anchor) if is_call else g.data_inputs(anchor)
    chunks = []
    for first in range(start, start + part_type.num_elements, lanes):
        operands = [
            _subvector(ctx, anchor, v, first, lanes)
            if isinstance(g.value_type(v), VectorType)
            else v
            for v in inputs
        ]
        chunk_type = VectorType(result_type.element_type, lanes)
        if is_call:
            name = re.sub(r"\.v\d+", f".v{lanes}", _call_name(anchor))
            chunks.append(
                _scalar_call(ctx, anchor, name, chunk_type, operands, lanewise=True)
            )
            continue
        state = _state_input(anchor)
        if state is not None and ctx.states.get(anchor):
            state = ctx.states[anchor][-1]
        chunks.append(
            _emit(ctx, anchor, anchor.name, chunk_type, operands, state=state).results[
                0
            ]
        )
    return _concat(ctx, anchor, chunks)


def _bits(ctx: Context, typ: Type) -> int:
    if isinstance(typ, (IntegerType, PointerType)) or typ in (typ_float, typ_double):
        return ctx.layout.size_in_bits(typ)
    raise ValueError(f"Cannot scalarize a bitcast of {typ} lanes")


def _as_integer(
    ctx: Context, anchor: Operation, value: Value, typ: IntegerType
) -> Value:
    if g.value_type(value) == typ:
        return value
    name = (
        ops.I_PtrToInt
        if isinstance(g.value_type(value), PointerType)
        else ops.I_BitCast
    )
    return _emit(ctx, anchor, name, typ, [value]).results[0]


def _bitcast_lane(
    ctx: Context, anchor: Operation, source: Value, typ: VectorType, number: int
) -> Value:
    """Lane `number` of a bitcast to `typ` that regroups bits: the source's
    lanes, a scalar source one lane, as integers, little endian; the result
    lane is the part of one wider source lane, shifted down and truncated,
    or several narrower ones, extended, shifted up and or-ed together."""
    if not ctx.layout.little_endian:
        raise ValueError("Cannot scalarize a big-endian vector bitcast")
    source_type = g.value_type(source)
    element = (
        source_type.element_type if isinstance(source_type, VectorType) else source_type
    )
    source_bits = _bits(ctx, element)
    lane_bits = _bits(ctx, typ.element_type)
    lane_type = IntegerType(lane_bits)
    first = number * lane_bits
    if lane_bits <= source_bits:
        if source_bits % lane_bits:
            raise ValueError("Cannot scalarize a bitcast of unaligned lanes")
        part = _as_integer(
            ctx,
            anchor,
            _piece(ctx, source, first // source_bits),
            IntegerType(source_bits),
        )
        if first % source_bits:
            part = _emit(
                ctx,
                anchor,
                ops.I_LShr,
                IntegerType(source_bits),
                [part, _integer(anchor, first % source_bits, source_bits)],
            ).results[0]
        if lane_bits < source_bits:
            part = _emit(ctx, anchor, ops.I_Trunc, lane_type, [part]).results[0]
        result = part
    else:
        if lane_bits % source_bits:
            raise ValueError("Cannot scalarize a bitcast of unaligned lanes")
        result = _integer(anchor, 0, lane_bits)
        for index in range(lane_bits // source_bits):
            part = _as_integer(
                ctx,
                anchor,
                _piece(ctx, source, first // source_bits + index),
                IntegerType(source_bits),
            )
            part = _emit(ctx, anchor, ops.I_ZExt, lane_type, [part]).results[0]
            if index:
                part = _emit(
                    ctx,
                    anchor,
                    ops.I_Shl,
                    lane_type,
                    [part, _integer(anchor, index * source_bits, lane_bits)],
                ).results[0]
            result = _emit(ctx, anchor, ops.I_Or, lane_type, [result, part]).results[0]
    if typ.element_type == lane_type:
        return result
    name = (
        ops.I_IntToPtr if isinstance(typ.element_type, PointerType) else ops.I_BitCast
    )
    return _emit(ctx, anchor, name, typ.element_type, [result]).results[0]


def _lane_call(
    ctx: Context, anchor: Operation, name: str, typ: Type, number: int
) -> Value:
    """Lane `number` of an element-wise intrinsic call: the scalar intrinsic
    `name` on that lane of each vector argument, other arguments as they
    are. The call keeps its attributes; a state it threads goes through the
    lanes in turn."""
    arguments = [_piece(ctx, v, number) for v in g.call_arguments(anchor)]
    return _scalar_call(ctx, anchor, name, typ, arguments, lanewise=True)


def _scalar_call(
    ctx: Context,
    anchor: Operation,
    name: str,
    typ: Type,
    arguments: list[Value],
    *,
    lanewise: bool = False,
) -> Value:
    """A call of scalar intrinsic `name` in place of vector call `anchor`,
    in its state chain. It keeps the call's attributes; those of its
    arguments only where it takes the same ones, `lanewise`."""
    attributes: dict[str, object] = {"num_arguments": len(arguments)}
    if not lanewise:
        attributes["argument_attributes"] = ()
    function_type = FunctionType(typ, tuple(g.value_type(v) for v in arguments), False)
    callee = Function(
        type=PointerType(0),
        name=name,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
    )
    state = _state_input(anchor)
    if state is not None and ctx.states.get(anchor):
        state = ctx.states[anchor][-1]
    return _emit(
        ctx,
        anchor,
        ops.I_Call,
        typ,
        [_constant(anchor, callee), *arguments],
        state=state,
        attributes={**attributes, "function_type": function_type},
    ).results[0]


def _gep(ctx: Context, anchor: Operation, inputs: list[Value], typ: Type) -> Value:
    assert isinstance(typ, PointerType)
    base = inputs[0]
    current = g.attr(anchor, "source_element_type")
    assert isinstance(current, Type)
    ctx.layout.alloc_size(current)
    bits = ctx.layout.index_size_bits(typ.address_space_id)
    index_type = IntegerType(bits)
    for position, index in enumerate(inputs[1:]):
        if position == 0:
            stride = ctx.layout.alloc_size(current)
        elif isinstance(current, StructType):
            field = g.int_constant(index)
            assert field is not None and g.value_type(index) == IntegerType(32)
            assert 0 <= field < len(current.element_types)
            base = _address(
                ctx,
                anchor,
                base,
                ctx.layout.struct_layout(current).field_offsets[field],
            )
            current = current.element_types[field]
            continue
        elif isinstance(current, (ArrayType, VectorType)):
            container = current
            current = current.element_type
            stride = (
                ctx.layout.store_size(current)
                if isinstance(container, VectorType)
                else ctx.layout.alloc_size(current)
            )
            if (
                isinstance(container, VectorType)
                and isinstance(current, IntegerType)
                and current.bits % 8
            ):
                raise ValueError("GEP vector element is not byte-addressable")
        else:
            raise ValueError("GEP index descends into a non-aggregate type")
        source_type = g.value_type(index)
        assert isinstance(source_type, IntegerType)
        if source_type.bits != bits:
            name = ops.I_SExt if source_type.bits < bits else ops.I_Trunc
            index = _emit(ctx, anchor, name, index_type, [index]).results[0]
        if stride != 1:
            index = _emit(
                ctx,
                anchor,
                ops.I_Mul,
                index_type,
                [index, _integer(anchor, stride, bits)],
            ).results[0]
        base = _emit(ctx, anchor, ops.I_PtrAdd, typ, [base, index]).results[0]
    return base


def _lane(
    ctx: Context, anchor: Operation, value: Value, number: int
) -> tuple[Value, int]:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if not 0 <= number < typ.num_elements:
        part_type = _piece_types(ctx, typ)[0]
        return _constant(anchor, PoisonValue(part_type)), 0
    for index, part_type in enumerate(_piece_types(ctx, typ)):
        assert isinstance(part_type, VectorType)
        if number < part_type.num_elements:
            return _piece(ctx, value, index), number
        number -= part_type.num_elements
    raise AssertionError("Invalid vector lane")


def _only_extracted(value: Value) -> bool:
    """Whether every use of `value` extracts a constant lane."""
    return bool(value.uses) and all(
        isinstance(use, OpOperand)
        and use.owner.name is ops.I_ExtractElement
        and use.number == 0
        and g.int_constant(g.data_inputs(use.owner)[1]) is not None
        for use in value.uses
    )


def _extract(ctx: Context, anchor: Operation, value: Value, number: int) -> Value:
    owner = value.owner
    if (
        not ctx.scalar
        and isinstance(owner, Operation)
        and owner.name is ops.I_Load
        and _only_extracted(value)
    ):
        # A split load whose lanes are only extracted loads them one by one,
        # as the scalar fallback would: one access each instead of a vector
        # load and a shift and move per lane.
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        if not 0 <= number < typ.num_elements:
            return _constant(anchor, PoisonValue(typ.element_type))
        key = (value, -1 - number)
        if key not in ctx.cache:
            offset = number * ctx.layout.store_size(typ.element_type)
            ctx.cache[key] = _emit(
                ctx,
                owner,
                ops.I_Load,
                typ.element_type,
                [_address(ctx, owner, g.data_inputs(owner)[0], offset)],
                state=_load_state(ctx, owner),
                align=_alignment(ctx, owner, offset),
            ).results[0]
        return ctx.cache[key]
    if ctx.scalar:
        typ = g.value_type(value)
        assert isinstance(typ, VectorType)
        if number >= typ.num_elements:
            return _constant(anchor, PoisonValue(typ.element_type))
        return _piece(ctx, value, number)
    piece, index = _lane(ctx, anchor, value, number)
    typ = g.value_type(piece)
    assert isinstance(typ, VectorType)
    return _emit(
        ctx,
        anchor,
        ops.I_ExtractElement,
        typ.element_type,
        [piece, _integer(anchor, index)],
    ).results[0]


def _shuffle(ctx: Context, anchor: Operation, lanes: range | None = None) -> Value:
    """Result lanes `lanes` (all of them by default) of shuffle `anchor`,
    from the pieces of its inputs."""
    mask = g.vector_mask(anchor.results[0])
    assert mask is not None
    inputs = g.data_inputs(anchor)
    source_type = g.value_type(inputs[0])
    assert isinstance(source_type, VectorType)
    full_type = g.value_type(anchor.results[0])
    assert isinstance(full_type, VectorType)
    if lanes is None:
        lanes = range(full_type.num_elements)
    mask = tuple(mask[i] for i in lanes)
    selected = [
        None
        if i is None
        else _lane(
            ctx,
            anchor,
            inputs[i // source_type.num_elements],
            i % source_type.num_elements,
        )
        for i in mask
    ]
    sources = list(dict.fromkeys(item[0] for item in selected if item is not None))
    typ = VectorType(full_type.element_type, len(lanes))
    if 1 <= len(sources) <= 2 and all(
        g.value_type(v) == g.value_type(sources[0]) for v in sources
    ):
        a, b = sources[0], sources[-1]
        at = g.value_type(a)
        assert isinstance(at, VectorType)
        indices = [
            UndefValue(IntegerType(32))
            if item is None
            else ConstantInt(
                IntegerType(32),
                item[1] + (at.num_elements if item[0] is not a else 0),
            )
            for item in selected
        ]
        new_mask = _constant(
            anchor,
            ConstantVector(VectorType(IntegerType(32), len(indices)), indices),
        )
        return _emit(ctx, anchor, ops.I_ShuffleVector, typ, [a, b, new_mask]).results[0]
    if sources and all(g.value_type(v) == typ for v in sources):
        # More sources of the result's own type: fold them in one at a time,
        # each shuffle keeping what the previous ones placed.
        return _fold_sources(ctx, anchor, selected, sources, typ)
    result = _constant(anchor, PoisonValue(typ))
    for number, item in enumerate(selected):
        if item is None:
            continue
        element = _extract(ctx, anchor, *item)
        result = _emit(
            ctx,
            anchor,
            ops.I_InsertElement,
            typ,
            [result, element, _integer(anchor, number)],
        ).results[0]
    return result


def _fold_sources(
    ctx: Context,
    anchor: Operation,
    selected: list[tuple[Value, int] | None],
    sources: list[Value],
    typ: VectorType,
) -> Value:
    """A shuffle from more than two sources of type `typ`, as shuffles of
    two: the lanes of the first two sources, then of each further one
    together with those placed so far."""
    lanes = typ.num_elements
    index_type = IntegerType(32)

    def mask(indices: list[int | None]) -> Value:
        return _constant(
            anchor,
            ConstantVector(
                VectorType(index_type, lanes),
                [
                    UndefValue(index_type) if i is None else ConstantInt(index_type, i)
                    for i in indices
                ],
            ),
        )

    first, second = sources[0], sources[1]
    indices: list[int | None] = []
    for item in selected:
        if item is None or item[0] not in (first, second):
            indices.append(None)
        else:
            indices.append(item[1] + (lanes if item[0] is second else 0))
    result = _emit(
        ctx, anchor, ops.I_ShuffleVector, typ, [first, second, mask(indices)]
    ).results[0]
    placed = {first, second}
    for source in sources[2:]:
        indices = []
        for number, item in enumerate(selected):
            if item is None:
                indices.append(None)
            elif item[0] is source:
                indices.append(lanes + item[1])
            elif item[0] in placed:
                indices.append(number)
            else:
                indices.append(None)
        result = _emit(
            ctx, anchor, ops.I_ShuffleVector, typ, [result, source, mask(indices)]
        ).results[0]
        placed.add(source)
    return result


def _rewrite(ctx: Context, operation: Operation) -> None:
    name = operation.name
    inputs = g.data_inputs(operation)
    result: Value
    if name is ops.I_Store:
        vector, ptr = inputs
        vector_type = g.value_type(vector)
        assert isinstance(vector_type, VectorType)
        state = _state_input(operation)
        assert state is not None
        offset = 0
        for n, part_type in enumerate(_piece_types(ctx, vector_type)):
            new = _emit(
                ctx,
                operation,
                name,
                typ_void,
                [_piece(ctx, vector, n), _address(ctx, operation, ptr, offset)],
                state=state,
                align=_alignment(ctx, operation, offset),
            )
            state = new.results[0]
            offset += ctx.layout.store_size(part_type)
        return
    typ = g.value_type(operation.results[0])
    if name is ops.I_ExtractElement and g.int_constant(inputs[1]) is None:
        result = _select_lane(ctx, operation, inputs[0], inputs[1])
    elif name is ops.I_ExtractElement:
        result = _extract(ctx, operation, inputs[0], _index(inputs[1]))
    elif isinstance(typ, VectorType) and _split(ctx, operation.results[0]):
        # Users take the pieces they need. Operations in the state chain
        # other than loads make them all, so that each piece keeps its turn.
        if ctx.scalar or (
            _state_input(operation) is not None and name is not ops.I_Load
        ):
            for n in range(len(_piece_types(ctx, typ))):
                _piece(ctx, operation.results[0], n)
        return
    elif not ctx.scalar and name is ops.I_ShuffleVector:
        result = _shuffle(ctx, operation)
    elif isinstance(typ, VectorType):
        # A result of one piece from split operands.
        assert not ctx.scalar
        result = _chunked(ctx, operation, 0, typ)
    elif name is ops.I_Call and not ctx.scalar:
        result = _reduce_pieces(ctx, operation)
    elif name is ops.I_Call and _call_name(operation).startswith(
        "llvm.experimental.cttz.elts."
    ):
        result = _first_set_lane(ctx, operation, typ)
    elif name is ops.I_Call and (
        _call_name(operation).split(".")[3] in _ORDERED_REDUCTIONS
    ):
        start, vector = g.call_arguments(operation)
        vector_type = g.value_type(vector)
        assert isinstance(vector_type, VectorType)
        step = _ORDERED_REDUCTIONS[_call_name(operation).split(".")[3]]
        result = start
        for n in range(vector_type.num_elements):
            result = _emit(
                ctx, operation, step, typ, [result, _piece(ctx, vector, n)]
            ).results[0]
    elif name is ops.I_Call:
        vector = g.call_arguments(operation)[0]
        vector_type = g.value_type(vector)
        assert isinstance(vector_type, VectorType)
        kind = _call_name(operation).split(".")[3]
        result = _piece(ctx, vector, 0)
        for n in range(1, vector_type.num_elements):
            lane = _piece(ctx, vector, n)
            if kind in _MINMAX_REDUCTIONS:
                assert isinstance(typ, IntegerType)
                result = _scalar_call(
                    ctx, operation, f"llvm.{kind}.i{typ.bits}", typ, [result, lane]
                )
            else:
                result = _emit(
                    ctx, operation, _REDUCTIONS[kind], typ, [result, lane]
                ).results[0]
    elif name is ops.I_BitCast:
        vector = inputs[0]
        vt = g.value_type(vector)
        if not (
            ctx.layout.little_endian
            and isinstance(vt, VectorType)
            and isinstance(vt.element_type, IntegerType)
            and isinstance(typ, IntegerType)
        ):
            raise ValueError("Cannot scalarize this vector-to-scalar bitcast")
        result = _integer(operation, 0, typ.bits)
        for n in range(vt.num_elements):
            part = _piece(ctx, vector, n)
            if vt.element_type != typ:
                part = _emit(ctx, operation, ops.I_ZExt, typ, [part]).results[0]
            if n:
                part = _emit(
                    ctx,
                    operation,
                    ops.I_Shl,
                    typ,
                    [
                        part,
                        _integer(operation, n * vt.element_type.bits, typ.bits),
                    ],
                ).results[0]
            result = _emit(ctx, operation, ops.I_Or, typ, [result, part]).results[0]
    else:
        raise ValueError(f"Cannot legalize vector user {name.name}")
    replace_uses_with(operation.results[0], result)


def _select_lane(
    ctx: Context, operation: Operation, vector: Value, index: Value
) -> Value:
    """`extractelement` at a variable index: each lane chosen where the index
    equals its number, the last lane otherwise, where LLVM's result would be
    poison. TSVC's searches read the lane that llvm.experimental.cttz.elts
    found."""
    typ = g.value_type(vector)
    index_type = g.value_type(index)
    assert isinstance(typ, VectorType) and isinstance(index_type, IntegerType)
    count = typ.num_elements
    result = _piece(ctx, vector, count - 1)
    for n in reversed(range(count - 1)):
        matches = _emit(
            ctx,
            operation,
            ops.I_ICmp,
            IntegerType(1),
            [index, _integer(operation, n, index_type.bits)],
            attributes={"pred": Predicate.EQ},
        ).results[0]
        result = _emit(
            ctx,
            operation,
            ops.I_Select,
            typ.element_type,
            [matches, _piece(ctx, vector, n), result],
        ).results[0]
    return result


def _first_set_lane(ctx: Context, operation: Operation, typ: Type) -> Value:
    """`llvm.experimental.cttz.elts`: the number of the first lane of the
    mask that is set, or the number of lanes if none is, as a chain of
    selects from the last lane to the first. Where the call says a mask
    of no set lane gives poison, the count of lanes serves as well."""
    assert isinstance(typ, IntegerType)
    mask = g.call_arguments(operation)[0]
    mask_type = g.value_type(mask)
    assert isinstance(mask_type, VectorType)
    result = _integer(operation, mask_type.num_elements, typ.bits)
    for n in reversed(range(mask_type.num_elements)):
        result = _emit(
            ctx,
            operation,
            ops.I_Select,
            typ,
            [_piece(ctx, mask, n), _integer(operation, n, typ.bits), result],
        ).results[0]
    return result


def _reduce_pieces(ctx: Context, operation: Operation) -> Value:
    """A reduction of a split vector: its pieces combined lane by lane with
    the reduction's operation, then the reduction of what is left, which the
    target reduces in one register."""
    vector = g.call_arguments(operation)[0]
    vector_type = g.value_type(vector)
    assert isinstance(vector_type, VectorType)
    name = _call_name(operation)
    kind = name.split(".")[3]
    typ = g.value_type(operation.results[0])
    pieces = [
        _piece(ctx, vector, n) for n in range(len(_piece_types(ctx, vector_type)))
    ]
    first_type = g.value_type(pieces[0])
    whole = [p for p in pieces if g.value_type(p) == first_type]
    rest = [p for p in pieces if g.value_type(p) != first_type]
    combined = whole[0]
    for piece in whole[1:]:
        if kind in _MINMAX_REDUCTIONS:
            assert isinstance(first_type, VectorType)
            combined = _scalar_call(
                ctx,
                operation,
                f"llvm.{kind}.v{first_type.num_elements}i{first_type.element_type.bits}",  # ty: ignore[unresolved-attribute]
                first_type,
                [combined, piece],
                lanewise=True,
            )
        else:
            combined = _emit(
                ctx, operation, _REDUCTIONS[kind], first_type, [combined, piece]
            ).results[0]
    result = None
    for piece in [combined, *rest]:
        piece_type = g.value_type(piece)
        assert isinstance(piece_type, VectorType)
        reduced = _scalar_call(
            ctx,
            operation,
            re.sub(r"\.v\d+", f".v{piece_type.num_elements}", name),
            typ,
            [piece],
            lanewise=True,
        )
        if result is None:
            result = reduced
        elif kind in _MINMAX_REDUCTIONS:
            assert isinstance(typ, IntegerType)
            result = _scalar_call(
                ctx, operation, f"llvm.{kind}.i{typ.bits}", typ, [result, reduced]
            )
        else:
            result = _emit(
                ctx, operation, _REDUCTIONS[kind], typ, [result, reduced]
            ).results[0]
    assert result is not None
    return result


def _run(ctx: Context, component: list[Operation], arguments: list[Value]) -> bool:
    affected = [op for op in component if _affected(ctx, op)]
    arguments = [arg for arg in arguments if _split(ctx, arg)]
    if not affected and not arguments:
        return False
    for argument in arguments:
        if argument.owner in (ctx.function.entry(), ctx.function.blocks[-1]):
            raise ValueError("Vector ABI values cannot be scalarized or split")
    for operation in affected:
        _validate(ctx, operation)
    # Publish all block argument pieces before following any loop backedge.
    for argument in arguments:
        assert isinstance(argument.owner, Block)
        typ = g.value_type(argument)
        assert isinstance(typ, VectorType)
        for n, part_type in enumerate(_piece_types(ctx, typ)):
            ctx.cache[argument, n] = argument.owner.add_argument(
                LLVMValueType(part_type)
            )
    for argument in arguments:
        typ = g.value_type(argument)
        assert isinstance(typ, VectorType)
        assert isinstance(argument.owner, Block)
        for edge in argument.owner.ins:
            old = edge.operands[argument.number].value
            for n in range(len(_piece_types(ctx, typ))):
                edge.add_operand(_piece(ctx, old, n))
    for operation in affected:
        _rewrite(ctx, operation)
    for operation in affected:
        states = [r for r in operation.results if r.type is type_state]
        if states:
            assert len(states) == 1
            outputs = ctx.states.get(operation, ())
            parallel = ctx.parallel_loads and (
                operation.name is ops.I_Load
                or (
                    operation.name is ops.I_Call
                    and _call_name(operation).startswith("llvm.masked.gather.")
                )
            )
            replacement = join_states(
                operation.block,
                outputs if parallel else outputs[-1:],
                fallback=_state_input(operation),
            )
            replace_uses_with(states[0], replacement)
    # Disconnect the old graph before removing vector arguments and cycles,
    # with the compares whose chunks their extensions made.
    for operation in affected:
        remove_operands(operation, 0, len(operation.operands))
    compares = [
        op
        for op in component
        if not ctx.scalar
        and _mask_compare(op)
        and not any(r.uses for r in op.results)
        and any(_split(ctx, v) for v in g.data_inputs(op))
    ]
    for operation in compares:
        remove_operands(operation, 0, len(operation.operands))
        invalidate_operation(operation)
    for argument in arguments:
        remove_block_argument(argument)
    assert all(not argument.uses for argument in arguments)
    for operation in affected:
        invalidate_operation(operation)
    return True


def vector_components(
    function: MIFunction,
) -> list[tuple[list[Operation], list[Value]]]:
    """The connected vector graphs `legalize_vectors()` decides on: their
    operations and block arguments (`_components()`)."""
    return _components(function)


def _components(function: MIFunction) -> list[tuple[list[Operation], list[Value]]]:
    """The connected vector graphs of `function`: operations joined by the
    vector values they define or read, block arguments by the values their
    edges pass. Constants join nothing, each user takes its own pieces of
    them. Each graph is legalized on its own, so that one operation that
    needs the scalar fallback takes only its own graph there."""
    parent: dict[object, object] = {}

    def find(node: object) -> object:
        root = node
        while parent.get(root, root) is not root:
            root = parent[root]
        while parent.get(node, node) is not root:
            parent[node], node = root, parent[node]
        return root

    def union(a: object, b: object) -> None:
        ra, rb = find(a), find(b)
        if ra is not rb:
            parent[ra] = rb

    def vector(value: Value) -> bool:
        return (
            value.type is not type_state
            and isinstance(g.value_type(value), VectorType)
            and not (
                isinstance(value.owner, Operation) and value.owner.name in _CONSTANTS
            )
        )

    operations: list[Operation] = []
    arguments: list[Value] = []
    for block in function:
        for argument in block.arguments:
            if vector(argument):
                arguments.append(argument)
                parent.setdefault(argument, argument)
                for edge in block.ins:
                    passed = edge.operands[argument.number].value
                    if vector(passed):
                        union(argument, passed)
        for op in block:
            if op.name in _CONSTANTS:
                continue
            values = [
                v
                for v in (*op.results, *_inputs(op))
                if v.type is not type_state and isinstance(g.value_type(v), VectorType)
            ]
            if not values:
                continue
            operations.append(op)
            parent.setdefault(op, op)
            for v in values:
                if vector(v):
                    union(op, v)
    groups: dict[object, tuple[list[Operation], list[Value]]] = {}
    for op in operations:
        groups.setdefault(find(op), ([], []))[0].append(op)
    for argument in arguments:
        groups.setdefault(find(argument), ([], []))[1].append(argument)
    return list(groups.values())


def legalize_vectors(
    function: MIFunction,
    policy: VectorLegalizationPolicy,
    layout: DataLayout,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Apply target vector choices before generic scalar legalization, to
    each connected vector graph on its own: split into the policy's pieces
    where every operation of the graph has a form for them, else lane by
    lane."""
    operations = [op for block in function for op in block]
    changed = False
    for component, arguments in _components(function):
        chosen = policy.for_component(component, layout)
        scalar = any(chosen.scalarize(op, layout) for op in component)
        ctx = Context(function, chosen, layout, scalar, parallel_loads)
        if not scalar and not _pieces_suffice(ctx, component):
            ctx.scalar = True
        changed |= _run(ctx, component, arguments)
    for operation in operations:
        if (
            operation.block is not INVALID_BLOCK
            and operation.name in _CONSTANTS
            and not any(r.uses for r in operation.results)
        ):
            invalidate_operation(operation)
    return changed


# What splitting into the policy's pieces can rewrite; anything else a split
# value reaches takes the scalar fallback.
_PIECE_OPERATIONS = frozenset(
    (
        ops.I_Load,
        ops.I_Store,
        ops.I_ExtractElement,
        ops.I_InsertElement,
        ops.I_ShuffleVector,
        ops.I_BitCast,
        *(_LANEWISE - {ops.I_ICmp, ops.I_FCmp, ops.I_Select}),
    )
)


def _piece_rewritable(ctx: Context, op: Operation) -> bool:
    if (
        op.name in (ops.I_ExtractElement, ops.I_InsertElement)
        and g.int_constant(g.data_inputs(op)[-1]) is None
    ):
        return False
    if op.name is ops.I_Call:
        name = _call_name(op)
        if name.startswith("llvm.vector.reduce."):
            return name.split(".")[3] in (*_REDUCTIONS, *_MINMAX_REDUCTIONS)
        return lane_intrinsic(name) is not None
    if op.name is ops.I_BitCast:
        source, result = g.value_type(op.operands[0].value), g.value_type(op.results[0])
        if not (isinstance(source, VectorType) and isinstance(result, VectorType)):
            return False
        if source.num_elements == result.num_elements:
            return True
        # Pieces of the same bytes cast one to one.
        return [ctx.layout.store_size(t) for t in _piece_types(ctx, source)] == [
            ctx.layout.store_size(t) for t in _piece_types(ctx, result)
        ]
    return op.name in _PIECE_OPERATIONS


def _pieces_suffice(ctx: Context, component: list[Operation]) -> bool:
    """Whether every operation splitting touches has a form for pieces.

    A wide value can reach an operation the policy accepts at its own width
    but that splitting cannot rewrite (a vector GEP, a call); the graph is
    then scalarized, as it would be for an operation the policy rejects.
    """
    return all(_piece_rewritable(ctx, op) for op in component if _affected(ctx, op))
