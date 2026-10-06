"""Legalize fixed vectors in unscheduled generic MIR using a target policy.

Run before scalar type/operation legalization and ABI materialization. Legal
packed operations stay intact; unsupported graphs become scalar lanes, while
wide memory-only graphs split into target-sized pieces. Block arguments and
edges carry the pieces through loops. Loads keep their incoming state and join
piece outputs; stores and potentially trapping lane operations remain serial.
The LLVM graph is retained only as provenance and is never modified.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from math import gcd

from ir.ir import Block, Operation, OperationName, Value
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


def _affected(ctx: Context, operation: Operation) -> bool:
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
    elif name in (ops.I_ExtractElement, ops.I_InsertElement):
        _index(g.data_inputs(operation)[-1])
    elif name is ops.I_ShuffleVector:
        assert g.vector_mask(operation.results[0]) is not None
    elif ctx.scalar and name in _LANEWISE | {ops.I_GetElementPtr}:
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


def _extract(ctx: Context, anchor: Operation, value: Value, number: int) -> Value:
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


def _shuffle(ctx: Context, anchor: Operation) -> Value:
    mask = g.vector_mask(anchor.results[0])
    assert mask is not None
    inputs = g.data_inputs(anchor)
    source_type = g.value_type(inputs[0])
    assert isinstance(source_type, VectorType)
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
    typ = g.value_type(anchor.results[0])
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
    if name is ops.I_ExtractElement:
        result = _extract(ctx, operation, inputs[0], _index(inputs[1]))
    elif not ctx.scalar and name is ops.I_ShuffleVector:
        result = _shuffle(ctx, operation)
    elif isinstance(typ, VectorType):
        if ctx.scalar:
            for n in range(typ.num_elements):
                _piece(ctx, operation.results[0], n)
        return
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


def _run(ctx: Context) -> bool:
    operations = [op for block in ctx.function for op in block]
    affected = [op for op in operations if _affected(ctx, op)]
    arguments = [
        arg for block in ctx.function for arg in block.arguments if _split(ctx, arg)
    ]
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
    # Disconnect the old graph before removing vector arguments and cycles.
    for operation in affected:
        remove_operands(operation, 0, len(operation.operands))
    for argument in arguments:
        remove_block_argument(argument)
    assert all(not argument.uses for argument in arguments)
    for operation in affected:
        invalidate_operation(operation)
    for operation in operations:
        if operation.name in _CONSTANTS and not any(r.uses for r in operation.results):
            invalidate_operation(operation)
    return True


def legalize_vectors(
    function: MIFunction,
    policy: VectorLegalizationPolicy,
    layout: DataLayout,
    *,
    parallel_loads: bool = True,
) -> bool:
    """Apply target vector choices before generic scalar legalization."""
    scalar = any(policy.scalarize(op, layout) for block in function for op in block)
    ctx = Context(function, policy, layout, scalar, parallel_loads)
    if not scalar and not _pieces_suffice(ctx):
        ctx.scalar = True
    return _run(ctx)


# What splitting into the policy's pieces can rewrite; anything else a split
# value reaches takes the scalar fallback.
_PIECE_OPERATIONS = frozenset(
    (
        ops.I_Load,
        ops.I_Store,
        ops.I_ExtractElement,
        ops.I_InsertElement,
        ops.I_ShuffleVector,
    )
)


def _pieces_suffice(ctx: Context) -> bool:
    """Whether every operation splitting touches has a form for pieces.

    A wide value can reach an operation the policy accepts at its own width:
    mafft converts `<4 x double>` loads with `fptrunc` to `<4 x float>`,
    whose 128-bit result is legal, but the loads split into two pieces and a
    conversion of pieces has no rewrite. The graph is then scalarized, as it
    would be for an operation the policy rejects.
    """
    return all(
        op.name in _PIECE_OPERATIONS
        for block in ctx.function
        for op in block
        if _affected(ctx, op)
    )
