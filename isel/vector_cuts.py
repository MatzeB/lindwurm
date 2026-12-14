"""Cut a connected vector graph into parts that legalize on their own.

`legalize_vectors()` (isel/vector_legalize.py) gives every vector of a graph
the same pieces. A graph whose pieces something decides, a target intrinsic
of 512 bits or a vector argument in a wide register, can hold operations
without a form at that width. `cut_graph()` takes those out into graphs of
their own: each value that crosses is taken apart on one side and put
together on the other. With pieces of 512 bits on one side and 256 on the
other,

    %b = g.shl <64 x i8> %a, %n          // no 512-bit form
    %c = g.builtin_call @target(%b)      // only a 512-bit form

becomes

    %a.lo = g.shufflevector %a, poison, <0, ..., 31>       // bridge
    %a.hi = g.shufflevector %a, poison, <32, ..., 63>      // bridge
    %a.n = g.shufflevector %a.lo, %a.hi, <0, ..., 63>
    %b.n = g.shl <64 x i8> %a.n, %n
    %b.lo = g.shufflevector %b.n, poison, <0, ..., 31>
    %b.hi = g.shufflevector %b.n, poison, <32, ..., 63>
    %b = g.shufflevector %b.lo, %b.hi, <0, ..., 63>        // bridge
    %c = g.builtin_call @target(%b)

The bridges read and make vectors that are legal on both sides. They belong
to no graph: `vector_components()` leaves them out, so that nothing joins
the two sides, and legalization leaves them as they are. `%a.n`, `%b.n` and
the shuffles that make or read them are ordinary operations of the narrow
graph, which legalization resolves to the halves. Masks of `i1` lanes and
vectors that only go lane by lane have no pieces to cross in: the caller
keeps what they join on one side.
"""

from __future__ import annotations

from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_constant, build_poison, build_values, function_of
from isel.vector_legalize import shared_vector
from llvm_ir.constants import ConstantInt, ConstantVector, PoisonValue
from llvm_ir.types import IntegerType, Type, VectorType
from mir.mioperation import MIOperationProperties

type Pieces = Callable[[VectorType], tuple[Type, ...]]


@dataclass(slots=True)
class GraphCuts:
    """The `bridges` between the graphs, the operations that belong to
    none."""

    bridges: set[Operation] = field(default_factory=set)


def _shuffle(
    block: Block,
    first: Value,
    second: Value | None,
    lanes: Iterable[int | None],
    bridges: set[Operation] | None,
) -> Value:
    """`shufflevector` of `lanes` from `first` and `second`, one of `bridges`
    unless it belongs to the graph on one side."""
    typ = g.value_type(first)
    assert isinstance(typ, VectorType)
    function = function_of(block)
    i32 = IntegerType(32)
    mask = [PoisonValue(i32) if i is None else ConstantInt(i32, i) for i in lanes]
    # Not `build_value()`, which makes nothing of a shuffle that leaves the
    # lanes in place: the two sides would share the vector again.
    (result,) = build_values(
        block,
        ops.I_ShuffleVector,
        (VectorType(typ.element_type, len(mask)),),
        (
            first,
            build_poison(function, typ) if second is None else second,
            build_constant(function, ConstantVector(VectorType(i32, len(mask)), mask)),
        ),
        MIOperationProperties(),
    )
    if bridges is not None:
        bridges.add(g.operation(result))
    return result


def _lanes(typ: Type) -> int:
    assert isinstance(typ, VectorType)
    return typ.num_elements


def _take_apart(
    block: Block,
    value: Value,
    parts: tuple[Type, ...],
    bridges: set[Operation] | None = None,
) -> list[Value]:
    """`value` as vectors of the types `parts`, the lanes it does not have
    undefined."""
    typ = g.value_type(value)
    if parts == (typ,):
        return [value]
    count = _lanes(typ)
    result = []
    start = 0
    for part in parts:
        lanes = range(start, start + _lanes(part))
        result.append(
            _shuffle(
                block, value, None, (i if i < count else None for i in lanes), bridges
            )
        )
        start += _lanes(part)
    return result


