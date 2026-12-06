"""Recognize packed multiply idioms before vector legalization splits them.

PMADDWD adds adjacent signed word products modulo i32, including the one
overflow case where all four inputs are -32768. Match the original shuffle
lanes before widening or splitting loses their common packed sources.
"""

from __future__ import annotations

from functools import partial

from ir.ir import Block, Operation, OpOperand, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, build_poison, build_value, function_of
from isel.generic_ops import BinOpProperties, BuiltinCallProperties
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, MIOperationProperties
from x86.gen.features import X86Feature
from x86.gen.instructions import I_PMULDQrr, I_PMULUDQrr
from x86.isel.vector import zmm_registers
from x86.policy import X86Policy

PMADD_INTRINSICS = {
    "llvm.x86.sse2.pmadd.wd": 4,
    "llvm.x86.avx2.pmadd.wd": 8,
    "llvm.x86.avx512.pmaddw.d.512": 16,
}

# The PMADDWD intrinsic of each width, by the dword lanes of its result.
_PMADD_BY_LANES = {lanes: name for name, lanes in PMADD_INTRINSICS.items()}


# How deep the known-bits walks below look through operands.
_KNOWN_BITS_DEPTH = 6


def _lanes(value: Value) -> list[int] | None:
    """The lanes of a constant integer vector, None for another value."""
    if not g.matches(value, ops.I_Constant):
        return None
    constant = g.payload(value)
    if isinstance(constant, ConstantAggregateZero):
        return [0]
    if isinstance(constant, ConstantVector) and all(
        isinstance(lane, ConstantInt) for lane in constant.operands
    ):
        return [lane.value for lane in constant.operands]  # ty: ignore[unresolved-attribute]
    return None


def _lane_bits(value: Value) -> int | None:
    """The width of the integer lanes of `value`, None for another type."""
    typ = g.value_type(value)
    if isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType):
        return typ.element_type.bits
    return None


def _counts(value: Value, width: int) -> list[int] | None:
    """The constant shift counts of a vector, if all are in range."""
    counts = _lanes(value)
    if counts is None or not all(0 <= count < width for count in counts):
        return None
    return counts


def sign_bits(value: Value, depth: int = 0) -> int:
    """How many of the high bits of every lane of `value` are known to equal
    its sign bit, at least 1, as LLVM's `ComputeNumSignBits()` counts them
    for constants, extensions, shifts by constants, sums and logic."""
    width = _lane_bits(value)
    if width is None:
        return 1
    lanes = _lanes(value)
    if lanes is not None:
        return min(
            width + 1 - (lane if lane >= 0 else ~lane).bit_length() for lane in lanes
        )
    operation = g.defining_op(value)
    if operation is None or depth > _KNOWN_BITS_DEPTH:
        return 1
    name = operation.name
    inputs = g.data_inputs(operation)
    source = _lane_bits(inputs[0]) if inputs else None
    if name is ops.I_SExt and source is not None:
        return width - source + sign_bits(inputs[0], depth + 1)
    if name is ops.I_ZExt and source is not None and source < width:
        return width - source + zero_bits(inputs[0], depth + 1)
    if name in (ops.I_AShr, ops.I_LShr, ops.I_Shl):
        counts = _counts(inputs[1], width)
        if counts is None:
            return 1
        if name is ops.I_Shl:
            return max(1, sign_bits(inputs[0], depth + 1) - max(counts))
        if name is ops.I_LShr:
            return max(1, zero_bits(value, depth))
        return min(width, sign_bits(inputs[0], depth + 1) + min(counts))
    if name in (ops.I_Add, ops.I_Sub):
        return max(1, min(sign_bits(v, depth + 1) for v in inputs) - 1)
    if name in (ops.I_And, ops.I_Or, ops.I_Xor):
        return min(sign_bits(v, depth + 1) for v in inputs)
    return 1


