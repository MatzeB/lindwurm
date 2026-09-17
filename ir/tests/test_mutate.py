from __future__ import annotations

import pytest

from ir.ir import Block, BlockEdge, Operation, OperationName, Region, Type, Value
from ir.mutate import (
    INVALID,
    invalidate_operation,
    remove_block_argument,
    remove_edge,
    remove_operands,
    replace_uses_with,
    set_edge_destination,
    set_edge_source,
)
from ir.tests.helpers import make_block, verify_region


def test_operation_and_edge_uses() -> None:
    operation = Operation(OperationName("op"))
    value, replacement = Value(Type()), Value(Type())
    first = operation.add_operand(value)
    inserted = operation.insert_operand(0, value)
    edge = Block().add_successor(Block())
    incoming = edge.add_operand(value)
    assert first.owner is operation and first.number == 1
    assert inserted.owner is operation and inserted.number == 0

    replace_uses_with(value, replacement)
    assert not value.uses
    assert all(use.value is replacement for use in (first, inserted, incoming))
    mapping: list[int | None] = []
    remove_operands(operation, 0, 1, lambda _op, remap: mapping.extend(remap))
    assert mapping == [None, 0]
    assert first.number == 0 and inserted._value is None
    first.set(value)
    assert value.uses == [first] and replacement.uses == [incoming]
    remove_edge(edge)
    assert not replacement.uses and not edge.source.outs and not edge.dest.ins


def test_remove_argument_on_parallel_edges_and_self_loop() -> None:
    region = Region(None)
    source, dest = make_block(region, "source"), make_block(region, "dest")
    removed, kept = dest.add_argument(Type()), dest.add_argument(Type())
    value = source.terminator().add_result(Type())
    edges = [
        source.add_successor(dest),
        source.add_successor(dest),
        dest.add_successor(dest),
    ]
    for edge in edges:
        edge.add_operand(value)
        edge.add_operand(value)
    # Removing an argument intentionally leaves its uses for the caller to fix.
    use = dest.terminator().add_operand(removed)
    mappings: list[tuple[BlockEdge, list[int | None]]] = []
    remove_block_argument(
        dest, removed, lambda edge, remap: mappings.append((edge, list(remap)))
    )
    assert mappings == [(edge, [None, 0]) for edge in edges]
    assert kept.index == 0 and removed._owner is None
    assert use.value is removed
    replace_uses_with(removed, kept)
    assert len(value.uses) == 3
    assert all(
        len(edge.operands) == 1 and edge.operands[0].number == 0 for edge in edges
    )
    assert not verify_region(region)


def test_set_edge_source_preserves_incoming_order_and_operands() -> None:
    source, dest = Block(), Block()
    value = Value(Type())
    first, second = source.add_successor(dest), source.add_successor(dest, [value])
    operand = second.operands[0]
    # Moving the second parallel edge makes it a self-loop.
    set_edge_source(second, dest)
    assert source.outs == [first] and dest.outs == [second]
    assert dest.ins == [first, second] and second.source is dest
    assert second.operands == [operand] and operand.owner is second
    assert value.uses == [operand]
    following = dest.add_successor(source)
    set_edge_source(second, dest)
    assert dest.outs == [second, following]
    remove_edge(second)
    assert not value.uses and dest.ins == [first]


def test_set_edge_destination_on_parallel_edge() -> None:
    source, dest, other = Block(), Block(), Block()
    first, second = source.add_successor(dest), source.add_successor(dest)
    set_edge_destination(second, other)
    set_edge_destination(second, other)
    assert source.outs == [first, second]
    assert dest.ins == [first] and other.ins == [second]
    remove_edge(second)
    assert source.outs == [first] and not other.ins


@pytest.mark.parametrize("same_destination", [False, True])
@pytest.mark.parametrize("mode", ["keep", "clear", "replace"])
def test_set_edge_destination_operands(same_destination: bool, mode: str) -> None:
    source, dest = Block(), Block()
    target = dest if same_destination else Block()
    old, new = Value(Type()), Value(Type())
    edge = source.add_successor(dest, [old])
    original = edge.operands[0]
    other_use = Operation(OperationName("op")).add_operand(old)
    values = None if mode == "keep" else () if mode == "clear" else (new, new)

    set_edge_destination(edge, target, values)

    assert source.outs == [edge] and target.ins == [edge]
    assert edge.source is source and edge.dest is target
    if not same_destination:
        assert not dest.ins
    if mode == "keep":
        assert edge.operands == [original]
        assert old.uses == [original, other_use]
    else:
        assert original._value is None and old.uses == [other_use]
        assert [operand.value for operand in edge.operands] == list(values or ())
        assert all(operand.owner is edge for operand in edge.operands)
        assert [operand.number for operand in edge.operands] == list(
            range(len(edge.operands))
        )
        assert new.uses == edge.operands


