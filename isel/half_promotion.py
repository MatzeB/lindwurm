"""`half` and `bfloat` as their i16 bits in generic MIR, for a target without
arithmetic of them, as LLVM's SoftPromoteHalf type action does.

A target that has no 16-bit floating-point registers holds these values as
integers: loads and stores move i16, `bitcast` to and from i16 goes away,
and what computes with them converts to `float` and back:

    %h = load half, ptr %p                %b = load i16, ptr %p
    %f = fpext half %h to double     ->   %f = fpext float (to_float %b) to double
    %c = fcmp olt half %h, %g             %c = fcmp olt float (fpext %h), (fpext %g)

The conversions are the target's (`HalfConversions`): by default the
integer arithmetic of isel/half_bits.py, `to_float()` and `from_float()`;
an instruction or a runtime call where the target has one, as x86's F16C
or `__extendhfsf2`. `fptrunc` of a `float` rounds once; one of a `double`
would round twice through `float` and needs the target's own conversion
(`__truncdfhf2`). Lanes the target has no vector conversion for convert
one by one.
`fcmp` compares the exact `float` values; `fadd`, `fsub`, `fmul`, `fdiv`,
`frem` and the math intrinsics of `_THROUGH_FLOAT` compute in `float` and
round back, `llvm.fma` in `double`, where the product and the sum are exact.
`fneg`, `llvm.fabs` and `llvm.copysign` change the sign bit, a `select`
chooses between bits, and lanes are extracted, inserted and shuffled as
bits. Casts from and to integers go through `float`. Arguments, returns and
block arguments keep their type.
`half_promotion_rules()` gives the rewrite rules.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from dataclasses import dataclass
from functools import partial

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import (
    build_call,
    build_call_properties,
    callee_name,
    callee_properties,
)
from isel.generic_build import (
    build_constant,
    build_fconst,
    build_iconst,
    build_poison,
    build_splat,
    build_value,
    build_values,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    LoadProperties,
    SelectProperties,
)
from isel.half_bits import HALF_TYPES, from_float, to_float
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import (
    ConstantFP,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.float_format import FORMATS, convert
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    Type,
    VectorType,
    typ_double,
    typ_float,
    typ_half,
)
from mir.arbitrary import arbitrary_state
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state

_I16 = IntegerType(16)


def _no_vectors(_block: Block, _typ: Type, _bits: Value) -> Value | None:
    return None


def _no_double(_block: Block, _typ: Type, _value: Value) -> Value | None:
    return None


@dataclass(frozen=True, slots=True)
class HalfConversions:
    """How the target converts: `to_float(block, typ, bits)` gives the
    `float` of the i16 `bits` of a `typ` (`half` or `bfloat`) value,
    `from_float(block, typ, value)` the i16 bits nearest to a `float`,
    `from_double(block, typ, value)` those nearest to a `double`, rounded
    once, or None where the target has no such conversion, and
    `vector_to_float(block, typ, bits)` and
    `vector_from_float(block, typ, value)` the same for `<N x i16>` bits
    and `<N x float>` lanes, or None where the target converts these lanes
    one by one."""

    to_float: Callable[[Block, Type, Value], Value] = to_float
    from_float: Callable[[Block, Type, Value], Value] = from_float
    from_double: Callable[[Block, Type, Value], Value | None] = _no_double
    vector_to_float: Callable[[Block, Type, Value], Value | None] = _no_vectors
    vector_from_float: Callable[[Block, Type, Value], Value | None] = _no_vectors


def _element(typ: Type) -> Type:
    return typ.element_type if isinstance(typ, VectorType) else typ


def _bits_type(typ: Type) -> Type:
    if isinstance(typ, VectorType):
        return VectorType(_I16, typ.num_elements)
    return _I16


def _is_half(typ: Type) -> bool:
    return _element(typ) in HALF_TYPES


def bits_of(block: Block, value: Value) -> Value:
    """The i16 bits, or lanes of them, of a `half` or `bfloat` `value`: what
    a bitcast made it from where that has the bits' width, poison for an
    undefined value, a scalar constant's encoding, else a bitcast."""
    typ = _bits_type(g.value_type(value))
    if g.matches(value, ops.I_BitCast):
        source = g.input_value(value, 0)
        if g.value_type(source) == typ:
            return source
        value = source
    if g.is_undef_or_poison(value):
        return build_poison(function_of(block), typ)
    encoding = g.float_constant_bits(value)
    if encoding is not None and typ == _I16:
        signed = encoding - (1 << 16) if encoding >> 15 else encoding
        return build_iconst(function_of(block), _I16, signed)
    return build_value(block, ops.I_BitCast, typ, (value,), CastProperties())