def zero_bits(value: Value, depth: int = 0) -> int:
    """How many of the high bits of every lane of `value` are known to be
    zero, as LLVM's `computeKnownBits()` finds them for constants,
    extensions, right shifts by constants, masks and logic."""
    width = _lane_bits(value)
    if width is None:
        return 0
    lanes = _lanes(value)
    if lanes is not None:
        return min(width - lane.bit_length() if lane >= 0 else 0 for lane in lanes)
    operation = g.defining_op(value)
    if operation is None or depth > _KNOWN_BITS_DEPTH:
        return 0
    name = operation.name
    inputs = g.data_inputs(operation)
    source = _lane_bits(inputs[0]) if inputs else None
    if name is ops.I_ZExt and source is not None:
        return width - source + zero_bits(inputs[0], depth + 1)
    if name is ops.I_SExt and source is not None:
        known = zero_bits(inputs[0], depth + 1)
        return width - source + known if known else 0
    if name in (ops.I_LShr, ops.I_AShr):
        counts = _counts(inputs[1], width)
        known = zero_bits(inputs[0], depth + 1)
        if counts is None or (name is ops.I_AShr and not known):
            return 0
        return min(width, known + min(counts))
    if name is ops.I_And:
        return max(zero_bits(v, depth + 1) for v in inputs)
    if name in (ops.I_Or, ops.I_Xor):
        return min(zero_bits(v, depth + 1) for v in inputs)
    return 0


def qword_product_opcode(
    a: Value, b: Value, features: X86Feature
) -> MIOperationName | None:
    """Multiply bounded qword lanes with one widening dword multiply, as
    LLVM's `combineMulToPMULDQ()` does: PMULDQ with SSE4.1 where both
    factors have more than 32 sign bits (`sign_bits()`), else PMULUDQ where
    the high dwords of both are zero (`zero_bits()`).

    The selected instruction reads each qword's low dword, which then holds
    the whole factor. Other factors retain the modulo-i64 sequence.
    """
    if X86Feature.FeatureSSE41 in features and sign_bits(a) > 32 and sign_bits(b) > 32:
        return I_PMULDQrr
    if zero_bits(a) >= 32 and zero_bits(b) >= 32:
        return I_PMULUDQrr
    return None


def _word_lanes(value: Value, lanes: int) -> tuple[Value, int] | None:
    extend = g.defining_op(value)
    if extend is None or extend.name is not ops.I_SExt:
        return None
    shuffled = extend.operands[0].value
    if g.value_type(shuffled) != VectorType(IntegerType(16), lanes):
        return None
    shuffle = g.defining_op(shuffled)
    if shuffle is None or shuffle.name is not ops.I_ShuffleVector:
        return None
    source = shuffle.operands[0].value
    if g.value_type(source) != VectorType(IntegerType(16), 2 * lanes):
        return None
    mask = g.vector_mask(shuffled)
    for parity in (0, 1):
        if mask == tuple(2 * i + parity for i in range(lanes)):
            return source, parity
    return None


def _word_product(value: Value, lanes: int) -> tuple[Value, Value, int] | None:
    multiply = g.defining_op(value)
    if multiply is None or multiply.name is not ops.I_Mul:
        return None
    a, b = (_word_lanes(v, lanes) for v in g.data_inputs(multiply))
    if a is None or b is None or a[1] != b[1]:
        return None
    return a[0], b[0], a[1]


def _discard_dead_products(pending: list[Value]) -> None:
    """Remove covered pure nodes so they no longer keep load uses alive."""
    while pending:
        operation = g.defining_op(pending.pop())
        if (
            operation is None
            or operation.name not in (ops.I_Mul, ops.I_SExt, ops.I_ShuffleVector)
            or any(result.uses for result in operation.results)
        ):
            continue
        pending.extend(g.data_inputs(operation))
        invalidate_operation(operation)


def _widest_pmadd(policy: X86Policy) -> int:
    """The dword lanes of the widest PMADDWD of the target: that of ZMM
    registers where vector legalization uses them, of YMM ones with AVX2."""
    if X86Feature.FeatureBWI in policy.features and zmm_registers(policy):
        return 16
    return 8 if X86Feature.FeatureAVX2 in policy.features else 4


