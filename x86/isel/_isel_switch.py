"""Select explicit bit tests and jump-table dispatches from legalized MIR.

Switch planning and CFG construction have already run in lower_x86_switches.
Selection preserves outgoing slots and their state/data arguments. The table
load is pinned to the dispatch state and its output reaches every successor.
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import matchers as g
from isel.isel import isel_block
from mir.jump_table import MIJumpTable, block_jump_table, set_block_jump_table
from mir.mifunction import copy_successor_probabilities
from mir.mioperation import add_mi_operand, new_mi_operation
from mir.mistate import type_state

from .. import isel
from ..gen import instructions as insn
from ..operands import (
    CCODE,
    ConstantAddress,
    RelocationType,
    add_address_op,
    add_reg_op,
    add_reg_res,
    add_state_res,
)
from . import _isel_eh
from .isel_context import X86ISel


def bit_test_flags(ctx: X86ISel, operation: Operation, block: Block) -> Value:
    assert len(g.data_inputs(operation)) == 2
    bits = isel._gpr_bits(operation.operands[0].value)
    assert bits in (32, 64)
    op = insn.I_BT32rr if bits == 32 else insn.I_BT64rr
    test = new_mi_operation(op, block)
    isel._isel_reg_op(ctx, test, op.OP_src1, operation.operands[0].value)
    isel._isel_reg_op(ctx, test, op.OP_src2, operation.operands[1].value)
    return add_reg_res(test, op.RES_EFLAGS)


def select_bit_test(ctx: X86ISel, operation: Operation) -> Value:
    block = isel_block(ctx, operation.block)
    return isel._setcc(ctx, block, bit_test_flags(ctx, operation, block), CCODE.BELOW)


def select_jump_table(ctx: X86ISel, operation: Operation) -> None:
    source = operation.block
    block = isel_block(ctx, source)
    table = block_jump_table(source)
    assert table is not None
    assert len(g.data_inputs(operation)) == 1
    # Keep source and selected graphs independently mutable.
    reference = MIJumpTable(table.entries)
    set_block_jump_table(block, reference)
    index_value = operation.operands[0].value
    if ctx.policy.static_relocation:
        index = isel._isel_value_now(ctx, index_value)
        assert index is not None
        op = insn.I_JMP64m
        jump = new_mi_operation(op, block)
        isel._set_or_enqueue_block_end(ctx, add_mi_operand(jump, type_state), source)
        add_address_op(
            jump,
            op.OP_dst,
            ConstantAddress(0, RelocationType.ABSOLUTE, reference),
            None,
            index,
            3,
        )
        state = add_state_res(jump, op.RES_state)
    else:
        state = _select_relative_jump(ctx, source, block, reference, index_value)
    copy_successor_probabilities(source, block)
    for edge in source.outs:
        isel._isel_jumptarget(
            ctx,
            source,
            edge.dest,
            state=state,
            values=_isel_eh.edge_operand_values(ctx, edge),
        )


def _select_relative_jump(
    ctx: X86ISel,
    source: Block,
    block: Block,
    reference: MIJumpTable,
    index_value: Value,
) -> Value:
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
    index = isel._isel_value_now(ctx, index_value)
    assert index is not None
    op = insn.I_MOVSX64rm32
    load = new_mi_operation(op, block)
    isel._set_or_enqueue_block_end(ctx, add_mi_operand(load, type_state), source)
    state = add_state_res(load, op.RES_state)
    offset = add_reg_res(load, op.RES_dst)
    add_address_op(load, op.OP_src, None, base, index, 2)
    op = insn.I_ADD64rr
    add = new_mi_operation(op, block)
    add_reg_op(add, op.OP_src1, base)
    add_reg_op(add, op.OP_src2, offset)
    target = add_reg_res(add, op.RES_dst)
    add_reg_res(add, op.RES_EFLAGS)
    op = insn.I_JMP64r
    jump = new_mi_operation(op, block)
    add_reg_op(jump, op.OP_dst, target)
    return state
