from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field
from typing import Iterable, TextIO

from .mimlir import MIFunction, MIOperation
from .mlir import (
    Block,
    BlockArgument,
    Operation,
    OpResult,
    Value,
)


def rpo(roots: Iterable[Operation]) -> list[Operation]:
    result = []
    worklist: list[Operation] = list(roots)
    seen = {id(node) for node in worklist}

    while worklist:
        node = worklist.pop()
        result.append(node)
        for operand in node.operands:
            if not isinstance(operand, OpResult):
                continue
            operation = operand.owner
            node_id = id(operation)
            if node_id in seen:
                continue
            seen.add(node_id)
            worklist.append(operation)
    result.reverse()
    return result


@dataclass(slots=True)
class PrintContext:
    out: TextIO
    anon_names: dict[int, str] = field(default_factory=dict)
    inout_names: dict[BlockArgument, str] = field(default_factory=dict)

    def write(self, string: str) -> None:
        self.out.write(string)

    def block_in_name(self, block_in: BlockArgument) -> str:
        name = block_in.name
        if name is not None:
            return name
        inout_names = self.inout_names
        name = inout_names.get(block_in)
        if name is None:
            name = f"%io{len(inout_names)}"
            inout_names[block_in] = name
        return name

    def value_name(self, value: Value) -> str:
        if isinstance(value, BlockArgument):
            return self.block_in_name(value)
        anon_names = self.anon_names
        name = anon_names.get(id(value))
        if name is None:
            name = f"%v{len(anon_names)}"
            anon_names[id(value)] = name
        return name


def print_operands(out: PrintContext, operation: Operation) -> None:
    sep = ""
    for operand in operation.operands:
        value = operand.value
        out.write(sep)
        if value is None:
            out.write("$None")
        elif isinstance(value, Value):
            out.write(out.value_name(value))
        else:
            out.write("TODO$BLOCK")
        sep = ", "


def print_results(out: PrintContext, operation: Operation) -> None:
    sep = ""
    for result in operation.results:
        out.write(sep)
        out.write(out.value_name(result))
        sep = ", "


def print_operation(out: PrintContext, operation: Operation) -> None:
    out.write("    ")
    if operation.results:
        print_results(out, operation)
        out.write(" = ")

    if isinstance(operation, MIOperation):
        kind = operation.kind
        out.write(kind.name)
    else:
        out.write(f"    MISSING PRINTER: {operation}\n")

    if operation.operands:
        out.write(" ")
        print_operands(out, operation)
    out.write("\n")


def print_block(out: PrintContext, block: Block) -> None:
    out.write(f"  {block.name} {{\n")

    schedule = rpo(roots=block.operations)

    for operation in schedule:
        print_operation(out, operation)

    out.write("  }\n")


def print_function(out: PrintContext, function: MIFunction) -> None:
    out.write("isel_function {\n")

    entry = function.entry()
    assert entry is not None
    queue: deque[Block] = deque((entry,))
    seen: set[Block] = {entry}

    while queue:
        block = queue.popleft()
        print_block(out, block)
        for successor in block.successors():
            if successor in seen:
                continue
            queue.append(successor)
            seen.add(successor)

    out.write("}\n")
