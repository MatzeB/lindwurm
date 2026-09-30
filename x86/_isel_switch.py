"""Materialize scalar switch plans in x86 MIR for x86/isel.py.

Prepare plans and their reachable predecessor graph before selecting roots.
Internal edges carry state; final edges supply original or computed phi inputs.
Comparisons, destination masks, jump tables, constants, affine maps and packed
values work for selectors/results of 1 through 64 bits. Numeric result tables
remain disabled. See doc/switch_lowering.md.

The selector is sign-extended to 32 bits, or to 64 when wider, and every test
runs at that width: case bounds are signed and fit an immediate there, a
signed comparison needs no bias, and a cluster's index `selector - base`
lies in `[0, size)` exactly for the selector values of the cluster. A
destination mask is one `bt` of the index.
"""

from __future__ import annotations

from dataclasses import dataclass, field, replace

from ir.ir import Block, IROperand, Operation, Value
from isel import generic as g
from isel import generic_ops
from isel.isel import isel_block, isel_unique_name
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
from llvm_ir.types import IntegerType
from mir.jump_table import MIJumpTable, set_block_jump_table
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationName,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistate import type_state

from . import isel
from .gen import instructions as insn
from .gen.registers import R_RCX, X86SubReg
from .isel_context import X86ISel
from .operands import (
    CCODE,
    ConstantAddress,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_res,
)

POLICY = SwitchLoweringPolicy(
    allow_jump_tables=True,
    allow_value_tables=False,
    bit_test_cost=0.0,
    jump_table_cost=2.0,
)


def _destinations(root: Strategy) -> tuple[Block, ...]:
    """The LLVM destinations actually retained by a scalar plan."""
    destinations: dict[Block, None] = {}
    pending = [root]
    while pending:
        node = pending.pop()
        if isinstance(node, Transfer):
            assert isinstance(node.destination, Block)
            destinations[node.destination] = None
        elif isinstance(node, If):
            pending.extend((node.no, node.yes))
        elif isinstance(node, ComputeValues):
            assert isinstance(node.destination, Block)
            destinations[node.destination] = None
            if node.requires_range_check or node.valid_mask is not None:
                pending.append(node.miss)
        elif isinstance(node, BitTests):
            pending.extend(action for _, action in node.masks)
            if node.requires_range_check or not node.exhaustive:
                pending.append(node.miss)
        elif isinstance(node, JumpTable):
            pending.extend(node.entries)
            if node.requires_range_check:
                pending.append(node.miss)
        elif not isinstance(node, Unreachable):
            raise ValueError("Unsupported x86 switch strategy")
    return tuple(destinations)


def prepare_switches(ctx: X86ISel) -> tuple[Block, ...] | None:
    """Build the planned CFG, retaining shared blocks and no-exit regions."""
    for block in g.source_blocks(ctx.source):
        terminator = block.terminator()
        if not g.matches(terminator, generic_ops.I_Switch):
            continue
        typ = g.value_type(g.input_value(terminator, 0))
        if not isinstance(typ, IntegerType) or not 1 <= typ.bits <= 64:
            raise ValueError("X86 switch selectors require integer widths 1 through 64")
        ctx.switch_plans[g.operation(terminator)] = plan_switch(
            g.operation(terminator),
            replace(
                POLICY,
                allow_jump_tables=ctx.policy.jump_tables,
                min_table_density=ctx.policy.jump_table_density,
            ),
        )
    if not ctx.switch_plans:
        return None

    predecessors: dict[Block, list[Block]] = {}
    pending = [g.source_blocks(ctx.source)[0]]
    reachable = set()
    while pending:
        block = pending.pop()
        if block in reachable:
            continue
        reachable.add(block)
        predecessors.setdefault(block, [])
        terminator = block.terminator()
        successors = (
            _destinations(ctx.switch_plans[g.operation(terminator)].root)
            if g.matches(terminator, generic_ops.I_Switch)
            else [
                edge.dest for edge in block.outs if edge.dest is not ctx.source.exit()
            ]
        )
        for dest in dict.fromkeys(successors):
            predecessors.setdefault(dest, []).append(block)
            pending.append(dest)
    ctx.predecessor_map = {block: tuple(preds) for block, preds in predecessors.items()}
    return tuple(block for block in ctx.source if block in reachable)


