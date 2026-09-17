from __future__ import annotations

import pytest

from ir.critical_edges import critical_edges, is_critical_edge, split_edge
from ir.ir import (
    TERMINATOR,
    Block,
    BlockEdge,
    Operation,
    OperationName,
    Region,
    Type,
    predecessor_blocks,
    successor_blocks,
)
from ir.tests.helpers import make_block, verify_region
from ir.verify import VerifyContext, check_block


def _jump(block: Block, edge: BlockEdge) -> Operation:
    assert block.outs == [edge]
    name = OperationName("jump")
    name.traits.add(TERMINATOR)
    jump = Operation(name, block, properties=edge)
    block.operations.append(jump)
    return jump


@pytest.mark.parametrize("self_loop", [False, True])
@pytest.mark.parametrize("edge_index", [0, 1])
def test_split_edge_preserves_operands_and_edge_order(
    self_loop: bool, edge_index: int
) -> None:
    region = Region(None)
    source = make_block(region, "source")
    dest = source if self_loop else make_block(region, "dest")
    dest.add_argument(Type())
    first, second = source.add_successor(dest), source.add_successor(dest)
    value = source.terminator().add_result(Type())
    first_operand, second_operand = first.add_operand(value), second.add_operand(value)
    original_edges = [first, second]
    edge = original_edges[edge_index]
    operands = edge.operands
    incoming_edges = list(dest.ins)
    uses = list(value.uses)
    assert critical_edges(region) == [first, second]

    middle = split_edge(region, edge)
    assert not middle.operations
    _jump(middle, edge)
    replacement = source.outs[edge_index]
    expected_edges = list(original_edges)
    expected_edges[edge_index] = replacement
    assert source.outs == expected_edges
    assert replacement.dest is middle and not replacement.operands
    assert middle.ins == [replacement] and middle.outs == [edge]
    assert not middle.arguments
    assert edge.source is middle and edge.dest is dest
    assert edge.operands is operands and dest.ins == incoming_edges
    assert middle.terminator().properties is edge
    assert second_operand.owner is second and first_operand.owner is first
    assert value.uses == uses
    assert predecessor_blocks(middle) == [source]
    assert successor_blocks(middle) == [dest]
    assert not verify_region(region)


@pytest.mark.parametrize(
    ("exits", "entries", "expected"),
    [(1, 1, False), (2, 1, False), (1, 2, False), (2, 2, True)],
)
def test_critical_edge_requires_both_fan_out_and_fan_in(
    exits: int, entries: int, expected: bool
) -> None:
    region = Region(None)
    source, target = make_block(region, "source"), make_block(region, "target")
    edge = source.add_successor(target)
    if exits == 2:
        source.add_successor(make_block(region, "other_target"))
    if entries == 2:
        make_block(region, "other_source").add_successor(target)
    assert is_critical_edge(edge) is expected
    assert critical_edges(region) == ([edge] if expected else [])


def test_split_all_critical_edges_and_keep_exit_last() -> None:
    region = Region(None)
    source, target = make_block(region, "source"), make_block(region, "target")
    exit_block = Block(parent=region)
    region.blocks.append(exit_block)
    target.add_argument(Type())
    value = source.add_argument(Type())
    edges = [source.add_successor(target, [value]) for _ in range(3)]
    for edge in critical_edges(region):
        middle = split_edge(region, edge)
        assert not middle.operations
        _jump(middle, edge)
        assert region.blocks[-1] is exit_block
        assert middle.outs == [edge] and not middle.arguments
    assert not critical_edges(region)
    assert [edge.dest.outs[0] for edge in source.outs] == edges
    for block in region.blocks:
        ctx = VerifyContext()
        check_block(ctx, region, block, is_end=block is exit_block)
        assert not ctx.errors


def test_split_noncritical_edge() -> None:
    region = Region(None)
    source, target = make_block(region, "source"), make_block(region, "target")
    edge = source.add_successor(target)
    assert not is_critical_edge(edge)
    middle = split_edge(region, edge)
    assert not middle.operations
    _jump(middle, edge)
    assert source.outs[0].dest is middle and middle.outs == [edge]
    assert not verify_region(region)
