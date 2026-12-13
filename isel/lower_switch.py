"""Materialize switch plans as generic MIR before scalar legalization.

The planner only borrows the CFG while choosing a strategy. Each chosen plan
immediately becomes real blocks and edge arguments, including state. A bit test
and a bounded jump-table dispatch remain explicit operations for target selection.
Unreachable blocks are removed after all switches have been materialized.
A switch on a constant becomes a jump, which can leave a loop with no way
out; such a loop gets its never-taken exit (`end_infinite_loops()`) as
`llvm2mir()` gives one to the loops it finds.
The current materializer supports scalar selectors and integer results up to
64 bits, with 32/64-bit comparison words. Memory result tables remain unsupported
and must be disabled in the supplied policy. A selector narrower than 32 bits
whose cases lie closer together as unsigned values is zero-extended before
planning, as CodeGenPrepare's optimizeSwitchType does.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from bisect import bisect_left, bisect_right
from dataclasses import dataclass, field, replace

from analysis.branch_probability import DENOMINATOR, probabilities_from_masses
from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, remove_edge
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import (
    build,
    build_fconst,
    build_iconst,
    build_value,
    function_of,
)
from isel.generic_ext_ops import I_BitTest, I_JumpTable
from isel.generic_ops import (
    BinOpProperties,
    BranchProperties,
    CastProperties,
    CompareProperties,
    SelectProperties,
)
from isel.infinite_loops import end_infinite_loops
from isel.switch import (
    AffineResult,
    BitTests,
    ComputeValues,
    ConstantResult,
    Equal,
    If,
    Index,
    InRange,
    JumpTable,
    LessThan,
    PackedLookup,
    ResultExpression,
    SelectResult,
    Strategy,
    SwitchFacts,
    SwitchLoweringPolicy,
    Transfer,
    Unreachable,
    plan_switch,
)
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, typ_i1
from mir.jump_table import MIJumpTable, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    get_value_name,
    has_profiled_probabilities,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import type_state

# Selector values as inclusive signed intervals, sorted and disjoint.
type _Reach = list[tuple[int, int]]


def _intersect(reach: _Reach, low: int, high: int) -> _Reach:
    return [
        (max(start, low), min(end, high))
        for start, end in reach
        if start <= high and end >= low
    ]


def _subtract(reach: _Reach, low: int, high: int) -> _Reach:
    result = []
    for start, end in reach:
        if end < low or start > high:
            result.append((start, end))
            continue
        if start < low:
            result.append((start, low - 1))
        if end > high:
            result.append((high + 1, end))
    return result


@dataclass(slots=True)
class _Masses:
    """How likely each selector value is, from the switch's probabilities:
    a case value its edge's probability, the default's spread evenly over
    the other values, as the planner's costs see it."""

    low: int
    high: int
    keys: list[int]
    weights: dict[int, float]
    density: float

    def mass(self, reach: _Reach) -> float:
        total = 0.0
        for start, end in reach:
            first = bisect_left(self.keys, start)
            last = bisect_right(self.keys, end)
            total += sum(self.weights[key] for key in self.keys[first:last])
            total += self.density * (end - start + 1 - (last - first))
        return total

    def index_range(self, index: Index) -> list[tuple[int, int]]:
        """An index's values, wrapping at the selector width as the
        subtraction does."""
        end = index.base + index.size - 1
        if end <= self.high:
            return [(index.base, end)]
        span = self.high - self.low + 1
        return [(index.base, self.high), (self.low, end - span)]


@dataclass(slots=True)
class SwitchContext:
    function: MIFunction = field(repr=False)
    root: Block = field(repr=False)
    state: Value = field(repr=False)
    selector: Value = field(repr=False)
    width: int
    names: set[str]
    # The selector's width where it was zero-extended to `width`: case values
    # are then its unsigned values. Zero for a sign-extended selector.
    zero_extended_bits: int = 0
    # Present when the switch had edge probabilities: the new branches get
    # theirs from it.
    masses: _Masses | None = None
    # The switch's probabilities came from `!prof` weights, and so do the
    # new branches'.
    profiled: bool = False