def _from_bits(block: Block, typ: Type, bits: Value) -> Value:
    return build_value(block, ops.I_BitCast, typ, (bits,), CastProperties())


def _drop_unread(value: Value) -> None:
    """Remove the pure operation of `value` once nothing reads it: a
    `half` value left behind must not reach the target's type checks."""
    if (
        isinstance(value.owner, Operation)
        and value.owner.name in (ops.I_BitCast, ops.I_ShuffleVector)
        and not any(result.uses for result in value.owner.results)
    ):
        invalidate_operation(value.owner)


def _promote_load(_ctx: RewriteContext, load: Operation) -> bool:
    typ = g.value_type(load.results[0])
    if not _is_half(typ):
        return False
    pointer, state = (operand.value for operand in load.operands)
    bits, new_state = build_values(
        load.block,
        ops.I_Load,
        (_bits_type(typ), type_state),
        (pointer, state),
        load.props(LoadProperties),
    )
    replace_uses_with(load.results[0], _from_bits(load.block, typ, bits))
    replace_uses_with(load.results[1], new_state)
    invalidate_operation(load)
    return True


def _promote_store(_ctx: RewriteContext, store: Operation) -> bool:
    value = store.operands[0].value
    typ = g.value_type(value)
    if not _is_half(typ):
        return False
    constant = g.payload(value)
    if isinstance(constant, ConstantVector) and all(
        isinstance(lane, (ConstantFP, UndefValue)) for lane in constant.operands
    ):
        lanes = [
            ConstantInt(_I16, (lane.bits ^ 0x8000) - 0x8000)
            if isinstance(lane, ConstantFP)
            else type(lane)(_I16)
            for lane in constant.operands
        ]
        bits = ConstantVector(VectorType(_I16, len(lanes)), lanes)
        store.operands[0].set(build_constant(function_of(store.block), bits))
        return True
    store.operands[0].set(bits_of(store.block, value))
    return True


def _lanes(
    block: Block,
    source: Value,
    result_type: VectorType,
    convert: Callable[[Block, Value], Value | None],
) -> Value | None:
    """`convert` of each lane of `source` into `result_type`'s lanes."""
    source_type = g.value_type(source)
    assert isinstance(source_type, VectorType)
    function = function_of(block)
    result = build_poison(function, result_type)
    for lane in range(source_type.num_elements):
        index = build_iconst(function, IntegerType(64), lane)
        element = build_value(
            block,
            ops.I_ExtractElement,
            source_type.element_type,
            (source, index),
            MIOperationProperties(),
        )
        converted = convert(block, element)
        if converted is None:
            return None
        result = build_value(
            block,
            ops.I_InsertElement,
            result_type,
            (result, converted, index),
            MIOperationProperties(),
        )
    return result


def _lane_to_float(
    conversions: HalfConversions, element: Type, block: Block, lane: Value
) -> Value:
    return conversions.to_float(block, element, lane)


def _lane_from_wide(
    conversions: HalfConversions,
    element: Type,
    single: bool,
    block: Block,
    value: Value,
) -> Value | None:
    if single:
        return conversions.from_float(block, element, value)
    return conversions.from_double(block, element, value)


