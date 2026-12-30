"""Split lane-independent ZMM intrinsics into two YMM operations.

`llvm.x86.pclmulqdq.512`, `llvm.x86.aesni.aes{enc,dec}{,last}.512` and
`llvm.x86.avx512.pternlog.{d,q}.512` become two `.256` calls on the halves
of their operands, whose results a shuffle joins: on a target without ZMM
registers in vector legalization (`zmm_registers()`) before legalization
(`split_wide_intrinsic_rule()`), and on one with them for a graph that
takes narrower pieces (`narrow_target_intrinsics()` in
x86/isel/vector_legalize.py), which calls `split_wide_intrinsic()`. For
example

    %r = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %a, <8 x i64> %b, i8 1)

becomes `.256` calls on lanes 0-3 and 4-7 of `%a` and `%b`.

VPTERNLOG has no YMM form without AVX-512VL: there the ternary logic
becomes the generic bitwise operations of its truth table instead
(`expand_ternary_logic()`), which legalization splits like any other.
`llvm.x86.avx512.pternlog.q.512(a, b, c, 150)` becomes `a ^ (b ^ c)`.

"""

from __future__ import annotations

from dataclasses import dataclass, field, replace
from functools import partial
from typing import Protocol

from ir.ir import Block, Operation, Value
from ir.mutate import replace_uses_with
from isel import matchers as g
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_splat,
    build_value,
    build_values,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    I_And,
    I_BuiltinCall,
    I_Or,
    I_ShuffleVector,
    I_Xor,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, Type, VectorType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import optional_input_state, state_result, type_state
from x86.gen.features import X86Feature
from x86.isel.masked_conversions import canonical_conversion
from x86.isel.simd_intrinsics import SIMD_INTRINSICS, SimdKind
from x86.isel.vector import zmm_registers
from x86.policy import X86Policy

# Intrinsics with N vector operands and an immediate of the given bits, or
# none, unchanged by the split: lane bits, vector operands, immediate bits,
# the feature of the YMM form beside AVX-512F and its spelling.
WIDE_INTRINSICS: dict[str, tuple[int, int, int | None, X86Feature, str]] = {
    "llvm.x86.pclmulqdq.512": (64, 2, 8, X86Feature.FeatureVPCLMULQDQ, "vpclmulqdq"),
    "llvm.x86.avx512.pternlog.d.512": (32, 3, 32, X86Feature.FeatureVLX, "avx512vl"),
    "llvm.x86.avx512.pternlog.q.512": (64, 3, 32, X86Feature.FeatureVLX, "avx512vl"),
    "llvm.x86.aesni.aesenc.512": (64, 2, None, X86Feature.FeatureVAES, "vaes"),
    "llvm.x86.aesni.aesenclast.512": (64, 2, None, X86Feature.FeatureVAES, "vaes"),
    "llvm.x86.aesni.aesdec.512": (64, 2, None, X86Feature.FeatureVAES, "vaes"),
    "llvm.x86.aesni.aesdeclast.512": (64, 2, None, X86Feature.FeatureVAES, "vaes"),
}

# Those that read no state: register-only, they can share a block's read
# state.
_PARALLEL_INTRINSICS = (
    "llvm.x86.pclmulqdq.512",
    "llvm.x86.avx512.pternlog.d.512",
    "llvm.x86.avx512.pternlog.q.512",
)

_TERNARY_LOGIC = ("llvm.x86.avx512.pternlog.d.512", "llvm.x86.avx512.pternlog.q.512")

# Each half has independent lane semantics, including PSHUFB's byte indices.
_LANE_LOCAL_YMM = {
    "llvm.x86.avx.min.ps.256": (X86Feature.FeatureAVX, "llvm.x86.sse.min.ps"),
    "llvm.x86.avx.max.ps.256": (X86Feature.FeatureAVX, "llvm.x86.sse.max.ps"),
    "llvm.x86.avx.min.pd.256": (X86Feature.FeatureAVX, "llvm.x86.sse2.min.pd"),
    "llvm.x86.avx.max.pd.256": (X86Feature.FeatureAVX, "llvm.x86.sse2.max.pd"),
    "llvm.x86.avx2.pshuf.b": (X86Feature.FeatureAVX2, "llvm.x86.ssse3.pshuf.b.128"),
    "llvm.x86.avx2.pmul.hr.sw": (
        X86Feature.FeatureAVX2,
        "llvm.x86.ssse3.pmul.hr.sw.128",
    ),
}


