"""Materialize switch plans as generic MIR before scalar legalization.

The planner only borrows the CFG while choosing a strategy. Each chosen plan
immediately becomes real blocks and edge arguments, including state. A bit test
and a bounded jump-table dispatch remain explicit operations for target selection.
Unreachable blocks are removed after all switches have been materialized.
The current materializer supports scalar selectors and integer results up to
64 bits, with 32/64-bit comparison words. Memory result tables remain unsupported
and must be disabled in the supplied policy.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from ir.ir import Block, Operation, OperationName, Value
from ir.mutate import invalidate_operation, remove_edge
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ops import GenericAttributes
from isel.rewrite import as_value, emit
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
    SwitchLoweringPolicy,
    Transfer,
    Unreachable,
    plan_switch,
)
from llvm_ir.constants import ConstantFP, ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import Predicate
from llvm_ir.types import IntegerType, Type, typ_i1, typ_void
from mir.jump_table import MIJumpTable, set_block_jump_table
from mir.mifunction import MIFunction, get_value_name, set_value_name
from mir.mistate import type_state


@dataclass(slots=True)
class SwitchContext:
    function: MIFunction = field(repr=False)
    source: object = field(repr=False)
    root: Block = field(repr=False)
    state: Value = field(repr=False)
    selector: Value = field(repr=False)
    width: int
    names: set[str]
    # The selector's width where it was zero-extended to `width`: case values
    # are then its unsigned values. Zero for a sign-extended selector.
    zero_extended_bits: int = 0


def _emit(
    ctx: SwitchContext,
    block: Block,
    name: OperationName,
    typ: Type,
    operands: tuple[Value, ...],
    **attributes: Any,
) -> Operation:
    operation = emit(block, name, typ, operands, **attributes)
    assert isinstance(operation.properties, GenericAttributes)
    operation.properties.source = ctx.source
    return operation


def _constant(block: Block, bits: int, value: int) -> Value:
    value &= (1 << bits) - 1
    if bits > 1 and value >= 1 << (bits - 1):
        value -= 1 << bits
    return as_value(block, ConstantInt(IntegerType(bits), value))


def _cast(ctx: SwitchContext, block: Block, value: Value, bits: int) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    if typ.bits == bits:
        return value
    name = ops.I_ZExt if typ.bits < bits else ops.I_Trunc
    return _emit(ctx, block, name, IntegerType(bits), (value,)).results[0]


def _binary(
    ctx: SwitchContext,
    block: Block,
    name: OperationName,
    value: Value,
    rhs: int,
) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return _emit(
        ctx, block, name, typ, (value, _constant(block, typ.bits, rhs))
    ).results[0]


def _case_value(ctx: SwitchContext, value: int) -> int:
    """A signed case value as the extended selector holds it."""
    bits = ctx.zero_extended_bits
    return value & ((1 << bits) - 1) if bits else value


def _index(ctx: SwitchContext, block: Block, index: Index) -> Value:
    if not index.base:
        return ctx.selector
    return _binary(ctx, block, ops.I_Sub, ctx.selector, _case_value(ctx, index.base))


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
    ctx: SwitchContext,
    block: Block,
    value: Value,
    rhs: int,
    pred: Predicate,
) -> Value:
    typ = g.value_type(value)
    assert isinstance(typ, IntegerType)
    return _emit(
        ctx,
        block,
        ops.I_ICmp,
        typ_i1,
        (value, _constant(block, typ.bits, rhs)),
        pred=pred,
    ).results[0]


def _bit_test(
    ctx: SwitchContext,
    block: Block,
    mask: int,
    index: Value,
    size: int,
) -> Value:
    assert 0 < size <= 64
    bits = 32 if size <= 32 else 64
    index = _cast(ctx, block, index, bits)
    return _emit(
        ctx, block, ops.I_BitTest, typ_i1, (_constant(block, bits, mask), index)
    ).results[0]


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


def _branch(ctx: SwitchContext, block: Block, condition: Value) -> tuple[Block, Block]:
    yes, no = _child(ctx), _child(ctx)
    _emit(ctx, block, ops.I_Br, typ_void, (condition,))
    block.add_successor(yes, [_state(ctx, block)])
    block.add_successor(no, [_state(ctx, block)])
    return yes, no


def _expression(
    ctx: SwitchContext,
    block: Block,
    expr: ResultExpression,
    index: Value,
    size: int,
) -> Value:
    if isinstance(expr, ConstantResult):
        if isinstance(expr.result_type, IntegerType):
            return _constant(block, expr.result_type.bits, expr.value)
        return as_value(block, ConstantFP(expr.result_type, expr.value))
    index = _cast(ctx, block, index, 64)
    if isinstance(expr, AffineResult):
        value = _binary(ctx, block, ops.I_Mul, index, expr.multiplier)
        value = _binary(ctx, block, ops.I_Add, value, expr.offset)
        return _cast(ctx, block, value, expr.bits)
    if isinstance(expr, PackedLookup):
        count = _binary(ctx, block, ops.I_Mul, index, expr.element_bits)
        # Packed lookups only reach shifts smaller than the packed word.
        value = _emit(
            ctx,
            block,
            ops.I_LShr,
            IntegerType(64),
            (_constant(block, 64, expr.data), count),
        ).results[0]
        value = _binary(ctx, block, ops.I_And, value, (1 << expr.element_bits) - 1)
        return _cast(ctx, block, value, expr.bits)
    if isinstance(expr, SelectResult):
        condition = _bit_test(ctx, block, expr.mask, index, size)
        return _emit(
            ctx,
            block,
            ops.I_Select,
            IntegerType(expr.bits),
            (
                condition,
                _constant(block, expr.bits, expr.if_set),
                _constant(block, expr.bits, expr.if_clear),
            ),
        ).results[0]
    raise ValueError("Switch result tables are not enabled")


def _transfer(ctx: SwitchContext, block: Block, action: Transfer) -> None:
    values = [value for _, value in action.incoming]
    assert len(values) + 1 == len(action.destination.arguments)
    block.add_successor(action.destination, [_state(ctx, block), *values])


def _jump_table(
    ctx: SwitchContext, block: Block, node: JumpTable, index: Value
) -> None:
    filler = next(action for action in node.entries if isinstance(action, Transfer))
    actions: dict[Transfer, int] = {}
    slots: list[int] = []
    for action in node.entries:
        if isinstance(action, Unreachable):
            action = filler
        assert isinstance(action, Transfer)
        if action not in actions:
            actions[action] = len(actions)
            _transfer(ctx, block, action)
        slots.append(actions[action])
    index = _cast(ctx, block, index, 64)
    set_block_jump_table(block, MIJumpTable(tuple(slots)))
    _emit(ctx, block, ops.I_JumpTable, typ_void, (index,))


def _materialize(ctx: SwitchContext, block: Block, node: Strategy) -> None:
    if isinstance(node, Unreachable):
        _emit(ctx, block, ops.I_Unreachable, typ_void, (_state(ctx, block),))
        return
    if isinstance(node, Transfer):
        _transfer(ctx, block, node)
        _emit(ctx, block, ops.I_Br, typ_void, ())
        return
    if isinstance(node, If):
        test = node.test
        if isinstance(test, (Equal, LessThan)):
            condition = _compare(
                ctx,
                block,
                ctx.selector,
                _case_value(ctx, test.value),
                Predicate.EQ if isinstance(test, Equal) else Predicate.SLT,
            )
        else:
            assert isinstance(test, InRange)
            condition = _compare(
                ctx,
                block,
                _index(ctx, block, test.index),
                test.index.size - 1,
                Predicate.ULE,
            )
        yes, no = _branch(ctx, block, condition)
        _materialize(ctx, yes, node.yes)
        _materialize(ctx, no, node.no)
        return
    assert isinstance(node, (BitTests, ComputeValues, JumpTable))
    index = _index(ctx, block, node.index)
    if node.requires_range_check:
        condition = _compare(ctx, block, index, node.index.size - 1, Predicate.ULE)
        block, miss = _branch(ctx, block, condition)
        _materialize(ctx, miss, node.miss)
    if isinstance(node, JumpTable):
        _jump_table(ctx, block, node, index)
        return
    if isinstance(node, BitTests):
        for i, (mask, action) in enumerate(node.masks):
            if node.exhaustive and i == len(node.masks) - 1:
                _materialize(ctx, block, action)
                return
            yes, no = _branch(
                ctx, block, _bit_test(ctx, block, mask, index, node.index.size)
            )
            _materialize(ctx, yes, action)
            block = no
        _materialize(ctx, block, node.miss)
        return
    if node.valid_mask is not None:
        block, miss = _branch(
            ctx, block, _bit_test(ctx, block, node.valid_mask, index, node.index.size)
        )
        _materialize(ctx, miss, node.miss)
    values = [
        _expression(ctx, block, expr, index, node.index.size)
        for expr in node.expressions
    ]
    assert len(values) + 1 == len(node.destination.arguments)
    block.add_successor(node.destination, [_state(ctx, block), *values])
    _emit(ctx, block, ops.I_Br, typ_void, ())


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
            function.defined_values.difference_update(operation.results)
            for result in operation.results:
                function.value_names.pop(id(result), None)
            invalidate_operation(operation)
        function.defined_values.difference_update(block.arguments)
        assert all(not argument.uses for argument in block.arguments)
        assert not block.ins
        for argument in block.arguments:
            function.value_names.pop(id(argument), None)
        function.blocks.remove(block)
        block.parent = None


def lower_switches(
    function: MIFunction, layout: DataLayout, policy: SwitchLoweringPolicy
) -> bool:
    """Expand each switch immediately; leave only the actual, reachable CFG."""
    switches = [op for block in function for op in block if op.name is ops.I_Switch]
    names = {get_value_name(block) for block in function}
    for switch in switches:
        typ = g.value_type(switch.operands[0].value)
        if not isinstance(typ, IntegerType) or not 1 <= typ.bits <= 64:
            raise ValueError(
                "Switch materialization requires integer widths 1 through 64"
            )
        plan = plan_switch(switch, policy, layout=layout)
        block = switch.block
        assert block.outs
        state = block.outs[0].operands[0].value
        assert all(edge.operands[0].value is state for edge in block.outs)
        ctx = SwitchContext(
            function,
            switch.properties,
            block,
            state,
            g.checked_value(plan.selector),
            32 if plan.bits <= 32 else 64,
            names,
        )
        for edge in tuple(block.outs):
            remove_edge(edge)
        invalidate_operation(switch)
        if plan.bits < ctx.width:
            extension = ops.I_SExt
            if _zero_extends(plan.root):
                extension = ops.I_ZExt
                ctx.zero_extended_bits = plan.bits
            ctx.selector = _emit(
                ctx, block, extension, IntegerType(ctx.width), (ctx.selector,)
            ).results[0]
        _materialize(ctx, block, plan.root)
    if switches:
        _remove_unreachable(function)
    return bool(switches)