def _promote_fpext(
    conversions: HalfConversions, _ctx: RewriteContext, extend: Operation
) -> bool:
    source = extend.operands[0].value
    typ = g.value_type(source)
    if not _is_half(typ):
        return False
    block = extend.block
    encoding = g.float_constant_bits(source)
    if encoding is not None and not isinstance(typ, VectorType):
        # A constant converts exactly here, as LLVM folds it.
        target = g.value_type(extend.results[0])
        bits, _ = convert(encoding, FORMATS[typ], FORMATS[target])
        replace_pure(extend, build_fconst(function_of(block), target, bits))
        return True
    bits = bits_of(block, source)
    element = _element(typ)
    if isinstance(typ, VectorType):
        wide: Type = VectorType(typ_float, typ.num_elements)
        result = conversions.vector_to_float(block, typ, bits) or _lanes(
            block, bits, wide, partial(_lane_to_float, conversions, element)
        )
        assert result is not None
    else:
        result = conversions.to_float(block, typ, bits)
        wide = typ_float
    target = g.value_type(extend.results[0])
    if target != wide:
        result = build_value(block, ops.I_FPExt, target, (result,), CastProperties())
    replace_pure(extend, result)
    _drop_unread(source)
    return True


def _promote_fptrunc(
    conversions: HalfConversions, _ctx: RewriteContext, truncate: Operation
) -> bool:
    """`fptrunc` of `float` lanes or of `double` ones where the target
    rounds those once; through `float` a `double` would round twice."""
    typ = g.value_type(truncate.results[0])
    source = truncate.operands[0].value
    if not _is_half(typ):
        return False
    block = truncate.block
    element = _element(typ)
    single = _element(g.value_type(source)) is typ_float
    scalar = partial(_lane_from_wide, conversions, element, single)
    if isinstance(typ, VectorType):
        bits = (
            conversions.vector_from_float(block, typ, source) if single else None
        ) or _lanes(block, source, VectorType(_I16, typ.num_elements), scalar)
    else:
        bits = scalar(block, source)
    if bits is None:
        return False
    replace_pure(truncate, _from_bits(block, typ, bits))
    return True


def _promote_fcmp(_ctx: RewriteContext, compare: Operation) -> bool:
    """`fcmp` of the two values extended to `float`, which holds them
    exactly; the extensions become conversions in their turn."""
    first, second = g.data_inputs(compare)
    typ = g.value_type(first)
    if not _is_half(typ):
        return False
    block = compare.block
    wide: Type = (
        VectorType(typ_float, typ.num_elements)
        if isinstance(typ, VectorType)
        else typ_float
    )
    first, second = (
        build_value(block, ops.I_FPExt, wide, (value,), CastProperties())
        for value in (first, second)
    )
    replace_pure(
        compare,
        build_value(
            block,
            ops.I_FCmp,
            g.value_type(compare.results[0]),
            (first, second),
            compare.props(CompareProperties),
        ),
    )
    return True


def _promote_shuffle(_ctx: RewriteContext, shuffle: Operation) -> bool:
    """A shuffle of `half` lanes moves their bits."""
    typ = g.value_type(shuffle.results[0])
    if not _is_half(typ):
        return False
    first, second, indices = g.data_inputs(shuffle)
    block = shuffle.block
    bits = build_value(
        block,
        ops.I_ShuffleVector,
        _bits_type(typ),
        (bits_of(block, first), bits_of(block, second), indices),
        shuffle.props(MIOperationProperties),
    )
    replace_pure(shuffle, _from_bits(block, typ, bits))
    for value in (first, second):
        _drop_unread(value)
    return True


def _promote_extract(_ctx: RewriteContext, extract: Operation) -> bool:
    """A `half` lane is the i16 lane of the vector's bits."""
    typ = g.value_type(extract.results[0])
    if not _is_half(typ):
        return False
    vector, index = g.data_inputs(extract)
    block = extract.block
    bits = build_value(
        block,
        ops.I_ExtractElement,
        _I16,
        (bits_of(block, vector), index),
        extract.props(MIOperationProperties),
    )
    replace_pure(extract, _from_bits(block, typ, bits))
    _drop_unread(vector)
    return True


