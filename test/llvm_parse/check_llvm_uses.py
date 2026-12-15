"""Audit operand/use links independently of the LLVM constructors under test."""

from __future__ import annotations

import sys
from collections import Counter, defaultdict
from collections.abc import Iterable
from pathlib import Path

from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import GetElementPtr
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.module import Module
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.values import User, Value
from llvm_parse.parser import parse


def check_uses(roots: Iterable[Value]) -> None:
    """Reconstruct incoming uses from operands, including repeated operands."""
    pending = list(roots)
    values: dict[Value, Value] = {}
    expected: dict[Value, Counter[tuple[User, int]]] = defaultdict(Counter)
    while pending:
        value = pending.pop()
        if value in values:
            continue
        values[value] = value
        if isinstance(value, Function):
            pending.extend(value.arguments)
            pending.extend(value.basic_blocks)
        if isinstance(value, BasicBlock):
            pending.extend(value.instructions)
        if isinstance(value, User):
            for index, operand in enumerate(value.operands):
                expected[operand][value, index] += 1
                pending.append(operand)

    for key, value in values.items():
        actual = Counter((use.user, use.index) for use in value.uses)
        assert actual == expected[key], (
            f"Incorrect uses for {type(value).__name__} {value.name}"
        )


def check_constructors() -> None:
    integer = IntegerType(64)
    pointer = PointerType(0)
    value = Value(integer)
    # Both constructors accept iterables, including generators consumed once.
    user = User(integer, (value for _ in range(2)))
    instruction = Instruction(integer, iter([value, value]), parent=None)
    assert all(operand is value for operand in user.operands)
    assert len(user.operands) == len(instruction.operands) == 2

    base = Value(pointer)
    gep = GetElementPtr(
        type=pointer,
        _parent=None,
        operands=[base, value],
        source_element_type=integer,
        inbounds=False,
    )
    initializer = ConstantInt(type=integer, value=42)
    global_ = GlobalVariable(
        type=integer,
        name="g",
        linkage=Linkage.INTERNAL,
        thread_local_mode=None,
        constant=False,
        initializer=initializer,
    )
    # GlobalValue's own post-init work must still run alongside use tracking.
    assert global_.dso_local
    check_uses([user, instruction, gep, global_])


def _metadata_values(module: Module) -> list[Value]:
    """The values numbered metadata tuples hold, such as a cast of a function
    in the CG Profile flag: what they use is used through them."""
    return [
        operand.value
        for node in module.metadata_nodes.values()
        if isinstance(node, MDTuple)
        for operand in node.operands
        if isinstance(operand, ValueAsMetadata)
    ]


def main() -> None:
    check_constructors()
    for filename in sys.argv[1:]:
        with Path(filename).open(encoding="utf-8") as source:
            module = parse(source)
        assert module is not None, filename
        check_uses([*module.globals, *_metadata_values(module)])
    print("Operand uses: OK")


if __name__ == "__main__":
    main()
