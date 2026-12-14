"""Bring the AVX-512 masked conversion intrinsics to the one form selection
takes: all lanes, in the current rounding mode.

`llvm.x86.avx512.mask.cvtps2dq.512(a, src, mask, rounding)` converts the
`float` lanes of `a` to i32 lanes where the i16 `mask` has their bit set
and keeps `src`'s elsewhere, rounding as `rounding` says: 4 in the current
mode, 8 to nearest (the default mode, which code is compiled for: `fpext`
and the others assume it too), 9 down, 10 up, 11 towards zero, the last
three suppressing exceptions. That is

    %r = call @llvm.x86.avx512.mask.cvtps2dq.512(round(a), poison, -1, 4)
    select (bitcast mask to <16 x i1>), %r, src

with `round` `llvm.floor`, `llvm.ceil` or `llvm.trunc` for 9, 10 and 11,
whose result converts exactly; the select goes where the mask has a
clear bit. Selection takes that form as `vcvtps2dq` of a ZMM register
(x86/isel/_isel_simd.py), and a graph without ZMM pieces as two
`llvm.x86.avx.cvt.ps2dq.256` (x86/isel/wide_intrinsics.py), as Clang's
`_mm512_cvtps_epi32()` and `_mm512_cvt_roundps_epi32()` call it.

`llvm.x86.avx512bf16.mask.cvtneps2bf16.128(a, src, mask)`, which Clang emits
for `_mm_cvtneps_pbh()` too, becomes `llvm.x86.vcvtneps2bf16128(a)` and the
select of its four low lanes; the four high ones are zero in either.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operand, Operation, OpOperand, Value
from ir.mutate import replace_uses_with
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_splat,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    I_BitCast,
    I_BuiltinCall,
    I_Constant,
    I_FPExt,
    I_Select,
    I_ShuffleVector,
    SelectProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, VectorType, typ_float
from mir.mioperation import MIOperationProperties
from x86.gen.features import X86Feature
from x86.isel.simd_intrinsics import (
    MASKED_CONVERSIONS_ROUND,
    SIMD_INTRINSICS,
    SimdKind,
)
from x86.policy import X86Policy

_I32 = IntegerType(32)
# The current mode and to nearest, which is the current mode.
_CURRENT = 4
_NEAREST = 8
_ROUNDING = {9: "llvm.floor", 10: "llvm.ceil", 11: "llvm.trunc"}
_EXTEND = "llvm.x86.avx512.mask.cvtps2pd.512"
# The masked conversions: those of SIMD_INTRINSICS with a pass-through and
# a mask after the source.
_CONVERSIONS = tuple(
    name
    for name, intrinsic in SIMD_INTRINSICS.items()
    if intrinsic.kind is SimdKind.CONVERT and len(intrinsic.arguments) >= 3
)


def masked_conversion_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(partial(_rewrite, policy), callees=_CONVERSIONS)


_NARROW_MASKED = "llvm.x86.avx512bf16.mask.cvtneps2bf16.128"
_NARROW = "llvm.x86.vcvtneps2bf16128"


def narrow_masked_bfloat_rule() -> RewriteRule[RewriteContext]:
    return RewriteRule(_narrow_bfloat, callees=(_NARROW_MASKED,))


def classify_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(partial(_classify, policy), callees=tuple(_CLASSIFY))


_CLASSIFY = {
    name.replace(".mask.", "."): name
    for name, intrinsic in SIMD_INTRINSICS.items()
    if intrinsic.kind is SimdKind.CLASSIFY
}


def _classify(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    """`llvm.x86.avx512.fpclass.*` as the i1 lanes of the integer VFPCLASS
    gives."""
    name = call.props(BuiltinCallProperties).callee_name
    intrinsic = SIMD_INTRINSICS[_CLASSIFY[name]]
    if intrinsic.feature not in policy.features:
        raise ValueError(f"{name} requires the {intrinsic.spelling} target feature")
    source_type = intrinsic.arguments[0]
    assert isinstance(source_type, VectorType)
    if g.call_properties(call).function_type != FunctionType(
        VectorType(IntegerType(1), source_type.num_elements),
        intrinsic.arguments,
        False,
    ):
        raise ValueError(f"Invalid signature for {name}")
    function = function_of(call)
    signature = FunctionType(intrinsic.result, intrinsic.arguments, False)
    bits = build_call(
        call.block,
        intrinsic.result,
        (
            build_constant(
                function, declare_function(function, _CLASSIFY[name], signature)
            ),
            *g.call_arguments(call),
        ),
        build_call_properties(
            I_BuiltinCall,
            {
                "function_type": signature,
                "num_arguments": 2,
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    ).results[0]
    for use in list(call.results[0].uses):
        if (integer := _integer_of(use, source_type.num_elements)) is not None:
            replace_pure(integer, bits)
    replace_pure(call, _mask_lanes(call, bits, source_type.num_elements))
    return True


def _integer_of(use: Operand, lanes: int) -> Operation | None:
    """The `bitcast` to an integer of the i1 `lanes` that `use` reads, or of
    eight with zeros above them, as Clang widens two or four for a
    `__mmask8`: the bits that VFPCLASS gives already."""
    if not isinstance(use, OpOperand):
        return None
    reader = use.owner
    if lanes < 8:
        if reader.name is not I_ShuffleVector or reader.operands[0] is not use:
            return None
        widened = reader.results[0]
        order = g.vector_mask(widened)
        payload = g.data_inputs(reader)[1]
        if (
            order is None
            or len(order) != 8
            or list(order[:lanes]) != list(range(lanes))
            or any(lane is None or lane < lanes for lane in order[lanes:])
            or not g.matches(payload, I_Constant)
            or not isinstance(g.payload(payload), ConstantAggregateZero)
            or len(widened.uses) != 1
        ):
            return None
        (only,) = widened.uses
        if not isinstance(only, OpOperand):
            return None
        reader = only.owner
    if reader.name is I_BitCast and g.value_type(reader.results[0]) == IntegerType(
        max(8, lanes)
    ):
        return reader
    return None


def canonical_conversion(call: Operation) -> bool:
    """Whether `call` converts all lanes in the current rounding mode."""
    _, _, mask, *rounding = g.call_arguments(call)
    return g.int_constant(mask) == -1 and all(
        g.int_constant(value) == _CURRENT for value in rounding
    )


def _rewrite(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    name = call.props(BuiltinCallProperties).callee_name
    if X86Feature.FeatureAVX512 not in policy.features:
        raise ValueError(f"{name} requires the avx512f target feature")
    intrinsic = SIMD_INTRINSICS[name]
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    if function_type != FunctionType(intrinsic.result, intrinsic.arguments, False):
        raise ValueError(f"Invalid signature for {name}")
    if name == _EXTEND:
        return _extend(call)
    if canonical_conversion(call):
        return False
    source, passthru, mask, *rounding_value = arguments
    source_type = intrinsic.arguments[0]
    result_type = intrinsic.result
    mask_type = intrinsic.arguments[2]
    assert isinstance(result_type, VectorType) and isinstance(mask_type, IntegerType)
    rounding = g.int_constant(rounding_value[0]) if rounding_value else _CURRENT
    rounds = name in MASKED_CONVERSIONS_ROUND
    if rounding not in (_CURRENT, _NEAREST, *(_ROUNDING if rounds else ())):
        raise ValueError(
            f"{name} needs a constant rounding of 4 or 8" + (" to 11" if rounds else "")
        )
    function = function_of(call)
    block = call.block
    if rounding in _ROUNDING:
        signature = FunctionType(source_type, (source_type,), False)
        assert isinstance(source_type, VectorType)
        element = "f32" if source_type.element_type is typ_float else "f64"
        callee = declare_function(
            function,
            f"{_ROUNDING[rounding]}.v{source_type.num_elements}{element}",
            signature,
        )
        source = build_call(
            block,
            source_type,
            (build_constant(function, callee), source),
            build_call_properties(
                I_BuiltinCall,
                {
                    "function_type": signature,
                    "num_arguments": 1,
                    "attributes": UNORDERED_ATTRIBUTES,
                },
            ),
        ).results[0]
    canonical = (
        source,
        build_poison(function, result_type),
        build_iconst(function, mask_type, -1),
        *(build_iconst(function, _I32, _CURRENT) for _ in rounding_value),
    )
    for operand, value in zip(call.operands, canonical, strict=False):
        operand.set(value)
    if g.int_constant(mask) == -1:
        return True
    converted = call.results[0]
    assert isinstance(source_type, VectorType)
    select = g.operation(
        _select(call, converted, mask, passthru, source_type.num_elements)
    )
    replace_uses_with(converted, select.results[0])
    select.operands[1].set(converted)
    return True


def _narrow_bfloat(_ctx: RewriteContext, call: Operation) -> bool:
    """`vcvtneps2bf16` of four lanes under a mask `<4 x i1>`."""
    intrinsic = SIMD_INTRINSICS[_NARROW]
    result_type = intrinsic.result
    masks = VectorType(IntegerType(1), 4)
    if g.call_properties(call).function_type != FunctionType(
        result_type, (*intrinsic.arguments, result_type, masks), False
    ):
        raise ValueError(f"Invalid signature for {_NARROW_MASKED}")
    source, passthru, mask = g.call_arguments(call)
    function = function_of(call)
    block = call.block
    signature = FunctionType(result_type, intrinsic.arguments, False)
    callee = declare_function(function, _NARROW, signature)
    converted = build_call(
        block,
        result_type,
        (build_constant(function, callee), source),
        build_call_properties(
            I_BuiltinCall,
            {
                "function_type": signature,
                "num_arguments": 1,
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    ).results[0]
    lanes = build_value(
        block,
        I_ShuffleVector,
        VectorType(IntegerType(1), 8),
        (
            mask,
            build_splat(function, masks, 1),
            build_constant(
                function,
                ConstantVector(
                    VectorType(_I32, 8), [ConstantInt(_I32, i) for i in range(8)]
                ),
            ),
        ),
        MIOperationProperties(),
    )
    replace_pure(
        call,
        build_value(
            block,
            I_Select,
            result_type,
            (lanes, converted, passthru),
            SelectProperties(),
        ),
    )
    return True


def _extend(call: Operation) -> bool:
    """`cvtps2pd` is exact, so its rounding does not matter: an `fpext`."""
    source, passthru, mask, rounding = g.call_arguments(call)
    if g.int_constant(rounding) not in (_CURRENT, _NEAREST):
        raise ValueError(f"{_EXTEND} needs a constant rounding of 4 or 8")
    result_type = g.value_type(passthru)
    value = build_value(call.block, I_FPExt, result_type, (source,), CastProperties())
    if g.int_constant(mask) != -1:
        value = _select(call, value, mask, passthru)
    replace_pure(call, value)
    return True


def _mask_lanes(call: Operation, mask: Value, count: int) -> Value:
    """The low `count` bits of the integer `mask` as i1 lanes."""
    function = function_of(call)
    bits = g.value_type(mask)
    assert isinstance(bits, IntegerType)
    typ = VectorType(IntegerType(1), bits.bits)
    lanes = build_value(call.block, I_BitCast, typ, (mask,), CastProperties())
    if bits.bits == count:
        return lanes
    return build_value(
        call.block,
        I_ShuffleVector,
        VectorType(IntegerType(1), count),
        (
            lanes,
            build_poison(function, typ),
            build_constant(
                function,
                ConstantVector(
                    VectorType(_I32, count),
                    [ConstantInt(_I32, i) for i in range(count)],
                ),
            ),
        ),
        MIOperationProperties(),
    )


def _select(
    call: Operation,
    value: Value,
    mask: Value,
    passthru: Value,
    converted: int | None = None,
) -> Value:
    """`value` where `mask` has a lane's bit set, `passthru` elsewhere. Only
    the low `converted` lanes are under the mask, where there are fewer than
    lanes: those above, zero in `value`, are zero."""
    function = function_of(call)
    block = call.block
    result_type = g.value_type(value)
    mask_type = g.value_type(mask)
    assert isinstance(result_type, VectorType) and isinstance(mask_type, IntegerType)
    lanes = build_value(
        block,
        I_BitCast,
        VectorType(IntegerType(1), mask_type.bits),
        (mask,),
        CastProperties(),
    )
    count = result_type.num_elements
    if converted is None or converted > count:
        converted = count
    if mask_type.bits != count or converted != count:
        # An i8 mask of two or four lanes: its low bits. Above them, set.
        bits = VectorType(IntegerType(1), mask_type.bits)
        lanes = build_value(
            block,
            I_ShuffleVector,
            VectorType(IntegerType(1), count),
            (
                lanes,
                build_poison(function, bits)
                if converted == count
                else build_splat(function, bits, 1),
                build_constant(
                    function,
                    ConstantVector(
                        VectorType(_I32, count),
                        [
                            ConstantInt(_I32, i if i < converted else mask_type.bits)
                            for i in range(count)
                        ],
                    ),
                ),
            ),
            MIOperationProperties(),
        )
    return build_value(
        block, I_Select, result_type, (lanes, value, passthru), SelectProperties()
    )