def _promote_insert(_ctx: RewriteContext, insert: Operation) -> bool:
    """The bits of a `half` go into the i16 lane of the vector's bits."""
    typ = g.value_type(insert.results[0])
    if not _is_half(typ):
        return False
    vector, value, index = g.data_inputs(insert)
    block = insert.block
    bits = build_value(
        block,
        ops.I_InsertElement,
        _bits_type(typ),
        (bits_of(block, vector), bits_of(block, value), index),
        insert.props(MIOperationProperties),
    )
    replace_pure(insert, _from_bits(block, typ, bits))
    for source in (vector, value):
        _drop_unread(source)
    return True


def _wide(typ: Type, element: Type = typ_float) -> Type:
    """`typ` with `element` lanes."""
    if isinstance(typ, VectorType):
        return VectorType(element, typ.num_elements)
    return element


def _promote_to_integer(_ctx: RewriteContext, cast: Operation) -> bool:
    """`fptosi` and `fptoui` of the exact `float`."""
    (source,) = g.data_inputs(cast)
    typ = g.value_type(source)
    if not _is_half(typ):
        return False
    wide = build_value(cast.block, ops.I_FPExt, _wide(typ), (source,), CastProperties())
    cast.operands[0].set(wide)
    return True


def _promote_from_integer(_ctx: RewriteContext, cast: Operation) -> bool:
    """`sitofp` and `uitofp` through `float`, as LLVM: exact for `half`,
    whose largest value a `float` holds with all bits below it; a `bfloat`
    of an integer of more than 24 bits rounds twice."""
    typ = g.value_type(cast.results[0])
    if not _is_half(typ):
        return False
    block = cast.block
    name = cast.name
    assert isinstance(name, MIOperationName)
    wide = build_value(
        block, name, _wide(typ), g.data_inputs(cast), cast.props(CastProperties)
    )
    replace_pure(
        cast, build_value(block, ops.I_FPTrunc, typ, (wide,), CastProperties())
    )
    return True


# Intrinsics of one to three `half` values computed in `float` and rounded
# back, as LLVM promotes them.
_THROUGH_FLOAT = (
    "acos",
    "asin",
    "atan",
    "atan2",
    "ceil",
    "cos",
    "cosh",
    "exp",
    "exp10",
    "exp2",
    "floor",
    "log",
    "log10",
    "log2",
    "maximum",
    "maximumnum",
    "maxnum",
    "minimum",
    "minimumnum",
    "minnum",
    "nearbyint",
    "pow",
    "rint",
    "round",
    "roundeven",
    "sin",
    "sinh",
    "sqrt",
    "tan",
    "tanh",
    "trunc",
)
_MINMAX = frozenset(
    ("maximum", "maximumnum", "maxnum", "minimum", "minimumnum", "minnum")
)
_FORMAT_NAMES = {typ_float: "f32", typ_double: "f64"}


def _intrinsic(call: Operation) -> str:
    return call.props(BuiltinCallProperties).callee_name.split(".")[1]


def _call(
    block: Block, stem: str, result: Type, arguments: list[Value], flags: int = 0
) -> Value:
    """The intrinsic `stem`, overloaded by the type of its `arguments`,
    with the arbitrary state the transfer gives such a call."""
    function = function_of(block)
    typ = g.value_type(arguments[0])
    signature = FunctionType(result, (typ,) * len(arguments), False)
    lanes = f"v{typ.num_elements}" if isinstance(typ, VectorType) else ""
    callee = declare_function(
        function, f"{stem}.{lanes}{_FORMAT_NAMES[_element(typ)]}", signature
    )
    call = build_call(
        block,
        result,
        (build_constant(function, callee), *arguments),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": signature,
                "num_arguments": len(arguments),
                "flags": flags,
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    )
    call.add_operand(arbitrary_state(function))
    call.add_result(type_state)
    return call.results[0]


