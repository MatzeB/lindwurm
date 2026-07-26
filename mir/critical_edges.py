from __future__ import annotations

from ir.critical_edges import MakeJump
from ir.critical_edges import critical_edges as ir_critical_edges
from ir.critical_edges import split_edge as ir_split_edge
from ir.ir import Block, BlockOperand, Operation, Value

from .mifunction import MIFunction, set_value_name
from .mioperation import add_mi_operand, operand_constraints, remap_mi_operands


def _copy_mi_operand(source: Operation, index: int, target: Operation) -> None:
    """Like the plain operand copy, but carries the constraint across."""
    constraint = operand_constraints(source)[index]
    assert constraint is not None
    value = source.operands[index].value
    assert isinstance(value, Value)
    add_mi_operand(target, constraint, value)


def split_edge(
    function: MIFunction,
    block_operand: BlockOperand,
    make_jump: MakeJump,
) -> Block:
    """ir.critical_edges.split_edge() with MIR operand constraints and naming."""
    source = block_operand.owner.block
    target = block_operand.value
    assert isinstance(target, Block)

    new_block = ir_split_edge(
        function,
        block_operand,
        make_jump,
        copy_operand=_copy_mi_operand,
        remapped=remap_mi_operands,
    )
    new_block.name = set_value_name(new_block, f"{source.name}_{target.name}")
    return new_block


def split_critical_edges(function: MIFunction, make_jump: MakeJump) -> None:
    """Give every critical edge its own block.

    A terminator with several targets has to set up each target's block
    arguments before branching, which collides when two targets want different
    values in the same register.
    """
    for block_operand in ir_critical_edges(function):
        split_edge(function, block_operand, make_jump)
