from __future__ import annotations

from ir.critical_edges import critical_edges as ir_critical_edges
from ir.critical_edges import split_edge as ir_split_edge
from ir.ir import Block, BlockEdge

from .arbitrary import carry_edge_arbitrary
from .block_address import move_block_address
from .mifunction import MIFunction, get_value_name, set_value_name


def split_edge(function: MIFunction, edge: BlockEdge) -> Block:
    """`ir.critical_edges.split_edge()` with MIR block naming."""
    source, target = edge.source, edge.dest
    new_block = ir_split_edge(function, edge)
    carry_edge_arbitrary(source, new_block)
    move_block_address(source, target, new_block)
    set_value_name(new_block, f"{get_value_name(source)}_{get_value_name(target)}")
    return new_block


def split_critical_edges(function: MIFunction) -> list[Block]:
    """Give every critical edge its own block.

    Return the new blocks. The caller must add their terminators.

    A terminator with several targets has to set up each target's block
    arguments before branching, which collides when two targets want different
    values in the same register. Noncritical edges can need private transfers
    too once allocation has chosen their successor homes; the allocator uses
    `split_edge()` for those without changing the original edge's identity.
    """
    return [split_edge(function, edge) for edge in ir_critical_edges(function)]
