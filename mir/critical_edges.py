from __future__ import annotations

from collections.abc import Sequence

from ir.critical_edges import critical_edges as ir_critical_edges
from ir.critical_edges import split_edge as ir_split_edge
from ir.critical_edges import split_edges as ir_split_edges
from ir.ir import Block, BlockEdge

from .arbitrary import carry_edge_arbitrary
from .block_address import move_block_address
from .mifunction import MIFunction, get_value_name, set_value_name
from .returns_twice import is_abnormal_edge


def split_edge(function: MIFunction, edge: BlockEdge) -> Block:
    """`ir.critical_edges.split_edge()` with MIR block naming."""
    source, target = edge.source, edge.dest
    new_block = ir_split_edge(function, edge)
    _finish_split(source, target, new_block)
    return new_block


def _finish_split(source: Block, target: Block, block: Block) -> None:
    carry_edge_arbitrary(source, block)
    move_block_address(source, target, block)
    set_value_name(block, f"{get_value_name(source)}_{get_value_name(target)}")


def split_edges(function: MIFunction, edges: Sequence[BlockEdge]) -> list[Block]:
    """Split existing edges in one block-order pass, retaining MIR details."""
    endpoints = [(edge.source, edge.dest) for edge in edges]
    blocks = ir_split_edges(function, edges)
    for (source, target), block in zip(endpoints, blocks, strict=True):
        _finish_split(source, target, block)
    return blocks


def split_critical_edges(function: MIFunction) -> list[Block]:
    """Give every critical edge its own block.

    Return the new blocks. The caller must add their terminators.

    A terminator with several targets has to set up each target's block
    arguments before branching, which collides when two targets want different
    values in the same register. Noncritical edges can need private transfers
    too once allocation has chosen their successor homes; the allocator uses
    `split_edge()` for those without changing the original edge's identity.
    Abnormal edges stay whole: no instruction takes them, and they carry
    nothing but state (doc/returns_twice.md).
    """
    edges = [
        edge
        for edge in ir_critical_edges(function)
        if not is_abnormal_edge(edge.source, edge.dest)
    ]
    return split_edges(function, edges)
