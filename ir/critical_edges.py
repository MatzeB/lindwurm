from __future__ import annotations

from ir.ir import BlockEdge, Region


def is_critical_edge(edge: BlockEdge) -> bool:
    """Whether both the source has multiple exits and the target multiple entries."""
    return len(edge.source.outs) > 1 and len(edge.dest.ins) > 1


def critical_edges(region: Region) -> list[BlockEdge]:
    return [
        edge for block in region.blocks for edge in block.outs if is_critical_edge(edge)
    ]
