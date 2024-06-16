from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from typing import TextIO

from .graph import (
    ISelBlock,
    ISelBlockIn,
    ISelBlockOut,
    ISelGraph,
    ISelInstruction,
    ISelNode,
    ISelUse,
    ISelValue,
)


@dataclass(slots=True)
class PrintContext:
    out: TextIO
    anon_names: dict[ISelValue, str] = field(default_factory=dict)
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

    def value_name(self, use: ISelUse) -> str:
        value = use.value
        if value is None:
            return "$None"
        node = value.node
        if isinstance(node, ISelBlockIn):
            return self.block_in_name(node)
        anon_names = self.anon_names
        name = anon_names.get(value)
        if name is None:
            name = f"%v{len(anon_names)}"
            anon_names[value] = name
        return name


def print_operands(out: PrintContext, node: ISelNode) -> None:
    sep = ""
    for use in node.ins:
        out.write(sep)
        out.write(out.value_name(use))
        sep = ", "


def print_instruction(out: PrintContext, instruction: ISelInstruction) -> None:
    kind = instruction.kind
    out.write(f"    {kind.name}")
    print_operands(out, instruction)
    out.write("\n")


def print_out(out: PrintContext, block_out: ISelBlockOut) -> None:
    name = out.block_in_name(block_out.block_in)
    out.write(f"    {name} = ")
    print_operands(out, block_out)
    out.write("\n")


def print_block(out: PrintContext, block: ISelBlock) -> None:
    out.write(f"  {block.name} {{\n")

    for terminator in block.terminators:
        print_instruction(out, terminator)

    for block_out in block.outs:
        print_out(out, block_out)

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