def test_replace_uses_with_self_or_unused_value() -> None:
    value, replacement = Value(Type()), Value(Type())
    operation = Operation(OperationName("op"))
    use = operation.add_operand(value)
    existing = operation.add_operand(replacement)
    replace_uses_with(value, value)
    assert value.uses == [use]
    replace_uses_with(value, replacement)
    assert not value.uses and replacement.uses == [existing, use]
    replace_uses_with(value, replacement)
    assert replacement.uses == [existing, use]


@pytest.mark.parametrize(
    ("start", "count", "remaining", "expected_mapping"),
    [
        (0, 0, [0, 1, 2], [0, 1, 2]),
        (1, 1, [0, 2], [0, None, 1]),
        (0, 2, [2], [None, None, 0]),
        (1, 2, [0], [0, None, None]),
        (0, 3, [], [None, None, None]),
        (3, 0, [0, 1, 2], [0, 1, 2]),
    ],
)
def test_remove_operand_ranges(
    start: int, count: int, remaining: list[int], expected_mapping: list[int | None]
) -> None:
    op = Operation(OperationName("op"))
    value = Value(Type())
    operands = [op.add_operand(value), op.add_operand(), op.add_operand(value)]
    mapping: list[int | None] = []
    remove_operands(op, start, count, lambda _op, remap: mapping.extend(remap))
    assert op.operands == [operands[index] for index in remaining]
    assert mapping == expected_mapping
    assert [operand.number for operand in op.operands] == list(range(len(remaining)))
    assert value.uses == [operand for operand in op.operands if operand._value is value]
    assert all(operand._value is None for operand in operands[start : start + count])


@pytest.mark.parametrize(("start", "count"), [(-1, 1), (2, 0), (0, -1), (0, 2)])
def test_invalid_operand_range_leaves_operation_intact(start: int, count: int) -> None:
    op = Operation(OperationName("op"))
    value = Value(Type())
    operand = op.add_operand(value)
    with pytest.raises(AssertionError):
        remove_operands(op, start, count)
    assert op.operands == value.uses == [operand]
    assert operand.value is value and operand.number == 0


def test_remove_argument_without_predecessors() -> None:
    block = Block()
    first, second = block.add_argument(Type()), block.add_argument(Type())
    assert remove_block_argument(block, first) is first
    assert block.arguments == [second] and second.index == 0
    assert first._owner is None
    with pytest.raises(AssertionError):
        _ = first.owner


def test_remove_argument_rejects_wrong_block() -> None:
    block, other = Block(), Block()
    arg, wrong = block.add_argument(Type()), other.add_argument(Type())
    with pytest.raises(AssertionError):
        remove_block_argument(block, wrong)
    assert block.arguments == [arg] and other.arguments == [wrong]
    assert wrong.owner is other


def test_invalidate_operation_detaches_operand_uses() -> None:
    block = Block()
    op = Operation(OperationName("op"), block)
    keep = Operation(OperationName("keep"), block)
    block.operations.extend([op, keep])
    value = Value(Type())
    operands = [op.add_operand(value), op.add_operand(value), op.add_operand()]
    keep_use = keep.add_operand(value)
    op.add_result(Type())
    invalidate_operation(op)
    assert block.operations == [keep]
    assert op.name is INVALID and op._block is None
    assert not op.results and not op.operands
    assert all(operand._value is None for operand in operands)
    assert value.uses == [keep_use]


def test_invalidate_operation_rejects_live_result() -> None:
    block = Block()
    op = Operation(OperationName("op"), block)
    block.operations.append(op)
    result = op.add_result(Type())
    edge = block.add_successor(Block(), [result])
    with pytest.raises(AssertionError):
        invalidate_operation(op)
    assert edge.operands[0].value is result
