"""
Reductions of shuffles that together take every lane of one vector once.

## Interface

`R_REDUCE_WITHOUT_PERMUTATIONS`, a rewrite rule, replaces each integer
`llvm.vector.reduce.{add,mul,and,or,xor}` whose operand is a tree of the
reduction's own lane-wise operation (`add` for `add`, and so on) over
shuffles of one vector, which between them take each of its lanes exactly
once, by the reduction of that vector. The inner operations of the tree
must have no other reader; the shuffles may, and stay for those. What
nothing reads any more goes. Calls of the same element-wise intrinsic on
the same arguments count as one vector, as vectorized code repeats them
for each shuffle.

The operations are associative and commutative on integers, so the
reduction adds up the same lanes in another order: the shuffles only
reorder what is reduced anyway. JM lencod's `HadamardSAD8x8` sums the
eight strided columns of an 8x8 matrix and reduces the sum, which is the
sum of the matrix. Its shuffles are a transpose; without them the matrix
is reduced piece by piece, and with no shuffle left in its graph, the
`abs` can take YMM registers. Floating reductions are left alone: their
order is part of their meaning unless they may be reassociated.
"""

from __future__ import annotations

from collections import Counter

from ir.ir import INVALID_BLOCK, Operation, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.calls import build_call, build_call_properties
from isel.generic_build import build_constant, function_of
from isel.generic_ops import BuiltinCallProperties
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import declare_function, replace_pure
from isel.vector_legalize import lane_intrinsic
from llvm_ir.types import FunctionType, IntegerType, VectorType
from mir.mistate import type_state

_COMBINES = {
    "add": ops.I_Add,
    "mul": ops.I_Mul,
    "and": ops.I_And,
    "or": ops.I_Or,
    "xor": ops.I_Xor,
}


def _leaves(value: Value, combine: object, leaves: list[Value]) -> None:
    """The operands of the tree of `combine` operations that `value` is;
    an inner one that something else reads too is a leaf."""
    operation = g.defining_op(value)
    if operation is None or operation.name is not combine:
        leaves.append(value)
        return
    for operand in g.data_inputs(operation):
        inner = g.defining_op(operand)
        if inner is not None and inner.name is combine and len(operand.uses) > 1:
            leaves.append(operand)
        else:
            _leaves(operand, combine, leaves)


def _same_argument(a: Value, b: Value) -> bool:
    """The same value, or integer constants of one type and value, such as
    `abs`'s poison flag, which each call has its own copy of."""
    if a is b:
        return True
    value = g.int_constant(a)
    return (
        value is not None
        and value == g.int_constant(b)
        and g.value_type(a) == g.value_type(b)
    )


def _same_vector(a: Value, b: Value) -> bool:
    """Whether `a` and `b` are one vector: the same value, or results of
    calls of one element-wise intrinsic, which has no effects, on the same
    arguments."""
    if a is b:
        return True
    first, second = g.defining_op(a), g.defining_op(b)
    if (
        first is None
        or second is None
        or first.name is not ops.I_BuiltinCall
        or second.name is not ops.I_BuiltinCall
        or first.props(BuiltinCallProperties).callee_name
        != second.props(BuiltinCallProperties).callee_name
        or lane_intrinsic(first.props(BuiltinCallProperties).callee_name) is None
    ):
        return False
    ours, theirs = g.call_arguments(first), g.call_arguments(second)
    return len(ours) == len(theirs) and all(
        _same_argument(ours[i], theirs[i]) for i in range(len(ours))
    )


def _permuted_source(leaves: list[Value]) -> Value | None:
    """The vector whose lanes the shuffles `leaves` take, each exactly once
    among them, or None."""
    source: Value | None = None
    taken: Counter[int] = Counter()
    for leaf in leaves:
        shuffle = g.defining_op(leaf)
        if shuffle is None or shuffle.name is not ops.I_ShuffleVector:
            return None
        vector = g.data_inputs(shuffle)[0]
        typ = g.value_type(vector)
        mask = g.vector_mask(leaf)
        if (
            not isinstance(typ, VectorType)
            or mask is None
            or any(lane is None or lane >= typ.num_elements for lane in mask)
        ):
            return None
        if source is None:
            source = vector
        elif not _same_vector(source, vector):
            return None
        taken.update(lane for lane in mask if lane is not None)
    if source is None:
        return None
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    if taken != Counter(range(typ.num_elements)):
        return None
    return source


def _remove_unread(values: list[Value]) -> None:
    """Remove what `values` define where nothing reads it any more: lane-wise
    operations and shuffles, and calls of element-wise intrinsics, whose
    state the later readers of their state take instead."""
    pending = list(values)
    while pending:
        operation = g.defining_op(pending.pop())
        if operation is None or operation.block is INVALID_BLOCK:
            continue
        if any(r.uses for r in operation.results if r.type is not type_state):
            continue
        name = operation.name
        if name is ops.I_BuiltinCall:
            if (
                lane_intrinsic(operation.props(BuiltinCallProperties).callee_name)
                is None
            ):
                continue
            arguments = g.call_arguments(operation)
            replace_pure(operation, arguments[0])
            continue
        if name not in (ops.I_ShuffleVector, *_COMBINES.values()):
            continue
        inputs = g.data_inputs(operation)
        invalidate_operation(operation)
        pending.extend(inputs)


def _reduce_without_permutation(_ctx: RewriteContext, operation: Operation) -> bool:
    name = operation.props(BuiltinCallProperties).callee_name
    combine = _COMBINES[name.split(".")[3]]
    arguments = g.call_arguments(operation)
    if len(arguments) != 1:
        return False
    leaves: list[Value] = []
    _leaves(arguments[0], combine, leaves)
    source = _permuted_source(leaves)
    if source is None:
        return False
    typ = g.value_type(source)
    assert isinstance(typ, VectorType)
    element = typ.element_type
    assert isinstance(element, IntegerType)
    kind = name.split(".")[3]
    reduced = f"llvm.vector.reduce.{kind}.v{typ.num_elements}i{element.bits}"
    signature = FunctionType(element, (typ,), False)
    replace_pure(
        operation,
        build_call(
            operation.block,
            element,
            (
                build_constant(
                    function_of(operation),
                    declare_function(function_of(operation), reduced, signature),
                ),
                source,
            ),
            build_call_properties(
                ops.I_BuiltinCall,
                {
                    "function_type": signature,
                    "num_arguments": 1,
                    "argument_attributes": ((),),
                },
            ),
        ),
    )
    _remove_unread([arguments[0]])
    return True


R_REDUCE_WITHOUT_PERMUTATIONS = RewriteRule(
    _reduce_without_permutation,
    callee_prefixes=tuple(f"llvm.vector.reduce.{kind}." for kind in _COMBINES),
)
