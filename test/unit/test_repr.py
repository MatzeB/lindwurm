"""The repr of an IR object has to be short and quick.

pytest takes the repr of the arguments and values of a failing test. Dataclasses
generate one that prints every field, and ours link operands to their uses and
back: following that the repr of a single operation visits the whole function
over and over, and a failing test never reported its failure.
"""

from __future__ import annotations

from ir.ir import INVALID_BLOCK, Operand
from llvm_ir.function import Function
from llvm_ir.metadata import MDTuple, NamedMetadata
from llvm_parse.parser import parse
from x86.isel.lowering import lower_to_x86
from x86.policy import x86_policy

LIMIT = 1000


def test_invalid_block_repr() -> None:
    assert repr(INVALID_BLOCK) == "<INVALID_BLOCK>"


def test_metadata_repr_does_not_walk_cyclic_operands() -> None:
    node = MDTuple()
    node.operands.append(node)
    named = NamedMetadata("cycle", [node])
    assert repr(node) == object.__repr__(node)
    assert repr(named) == object.__repr__(named)


def _function() -> Function:
    with open("test/inputs/nsieve.ll", encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None
    return next(function for function in module.functions if function.basic_blocks)


def test_llvm_ir_reprs_do_not_walk_the_function() -> None:
    function = _function()
    for block in function.basic_blocks:
        assert len(repr(block)) < LIMIT * len(block.instructions) + LIMIT
        for instruction in block.instructions:
            assert len(repr(instruction)) < LIMIT
            for use in instruction.uses:
                assert len(repr(use)) < LIMIT
    for argument in function.arguments:
        assert len(repr(argument)) < LIMIT


def test_mir_reprs_are_short() -> None:
    llvm_function = _function()
    function = lower_to_x86(llvm_function, x86_policy(llvm_function))
    assert (
        repr(function)
        == f"<MIFunction {function.name} of {len(function.blocks)} blocks>"
    )
    for block in function.blocks:
        assert repr(block) == object.__repr__(block)
        values = [*block.arguments]
        edges = [*block.ins, *block.outs]
        operands: list[Operand] = [
            operand for edge in edges for operand in edge.operands
        ]
        for operation in block.operations:
            assert repr(operation) == f"<Operation {operation.name.name} in {block!r}>"
            values.extend(operation.results)
            operands.extend(operation.operands)
        for item in (*values, *edges, *operands):
            assert len(repr(item)) < LIMIT
