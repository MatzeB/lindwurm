from __future__ import annotations

from collections.abc import Iterable

from ir.ir import Block, BlockEdge, Region

from .mutate import set_edge_source


def is_critical_edge(edge: BlockEdge) -> bool:
    """Whether both the source has multiple exits and the target multiple entries."""
    return len(edge.source.outs) > 1 and len(edge.dest.ins) > 1


def critical_edges(region: Region) -> list[BlockEdge]:
    return [
        edge for block in region.blocks for edge in block.outs if is_critical_edge(edge)
    ]


def split_edge(region: Region, edge: BlockEdge) -> Block:
    """Insert an argument-free block on an edge.

    Return the new block. The caller must add its terminator.

    Move the original edge to the new block, preserving its operands and its
    incoming position at the target. A new edge replaces it in the source's
    outgoing slot. The source dominates the new block, so the operands need
    no intermediate block arguments.

    Branches that identify successors by outgoing position keep selecting the
    same arm. Callers storing direct edge references must retarget those to
    the replacement edge in that slot.
    """
    source = edge.source
    block = _split_edge(region, edge)
    # Keep the trailing pseudo exit block last.
    region.blocks.insert(region.blocks.index(source) + 1, block)
    return block


def split_edges(region: Region, edges: Iterable[BlockEdge]) -> list[Block]:
    """Split existing edges in order, placing their blocks in one pass.

    Each source's new blocks appear immediately after it, in reverse split
    order just as with successive calls to split_edge().
    """
    inserted: dict[Block, list[Block]] = {}
    result: list[Block] = []
    for edge in edges:
        source = edge.source
        block = _split_edge(region, edge)
        inserted.setdefault(source, []).append(block)
        result.append(block)
    if inserted:
        ordered = []
        for block in region.blocks:
            ordered.append(block)
            if split := inserted.get(block):
                ordered.extend(reversed(split))
        region.blocks[:] = ordered
    return result


def _split_edge(region: Region, edge: BlockEdge) -> Block:
    source = edge.source
    target = edge.dest
    assert source.parent is region and target.parent is region
    assert edge in source.outs and edge in target.ins
    outgoing_index = source.outs.index(edge)

    new_block = Block(parent=region)
    set_edge_source(edge, new_block)
    source.insert_successor(outgoing_index, new_block)
    return new_block