def _promote_math(
    conversions: HalfConversions, _ctx: RewriteContext, call: Operation
) -> bool:
    """The intrinsics of `_THROUGH_FLOAT` in `float`. `llvm.fma` in
    `double`, whose one rounding back needs the target's `from_double`;
    `llvm.fmuladd` as the two operations, which round one by one, as llc."""
    typ = g.value_type(call.results[0])
    if not _is_half(typ):
        return False
    block = call.block
    intrinsic = _intrinsic(call)
    arguments = list(g.call_arguments(call))
    if intrinsic == "fmuladd":
        first, second, third = arguments
        product = build_value(
            block, ops.I_FMul, typ, (first, second), BinOpProperties()
        )
        replace_pure(
            call,
            build_value(block, ops.I_FAdd, typ, (product, third), BinOpProperties()),
        )
        return True
    element: Type = typ_float
    if intrinsic == "fma":
        if conversions.from_double is _no_double:
            return False
        element = typ_double
    wide = _wide(typ, element)
    result = _call(
        block,
        f"llvm.{intrinsic}",
        wide,
        [
            build_value(block, ops.I_FPExt, wide, (value,), CastProperties())
            for value in arguments
        ],
        # What a `half` minimum or maximum may assume holds in `float`.
        g.call_properties(call).flags if intrinsic in _MINMAX else 0,
    )
    replace_pure(
        call, build_value(block, ops.I_FPTrunc, typ, (result,), CastProperties())
    )
    return True