def _constant(block: Block, bits: int, value: int) -> Value:
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    return build_iconst(function_of(block), IntegerType(bits), value)


def _cast(block: Block, value: Value, bits: int) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    if typ.bits == bits:
        return value
    name = ops.I_ZExt if typ.bits < bits else ops.I_Trunc
    return build_value(block, name, IntegerType(bits), (value,), CastProperties())


def _binary(
    block: Block,
    name: MIOperationName,
    value: Value,
    rhs: int,
) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return build_value(
        block,
        name,
        typ,
        (value, _constant(block, typ.bits, rhs)),
        BinOpProperties(),
    )


def _case_value(ctx: SwitchContext, value: int) -> int:
    """A signed case value as the extended selector holds it."""
    bits = ctx.zero_extended_bits
    return value & ((1 << bits) - 1) if bits else value


def _index(ctx: SwitchContext, block: Block, index: Index) -> Value:
    if not index.base:
        return ctx.selector
    return _binary(block, ops.I_Sub, ctx.selector, _case_value(ctx, index.base))


def _zero_extends(node: Strategy) -> bool:
    """Whether a plan works on the zero-extended selector: it orders no
    values (`LessThan` is signed) and no range or table runs from negative
    to non-negative values, which zero extension pulls apart. SelectionDAG
    zero-extends the selector of its range checks and tables the same way,
    and a load then extends as it is: `movzwl` rather than `movswl`."""
    pending: list[Strategy] = [node]
    while pending:
        node = pending.pop()
        if isinstance(node, If):
            if isinstance(node.test, LessThan):
                return False
            if isinstance(node.test, InRange) and not _same_sign(node.test.index):
                return False
            pending.extend((node.yes, node.no))
        elif isinstance(node, (JumpTable, BitTests, ComputeValues)):
            if not _same_sign(node.index):
                return False
            pending.append(node.miss)
    return True


def _same_sign(index: Index) -> bool:
    return (index.base < 0) == (index.base + index.size - 1 < 0)


def _compare(
    block: Block,
    value: Value,
    rhs: int,
    pred: Predicate,
) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return build_value(
        block,
        ops.I_ICmp,
        typ_i1,
        (value, _constant(block, typ.bits, rhs)),
        CompareProperties(pred=pred),
    )


def _bit_test(
    block: Block,
    mask: int,
    index: Value,
    size: int,
) -> Value:
    assert 0 < size <= 64
    bits = 32 if size <= 32 else 64
    index = _cast(block, index, bits)
    return build_value(
        block,
        I_BitTest,
        typ_i1,
        (_constant(block, bits, mask), index),
        MIOperationProperties(),
    )


def _state(ctx: SwitchContext, block: Block) -> Value:
    return ctx.state if block is ctx.root else block.arguments[0]


def _child(ctx: SwitchContext) -> Block:
    number = len(ctx.names)
    while (name := f"switch{number}") in ctx.names:
        number += 1
    ctx.names.add(name)
    block = Block(parent=ctx.function)
    set_value_name(block, name)
    block.add_argument(type_state)
    ctx.function.blocks.insert(-1, block)
    return block


def _branch(
    ctx: SwitchContext,
    block: Block,
    condition: Value,
    yes_reach: _Reach,
    no_reach: _Reach,
) -> tuple[Block, Block]:
    """Branch to two new blocks, which the selector values in `yes_reach`
    and `no_reach` get to."""
    yes, no = _child(ctx), _child(ctx)
    build(block, ops.I_Br, (condition,), BranchProperties())
    block.add_successor(yes, [_state(ctx, block)])
    block.add_successor(no, [_state(ctx, block)])
    masses = ctx.masses
    if masses is not None:
        set_successor_probabilities(
            block,
            probabilities_from_masses((masses.mass(yes_reach), masses.mass(no_reach))),
            ctx.profiled,
        )
    return yes, no


def _split(reach: _Reach, ranges: list[tuple[int, int]]) -> tuple[_Reach, _Reach]:
    """The values of `reach` within `ranges`, and the others."""
    inside: _Reach = []
    outside = reach
    for low, high in ranges:
        inside.extend(_intersect(reach, low, high))
        outside = _subtract(outside, low, high)
    return sorted(inside), outside