def _lanes_mask(function: MIFunction, lanes: range | list[int]) -> Value:
    """The mask of a shuffle that takes `lanes`, an `<N x i32>` constant."""
    lane = IntegerType(32)
    indices = list(lanes)
    return build_constant(
        function,
        ConstantVector(
            VectorType(lane, len(indices)), [ConstantInt(lane, i) for i in indices]
        ),
    )


def _half(block: Block, value: Value, upper: bool) -> Value:
    """The lower or upper half of the lanes of `value`, by a shuffle."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    half = typ.num_elements // 2
    function = function_of(block)
    start = half if upper else 0
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, half),
        (
            value,
            build_poison(function, typ),
            _lanes_mask(function, range(start, start + half)),
        ),
        MIOperationProperties(),
    )


def _joined(block: Block, low: Value, high: Value) -> Value:
    """The lanes of `low`, then those of `high`, by a shuffle."""
    typ = g.value_type(low)
    assert isinstance(typ, VectorType)
    lanes = 2 * typ.num_elements
    return build_value(
        block,
        ops.I_ShuffleVector,
        VectorType(typ.element_type, lanes),
        (low, high, _lanes_mask(function_of(block), range(lanes))),
        MIOperationProperties(),
    )


def _intrinsic(
    block: Block, name: str, typ: VectorType, arguments: tuple[Value, ...]
) -> Value:
    """A call of the target intrinsic `name`, of result type `typ`."""
    function = function_of(block)
    function_type = FunctionType(typ, tuple(g.value_type(a) for a in arguments), False)
    target = declare_function(function, name, function_type)
    return build_call(
        block,
        typ,
        (build_constant(function, target), *arguments),
        build_call_properties(
            ops.I_Call,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": function_type,
                "num_arguments": len(arguments),
                "argument_attributes": (),
            },
        ),
    ).results[0]


def _pmadd(block: Block, a: Value, b: Value, lanes: int, widest: int) -> Value:
    """PMADDWD of the words `a` and `b` into `lanes` dwords: one intrinsic
    of at most `widest` lanes, or the halves of wider ones joined."""
    if lanes <= widest:
        return _intrinsic(
            block,
            _PMADD_BY_LANES[lanes],
            VectorType(IntegerType(32), lanes),
            (a, b),
        )
    halves = [
        _pmadd(
            block,
            _half(block, a, upper),
            _half(block, b, upper),
            lanes // 2,
            widest,
        )
        for upper in (False, True)
    ]
    return _joined(block, *halves)


def _combine_word_product(
    _ctx: RewriteContext, operation: Operation, widest: int
) -> bool:
    """Replace complementary even/odd signed word products with PMADDWD.

    Whole XMM, YMM and ZMM shapes are matched, wider ones in pieces of the
    widest form the target has (`_widest_pmadd()`), as LLVM's
    `matchPMADDWD_2()` splits them. Unsupported shapes and zero
    extensions retain their original arithmetic and legalization.
    """
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(typ, VectorType)
        or typ.element_type != IntegerType(32)
        or typ.num_elements < 4
        or typ.num_elements & (typ.num_elements - 1)
    ):
        return False
    products = g.data_inputs(operation)
    a, b = (_word_product(v, typ.num_elements) for v in products)
    if a is None or b is None or a[2] == b[2]:
        return False
    if not ((a[0] is b[0] and a[1] is b[1]) or (a[0] is b[1] and a[1] is b[0])):
        return False
    replacement = _pmadd(operation.block, a[0], a[1], typ.num_elements, widest)
    replace_pure(operation, replacement)
    _discard_dead_products(list(products))
    return True


def narrow_word_intrinsic(operation: Operation, widest: int) -> bool:
    """Split a PMADDWD intrinsic of more than `widest` dword lanes into
    intrinsics of `widest`, the pieces of its operands in and those of its
    result joined: for a graph that vector legalization gives narrower
    pieces than the intrinsic's vectors, which a target intrinsic must not
    have (`narrow_target_intrinsics()` in x86/isel/vector_legalize.py)."""
    name = operation.props(BuiltinCallProperties).callee_name
    lanes = PMADD_INTRINSICS.get(name)
    if lanes is None or lanes <= widest:
        return False
    a, b = g.call_arguments(operation)
    replace_pure(operation, _pmadd(operation.block, a, b, lanes, widest))
    return True


PMULH_INTRINSICS = {
    (True, 8): "llvm.x86.sse2.pmulh.w",
    (False, 8): "llvm.x86.sse2.pmulhu.w",
    (True, 16): "llvm.x86.avx2.pmulh.w",
    (False, 16): "llvm.x86.avx2.pmulhu.w",
}


def _word_factors(product: Value, lanes: int) -> tuple[Value, Value, bool] | None:
    """The word vectors whose extensions `product` multiplies in dword
    lanes, and whether both are sign extensions; None unless both extend
    the same way."""
    multiply = g.defining_op(product)
    if multiply is None or multiply.name is not ops.I_Mul:
        return None
    extends = [g.defining_op(v) for v in g.data_inputs(multiply)]
    if any(e is None or e.name not in (ops.I_SExt, ops.I_ZExt) for e in extends):
        return None
    first, second = extends
    assert first is not None and second is not None
    if first.name is not second.name:
        return None
    a, b = first.operands[0].value, second.operands[0].value
    word = VectorType(IntegerType(16), lanes)
    if g.value_type(a) != word or g.value_type(b) != word:
        return None
    return a, b, first.name is ops.I_SExt


def _combine_word_high_product(
    _ctx: RewriteContext, operation: Operation, features: X86Feature
) -> bool:
    """Replace the high halves of word products, `trunc(lshr(mul(ext a,
    ext b), 16))` in dword lanes (or `ashr`), by PMULHW for sign extensions
    and PMULHUW for zero extensions, as LLVM's `combinePMULH()` does, and
    the low halves of the same products by a multiply of the words. Only
    whole XMM/YMM shapes are matched."""
    typ = g.value_type(operation.results[0])
    if (
        not isinstance(typ, VectorType)
        or typ.element_type != IntegerType(16)
        or typ.num_elements not in (8, 16)
        or (typ.num_elements == 16 and X86Feature.FeatureAVX2 not in features)
    ):
        return False
    shift = g.defining_op(operation.operands[0].value)
    if (
        shift is None
        or shift.name not in (ops.I_LShr, ops.I_AShr)
        or g.value_type(shift.results[0])
        != VectorType(IntegerType(32), typ.num_elements)
        or set(_lanes(shift.operands[1].value) or ()) != {16}
    ):
        return False
    factors = _word_factors(shift.operands[0].value, typ.num_elements)
    if factors is None:
        return False
    a, b, signed = factors
    function_type = FunctionType(typ, (typ, typ), False)
    target = declare_function(
        function_of(operation),
        PMULH_INTRINSICS[signed, typ.num_elements],
        function_type,
    )
    replacement = build_call(
        operation.block,
        typ,
        (build_constant(function_of(operation), target), a, b),
        build_call_properties(
            ops.I_Call,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": function_type,
                "num_arguments": 2,
                "argument_attributes": (),
            },
        ),
    )
    replace_pure(operation, replacement)
    _narrow_low_halves(shift.operands[0].value, a, b, typ)
    return True


def _narrow_low_halves(product: Value, a: Value, b: Value, typ: VectorType) -> None:
    """Multiply the words themselves for the low halves of `product`, the
    product of their extensions: PMULLW to go with the PMULHW."""
    for use in list(product.uses):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if user.name is ops.I_Trunc and g.value_type(user.results[0]) == typ:
            replace_pure(
                user,
                build_value(
                    user.block,
                    ops.I_Mul,
                    typ,
                    (a, b),
                    BinOpProperties(),
                ),
            )


def word_product_rule(policy: X86Policy) -> RewriteRule[RewriteContext]:
    """PMADDWD for the sums of complementary word products."""
    return RewriteRule(
        partial(_combine_word_product, widest=_widest_pmadd(policy)),
        operations=(ops.I_Add,),
    )


def word_high_product_rule(features: X86Feature) -> RewriteRule[RewriteContext]:
    """PMULHW and PMULHUW for the high halves of word products."""
    return RewriteRule(
        partial(_combine_word_high_product, features=features),
        operations=(ops.I_Trunc,),
    )