def parallel_wide_intrinsics(features: X86Feature) -> frozenset[str]:
    """Register-only intrinsics that can share a block's read state."""
    return frozenset(
        name
        for name in _PARALLEL_INTRINSICS
        if X86Feature.FeatureAVX512 | WIDE_INTRINSICS[name][3] in features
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
    immediates = () if imm_bits is None else (IntegerType(imm_bits),)
    arguments = g.call_arguments(call)
    if (
        props.function_type != FunctionType(wide, (wide,) * arity + immediates, False)
        or len(arguments) != arity + len(immediates)
        or (immediates and g.int_constant(arguments[-1]) is None)
        or props.bundles
    ):
        raise ValueError(f"Invalid vector intrinsic: {name}")
    if (
        name in _TERNARY_LOGIC
        and X86Feature.FeatureAVX512 in features
        and X86Feature.FeatureVLX not in features
    ):
        expand_ternary_logic(function, call)
        return
    if X86Feature.FeatureAVX512 | feature not in features:
        raise ValueError(f"{name} split lowering requires avx512f and {spelling}")
    _split_into_halves(
        function, call, name.removesuffix(".512") + ".256", arity, immediates
    )


def split_lane_local_ymm(
    function: MIFunction, features: X86Feature, call: Operation
) -> bool:
    """Use 128-bit forms when a connected vector graph cannot keep YMM pieces."""
    props = call.props(BuiltinCallProperties)
    form = _LANE_LOCAL_YMM.get(props.callee_name)
    if form is None or form[0] not in features:
        return False
    wide = props.function_type.return_type
    if (
        not isinstance(wide, VectorType)
        or wide.num_elements % 2
        or props.function_type != FunctionType(wide, (wide, wide), False)
        or len(g.call_arguments(call)) != 2
        or props.bundles
    ):
        raise ValueError(f"Invalid vector intrinsic: {props.callee_name}")
    _split_into_halves(function, call, form[1], 2, ())
    return True


def _split_into_halves(
    function: MIFunction,
    call: Operation,
    name: str,
    arity: int,
    immediates: tuple[IntegerType, ...],
    drop_rest: bool = False,
    rest: tuple[Value, ...] | None = None,
    vector_form: tuple[Type, ...] | None = None,
) -> tuple[Operation, Operation]:
    """Replace `call` by two of `name` on the halves of its `arity` vector
    operands, its `immediates` unchanged or, with `drop_rest`, left out, or
    replaced by `rest` of the types `immediates`, and join their results."""
    arguments = g.call_arguments(call)
    vectors = arguments[:arity]
    if rest is not None:
        selector = rest
    else:
        selector = () if drop_rest else tuple(arguments[arity:])
    block = call.block
    state = optional_input_state(call)
    wide = call.props(BuiltinCallProperties).function_type.return_type
    assert isinstance(wide, VectorType)
    half = _half(wide)
    halves_of = tuple(_half(g.value_type(vector)) for vector in vectors)
    signature = halves_of if vector_form is None else vector_form
    properties = replace(
        call.props(BuiltinCallProperties),
        callee_name=name,
        function_type=FunctionType(half, signature + immediates, False),
        num_arguments=len(vectors) + len(selector),
    )

    calls = []
    for upper in (False, True):
        pieces = tuple(
            _shuffle(
                function,
                block,
                (vector, build_poison(function, g.value_type(vector))),
                piece,
                piece.num_elements if upper else 0,
            )
            for vector, piece in zip(vectors, halves_of, strict=True)
        )
        # VCVTPH2PS's 128-bit form reads only the low half of its register
        # operand, but the intrinsic takes eight input lanes.
        pieces = tuple(
            piece
            if typ == g.value_type(piece)
            else _pad_half(function, block, piece, typ)
            for piece, typ in zip(pieces, signature, strict=True)
        )
        if state is None:
            value = build_value(
                block, I_BuiltinCall, half, (*pieces, *selector), replace(properties)
            )
        else:
            value, state = build_values(
                block,
                I_BuiltinCall,
                (half, type_state),
                (*pieces, *selector, state),
                replace(properties),
            )
        calls.append(value)
    low, high = calls
    combined = _shuffle(function, block, (low, high), wide, 0)
    if state is not None:
        replace_uses_with(state_result(call), state)
    replace_pure(call, combined)
    first_call, second_call = (value.owner for value in calls)
    assert isinstance(first_call, Operation) and isinstance(second_call, Operation)
    return first_call, second_call


def _pad_half(function: MIFunction, block: Block, piece: Value, typ: Type) -> Value:
    assert isinstance(typ, VectorType) and _half(typ) == g.value_type(piece)
    return _shuffle(
        function, block, (piece, build_poison(function, _half(typ))), typ, 0
    )


def _half(typ: Type) -> VectorType:
    if not isinstance(typ, VectorType) or typ.num_elements % 2:
        raise ValueError(f"Cannot split a vector of {typ}")
    return VectorType(typ.element_type, typ.num_elements // 2)


def splits_to_generic(name: str, features: X86Feature) -> bool:
    """Whether `split_wide_intrinsic()` makes `name` of `WIDE_INTRINSICS`
    generic operations, which take pieces of any width."""
    return name in _TERNARY_LOGIC and X86Feature.FeatureVLX not in features


def narrowest_simd_form(call: Operation, features: X86Feature) -> int:
    """The bits of the narrowest form that `split_simd_intrinsic()` and
    `split_lane_local_ymm()` can give `call` of `SIMD_INTRINSICS` with
    `features`."""
    name = call.props(BuiltinCallProperties).callee_name
    intrinsic = SIMD_INTRINSICS[name]
    if intrinsic.bits == 256 and name not in _LANE_LOCAL_YMM:
        return 256
    if intrinsic.bits > 256 and (
        any(not isinstance(argument, VectorType) for argument in intrinsic.arguments)
        and intrinsic.kind is not SimdKind.BINARY_IMMEDIATE
        and not (
            intrinsic.kind is SimdKind.CONVERT
            and len(intrinsic.arguments) >= 3
            and canonical_conversion(call)
        )
    ):
        return intrinsic.bits
    while intrinsic.narrower is not None:
        narrower = SIMD_INTRINSICS[intrinsic.narrower]
        if narrower.feature not in features:
            break
        intrinsic = narrower
    return intrinsic.bits


def split_simd_intrinsic(function: MIFunction, call: Operation, widest: int) -> bool:
    """Split a 512-bit intrinsic of `SIMD_INTRINSICS` that works within
    128-bit lanes into its `narrower` form on the halves of its operands,
    and those again while they are wider than `widest` i32 lanes, the
    widest pieces of the call's graph. False for any other call."""
    intrinsic = SIMD_INTRINSICS.get(call.props(BuiltinCallProperties).callee_name)
    if intrinsic is None or intrinsic.bits != 512:
        return False
    _split_simd(function, call, widest)
    return True


def _split_simd(function: MIFunction, call: Operation, widest: int) -> None:
    props = call.props(BuiltinCallProperties)
    intrinsic = SIMD_INTRINSICS[props.callee_name]
    if intrinsic.bits <= widest * 32:
        return
    if intrinsic.narrower is None or props.function_type != FunctionType(
        intrinsic.result, intrinsic.arguments, False
    ):
        raise ValueError(f"Cannot split {props.callee_name}")
    # A masked AVX-512 conversion is split in its canonical form
    # (x86/isel/masked_conversions.py): its narrower form takes the
    # source, or the source, a pass-through and a mask, which is all ones
    # again; the rounding drops out.
    narrower = SIMD_INTRINSICS[intrinsic.narrower].arguments
    arity = len(narrower)
    immediates: tuple[IntegerType, ...] = ()
    rest = None
    if intrinsic.kind is SimdKind.BINARY_IMMEDIATE:
        # Each lane by the same immediate, the last argument.
        *_, immediate = narrower
        assert isinstance(immediate, IntegerType)
        arity -= 1
        immediates = (immediate,)
    elif any(not isinstance(argument, VectorType) for argument in intrinsic.arguments):
        if not canonical_conversion(call):
            raise ValueError(f"Cannot split {props.callee_name}")
        arity = sum(isinstance(argument, VectorType) for argument in narrower)
        immediates = tuple(
            argument
            for argument in narrower[arity:]
            if isinstance(argument, IntegerType)
        )
        if len(immediates) != len(narrower) - arity:
            raise ValueError(f"Cannot split {props.callee_name}")
        rest = tuple(build_iconst(function, argument, -1) for argument in immediates)
    for half in _split_into_halves(
        function,
        call,
        intrinsic.narrower,
        arity,
        immediates,
        rest=rest,
        vector_form=narrower[:arity],
    ):
        _split_simd(function, half, widest)


# The constants of a truth table's terms, before they are built.
_ZERO = 0
_ONES = -1


class BitwiseBuilder[T](Protocol):
    """Makes the and, or or xor (`I_And`, `I_Or`, `I_Xor`) of two terms,
    each a built value or one of the constants `_ZERO` and `_ONES`."""

    def binary(self, name: MIOperationName, a: T | int, b: T | int) -> T: ...


def _xor[T](builder: BitwiseBuilder[T], a: T | int, b: T | int) -> T | int:
    if isinstance(a, int) and isinstance(b, int):
        return a ^ b
    if b == _ZERO:
        return a
    if a == _ZERO:
        return b
    return builder.binary(I_Xor, a, b)


def _and[T](builder: BitwiseBuilder[T], a: T | int, b: T | int) -> T | int:
    if a == _ZERO or b == _ZERO:
        return _ZERO
    if b == _ONES:
        return a
    if a == _ONES:
        return b
    return builder.binary(I_And, a, b)


def _or[T](builder: BitwiseBuilder[T], a: T | int, b: T | int) -> T | int:
    if a == _ONES or b == _ONES:
        return _ONES
    if b == _ZERO:
        return a
    if a == _ZERO:
        return b
    return builder.binary(I_Or, a, b)


def truth_table[T](
    builder: BitwiseBuilder[T], variables: tuple[T, ...], table: int
) -> T | int:
    """The function of `variables` whose bit `i` of `table` is its value
    where the variables are the bits of `i`, the first the highest: a
    Shannon expansion on the first variable, with the cofactors that are
    equal, complementary or constant as their cheaper forms. The result is
    a built value or `_ZERO` or `_ONES`."""
    size = 1 << len(variables)
    full = (1 << size) - 1
    table &= full
    if table == 0:
        return _ZERO
    if table == full:
        return _ONES
    half = size >> 1
    mask = (1 << half) - 1
    high = table >> half
    low = table & mask
    first = variables[0]
    others = variables[1:]
    if high == low:
        return truth_table(builder, others, low)
    if high == low ^ mask:
        return _xor(builder, first, truth_table(builder, others, low))
    if low == 0:
        return _and(builder, first, truth_table(builder, others, high))
    if high == 0:
        inverse = _xor(builder, first, _ONES)
        return _and(builder, inverse, truth_table(builder, others, low))
    if high == mask:
        return _or(builder, first, truth_table(builder, others, low))
    if low == mask:
        inverse = _xor(builder, first, _ONES)
        return _or(builder, inverse, truth_table(builder, others, high))
    # low ^ (first & (high ^ low)): where `first` is set, the low half turns
    # into the high one.
    return _xor(
        builder,
        truth_table(builder, others, low),
        _and(builder, first, truth_table(builder, others, high ^ low)),
    )


@dataclass(slots=True)
class _VectorBuilder:
    """Builds the operations of `truth_table()` in front of `call`."""

    function: MIFunction
    call: Operation
    typ: VectorType
    built: dict[int, Value] = field(default_factory=dict)

    def value(self, term: Value | int) -> Value:
        if not isinstance(term, int):
            return term
        if term not in self.built:
            self.built[term] = build_splat(self.function, self.typ, term)
        return self.built[term]

    def binary(self, name: MIOperationName, a: Value | int, b: Value | int) -> Value:
        return build_value(
            self.call.block,
            name,
            self.typ,
            (self.value(a), self.value(b)),
            BinOpProperties(),
        )


def expand_ternary_logic(function: MIFunction, call: Operation) -> None:
    """Replace `llvm.x86.avx512.pternlog.{d,q}.512(a, b, c, imm)` by the
    and, or and xor of `a`, `b` and `c` its table `imm` describes: bit
    `4a + 2b + c` of `imm` is the result bit (VPTERNLOG)."""
    a, b, c, selector = g.call_arguments(call)
    table = g.int_constant(selector)
    typ = g.value_type(call.results[0])
    assert table is not None and isinstance(typ, VectorType)
    builder = _VectorBuilder(function, call, typ)
    replace_pure(call, builder.value(truth_table(builder, (a, b, c), table)))


def _split_intrinsic(policy: X86Policy, ctx: RewriteContext, call: Operation) -> bool:
    if zmm_registers(policy):
        # Kept whole, or split by vector legalization where their graph
        # takes narrower pieces.
        return False
    split_wide_intrinsic(ctx.function, policy.features, call)
    return True


def split_wide_intrinsic_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    return RewriteRule(
        partial(_split_intrinsic, policy), callees=tuple(WIDE_INTRINSICS)
    )