def _mask_values(index: Index, mask: int) -> list[tuple[int, int]]:
    """The selector values whose bit is set in a mask over the index."""
    return [
        (index.base + bit, index.base + bit)
        for bit in range(index.size)
        if mask >> bit & 1
    ]


def _expression(
    block: Block,
    expr: ResultExpression,
    index: Value,
    size: int,
) -> Value:
    if isinstance(expr, ConstantResult):
        if isinstance(expr.result_type, IntegerType):
            return _constant(block, expr.result_type.bits, expr.value)
        return build_fconst(function_of(block), expr.result_type, expr.value)
    index = _cast(block, index, 64)
    if isinstance(expr, AffineResult):
        value = _binary(block, ops.I_Mul, index, expr.multiplier)
        value = _binary(block, ops.I_Add, value, expr.offset)
        return _cast(block, value, expr.bits)
    if isinstance(expr, PackedLookup):
        count = _binary(block, ops.I_Mul, index, expr.element_bits)
        # Packed lookups only reach shifts smaller than the packed word.
        value = build_value(
            block,
            ops.I_LShr,
            IntegerType(64),
            (_constant(block, 64, expr.data), count),
            BinOpProperties(),
        )
        value = _binary(block, ops.I_And, value, (1 << expr.element_bits) - 1)
        return _cast(block, value, expr.bits)
    if isinstance(expr, SelectResult):
        condition = _bit_test(block, expr.mask, index, size)
        return build_value(
            block,
            ops.I_Select,
            IntegerType(expr.bits),
            (
                condition,
                _constant(block, expr.bits, expr.if_set),
                _constant(block, expr.bits, expr.if_clear),
            ),
            SelectProperties(),
        )
    raise ValueError("Switch result tables are not enabled")


def _transfer(ctx: SwitchContext, block: Block, action: Transfer) -> None:
    values = [value for _, value in action.incoming]
    assert len(values) + 1 == len(action.destination.arguments)
    block.add_successor(action.destination, [_state(ctx, block), *values])


def _jump_table(
    ctx: SwitchContext, block: Block, node: JumpTable, index: Value, reach: _Reach
) -> None:
    filler = next(action for action in node.entries if isinstance(action, Transfer))
    actions: dict[Transfer, int] = {}
    slots: list[int] = []
    masses: list[float] = []
    for position, action in enumerate(node.entries):
        if isinstance(action, Unreachable):
            action = filler
        assert isinstance(action, Transfer)
        if action not in actions:
            actions[action] = len(actions)
            masses.append(0.0)
            _transfer(ctx, block, action)
        slots.append(actions[action])
        if ctx.masses is not None:
            value = node.index.base + position
            masses[actions[action]] += ctx.masses.mass(_intersect(reach, value, value))
    index = _cast(block, index, 64)
    set_block_jump_table(block, MIJumpTable(tuple(slots)))
    build(block, I_JumpTable, (index,), MIOperationProperties())
    if ctx.masses is not None and len(masses) > 1:
        set_successor_probabilities(
            block, probabilities_from_masses(masses), ctx.profiled
        )