def _signed64(value: int) -> int:
    value &= (1 << 64) - 1
    return value - (1 << 64) if value >= 1 << 63 else value


@dataclass(slots=True)
class _SwitchContext:
    isel: X86ISel = field(repr=False)
    switch: Operation = field(repr=False)
    root: Block = field(repr=False)
    # Sign-extended to `width`.
    selector: Value = field(repr=False)
    bits: int
    width: int


def _signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    return value - (1 << bits) if value >> (bits - 1) else value


def _constant(ctx: _SwitchContext, value: int) -> Value:
    return isel._isel_int_constant(ctx.isel, value, 64)


def _binary(
    ctx: _SwitchContext, block: Block, name: str, lhs: Value, rhs: Value | int
) -> Value:
    op: MIOperationName = getattr(insn, f"I_{name}64rr")
    immediate = isinstance(rhs, int) and -(1 << 31) <= _signed64(rhs) < 1 << 31
    if immediate:
        assert isinstance(rhs, int)
        suffix = "rri32" if name == "IMUL" else "ri32"
        op = getattr(insn, f"I_{name}64{suffix}")
        operation = new_mi_operation(op, block, op.properties_type(src2=_signed64(rhs)))
        add_reg_op(operation, op.OP_src1, lhs)
    else:
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_src1, lhs)
        add_reg_op(
            operation,
            op.OP_src2,
            _constant(ctx, rhs) if isinstance(rhs, int) else rhs,
        )
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _mask(ctx: _SwitchContext, block: Block, value: Value, bits: int) -> Value:
    return value if bits == 64 else _binary(ctx, block, "AND", value, (1 << bits) - 1)


def _compare(ctx: _SwitchContext, block: Block, value: Value, constant: int) -> Value:
    """Flags of `value` against the signed `constant`, at the selector width."""
    immediate = -(1 << 31) <= constant < 1 << 31
    if ctx.width == 32:
        op = insn.I_CMP32ri
    else:
        op = insn.I_CMP64ri32 if immediate else insn.I_CMP64rr
    properties = op.properties_type(src2=constant) if immediate else None
    operation = new_mi_operation(op, block, properties)
    add_reg_op(operation, op.OP_src1, value)
    if not immediate:
        add_reg_op(operation, op.OP_src2, _constant(ctx, constant))
    return add_reg_res(operation, op.RES_EFLAGS)


def _shift(block: Block, value: Value, count: Value) -> Value:
    op = insn.I_SHR64rCL
    operation = new_mi_operation(op, block)
    operand = add_reg_op(operation, op.OP_CL, count)
    constraint = isel.operand_constraints(operation)[operand.number]
    assert isinstance(constraint, FixedRegisterOperand)
    constraint.expected_register = R_RCX
    constraint.subregister_index = X86SubReg.sub_8bit
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _bit_flags(
    ctx: _SwitchContext, block: Block, mask: int, index: Value, size: int
) -> Value:
    """Flags with CF set where bit `index` of `mask` is: `bt`, which takes a
    register's bit number modulo its width."""
    # Even a small mask needs BT64 when indices 32..63 are reachable. BT32
    # would alias those indices onto bits 0..31 and take the wrong case.
    assert 0 < size <= 64
    op = insn.I_BT32rr if size <= 32 else insn.I_BT64rr
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_src1, _constant(ctx, mask))
    add_reg_op(operation, op.OP_src2, index)
    return add_reg_res(operation, op.RES_EFLAGS)


def _index(
    ctx: _SwitchContext, block: Block, index: Index, *, clean: bool = False
) -> Value:
    """`selector - base` at the selector width: in `[0, size)` exactly for the
    values of the cluster, as clusters do not wrap in signed order. `clean`
    asks for a register without stray upper bits, for 64-bit arithmetic."""
    value = ctx.selector
    if ctx.width == 32:
        if index.base:
            # A 32-bit write clears the upper half.
            op = insn.I_SUB32ri
            operation = new_mi_operation(op, block, op.properties_type(src2=index.base))
            add_reg_op(operation, op.OP_src1, value)
            value = add_reg_res(operation, op.RES_dst)
            add_reg_res(operation, op.RES_EFLAGS)
        elif clean:
            value = isel._register_move(ctx.isel, block, insn.I_MOV32rr, value)
        return value
    if index.base:
        value = _binary(ctx, block, "SUB", value, index.base)
    return value


