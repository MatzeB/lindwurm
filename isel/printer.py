from __future__ import annotations

from collections import deque
from typing import TextIO, TypeAlias

from .graph import ISelBlock, ISelGraph

PrintContext: TypeAlias = TextIO


def print_block(out: PrintContext, block: ISelBlock) -> None:
    out.write(f"  {block.name} {{\n")

    out.write("  }\n")


def print_graph(out: PrintContext, graph: ISelGraph) -> None:
    out.write("isel_graph {\n")

    entry = graph.entry
    assert entry is not None
    queue: deque[ISelBlock] = deque((entry,))
    seen: set[ISelBlock] = {entry}

    while queue:
        block = queue.popleft()
        print_block(out, block)
        for successor in block.successors:
            if successor in seen:
                continue
            queue.append(successor)
            seen.add(successor)

    out.write("}\n")
