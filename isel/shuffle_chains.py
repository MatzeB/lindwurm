"""
Shuffle chains of constants and one scalar, before vector legalization.

## Interface

`R_COMPOSE_SHUFFLE_CHAINS`, a rewrite rule, replaces each `shufflevector` whose
defined lanes all come, through other shuffles and `insertelement`s, from
constant lanes or from one and the same scalar by one blend of a splat of
that scalar with a constant vector of the shuffle's type:
`shufflevector(splat(s), C, mask)`, every lane in place, the lanes of the
splat where the scalar goes, those of `C` where a constant does. A shuffle
of constant lanes alone becomes the constant, one of the scalar alone its
splat. Only a chain is composed, a shuffle of at least one other
shuffle: a single shuffle of an insert into a constant is already two
instructions. The walk follows each lane through at most sixteen links.

Vectorized code builds such vectors in steps: ldecod's `ercReset` puts a
zero vector and a splat together into 16 lanes and interleaves those with a
vector of ones into 24. Taken step by step, each piece of the 24 lanes is a
shuffle of pieces of the 16 and of the ones; composed, it is a broadcast
and one blend with a constant per piece. LLVM's DAG combine composes such
chains (`combineX86ShufflesRecursively()` takes constant operands apart
into their lanes); the target's own shuffle lowering then sees only the
blend.

Chains of two or more vectors other than splats are left alone: their
composed mask may read more pieces than each step does.
"""

from __future__ import annotations

from ir.ir import Operation, Value
from ir.mutate import invalidate_operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_poison,
    build_value,
    function_of,
)
from isel.rewrite import RewriteContext, RewriteRule
from isel.rewrite_utils import replace_pure
from isel.vector_legalize import constant_lane
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantInt,
    ConstantVector,
    UndefValue,
)
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationProperties

# How many shuffles and inserts a lane is followed through.
_DEPTH = 16


def _compose(_ctx: RewriteContext, shuffle: Operation) -> bool:
    block = shuffle.block
    function = function_of(block)
    typ = g.value_type(shuffle.results[0])
    mask = g.vector_mask(shuffle.results[0])
    if not isinstance(typ, VectorType) or typ.scalable or mask is None:
        return False
    sources = [operand.value for operand in shuffle.operands[:2]]
    if _composed(shuffle, typ) or not any(
        g.matches(value, ops.I_ShuffleVector) for value in sources
    ):
        # One step already: a shuffle of an insert into a constant is the
        # insert and one shuffle, one fewer than a splat and a blend.
        return False
    lanes: list[Constant | Value | None] = []
    scalar: Value | None = None
    for lane in range(typ.num_elements):
        traced = _trace(shuffle.results[0], lane, _DEPTH)
        if traced is _UNKNOWN:
            return False
        if isinstance(traced, Value):
            if scalar is not None and traced is not scalar:
                return False
            scalar = traced
        lanes.append(traced)  # ty: ignore[invalid-argument-type]
    constants = [lane for lane in lanes if isinstance(lane, Constant)]
    element = typ.element_type
    constant = ConstantVector(
        typ,
        [lane if isinstance(lane, Constant) else UndefValue(element) for lane in lanes],
    )
    if scalar is None:
        replacement = build_constant(function, constant)
    else:
        index = IntegerType(32)
        inserted = build_value(
            block,
            ops.I_InsertElement,
            typ,
            (
                build_poison(function, typ),
                scalar,
                build_iconst(function, IntegerType(64), 0),
            ),
            MIOperationProperties(),
            simplify=False,
        )
        splat = build_value(
            block,
            ops.I_ShuffleVector,
            typ,
            (
                inserted,
                build_poison(function, typ),
                build_constant(
                    function,
                    ConstantAggregateZero(VectorType(index, typ.num_elements)),
                ),
            ),
            MIOperationProperties(),
            simplify=False,
        )
        replacement = splat
        if constants:
            lanes_mask: list[Constant] = [
                UndefValue(index)
                if lane is None
                else ConstantInt(
                    index, n + (typ.num_elements if lane is not scalar else 0)
                )
                for n, lane in enumerate(lanes)
            ]
            replacement = build_value(
                block,
                ops.I_ShuffleVector,
                typ,
                (
                    splat,
                    build_constant(function, constant),
                    build_constant(
                        function,
                        ConstantVector(VectorType(index, typ.num_elements), lanes_mask),
                    ),
                ),
                MIOperationProperties(),
                simplify=False,
            )
    inputs = [operand.value for operand in shuffle.operands]
    replace_pure(shuffle, replacement)
    for value in inputs:
        _remove_if_dead(value)
    return True