def _state(ctx: _SwitchContext, block: Block, operand: IROperand) -> None:
    if block is ctx.root:
        isel._set_or_enqueue_block_end(ctx.isel, operand, g.value_block(ctx.switch))
    else:
        operand.set(block.arguments[0])


def _child(ctx: _SwitchContext, block: Block) -> Block:
    child = Block(parent=ctx.isel.function)
    child.name = isel_unique_name(ctx.isel, "switch")
    child.add_argument(type_state)
    ctx.isel.function.blocks.insert(-1, child)
    edge = block.add_successor(child)
    _state(ctx, block, edge.add_operand())
    return child


def _branch(
    ctx: _SwitchContext, block: Block, flags: Value, condition: CCODE
) -> tuple[Block, Block]:
    yes, no = _child(ctx, block), _child(ctx, block)
    op = insn.I_JCC_1
    operation = new_mi_operation(op, block, op.properties_type(cond=condition))
    add_reg_op(operation, op.OP_EFLAGS, flags)
    return yes, no


def _expression(
    ctx: _SwitchContext, block: Block, expr: ResultExpression, index: Value, size: int
) -> Value:
    if isinstance(expr, ConstantResult):
        if isinstance(expr.result_type, IntegerType):
            return _constant(ctx, expr.value)
        return isel._fp_bits_constant(ctx.isel, expr.value, expr.result_type)
    if isinstance(expr, AffineResult):
        value = _binary(ctx, block, "IMUL", index, expr.multiplier)
        value = _binary(ctx, block, "ADD", value, expr.offset)
        return _mask(ctx, block, value, expr.bits)
    if isinstance(expr, PackedLookup):
        count = _binary(ctx, block, "IMUL", index, expr.element_bits)
        value = _shift(block, _constant(ctx, expr.data), count)
        return _mask(ctx, block, value, expr.element_bits)
    if isinstance(expr, SelectResult):
        flags = _bit_flags(ctx, block, expr.mask, index, size)
        op = insn.I_CMOV64rr
        operation = new_mi_operation(op, block, op.properties_type(cond=CCODE.BELOW))
        add_reg_op(operation, op.OP_EFLAGS, flags)
        add_reg_op(operation, op.OP_src1, _constant(ctx, expr.if_clear))
        add_reg_op(operation, op.OP_src2, _constant(ctx, expr.if_set))
        return add_reg_res(operation, op.RES_dst)
    raise ValueError("X86 switch table results are not enabled")


def _jump_table(
    ctx: _SwitchContext, block: Block, node: JumpTable, index: Value
) -> None:
    """Read signed offsets from a function-local table, then branch through one.

    All actual successors are CFG edges with their state and phi inputs. The
    load is pinned by this block's state, and its result state reaches every
    successor. Address arithmetic alone may move across the bounds check.
    """
    # Undefined holes can reuse any defined action without adding a CFG edge.
    filler = next(action for action in node.entries if isinstance(action, Transfer))
    actions: list[Transfer] = []
    action_slots: dict[Transfer, int] = {}
    slots: list[int] = []
    for action in node.entries:
        if isinstance(action, Unreachable):
            action = filler
        assert isinstance(action, Transfer)
        # The planner reuses actions for repeated cases. Equality includes
        # destination, predecessor and all incoming values, not only labels.
        if action not in action_slots:
            action_slots[action] = len(actions)
            actions.append(action)
        slots.append(action_slots[action])
    reference = MIJumpTable(tuple(slots))
    set_block_jump_table(block, reference)
    op = insn.I_LEA64r
    base_op = new_mi_operation(op, block)
    add_address_op(
        base_op,
        op.OP_src,
        ConstantAddress(0, RelocationType.RIPREL, reference),
        None,
        None,
        0,
    )
    base = add_reg_res(base_op, op.RES_dst)
    op = insn.I_MOVSX64rm32
    load = new_mi_operation(op, block)
    _state(ctx, block, add_mi_operand(load, type_state))
    state = add_state_res(load, op.RES_state)
    offset = add_reg_res(load, op.RES_dst)
    add_address_op(load, op.OP_src, None, base, index, 2)
    target = _binary(ctx, block, "ADD", base, offset)
    op = insn.I_JMP64r
    jump = new_mi_operation(op, block)
    add_reg_op(jump, op.OP_dst, target)
    for action in actions:
        assert isinstance(action.predecessor, Block)
        assert isinstance(action.destination, Block)
        isel._isel_jumptarget(
            ctx.isel,
            action.predecessor,
            action.destination,
            source=block,
            state=state,
            values=tuple(g.checked_value(value) for _, value in action.incoming),
        )


