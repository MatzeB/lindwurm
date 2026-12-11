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
"""

from __future__ import annotations

from functools import partial

from ir.ir import Operation
from ir.mutate import replace_uses_with
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BuiltinCallProperties,
    CastProperties,
    I_BitCast,
    I_BuiltinCall,
    I_Select,
    SelectProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function
from llvm_ir.types import FunctionType, IntegerType, VectorType, typ_float
from x86.gen.features import X86Feature
from x86.policy import X86Policy

_I16 = IntegerType(16)
_I32 = IntegerType(32)
_FLOATS = VectorType(typ_float, 16)
# The current mode and to nearest, which is the current mode.
_CURRENT = 4
_NEAREST = 8
_ROUNDING = {9: "llvm.floor.v16f32", 10: "llvm.ceil.v16f32", 11: "llvm.trunc.v16f32"}
# The source and result lanes of each, and whether it rounds: VCVTPH2PS is
# exact, its rounding argument only suppresses exceptions (8).
_CONVERSIONS = {
    "llvm.x86.avx512.mask.cvtps2dq.512": (_FLOATS, VectorType(_I32, 16), True),
    "llvm.x86.avx512.mask.vcvtph2ps.512": (VectorType(_I16, 16), _FLOATS, False),
}


def masked_conversion_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(partial(_rewrite, policy), callees=tuple(_CONVERSIONS))


def canonical_conversion(call: Operation) -> bool:
    """Whether `call` converts all lanes in the current rounding mode."""
    _, _, mask, rounding = g.call_arguments(call)
    return g.int_constant(mask) == -1 and g.int_constant(rounding) == _CURRENT


def _rewrite(policy: X86Policy, _ctx: RewriteContext, call: Operation) -> bool:
    name = call.props(BuiltinCallProperties).callee_name
    if X86Feature.FeatureAVX512 not in policy.features:
        raise ValueError(f"{name} requires the avx512f target feature")
    source_type, result_type, rounds = _CONVERSIONS[name]
    function_type = g.call_properties(call).function_type
    arguments = g.call_arguments(call)
    if function_type != FunctionType(
        result_type, (source_type, result_type, _I16, _I32), False
    ):
        raise ValueError(f"Invalid signature for {name}")
    if canonical_conversion(call):
        return False
    source, passthru, mask, rounding_value = arguments
    rounding = g.int_constant(rounding_value)
    if rounding not in (_CURRENT, _NEAREST, *(_ROUNDING if rounds else ())):
        raise ValueError(f"{name} needs a constant rounding of 4 or 8 to 11")
    function = function_of(call)
    block = call.block
    if rounding in _ROUNDING:
        signature = FunctionType(source_type, (source_type,), False)
        callee = declare_function(function, _ROUNDING[rounding], signature)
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
        build_iconst(function, _I16, -1),
        build_iconst(function, _I32, _CURRENT),
    )
    for operand, value in zip(call.operands, canonical, strict=False):
        operand.set(value)
    if g.int_constant(mask) == -1:
        return True
    converted = call.results[0]
    lanes = build_value(
        block, I_BitCast, VectorType(IntegerType(1), 16), (mask,), CastProperties()
    )
    select = g.operation(
        build_value(
            block,
            I_Select,
            result_type,
            (lanes, converted, passthru),
            SelectProperties(),
        )
    )
    replace_uses_with(converted, select.results[0])
    select.operands[1].set(converted)
    return True