def _materialize(
    ctx: SwitchContext, block: Block, node: Strategy, reach: _Reach
) -> None:
    """`reach` is what selector values get here, for the probabilities."""
    if isinstance(node, Unreachable):
        build(
            block,
            ops.I_Unreachable,
            (_state(ctx, block),),
            MIOperationProperties(),
        )
        return
    if isinstance(node, Transfer):
        _transfer(ctx, block, node)
        build(block, ops.I_Br, (), BranchProperties())
        return
    masses = ctx.masses
    if isinstance(node, If):
        test = node.test
        if isinstance(test, (Equal, LessThan)):
            condition = _compare(
                block,
                ctx.selector,
                _case_value(ctx, test.value),
                Predicate.EQ if isinstance(test, Equal) else Predicate.SLT,
            )
            if isinstance(test, Equal):
                yes_reach, no_reach = _split(reach, [(test.value, test.value)])
            else:
                low = -(1 << (ctx.width - 1))
                yes_reach, no_reach = _split(reach, [(low, test.value - 1)])
        else:
            assert isinstance(test, InRange)
            condition = _compare(
                block,
                _index(ctx, block, test.index),
                test.index.size - 1,
                Predicate.ULE,
            )
            ranges = masses.index_range(test.index) if masses is not None else []
            yes_reach, no_reach = _split(reach, ranges)
        yes, no = _branch(ctx, block, condition, yes_reach, no_reach)
        _materialize(ctx, yes, node.yes, yes_reach)
        _materialize(ctx, no, node.no, no_reach)
        return
    assert isinstance(node, (BitTests, ComputeValues, JumpTable))
    index = _index(ctx, block, node.index)
    if node.requires_range_check:
        condition = _compare(block, index, node.index.size - 1, Predicate.ULE)
        ranges = masses.index_range(node.index) if masses is not None else []
        inside, outside = _split(reach, ranges)
        block, miss = _branch(ctx, block, condition, inside, outside)
        _materialize(ctx, miss, node.miss, outside)
        reach = inside
    if isinstance(node, JumpTable):
        _jump_table(ctx, block, node, index, reach)
        return
    if isinstance(node, BitTests):
        for i, (mask, action) in enumerate(node.masks):
            if node.exhaustive and i == len(node.masks) - 1:
                _materialize(ctx, block, action, reach)
                return
            hit, reach = _split(reach, _mask_values(node.index, mask))
            yes, no = _branch(
                ctx,
                block,
                _bit_test(block, mask, index, node.index.size),
                hit,
                reach,
            )
            _materialize(ctx, yes, action, hit)
            block = no
        _materialize(ctx, block, node.miss, reach)
        return
    if node.valid_mask is not None:
        valid, invalid = _split(reach, _mask_values(node.index, node.valid_mask))
        block, miss = _branch(
            ctx,
            block,
            _bit_test(block, node.valid_mask, index, node.index.size),
            valid,
            invalid,
        )
        _materialize(ctx, miss, node.miss, invalid)
    values = [
        _expression(block, expr, index, node.index.size) for expr in node.expressions
    ]
    assert len(values) + 1 == len(node.destination.arguments)
    block.add_successor(node.destination, [_state(ctx, block), *values])
    build(block, ops.I_Br, (), BranchProperties())


def _switch_masses(
    switch: Operation, bits: int, low: int, high: int
) -> tuple[SwitchFacts | None, _Masses | None]:
    """Case weights for the planner and value masses for the new branches,
    from the probabilities of the switch's edges: slot 0 is the default,
    then one per case. The selector holds values from `low` to `high`."""
    probabilities = successor_probabilities(switch.block)
    if probabilities is None:
        return None, None
    signed_high = (1 << (bits - 1)) - 1
    weights: dict[int, float] = {}
    for operand, numerator in zip(switch.operands[1:], probabilities[1:], strict=True):
        integer = g.int_constant(operand.value)
        if integer is None:
            return None, None
        value = integer & ((1 << bits) - 1)
        weights[value - (1 << bits) if value > signed_high else value] = (
            numerator / DENOMINATOR
        )
    default = probabilities[0] / DENOMINATOR
    others = (high - low + 1) - len(weights)
    masses = _Masses(
        low, high, sorted(weights), weights, default / others if others else 0.0
    )
    return SwitchFacts(low, high, weights, default), masses


def _unsigned_spans_less(switch: Operation, bits: int) -> bool:
    """Whether the case values of a switch on `bits` lie closer together as
    unsigned values than as signed ones."""
    values = [
        integer & ((1 << bits) - 1)
        for operand in switch.operands[1:]
        if (integer := g.int_constant(operand.value)) is not None
    ]
    if not values:
        return False
    signed = [value - (1 << bits) if value >> (bits - 1) else value for value in values]
    return max(values) - min(values) < max(signed) - min(signed)


