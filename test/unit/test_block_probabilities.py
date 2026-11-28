from __future__ import annotations

from io import StringIO

import pytest

from ir.ir import Block
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build
from isel.generic_ops import BranchProperties
from isel.split_block import BlockNames, split_after
from llvm_ir.types import typ_void
from mir.mifunction import (
    MIBlockProperties,
    MIFunction,
    move_successor_probabilities,
    set_block_alignment,
    set_successor_probabilities,
    successor_probabilities,
)
from mir.mioperation import MIOperationProperties
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from test.mir.fixtures import parse_mir_fragment
from x86.print import print_context

EDGE_PROBABILITIES = (0x60000000, 0x20000000)
SELECT_PROBABILITIES = (0x20000000, 0x60000000)


def _function() -> MIFunction:
    return parse_mir_fragment(
        StringIO("""func @weighted {
  ^entry(%s:state, %c:llvm<i1>, %p:llvm<ptr>, %x:llvm<i32>):
    %v:llvm<i32>, %s1:state = g.load %p, %s
    %selected:llvm<i32> = g.select [probabilities=(0x20000000, 0x60000000)] %c, %v, %x
    g.br [probabilities=(0x60000000, 0x20000000)] %c
    > ^yes %s1
    > ^no %s1
  ^yes(%s2:state):
    g.return
    > ^exit %s2
  ^no(%s3:state):
    g.return
    > ^exit %s3
  ^exit(%s4:state):
}
""")
    )[0]


def _check(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)


def _text(function: MIFunction) -> str:
    out = StringIO()
    print_function(print_context(out), function)
    return out.getvalue()


def test_probabilities_survive_terminator_property_replacement() -> None:
    function = _function()
    block = function.entry()
    assert isinstance(block.properties, MIBlockProperties)
    assert block.properties.successor_probabilities == EDGE_PROBABILITIES
    block.terminator().properties = ops.BranchProperties()
    assert successor_probabilities(block) == EDGE_PROBABILITIES
    assert not hasattr(block.terminator().properties, "successor_probabilities")
    _check(function)


def test_select_metadata_is_independent_of_block_edge_probabilities() -> None:
    function = _function()
    block = function.entry()
    select = block.operations[1]
    assert g.select_probabilities(select) == SELECT_PROBABILITIES
    assert successor_probabilities(block) == EDGE_PROBABILITIES
    assert not hasattr(select.properties, "successor_probabilities")
    text = _text(function)
    assert text.count("probabilities=") == 2
    reparsed = parse_mir_fragment(StringIO(text))[0]
    assert (
        g.select_probabilities(reparsed.entry().operations[1]) == SELECT_PROBABILITIES
    )
    assert successor_probabilities(reparsed.entry()) == EDGE_PROBABILITIES
    assert _text(reparsed) == text
    _check(reparsed)


def test_native_branch_spelling_parses_into_block_metadata() -> None:
    function = parse_mir_fragment(
        StringIO("""func @native {
  ^entry(%s:state, %flags:x.eflags):
    x.JCC_1 [$x.equal, probabilities=(0x60000000, 0x20000000)] %flags:x.eflags
    > ^yes %s
    > ^no %s
  ^yes(%s1:state):
    x.RET64
    > ^exit %s1
  ^no(%s2:state):
    x.RET64
    > ^exit %s2
  ^exit(%s3:state):
}
""")
    )[0]
    assert successor_probabilities(function.entry()) == EDGE_PROBABILITIES
    assert not hasattr(
        function.entry().terminator().properties, "successor_probabilities"
    )
    text = _text(function)
    assert "[$x.equal, probabilities=(0x60000000, 0x20000000)]" in text
    assert _text(parse_mir_fragment(StringIO(text))[0]) == text
    _check(function)


def test_edge_probabilities_can_be_set_before_a_terminator_exists() -> None:
    block = Block()
    set_successor_probabilities(block, EDGE_PROBABILITIES)
    assert successor_probabilities(block) == EDGE_PROBABILITIES
    block.add_successor(Block())
    block.add_successor(Block())
    assert not block.operations


def test_move_keeps_probability_slots_and_unrelated_block_attributes() -> None:
    source, destination = Block(), Block()
    set_block_alignment(source, 16)
    set_block_alignment(destination, 32)
    set_successor_probabilities(source, EDGE_PROBABILITIES)
    move_successor_probabilities(source, destination)
    assert isinstance(source.properties, MIBlockProperties)
    assert isinstance(destination.properties, MIBlockProperties)
    assert source.properties.successor_probabilities is None
    assert destination.properties.successor_probabilities == EDGE_PROBABILITIES
    assert source.properties.alignment == 16
    assert destination.properties.alignment == 32


def test_split_suffix_moves_probabilities_with_the_outgoing_edges() -> None:
    function = _function()
    block = function.entry()
    pivot = block.operations[0]
    final, _ = split_after(pivot, BlockNames(function), "split")
    build(block, ops.I_Br, typ_void, (), BranchProperties())
    block.add_successor(final, (pivot.results[-1],))
    assert successor_probabilities(block) is None
    assert successor_probabilities(final) == EDGE_PROBABILITIES
    _check(function)


@pytest.mark.parametrize(
    ("probabilities", "message"),
    [
        ((1 << 31,), "1 successor probabilities for 2 outgoing edges"),
        ((0, 0), "Successor probabilities do not sum to 1"),
    ],
)
def test_verifier_checks_block_probability_shape_and_sum(
    probabilities: tuple[int, ...], message: str
) -> None:
    function = _function()
    set_successor_probabilities(function.entry(), probabilities)
    assert successor_probabilities(function.entry()) == probabilities
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert len(ctx.errors) == 1
    assert message in ctx.errors[0]


@pytest.mark.parametrize("block_index", [0, -1])
@pytest.mark.parametrize("properties", [object(), {}, MIOperationProperties()])
def test_verifier_rejects_unrelated_block_properties(
    block_index: int, properties: object
) -> None:
    function = _function()
    function.blocks[block_index].properties = properties
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert len(ctx.errors) == 1
    assert "Wrong block properties type" in ctx.errors[0]
    assert f"expected {MIBlockProperties} or None" in ctx.errors[0]