def _put_together(
    block: Block,
    parts: list[Value],
    typ: VectorType,
    bridges: set[Operation] | None = None,
) -> Value:
    """The vector of `typ` whose lanes are those of `parts` in order,
    without the padding of the last one: pairs joined until one is left."""
    widest = max(_lanes(g.value_type(part)) for part in parts)
    level = [
        part
        if (count := _lanes(g.value_type(part))) == widest
        else _shuffle(
            block,
            part,
            None,
            (i if i < count else None for i in range(widest)),
            bridges,
        )
        for part in parts
    ]
    while len(level) > 1:
        count = _lanes(g.value_type(level[0]))
        joined = []
        for i in range(0, len(level), 2):
            pair = level[i : i + 2]
            joined.append(
                _shuffle(
                    block,
                    pair[0],
                    pair[1] if len(pair) == 2 else None,
                    (
                        lane if lane < count * len(pair) else None
                        for lane in range(2 * count)
                    ),
                    bridges,
                )
            )
        level = joined
    if _lanes(g.value_type(level[0])) != typ.num_elements:
        return _shuffle(block, level[0], None, range(typ.num_elements), bridges)
    return level[0]


def _cross(
    block: Block, value: Value, wide: Pieces, narrow: Pieces, cuts: GraphCuts, up: bool
) -> Value:
    """A copy of `value` for the other side, made in `block`: from the wide
    graph into the narrow one, or `up` from the narrow one into the wide."""
    typ = g.value_type(value)
    assert isinstance(typ, VectorType)
    wide_types = wide(typ)
    narrow_types = [narrow(part) for part in wide_types if isinstance(part, VectorType)]
    assert len(narrow_types) == len(wide_types)
    if not up:
        parts: list[Value] = []
        for part, pieces in zip(
            _take_apart(block, value, wide_types),
            narrow_types,
            strict=True,
        ):
            if pieces == (g.value_type(part),):
                # Legal on both sides: the same lanes, as another value.
                parts.append(
                    _shuffle(
                        block,
                        part,
                        None,
                        range(_lanes(g.value_type(part))),
                        cuts.bridges,
                    )
                )
            else:
                parts += _take_apart(block, part, pieces, cuts.bridges)
        return _put_together(block, parts, typ)
    pieces = [piece for part in narrow_types for piece in part]
    taken = iter(_take_apart(block, value, tuple(pieces)))
    joined = []
    for part, made in zip(wide_types, narrow_types, strict=True):
        assert isinstance(part, VectorType)
        own = [next(taken) for _ in made]
        if len(own) == 1:
            joined.append(
                _shuffle(block, own[0], None, range(_lanes(part)), cuts.bridges)
            )
        else:
            joined.append(_put_together(block, own, part, cuts.bridges))
    return _put_together(block, joined, typ)


def cut_graph(
    group: list[Operation], wide: Pieces, narrow: Pieces, cuts: GraphCuts
) -> None:
    """Take `group`, operations of one graph in function order, out of it:
    the graph keeps the pieces `wide`, the group may take the pieces
    `narrow` or wider ones. No `i1` vector or other value without pieces
    may cross between them."""
    members = set(group)
    narrowed: dict[tuple[Value, Block], Value] = {}
    for operation in group:
        for operand in list(operation.operands):
            value = operand.value
            if not shared_vector(value) or value.owner in members:
                continue
            key = (value, operation.block)
            if key not in narrowed:
                narrowed[key] = _cross(
                    operation.block, value, wide, narrow, cuts, up=False
                )
            operand.set(narrowed[key])
    for operation in group:
        for result in operation.results:
            if not shared_vector(result):
                continue
            outside = [
                use
                for use in result.uses
                if not (isinstance(use, OpOperand) and use.owner in members)
            ]
            if not outside:
                continue
            widened = _cross(operation.block, result, wide, narrow, cuts, up=True)
            for use in outside:
                use.set(widened)
