from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from typing import Iterable, TextIO

from .graph import (
    ISelBlock,
    ISelBlockIn,
    ISelBlockOut,
    ISelGraph,
    ISelInstruction,
    ISelNode,
    ISelValue,
)


def rpo(roots: Iterable[ISelNode]) -> list[ISelNode]:
    result = []
    worklist = list(roots)
    seen = {id(node) for node in worklist}

    while worklist:
        node = worklist.pop()
        result.append(node)
        for use in node.ins:
            value = use.value
            if value is None:
                continue
            node = value.node
            node_id = id(node)
            if node_id in seen:
                continue
            seen.add(node_id)
            worklist.append(node)
    result.reverse()
    return result


@dataclass(slots=True)
class PrintContext:
    out: TextIO
    anon_names: dict[int, str] = field(default_factory=dict)
    inout_names: dict[ISelBlockIn, str] = field(default_factory=dict)

    def write(self, string: str) -> None:
        self.out.write(string)

    def block_in_name(self, block_in: ISelBlockIn) -> str:
        name = block_in.name
        if name is not None:
            return name
        inout_names = self.inout_names
        name = inout_names.get(block_in)
        if name is None:
            name = f"%io{len(inout_names)}"
            inout_names[block_in] = name
        return name

    def value_name(self, value: ISelValue) -> str:
        node = value.node
        if isinstance(node, ISelBlockIn):
            return self.block_in_name(node)
        anon_names = self.anon_names
        name = anon_names.get(id(value))
        if name is None:
            name = f"%v{len(anon_names)}"
            anon_names[id(value)] = name
        return name


def print_in_operands(out: PrintContext, node: ISelNode) -> None:
    sep = ""
    for use in node.ins:
        out.write(sep)
        value = use.value
        if value is None:
            out.write("$None")
        else:
            out.write(out.value_name(value))
        sep = ", "


def print_out_operands(out: PrintContext, node: ISelNode) -> None:
    sep = ""
    for value in node.outs:
        out.write(sep)
        out.write(out.value_name(value))
        sep = ", "


def print_node(out: PrintContext, node: ISelNode) -> None:
    out.write("    ")
    if node.outs:
        print_out_operands(out, node)
        out.write(" = ")

    if isinstance(node, ISelInstruction):
        kind = node.kind
        out.write(kind.name)
    elif isinstance(node, ISelBlockOut):
        name = out.block_in_name(node.block_in)
        out.write(f"{name} = ")
    else:
        out.write(f"    MISSING PRINTER: {node}\n")

    if node.ins:
        out.write(" ")
        print_in_operands(out, node)
    out.write("\n")


def print_block(out: PrintContext, block: ISelBlock) -> None:
    out.write(f"  {block.name} {{\n")

    schedule = rpo(roots=(*block.outs, *block.terminators))

    for node in schedule:
        print_node(out, node)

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