def _promote_sign(_ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.fabs` clears the sign bit, `llvm.copysign` takes the second
    argument's."""
    typ = g.value_type(call.results[0])
    if not _is_half(typ):
        return False
    block = call.block
    function = function_of(block)
    bits_type = _bits_type(typ)
    assert isinstance(bits_type, IntegerType | VectorType)
    arguments = g.call_arguments(call)
    parts = [
        build_value(
            block,
            ops.I_And,
            bits_type,
            (bits_of(block, value), build_splat(function, bits_type, mask)),
            BinOpProperties(),
        )
        for value, mask in zip(arguments, (0x7FFF, -0x8000), strict=False)
    ]
    bits = parts[0]
    if len(parts) == 2:
        bits = build_value(block, ops.I_Or, bits_type, tuple(parts), BinOpProperties())
    replace_pure(call, _from_bits(block, typ, bits))
    for value in arguments:
        _drop_unread(value)
    return True


def _promote_arithmetic(_ctx: RewriteContext, operation: Operation) -> bool:
    """`fadd`, `fsub`, `fmul` and `fdiv` in `float`, rounded back: `float`
    has more than twice the precision plus two bits, so rounding twice
    gives the correctly rounded result, as LLVM promotes them. The exact
    `frem` is a `half` itself."""
    typ = g.value_type(operation.results[0])
    if not _is_half(typ):
        return False
    block = operation.block
    wide = _wide(typ)
    first, second = (
        build_value(block, ops.I_FPExt, wide, (value,), CastProperties())
        for value in g.data_inputs(operation)
    )
    name = operation.name
    assert isinstance(name, MIOperationName)
    result = build_value(
        block,
        name,
        wide,
        (first, second),
        operation.props(BinOpProperties),
    )
    replace_pure(
        operation,
        build_value(block, ops.I_FPTrunc, typ, (result,), CastProperties()),
    )
    return True


def _promote_fneg(_ctx: RewriteContext, negate: Operation) -> bool:
    """`fneg` flips the sign bit."""
    typ = g.value_type(negate.results[0])
    if not _is_half(typ):
        return False
    block = negate.block
    (source,) = g.data_inputs(negate)
    bits_type = _bits_type(typ)
    assert isinstance(bits_type, IntegerType | VectorType)
    bits = build_value(
        block,
        ops.I_Xor,
        bits_type,
        (
            bits_of(block, source),
            build_splat(function_of(block), bits_type, -0x8000),
        ),
        BinOpProperties(),
    )
    replace_pure(negate, _from_bits(block, typ, bits))
    _drop_unread(source)
    return True


def _promote_select(_ctx: RewriteContext, select: Operation) -> bool:
    """A select of `half` values chooses between their bits."""
    typ = g.value_type(select.results[0])
    if not _is_half(typ):
        return False
    condition, first, second = g.data_inputs(select)
    block = select.block
    bits = build_value(
        block,
        ops.I_Select,
        _bits_type(typ),
        (condition, bits_of(block, first), bits_of(block, second)),
        select.props(SelectProperties),
    )
    replace_pure(select, _from_bits(block, typ, bits))
    for value in (first, second):
        _drop_unread(value)
    return True


def _fold_bits(_ctx: RewriteContext, bitcast: Operation) -> bool:
    """`bitcast (bitcast x to half) to i16` is x, and so for lanes; one
    of a vector of another kind becomes a bitcast of it, the `half` one
    left unread."""
    source = bitcast.operands[0].value
    if not _is_half(g.value_type(source)) or not g.matches(source, ops.I_BitCast):
        return False
    inner = g.input_value(source, 0)
    if g.value_type(inner) == g.value_type(bitcast.results[0]):
        replace_pure(bitcast, inner)
    else:
        bitcast.operands[0].set(inner)
    if not g.operation(source).results[0].uses:
        invalidate_operation(g.operation(source))
    return True


def _float_name(name: str) -> str:
    """The name of an intrinsic overloaded by `half` or `bfloat`, for
    `float`: `llvm.ldexp.v4f16.v4i32` gives `llvm.ldexp.v4f32.v4i32`."""
    return re.sub(r"\.(v\d+)?b?f16(?=\.|$)", r".\1f32", name)


def _promote_scaling(_ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.ldexp` and `llvm.powi`, with an integer besides the `half`, in
    `float`."""
    typ = g.value_type(call.results[0])
    if not _is_half(typ) or g.call_properties(call).bundles:
        return False
    block = call.block
    function = function_of(block)
    source, integer = g.call_arguments(call)
    wide = _wide(typ)
    signature = FunctionType(wide, (wide, g.value_type(integer)), False)
    callee = declare_function(function, _float_name(callee_name(call)), signature)
    extended = build_value(block, ops.I_FPExt, wide, (source,), CastProperties())
    promoted = build_call(
        block,
        wide,
        (build_constant(function, callee), extended, integer),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "function_type": signature,
                "num_arguments": 2,
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    )
    promoted.add_operand(arbitrary_state(function))
    promoted.add_result(type_state)
    result = build_value(
        block, ops.I_FPTrunc, typ, (promoted.results[0],), CastProperties()
    )
    replace_pure(call, result)
    return True


def _promote_minmax_reduction(_ctx: RewriteContext, call: Operation) -> bool:
    """A minimum or maximum of `half` lanes, which `float` holds exactly."""
    typ = g.value_type(call.results[0])
    if typ not in HALF_TYPES:
        return False
    (source,) = g.call_arguments(call)
    block = call.block
    wide = _wide(g.value_type(source))
    extended = build_value(block, ops.I_FPExt, wide, (source,), CastProperties())
    stem = callee_name(call).rsplit(".", 1)[0]
    flags = g.call_properties(call).flags
    result = _call(block, stem, typ_float, [extended], flags)
    replace_pure(
        call, build_value(block, ops.I_FPTrunc, typ, (result,), CastProperties())
    )
    return True


def _promote_integer_conversion_intrinsic(
    _ctx: RewriteContext, operation: Operation
) -> bool:
    props = operation.props(BuiltinCallProperties)
    (source,) = g.call_arguments(operation)
    typ = g.value_type(source)
    if not _is_half(typ) or props.bundles:
        return False
    block = operation.block
    wide = _wide(typ)
    extended = build_value(block, ops.I_FPExt, wide, (source,), CastProperties())
    name = _float_name(callee_name(operation))
    signature = FunctionType(props.function_type.return_type, (wide,), False)
    target = declare_function(function_of(block), name, signature)
    operation.properties = callee_properties(target, props)
    operation.operands[0].set(extended)
    return True


def _upgrade_fp16_conversion(_ctx: RewriteContext, operation: Operation) -> bool:
    """LLVM 21's half conversions read or return the i16 encoding."""
    (source,) = g.call_arguments(operation)
    result_type = g.value_type(g.result_value(operation))
    source_type = g.value_type(source)
    block = operation.block
    if callee_name(operation).startswith("llvm.convert.from.fp16."):
        if source_type != _I16 or result_type not in (typ_float, typ_double):
            return False
        bits = build_value(block, ops.I_BitCast, typ_half, (source,), CastProperties())
        result = build_value(block, ops.I_FPExt, result_type, (bits,), CastProperties())
    else:
        if source_type not in (typ_float, typ_double) or result_type != _I16:
            return False
        half = build_value(block, ops.I_FPTrunc, typ_half, (source,), CastProperties())
        result = build_value(block, ops.I_BitCast, _I16, (half,), CastProperties())
    replace_pure(operation, result)
    return True


def half_promotion_rules(
    conversions: HalfConversions | None = None,
) -> tuple[RewriteRule[RewriteContext], ...]:
    """The rules that hold `half` and `bfloat` as bits, converting with
    `conversions`, by default `HalfConversions()`."""
    if conversions is None:
        conversions = HalfConversions()
    return (
        RewriteRule(
            _upgrade_fp16_conversion,
            callee_prefixes=("llvm.convert.from.fp16.", "llvm.convert.to.fp16."),
        ),
        RewriteRule(_promote_load, operations=(ops.I_Load,)),
        RewriteRule(_promote_store, operations=(ops.I_Store,)),
        RewriteRule(partial(_promote_fpext, conversions), operations=(ops.I_FPExt,)),
        RewriteRule(
            partial(_promote_fptrunc, conversions), operations=(ops.I_FPTrunc,)
        ),
        RewriteRule(_promote_fcmp, operations=(ops.I_FCmp,)),
        RewriteRule(_promote_shuffle, operations=(ops.I_ShuffleVector,)),
        RewriteRule(
            _promote_arithmetic,
            operations=(ops.I_FAdd, ops.I_FSub, ops.I_FMul, ops.I_FDiv, ops.I_FRem),
        ),
        RewriteRule(_promote_extract, operations=(ops.I_ExtractElement,)),
        RewriteRule(_promote_insert, operations=(ops.I_InsertElement,)),
        RewriteRule(_promote_to_integer, operations=(ops.I_FPToSI, ops.I_FPToUI)),
        RewriteRule(_promote_from_integer, operations=(ops.I_SIToFP, ops.I_UIToFP)),
        RewriteRule(
            partial(_promote_math, conversions),
            callee_prefixes=tuple(
                f"llvm.{name}." for name in (*_THROUGH_FLOAT, "fma", "fmuladd")
            ),
        ),
        RewriteRule(_promote_scaling, callee_prefixes=("llvm.ldexp.", "llvm.powi.")),
        RewriteRule(
            _promote_minmax_reduction,
            callee_prefixes=tuple(
                f"llvm.vector.reduce.{kind}."
                for kind in ("fmax", "fmin", "fmaximum", "fminimum")
            ),
        ),
        RewriteRule(_promote_sign, callee_prefixes=("llvm.fabs.", "llvm.copysign.")),
        RewriteRule(_promote_fneg, operations=(ops.I_FNeg,)),
        RewriteRule(_promote_select, operations=(ops.I_Select,)),
        RewriteRule(_fold_bits, operations=(ops.I_BitCast,)),
        RewriteRule(
            _promote_integer_conversion_intrinsic,
            callee_prefixes=(
                "llvm.fptosi.sat.",
                "llvm.fptoui.sat.",
                "llvm.lrint.",
                "llvm.llrint.",
                "llvm.lround.",
                "llvm.llround.",
            ),
        ),
    )
