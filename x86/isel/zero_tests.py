"""Whole-vector zero tests in one form, before vector legalization.

## Interface

The rewrite rules of `zero_test_rules(features)` rewrite, with SSE4.1,
every test whether all bits of a vector are zero into one form,
`icmp eq/ne (llvm.vector.reduce.or X), 0`, where X is an integer vector of
a multiple of 128 bits; instruction selection makes that a `ptest` of X
(`zero_test_flags()` in x86/isel/_isel_vectors.py). The forms, as clang emits them:

- the or of all lanes, by `llvm.vector.reduce.or` or by a tree of shuffles
  that or the upper half of the lanes onto the lower one until lane 0 holds
  them all (403.gcc's `bitmap_operation`), compared with zero;
- the vector bitcast to one wide integer, compared with zero (X is the
  vector) or with another vector bitcast alike (X is their `xor`);
- a compare of two vectors, `icmp ne A, B` or `icmp eq A, B`, whose lanes
  are reduced to whether any lane differs or all are equal: by the or/and
  reduction of the mask, again as call or as shuffle tree, or by the mask
  bitcast to an integer and compared with zero or all ones. X is `A ^ B`,
  or A where B is zero. Whether any lane is equal or all differ needs each
  lane's result, and keeps the mask, as does a bitcast that another user
  reads too, such as the `cttz` of a search: the test is then one compare
  of bits it computes anyway.
- any other mask made of compares by `or`, `and`, `xor`, `select` and
  `freeze`, as vectorized loops accumulate them, reduced to whether any
  lane is set: X is the mask sign-extended to the compare's lanes, which
  mask lowering gives it anyway. Whether all lanes are set would need the
  carry flag of `ptest` and keeps the mask.

With SSE2 but not SSE4.1, a vector bitcast to one wide integer and
compared with zero or another such bitcast becomes the lanes' equality
mask compared with all ones, which mask lowering selects as `pcmpeqb` and
`pmovmskb`: an `or` of `xor`s is the `and` of the pairs' masks, as
expanded `bcmp` calls have it (isel/memcmp.py). The other forms keep their
lane-wise code, which is as good as the mask would be. LLVM matches the
same shapes in X86ISelLowering's `MatchVectorAllEqualTest()` and
`combineVectorSizedSetCCEquality()`; doc/x86_vectors.md has the reasoning.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Block, Operation, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import ConstantAggregateZero, ConstantInt, ConstantVector
from llvm_ir.instructions import Predicate
from llvm_ir.types import FunctionType, IntegerType, Type, VectorType
from mir.mistate import type_state
from x86.gen.features import X86Feature
from x86.isel.vector import element_bits

# Operations the rewrite may leave without users, removed after it.
_PURE = frozenset(
    (
        ops.I_ICmp,
        ops.I_BitCast,
        ops.I_ShuffleVector,
        ops.I_ExtractElement,
        ops.I_Or,
        ops.I_And,
        ops.I_Freeze,
    )
)


def _whole(typ: Type, *, integer: bool = True) -> bool:
    """Whether a vector of `typ` fills whole XMM registers, with lanes of
    integers (or any element `element_bits()` takes, unless `integer`)."""
    if not isinstance(typ, VectorType) or typ.scalable:
        return False
    element = typ.element_type
    if integer and not (isinstance(element, IntegerType) and element.bits % 8 == 0):
        return False
    try:
        bits = element_bits(typ) * typ.num_elements
    except ValueError:
        return False
    return bits % 128 == 0


def _is_zero(value: Value) -> bool:
    constant = g.payload(value)
    if isinstance(constant, ConstantAggregateZero):
        return True
    return isinstance(constant, ConstantVector) and all(
        isinstance(lane, ConstantInt) and lane.value == 0 for lane in constant.operands
    )


def _shuffle_tree(extract: Operation) -> tuple[str, Value] | None:
    """`("or" | "and", vector)` if `extract` takes lane 0 of the or (and) of
    all lanes of `vector`, each step a shuffle that moves the upper half of
    the lanes still counted onto the lower half."""
    vector, index = g.data_inputs(extract)
    typ = g.value_type(vector)
    if g.int_constant(index) != 0 or not isinstance(typ, VectorType):
        return None
    lanes = typ.num_elements
    if lanes < 2 or lanes & (lanes - 1):
        return None
    kind = None
    half = 1
    while half < lanes:
        if not g.matches(vector, ops.I_Or, ops.I_And):
            return None
        step = g.operation(vector)
        name = "or" if step.name is ops.I_Or else "and"
        if kind not in (None, name):
            return None
        kind = name
        first, second = g.data_inputs(step)
        for shuffled, other in ((first, second), (second, first)):
            if not g.matches(shuffled, ops.I_ShuffleVector):
                continue
            mask = g.vector_mask(shuffled)
            if (
                g.input_value(shuffled, 0) is other
                and g.value_type(shuffled) == typ
                and mask is not None
                and all(mask[n] == n + half for n in range(half))
            ):
                vector = other
                break
        else:
            return None
        half *= 2
    assert kind is not None
    return kind, vector


def _reduction(value: Value) -> tuple[str, Value, bool] | None:
    """`(kind, vector, is_call)` if `value` is the or/and reduction of the
    lanes of `vector`, by `llvm.vector.reduce` or by a shuffle tree."""
    if g.matches(value, ops.I_BuiltinCall):
        call = g.operation(value)
        name = call.props(BuiltinCallProperties).callee_name
        for kind in ("or", "and"):
            if name.startswith(f"llvm.vector.reduce.{kind}."):
                arguments = g.call_arguments(call)
                if len(arguments) == 1:
                    return kind, arguments[0], True
        return None
    if g.matches(value, ops.I_ExtractElement):
        tree = _shuffle_tree(g.operation(value))
        if tree is not None:
            return *tree, False
    return None


def _compare(mask: Value) -> tuple[Value, Value, bool] | None:
    """`(a, b, differs)` if `mask` is `icmp ne a, b` (`differs`) or
    `icmp eq a, b` of vectors that fill whole registers, looking through a
    `freeze` that nothing else reads."""
    if g.matches(mask, ops.I_Freeze) and len(g.data_uses(mask)) == 1:
        mask = g.input_value(mask, 0)
    if not g.matches(mask, ops.I_ICmp):
        return None
    predicate = g.operation(mask).props(CompareProperties).pred
    if predicate not in (Predicate.EQ, Predicate.NE):
        return None
    a, b = g.data_inputs(g.operation(mask))
    if not _whole(g.value_type(a)):
        return None
    return a, b, predicate is Predicate.NE


# What a reduction of a mask asks, by whether its lanes say "differs":
# whether all of X is zero, and with which polarity (True: equal to zero).
_ANY, _ALL, _NONE, _NOT_ALL = range(4)
_MASK_TESTS = {
    (_ANY, True): False,
    (_ALL, False): True,
    (_NONE, True): True,
    (_NOT_ALL, False): False,
}


def _mask_bits(mask: Value, depth: int = 0) -> int | None:
    """The lane width of a compare that `mask` is made of through `or`,
    `and`, `xor`, `select` and `freeze`: the width of the integer lanes
    mask lowering gives it, each all ones or zero."""
    operation = g.defining_op(mask)
    if operation is None or depth > 8:
        return None
    if operation.name is ops.I_ICmp:
        typ = g.value_type(g.data_inputs(operation)[0])
        if not isinstance(typ, VectorType):
            return None
        try:
            return element_bits(typ)
        except ValueError:
            return None
    if operation.name not in (
        ops.I_Or,
        ops.I_And,
        ops.I_Xor,
        ops.I_Select,
        ops.I_Freeze,
    ):
        return None
    for value in g.data_inputs(operation):
        if g.value_type(value) == g.value_type(mask):
            bits = _mask_bits(value, depth + 1)
            if bits is not None:
                return bits
    return None


def _mask_test(mask: Value, question: int) -> tuple[Value, Value | None, bool] | None:
    compare = _compare(mask)
    if compare is None:
        # Any other mask whose lanes are a compare's: whether any lane is
        # set is whether its integer lanes are nonzero.
        if question not in (_ANY, _NONE):
            return None
        typ = g.value_type(mask)
        assert isinstance(typ, VectorType)
        bits = _mask_bits(mask)
        if bits is None or bits * typ.num_elements % 128:
            return None
        return mask, None, question == _NONE
    a, b, differs = compare
    zero = _MASK_TESTS.get((question, differs))
    if zero is None:
        return None
    return a, b, zero


def _lanewise(compare: Operation) -> bool:
    """Whether `compare` compares lanes, as `_mm_cmpeq_epi32()` of vectors
    bitcast from `<2 x i64>` does, rather than whole values."""
    return isinstance(g.value_type(compare.results[0]), VectorType)


def _zero_test(operation: Operation) -> tuple[Value, Value | None, bool] | None:
    """`(a, b, zero)` if `operation` tests whether `a ^ b` (just `a` where
    `b` is None) is all zero bits (`zero`) or not, and is not in the
    canonical form already."""
    if operation.name is ops.I_ICmp:
        predicate = operation.props(CompareProperties).pred
        if predicate not in (Predicate.EQ, Predicate.NE) or _lanewise(operation):
            return None
        equal = predicate is Predicate.EQ
        lhs, rhs = g.data_inputs(operation)
        if g.int_constant(lhs) is not None:
            lhs, rhs = rhs, lhs
        constant = g.int_constant(rhs)
        reduction = _reduction(lhs)
        if reduction is not None:
            kind, vector, is_call = reduction
            if kind == "or" and constant == 0 and _whole(g.value_type(vector)):
                return None if is_call else (vector, None, equal)
            return None
        if not g.matches(lhs, ops.I_BitCast):
            return None
        source = g.input_value(lhs, 0)
        typ = g.value_type(source)
        if not isinstance(typ, VectorType):
            return None
        if typ.element_type == IntegerType(1):
            if len(g.data_uses(lhs)) > 1:
                # Another user needs the mask's bits, as `cttz` finding the
                # first lane does: the test is one more instruction on the
                # mask, which a `ptest` would compute a second time.
                return None
            if constant == 0:
                question = _NONE if equal else _ANY
            elif constant == -1:
                question = _ALL if equal else _NOT_ALL
            else:
                return None
            return _mask_test(source, question)
        return _bitcast_test(operation)
    if (
        operation.name not in (ops.I_BuiltinCall, ops.I_ExtractElement)
        or not operation.results
        or operation.results[0].type is type_state
        or g.value_type(operation.results[0]) != IntegerType(1)
    ):
        return None
    reduction = _reduction(operation.results[0])
    if reduction is None:
        return None
    kind, mask, _ = reduction
    return _mask_test(mask, _ANY if kind == "or" else _ALL)


def _bitcast_test(operation: Operation) -> tuple[Value, Value | None, bool] | None:
    """`(a, b, zero)` as `_zero_test()` if `operation` compares a vector
    of whole registers bitcast to one integer with zero or with another
    vector of its type bitcast alike."""
    if operation.name is not ops.I_ICmp or _lanewise(operation):
        return None
    predicate = operation.props(CompareProperties).pred
    if predicate not in (Predicate.EQ, Predicate.NE):
        return None
    lhs, rhs = g.data_inputs(operation)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    if not g.matches(lhs, ops.I_BitCast):
        return None
    source = g.input_value(lhs, 0)
    typ = g.value_type(source)
    if (
        not isinstance(typ, VectorType)
        or typ.element_type == IntegerType(1)
        or not _whole(typ, integer=False)
    ):
        return None
    equal = predicate is Predicate.EQ
    if g.int_constant(rhs) == 0:
        return source, None, equal
    if g.matches(rhs, ops.I_BitCast) and g.value_type(g.input_value(rhs, 0)) == typ:
        return source, g.input_value(rhs, 0), equal
    return None


def _xor_leaves(value: Value) -> list[tuple[Value, Value | None]]:
    """The pairs whose `xor`s `value` ors together, a leaf that is no
    `xor` paired with None (zero)."""
    if g.matches(value, ops.I_Or):
        first, second = g.data_inputs(g.operation(value))
        return [*_xor_leaves(first), *_xor_leaves(second)]
    if g.matches(value, ops.I_Xor):
        first, second = g.data_inputs(g.operation(value))
        return [(first, second)]
    return [(value, None)]


def _byte_lanes(block: Block, value: Value) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    lanes = VectorType(IntegerType(8), element_bits(typ) * typ.num_elements // 8)
    if typ == lanes:
        return value
    return build_value(block, ops.I_BitCast, lanes, (value,), CastProperties())


def _rewrite_as_mask(anchor: Operation, a: Value, b: Value | None, zero: bool) -> None:
    """Test whether all lanes are equal, by the `and` of the pairs' byte
    equality masks bitcast to an integer and compared with all ones."""
    block = anchor.block
    function = function_of(block)
    pairs = [(a, b)] if b is not None else _xor_leaves(a)
    masks = []
    for first, second in pairs:
        first = _byte_lanes(block, first)
        typ = g.value_type(first)
        assert isinstance(typ, VectorType)
        second = (
            _byte_lanes(block, second)
            if second is not None
            else build_constant(function, ConstantAggregateZero(typ))
        )
        mask_type = VectorType(IntegerType(1), typ.num_elements)
        masks.append(
            build_value(
                block,
                ops.I_ICmp,
                mask_type,
                (first, second),
                CompareProperties(pred=Predicate.EQ),
            )
        )
    mask = masks[0]
    for other in masks[1:]:
        mask = build_value(
            block, ops.I_And, g.value_type(mask), (mask, other), BinOpProperties()
        )
    mask_type = g.value_type(mask)
    assert isinstance(mask_type, VectorType)
    bits = IntegerType(mask_type.num_elements)
    test = build_value(
        block,
        ops.I_ICmp,
        IntegerType(1),
        (
            build_value(block, ops.I_BitCast, bits, (mask,), CastProperties()),
            build_iconst(function, bits, -1),
        ),
        CompareProperties(pred=Predicate.EQ if zero else Predicate.NE),
    )
    inputs = list(g.data_inputs(anchor))
    replace_pure(anchor, test)
    _remove_unused(inputs)


def _integer_lanes(block: Block, value: Value) -> Value:
    """`value` as a vector of integer lanes, bitcast to i64 lanes if it
    has others; a mask sign-extended to its compare's lanes."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    if typ.element_type == IntegerType(1):
        bits = _mask_bits(value)
        assert bits is not None
        lanes = VectorType(IntegerType(bits), typ.num_elements)
        return build_value(block, ops.I_SExt, lanes, (value,), CastProperties())
    if isinstance(typ.element_type, IntegerType):
        return value
    lanes = VectorType(IntegerType(64), element_bits(typ) * typ.num_elements // 64)
    return build_value(block, ops.I_BitCast, lanes, (value,), CastProperties())


def _rewrite(anchor: Operation, a: Value, b: Value | None, zero: bool) -> None:
    block = anchor.block
    function = function_of(block)
    if b is not None and _is_zero(a):
        a, b = b, None
    if b is not None and not _is_zero(b):
        a = _integer_lanes(block, a)
        b = _integer_lanes(block, b)
        a = build_value(block, ops.I_Xor, g.value_type(a), (a, b), BinOpProperties())
    a = _integer_lanes(block, a)
    typ = g.value_type(a)
    assert isinstance(typ, VectorType)
    element = typ.element_type
    assert isinstance(element, IntegerType)
    signature = FunctionType(element, (typ,), False)
    name = f"llvm.vector.reduce.or.v{typ.num_elements}i{element.bits}"
    reduction = build_call(
        block,
        element,
        (
            build_constant(
                function,
                declare_function(function, name, signature),
            ),
            a,
        ),
        build_call_properties(
            ops.I_BuiltinCall,
            {
                "attributes": UNORDERED_ATTRIBUTES,
                "function_type": signature,
                "num_arguments": 1,
                "argument_attributes": ((),),
            },
        ),
    )
    test = build_value(
        block,
        ops.I_ICmp,
        IntegerType(1),
        (reduction.results[0], build_iconst(function, element, 0)),
        CompareProperties(pred=Predicate.EQ if zero else Predicate.NE),
    )
    inputs = list(g.data_inputs(anchor))
    replace_pure(anchor, test)
    _remove_unused(inputs)


def _remove_unused(pending: list[Value]) -> None:
    """Remove the pure operations among `pending` that nothing reads any
    more, and so on up their inputs."""
    while pending:
        operation = g.defining_op(pending.pop())
        if (
            operation is None
            or operation.block is INVALID_BLOCK
            or operation.name not in _PURE
            or any(result.uses for result in operation.results)
        ):
            continue
        pending.extend(g.data_inputs(operation))
        invalidate_operation(operation)


def _rewrite_zero_test(_ctx: RewriteContext, operation: Operation) -> bool:
    test = _zero_test(operation)
    if test is None:
        return False
    _rewrite(operation, *test)
    return True


def _rewrite_bitcast_test(_ctx: RewriteContext, operation: Operation) -> bool:
    test = _bitcast_test(operation)
    if test is None:
        return False
    _rewrite_as_mask(operation, *test)
    return True


# With SSE4.1, the zero tests in all their forms: compares, and the or/and
# reductions of masks, as calls or as lanes extracted from shuffle trees.
R_ZERO_TESTS = RewriteRule(
    _rewrite_zero_test,
    operations=(ops.I_ICmp, ops.I_BuiltinCall, ops.I_ExtractElement),
)
# With SSE2 alone, the compares of vectors bitcast to one integer.
R_BITCAST_TESTS = RewriteRule(_rewrite_bitcast_test, operations=(ops.I_ICmp,))


def zero_test_rules(features: X86Feature) -> tuple[RewriteRule[RewriteContext], ...]:
    """The zero-test rule `features` allow: all forms with SSE4.1, bitcast
    compares as equality masks with SSE2 alone, none without."""
    if X86Feature.FeatureSSE41 in features:
        return (R_ZERO_TESTS,)
    if X86Feature.FeatureSSE2 in features:
        return (R_BITCAST_TESTS,)
    return ()