R_COMPOSE_SHUFFLE_CHAINS = RewriteRule(_compose, operations=(ops.I_ShuffleVector,))


def _composed(shuffle: Operation, typ: VectorType) -> bool:
    """Whether `shuffle` is a splat of type `typ` as this pass makes one, or
    the blend of such a splat with a constant, every lane in place."""
    first, second = (operand.value for operand in shuffle.operands[:2])
    mask = g.vector_mask(shuffle.results[0])
    assert mask is not None
    if _splat(first, typ):
        return g.is_undef_or_poison(second) or (
            g.matches(second, ops.I_Constant)
            and all(lane in (None, n, n + len(mask)) for n, lane in enumerate(mask))
        )
    return (
        g.matches(first, ops.I_InsertElement)
        and g.is_undef_or_poison(second)
        and _splat(shuffle.results[0], typ)
    )


def _splat(value: Value, typ: VectorType) -> bool:
    """Whether `value` is lane 0 of an insert into an undefined vector of
    `typ`, shuffled into all lanes of `typ`."""
    if not g.matches(value, ops.I_ShuffleVector) or g.value_type(value) != typ:
        return False
    mask = g.vector_mask(value)
    source = g.operation(value).operands[0].value
    if mask is None or not g.matches(source, ops.I_InsertElement):
        return False
    vector, _, index = g.data_inputs(g.operation(source))
    return (
        g.value_type(source) == typ
        and g.is_undef_or_poison(vector)
        and g.int_constant(index) == 0
        and all(lane in (None, 0) for lane in mask)
    )


def _remove_if_dead(value: Value) -> None:
    """Remove the shuffle or insert that made `value` once nothing reads it,
    and so on up the chain."""
    pending = [value]
    while pending:
        value = pending.pop()
        if not g.matches(value, ops.I_ShuffleVector, ops.I_InsertElement):
            continue
        operation = g.operation(value)
        if any(result.uses for result in operation.results):
            continue
        pending.extend(operand.value for operand in operation.operands)
        invalidate_operation(operation)


class _Unknown:
    """A lane that comes from something else than a constant or a scalar."""


_UNKNOWN = _Unknown()


def _trace(value: Value, lane: int, depth: int) -> Constant | Value | _Unknown | None:
    """Lane `lane` of `value`: a constant, the scalar inserted there, None
    where it is undefined, or `_UNKNOWN`."""
    if g.is_undef_or_poison(value):
        return None
    if g.matches(value, ops.I_Constant):
        payload = g.payload(value)
        if not isinstance(payload, ConstantAggregateZero | ConstantVector):
            return _UNKNOWN
        lane_constant = constant_lane(payload, lane)
        return None if isinstance(lane_constant, UndefValue) else lane_constant
    if depth == 0:
        return _UNKNOWN
    if g.matches(value, ops.I_InsertElement):
        source, scalar, index_value = g.data_inputs(g.operation(value))
        index = g.int_constant(index_value)
        if index is None:
            return _UNKNOWN
        if index == lane:
            return scalar
        return _trace(source, lane, depth - 1)
    if g.matches(value, ops.I_ShuffleVector):
        operation = g.operation(value)
        mask = g.vector_mask(value)
        source_type = g.value_type(operation.operands[0].value)
        if mask is None or not isinstance(source_type, VectorType):
            return _UNKNOWN
        selected = mask[lane]
        if selected is None:
            return None
        width = source_type.num_elements
        source = operation.operands[0 if selected < width else 1].value
        return _trace(source, selected % width, depth - 1)
    return _UNKNOWN
