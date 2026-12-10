"""Fold the literal lanes of the unsigned-byte multiply-add intrinsics.

`llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> <1, 2, ...>, <16 x i8> <3, 4, ...>)`
becomes `<8 x i16> <11, ...>`: each lane the saturated sum of a pair of
unsigned-times-signed byte products. Their selection is that of
`SIMD_INTRINSICS` (x86/isel/simd_intrinsics.py), which lists them."""

from __future__ import annotations

from functools import partial

from ir.ir import Operation, Value
from isel import matchers as g
from isel.generic_build import build_constant, function_of
from isel.generic_ops import BuiltinCallProperties, I_PoisonValue, I_UndefValue
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import constant_lane
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    PoisonValue,
    UndefValue,
)
from llvm_ir.types import VectorType

from ..gen.features import X86Feature
from ..policy import X86Policy
from .simd_intrinsics import SIMD_INTRINSICS

PMADDUBSW_INTRINSICS = (
    "llvm.x86.ssse3.pmadd.ub.sw.128",
    "llvm.x86.avx2.pmadd.ub.sw",
    "llvm.x86.avx512.pmaddubs.w.512",
)


def pmaddubsw_arguments(
    features: X86Feature, call: Operation, name: str
) -> tuple[VectorType, Value, Value]:
    intrinsic = SIMD_INTRINSICS[name]
    if intrinsic.feature not in features:
        raise ValueError(f"{name} requires the {intrinsic.spelling} target feature")
    args = g.call_arguments(call)
    function_type = g.call_properties(call).function_type
    if (
        function_type.return_type != intrinsic.result
        or function_type.variable_arguments
        or tuple(g.value_type(arg) for arg in args) != intrinsic.arguments
    ):
        raise ValueError(f"Invalid signature for {name}")
    assert isinstance(intrinsic.result, VectorType)
    return intrinsic.result, args[0], args[1]


def _literal_vector(value: Value) -> Constant | None:
    typ = g.value_type(value)
    if g.matches(value, I_UndefValue):
        return UndefValue(typ)
    if g.matches(value, I_PoisonValue):
        return PoisonValue(typ)
    payload = g.payload(value)
    if isinstance(payload, ConstantAggregateZero):
        return payload
    if isinstance(payload, ConstantVector) and all(
        isinstance(lane, (ConstantInt, UndefValue)) for lane in payload.operands
    ):
        return payload
    return None


def _fold_pmaddubsw(
    features: X86Feature, _ctx: RewriteContext, call: Operation
) -> bool:
    props = call.props(BuiltinCallProperties)
    result, lhs, rhs = pmaddubsw_arguments(features, call, props.callee_name)
    if props.bundles:
        return False
    left, right = _literal_vector(lhs), _literal_vector(rhs)
    # Like LLVM's simplifyX86pmadd, choose zero for an undef input.
    if (
        isinstance(left, ConstantAggregateZero)
        or isinstance(right, ConstantAggregateZero)
        or type(left) is UndefValue
        or type(right) is UndefValue
    ):
        folded: Constant = ConstantAggregateZero(result)
    elif left is None or right is None:
        return False
    else:
        lanes: list[Constant] = []
        for i in range(0, result.num_elements * 2, 2):
            pairs = tuple(
                (constant_lane(left, j), constant_lane(right, j)) for j in (i, i + 1)
            )
            if any(isinstance(lane, PoisonValue) for pair in pairs for lane in pair):
                lanes.append(PoisonValue(result.element_type))
                continue
            total = sum(
                (a.value & 255) * b.value
                for a, b in pairs
                if isinstance(a, ConstantInt) and isinstance(b, ConstantInt)
            )
            lanes.append(
                ConstantInt(result.element_type, max(-32768, min(32767, total)))
            )
        folded = ConstantVector(result, lanes)
    replace_pure(call, build_constant(function_of(call), folded))
    return True


def pmaddubsw_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """Fold literal lanes and diagnose missing features before legalizing types."""
    return RewriteRule(
        partial(_fold_pmaddubsw, policy.features),
        callees=tuple(PMADDUBSW_INTRINSICS),
        name="pmaddubsw constants",
    )
