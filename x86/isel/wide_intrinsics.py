"""Split lane-independent ZMM intrinsics into two YMM operations.

`llvm.x86.pclmulqdq.512` and `llvm.x86.avx512.pternlog.{d,q}.512` become
two `.256` calls on the halves of their operands, whose results a shuffle
joins: on a target without ZMM registers in vector legalization
(`zmm_registers()`) before legalization (`split_wide_intrinsic_rule()`),
and on one with them for a graph that takes narrower pieces
(`narrow_target_intrinsics()` in x86/isel/vector_legalize.py), which
calls `split_wide_intrinsic()`. For example

    %r = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %a, <8 x i64> %b, i8 1)

becomes `.256` calls on lanes 0-3 and 4-7 of `%a` and `%b`."""

from __future__ import annotations

from dataclasses import replace
from functools import partial

from ir.ir import Block, Operation, Value
from ir.mutate import replace_uses_with
from isel import matchers as g
from isel.generic_build import build_constant, build_poison, build_value, build_values
from isel.generic_ops import BuiltinCallProperties, I_BuiltinCall, I_ShuffleVector
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationProperties
from mir.mistate import optional_input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.isel.vector import zmm_registers
from x86.policy import X86Policy

# Intrinsics with N vector operands and an immediate unchanged by the split.
WIDE_INTRINSICS = {
    "llvm.x86.pclmulqdq.512": (64, 2, 8, X86Feature.FeatureVPCLMULQDQ, "vpclmulqdq"),
    "llvm.x86.avx512.pternlog.d.512": (32, 3, 32, X86Feature.FeatureVLX, "avx512vl"),
    "llvm.x86.avx512.pternlog.q.512": (64, 3, 32, X86Feature.FeatureVLX, "avx512vl"),
}


def parallel_wide_intrinsics(features: X86Feature) -> frozenset[str]:
    """Register-only intrinsics that can share a block's read state."""
    return frozenset(
        name
        for name, (_, _, _, feature, _) in WIDE_INTRINSICS.items()
        if X86Feature.FeatureAVX512 | feature in features
    )


def _shuffle(
    function: MIFunction,
    block: Block,
    sources: tuple[Value, Value],
    typ: VectorType,
    start: int,
) -> Value:
    i32 = IntegerType(32)
    count = typ.num_elements
    mask = build_constant(
        function,
        ConstantVector(
            VectorType(i32, count),
            [ConstantInt(i32, i) for i in range(start, start + count)],
        ),
    )
    return build_value(
        block, I_ShuffleVector, typ, (*sources, mask), MIOperationProperties()
    )


def split_wide_intrinsic(
    function: MIFunction, features: X86Feature, call: Operation
) -> None:
    """Replace the 512-bit `call` of `WIDE_INTRINSICS` by two of 256 bits."""
    props = call.props(BuiltinCallProperties)
    name = props.callee_name
    bits, arity, imm_bits, feature, spelling = WIDE_INTRINSICS[name]
    lanes = 512 // bits
    wide = VectorType(IntegerType(bits), lanes)
    half = VectorType(wide.element_type, lanes // 2)
    imm = IntegerType(imm_bits)
    arguments = g.call_arguments(call)
    if (
        props.function_type != FunctionType(wide, (wide,) * arity + (imm,), False)
        or len(arguments) != arity + 1
        or g.int_constant(arguments[-1]) is None
        or props.bundles
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    if X86Feature.FeatureAVX512 | feature not in features:
        raise ValueError(f"{name} split lowering requires avx512f and {spelling}")
    *vectors, selector = arguments
    block = call.block
    poison = build_poison(function, wide)
    state = optional_input_state(call)
    properties = replace(
        props,
        callee_name=name.removesuffix(".512") + ".256",
        function_type=FunctionType(half, (half,) * arity + (imm,), False),
    )

    halves = []
    for start in (0, half.num_elements):
        pieces = tuple(
            _shuffle(function, block, (vector, poison), half, start)
            for vector in vectors
        )
        if state is None:
            piece = build_value(
                block, I_BuiltinCall, half, (*pieces, selector), properties
            )
        else:
            piece, state = build_values(
                block,
                I_BuiltinCall,
                (half, type_state),
                (*pieces, selector, state),
                properties,
            )
        halves.append(piece)
    low, high = halves
    combined = _shuffle(function, block, (low, high), wide, 0)
    if state is not None:
        replace_uses_with(state_result(call), state)
    replace_pure(call, combined)


def _split_intrinsic(
    features: X86Feature, ctx: RewriteContext, call: Operation
) -> bool:
    if zmm_registers(features):
        # Kept whole, or split by vector legalization where their graph
        # takes narrower pieces.
        return False
    split_wide_intrinsic(ctx.function, features, call)
    return True


def split_wide_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_split_intrinsic, policy.features), callees=tuple(WIDE_INTRINSICS)
    )