def _zero_extend_selector(switch: Operation, bits: int, width: int) -> list[Value]:
    """Switch on the zero-extension of the selector to `width` bits, with
    the case values extended alike: what CodeGenPrepare's
    optimizeSwitchType does before SelectionDAG plans the switch. Returns
    the new case values, which only the switch reads."""
    wide = IntegerType(width)
    selector = switch.operands[0].value
    extended = build_value(
        switch.block, ops.I_ZExt, wide, (selector,), CastProperties()
    )
    switch.operands[0].set(extended)
    cases: list[Value] = []
    for operand in switch.operands[1:]:
        integer = g.int_constant(operand.value)
        assert integer is not None
        case = build_iconst(function_of(switch), wide, integer & ((1 << bits) - 1))
        operand.set(case)
        cases.append(case)
    return cases


def _remove_unreachable(function: MIFunction) -> None:
    reachable: set[Block] = set()
    pending = [function.entry()]
    while pending:
        block = pending.pop()
        if block in reachable:
            continue
        reachable.add(block)
        pending.extend(edge.dest for edge in block.outs)
    reachable.add(function.exit())
    dead = [block for block in function if block not in reachable]
    # Detach all uses in the dead subgraph before dropping its definitions.
    for block in dead:
        for edge in tuple(block.outs):
            remove_edge(edge)
        for operation in block:
            for operand in operation.operands:
                operand.clear()
    for block in dead:
        for operation in tuple(block.operations):
            for result in operation.results:
                function.value_names.pop(result, None)
            invalidate_operation(operation)
        assert all(not argument.uses for argument in block.arguments)
        assert not block.ins
        for argument in block.arguments:
            function.value_names.pop(argument, None)
        function.blocks.remove(block)
        block.parent = None


def lower_switches(function: MIFunction, policy: SwitchLoweringPolicy) -> bool:
    """Expand each switch immediately; leave only the actual, reachable CFG."""
    layout = function.data_layout
    switches = [op for block in function for op in block if op.name is ops.I_Switch]
    names = {get_value_name(block) for block in function}
    for switch in switches:
        typ = g.value_type(switch.operands[0].value)
        if not isinstance(typ, IntegerType) or not 1 <= typ.bits <= 128:
            raise ValueError(
                "Switch materialization requires integer widths 1 through 128"
            )
        bits = typ.bits
        low, high = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
        cases: list[Value] = []
        if 1 < bits < 32 and _unsigned_spans_less(switch, bits):
            cases = _zero_extend_selector(switch, bits, 32)
            bits, low, high = 32, 0, (1 << bits) - 1
        facts, masses = _switch_masses(switch, bits, low, high)
        # Wide selectors retain their high bits in comparisons. The table,
        # packed-value and bit-test paths assume a native integer index.
        plan = plan_switch(
            switch,
            replace(
                policy,
                allow_jump_tables=False,
                allow_bit_tests=False,
                allow_value_tables=False,
                allow_packed_values=False,
                allow_affine_values=False,
            )
            if bits > 64
            else policy,
            facts=facts or SwitchFacts(low, high),
            layout=layout,
        )
        block = switch.block
        assert block.outs
        state = block.outs[0].operands[0].value
        assert all(edge.operands[0].value is state for edge in block.outs)
        ctx = SwitchContext(
            function,
            block,
            state,
            plan.selector,
            32 if plan.bits <= 32 else max(64, plan.bits),
            names,
            masses=masses,
            profiled=has_profiled_probabilities(block),
        )
        set_successor_probabilities(block, None)
        for edge in tuple(block.outs):
            remove_edge(edge)
        invalidate_operation(switch)
        for case in cases:
            if not case.uses and isinstance(case.owner, Operation):
                invalidate_operation(case.owner)
        if plan.bits < ctx.width:
            extension = ops.I_SExt
            if _zero_extends(plan.root):
                extension = ops.I_ZExt
                ctx.zero_extended_bits = plan.bits
            ctx.selector = build_value(
                block,
                extension,
                IntegerType(ctx.width),
                (ctx.selector,),
                CastProperties(),
            )
        _materialize(ctx, block, plan.root, [(low, high)])
    if switches:
        _remove_unreachable(function)
        end_infinite_loops(function)
    return bool(switches)
