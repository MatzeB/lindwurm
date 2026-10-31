from __future__ import annotations

from dataclasses import dataclass
from typing import assert_type

import pytest

from ir.ir import (
    BLOCK,
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    BlockEdge,
    Operand,
    Operation,
    OperationName,
    Region,
    Trait,
    Type,
    Value,
    ValueProducer,
    predecessor_blocks,
    successor_blocks,
    value_block,
)


def test_operand_lifecycle_and_duplicate_uses() -> None:
    first, second = Block().add_argument(Type()), Block().add_argument(Type())
    operand, other = Operand(first, 0), Operand(first, 1)
    assert first.uses == [operand, other]
    operand.set(first)
    assert len(first.uses) == 2 and operand.value is first
    operand.set(second)
    assert first.uses == [other] and second.uses == [operand]
    operand.clear()
    operand.clear()
    assert not second.uses and operand.value is INVALID_VALUE
    assert operand.value is INVALID_VALUE
    operand.set(first)
    assert first.uses == [other, operand]


def test_invalid_value_never_collects_placeholder_uses() -> None:
    operation = Operation(OperationName("op"))
    edge = Block().add_successor(Block())
    value = Block().add_argument(Type())
    operands = [
        Operand(INVALID_VALUE, 0),
        operation.add_operand(),
        edge.add_operand(),
    ]
    for operand in operands:
        assert operand.value is INVALID_VALUE
        operand.set(INVALID_VALUE)
        operand.clear()
        assert not INVALID_VALUE.uses
        operand.set(value)
        assert value.uses == [operand]
        operand.set(INVALID_VALUE)
        assert not value.uses and not INVALID_VALUE.uses
        operand.set(value)
        operand.clear()
        assert not value.uses and not INVALID_VALUE.uses
    assert not INVALID_BLOCK.operations and not INVALID_BLOCK.arguments


@pytest.mark.parametrize("index", [0, 1, 2])
def test_insert_operand_keeps_numbering_and_ownership(index: int) -> None:
    op = Operation(OperationName("op"))
    value = Block().add_argument(Type())
    before = [op.add_operand(value), op.add_operand()]
    inserted = op.insert_operand(index, value)
    assert op.operands == [*before[:index], inserted, *before[index:]]
    assert [operand.number for operand in op.operands] == [0, 1, 2]
    assert all(operand.owner is op for operand in op.operands)
    assert value.uses == [before[0], inserted]
    op.set_operand(before[1].number, value)
    assert before[1].value is value and value.uses[-1] is before[1]


@pytest.mark.parametrize("index", [0, 1, 2])
def test_insert_successor_links_and_values(index: int) -> None:
    source, dest = Block(), Block()
    before = [source.add_successor(dest), source.add_successor(dest)]
    first, second = Block().add_argument(Type()), Block().add_argument(Type())
    edge = source.insert_successor(index, dest, [first, second, first])
    assert source.outs == [*before[:index], edge, *before[index:]]
    assert dest.ins == [*before, edge]
    assert [operand.value for operand in edge.operands] == [first, second, first]
    assert [operand.number for operand in edge.operands] == [0, 1, 2]
    assert all(operand.owner is edge for operand in edge.operands)
    assert first.uses == [edge.operands[0], edge.operands[2]]
    assert second.uses == [edge.operands[1]]
    assert successor_blocks(source) == [dest, dest, dest]
    assert predecessor_blocks(dest) == [source, source, source]


@pytest.mark.parametrize("index", [-1, 1])
def test_invalid_successor_index_does_not_register_uses(index: int) -> None:
    source, dest = Block(), Block()
    value = Block().add_argument(Type())
    with pytest.raises(AssertionError):
        source.insert_successor(index, dest, [value])
    assert not source.outs and not dest.ins and not value.uses


def test_block_arguments_results_and_containers() -> None:
    region = Region(None)
    block = Block(parent=region)
    region.blocks.append(block)
    ty = Type()
    args = [block.add_argument(ty), block.add_argument(ty)]
    assert [arg.number for arg in args] == [0, 1]
    assert all(arg.owner is block and arg.type is ty for arg in args)
    op = Operation(OperationName("op"), properties=42)
    assert op.block is INVALID_BLOCK
    assert value_block(op) is INVALID_BLOCK
    op.block = block
    block.operations.append(op)
    results = [op.add_result(ty), op.add_result(ty)]
    assert [result.number for result in results] == [0, 1]
    assert all(result.owner is op and result.type is ty for result in results)
    assert isinstance(block, ValueProducer) and isinstance(op, ValueProducer)
    assert block.name is BLOCK and op.name is not BLOCK
    assert all(type(value) is Value for value in [*args, *results])
    assert all(value_block(value) is block for value in [*args, *results])
    assert value_block(op) is block
    assert op.block is block and op.properties == 42
    assert list(region) == [block] and list(block) == [op]
    assert block.terminator() is op


def test_identity_and_traits() -> None:
    ty = Type()
    source, dest = Block(), Block()
    pairs = [
        (Block().add_argument(ty), Block().add_argument(ty)),
        (Block(), Block()),
        (BlockEdge(source, dest), BlockEdge(source, dest)),
        (Region(None), Region(None)),
        (OperationName("same"), OperationName("same")),
        (Trait("same"), Trait("same")),
    ]
    for first, second in pairs:
        assert first is not second and len({first, second}) == 2
    trait = Trait("trait")
    name = OperationName("op")
    name.traits.add(trait)
    producer = ValueProducer(name)
    op = Operation(name)
    assert name.has_trait(trait) and producer.has_trait(trait) and op.has_trait(trait)
    assert not op.has_trait(Trait("trait"))


@dataclass(slots=True)
class _Properties:
    count: int


@dataclass(slots=True)
class _DerivedProperties(_Properties):
    flag: bool = False


@dataclass(slots=True)
class _OtherProperties:
    count: int


def test_props_returns_the_same_object_with_a_static_type() -> None:
    properties = _Properties(7)
    operation = Operation(OperationName("op"), properties=properties)
    assert_type(operation.properties, object)
    result = operation.props(_Properties)
    assert_type(result, _Properties)
    assert result is properties
    result.count = 11
    assert properties.count == 11
    assert operation.properties is properties


def test_props_accepts_subclasses() -> None:
    properties = _DerivedProperties(7, flag=True)
    operation = Operation(OperationName("op"), properties=properties)
    assert_type(operation.props(_Properties), _Properties)
    assert_type(operation.props(_DerivedProperties), _DerivedProperties)
    assert operation.props(_Properties) is properties
    assert operation.props(_DerivedProperties).flag


def test_props_can_explicitly_request_none() -> None:
    operation = Operation(OperationName("op"))
    assert operation.props(type(None)) is None


@pytest.mark.parametrize("properties", [None, object(), _OtherProperties(7)])
def test_props_rejects_a_different_type_without_mutating_properties(
    properties: object,
) -> None:
    operation = Operation(OperationName("op"), properties=properties)
    with pytest.raises(
        AssertionError, match="op properties: expected _Properties, got"
    ):
        operation.props(_Properties)
    assert operation.properties is properties