def _emit(ctx: _SwitchContext, block: Block, node: Strategy) -> None:
    if isinstance(node, Unreachable):
        operation = new_mi_operation(insn.I_TRAP, block)
        _state(ctx, block, add_mi_operand(operation, type_state))
        add_state_res(operation, insn.I_TRAP.RES_state)
        return
    if isinstance(node, Transfer):
        assert isinstance(node.predecessor, Block)
        assert isinstance(node.destination, Block)
        isel._isel_jumptarget(
            ctx.isel,
            node.predecessor,
            node.destination,
            source=block,
            state=None if block is ctx.root else block.arguments[0],
            values=tuple(g.checked_value(value) for _, value in node.incoming),
        )
        new_mi_operation(insn.I_JMP_1, block)
        return
    if isinstance(node, If):
        test = node.test
        if isinstance(test, Equal):
            flags = _compare(ctx, block, ctx.selector, _signed(test.value, ctx.bits))
            condition = CCODE.EQUAL
        elif isinstance(test, LessThan):
            flags = _compare(ctx, block, ctx.selector, _signed(test.value, ctx.bits))
            condition = CCODE.LESS
        else:
            assert isinstance(test, InRange)
            value = _index(ctx, block, test.index)
            flags = _compare(ctx, block, value, test.index.size - 1)
            condition = CCODE.BELOW_EQUAL
        yes, no = _branch(ctx, block, flags, condition)
        _emit(ctx, yes, node.yes)
        _emit(ctx, no, node.no)
        return
    if not isinstance(node, (BitTests, ComputeValues, JumpTable)):
        raise ValueError("Unsupported x86 switch strategy")
    index = _index(
        ctx, block, node.index, clean=isinstance(node, (ComputeValues, JumpTable))
    )
    if node.requires_range_check:
        flags = _compare(ctx, block, index, node.index.size - 1)
        block, miss = _branch(ctx, block, flags, CCODE.BELOW_EQUAL)
        _emit(ctx, miss, node.miss)
    if isinstance(node, JumpTable):
        _jump_table(ctx, block, node, index)
        return
    if isinstance(node, BitTests):
        for i, (mask, action) in enumerate(node.masks):
            if node.exhaustive and i == len(node.masks) - 1:
                _emit(ctx, block, action)
                return
            flags = _bit_flags(ctx, block, mask, index, node.index.size)
            yes, block = _branch(ctx, block, flags, CCODE.BELOW)
            _emit(ctx, yes, action)
        _emit(ctx, block, node.miss)
        return
    if node.valid_mask is not None:
        flags = _bit_flags(ctx, block, node.valid_mask, index, node.index.size)
        block, miss = _branch(ctx, block, flags, CCODE.BELOW)
        _emit(ctx, miss, node.miss)
    values = tuple(
        _expression(ctx, block, expr, index, node.index.size)
        for expr in node.expressions
    )
    assert isinstance(node.destination, Block)
    isel._isel_jumptarget(
        ctx.isel,
        g.value_block(ctx.switch),
        node.destination,
        source=block,
        state=None if block is ctx.root else block.arguments[0],
        values=values,
    )
    new_mi_operation(insn.I_JMP_1, block)


def select_switch(ctx: X86ISel, switch: Operation) -> Value:
    plan = ctx.switch_plans[g.operation(switch)]
    block = isel_block(ctx, g.value_block(switch))
    width = 32 if plan.bits <= 32 else 64
    if plan.bits < width:
        selector = isel._isel_extended(
            ctx, block, g.checked_value(plan.selector), plan.bits, width, signed=True
        )
    else:
        selector = isel._isel_value_now(ctx, g.checked_value(plan.selector))
        if selector is None:
            raise ValueError("Cannot select switch operand")
    _emit(
        _SwitchContext(ctx, switch, block, selector, plan.bits, width),
        block,
        plan.root,
    )
    return ctx.function.any_state()
