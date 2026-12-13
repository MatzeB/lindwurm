from __future__ import annotations

from io import StringIO
from typing import cast

import pytest

from ir.ir import (
    BLOCK,
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Region,
    Type,
    Value,
)
from ir.tests.helpers import make_block, verify_region
from ir.verify import (
    VerifyContext,
    check_block,
    check_block_argument,
    check_op_operand,
    check_op_result,
    check_operation,
    print_verify_errors,
)


@pytest.mark.parametrize(
    ("damage", "message"),
    [
        ("unset", "not assigned"),
        ("number", "Bad operand number"),
        ("owner", "Bad owner link"),
        ("uses", "missing in use list"),
        ("count", "operand count"),
        ("missing_out", "source.outs"),
        ("missing_in", "destination.ins"),
        ("duplicate_out", "source.outs"),
        ("duplicate_in", "destination.ins"),
        ("source", "wrong source"),
        ("dest", "wrong destination"),
        ("region", "different region"),
    ],
)
def test_verifier_rejects_malformed_edges(damage: str, message: str) -> None:
    region = Region(None)
    source, dest = make_block(region), make_block(region)
    dest.add_argument(Type())
    value = source.terminator().add_result(Type())
    edge = source.add_successor(dest)
    operand = edge.add_operand(value)
    assert not verify_region(region)
    match damage:
        case "unset":
            operand.clear()
        case "number":
            operand.number = 123
        case "owner":
            operand.owner = BlockEdge(source, dest)
        case "uses":
            value.uses.clear()
        case "count":
            dest.add_argument(Type())
        case "missing_out":
            source.outs.clear()
        case "missing_in":
            dest.ins.clear()
        case "duplicate_out":
            source.outs.append(edge)
        case "duplicate_in":
            dest.ins.append(edge)
        case "source":
            edge.source = dest
        case "dest":
            edge.dest = source
        case "region":
            source.parent = Region(None)
    assert any(message in error for error in verify_region(region))


@pytest.mark.parametrize(
    ("damage", "message"),
    [
        ("owner", "Bad owner link"),
        ("number", "differs from index"),
        ("unset", "not assigned"),
        ("uses", "missing in use list"),
    ],
)
def test_operation_operand_diagnostics(damage: str, message: str) -> None:
    op = Operation(OperationName("consumer"))
    value = Block().add_argument(Type())
    operand = op.add_operand(value)
    match damage:
        case "owner":
            operand.owner = Operation(OperationName("other"))
        case "number":
            operand.number = 9
        case "unset":
            operand.clear()
        case "uses":
            value.uses.clear()
    ctx = VerifyContext()
    check_op_operand(ctx, op, operand, 0)
    assert len(ctx.errors) == 1 and message in ctx.errors[0]
    assert ctx.errors[0].startswith(f"OpOperand {operand.number}: ")
    assert not ctx.context


@pytest.mark.parametrize(
    ("damage", "message"),
    [
        ("owner", "Bad owner link"),
        ("number", "differs from index"),
        ("uses", "wrong value"),
    ],
)
def test_operation_result_diagnostics(damage: str, message: str) -> None:
    op = Operation(OperationName("producer"))
    result = op.add_result(Type())
    match damage:
        case "owner":
            result.owner = Operation(OperationName("other"))
        case "number":
            result.number = 9
        case "uses":
            # A stale use points elsewhere but is still recorded on this result.
            use = Operation(OperationName("consumer")).add_operand(
                Block().add_argument(Type())
            )
            result.uses.append(use)
    ctx = VerifyContext()
    check_op_result(ctx, op, result, 0)
    assert len(ctx.errors) == 1 and message in ctx.errors[0]
    assert not ctx.context


def test_verifier_rejects_wrong_operation_operand_and_result_types() -> None:
    ctx = VerifyContext()
    block = Block()
    op = Operation(OperationName("op"))
    check_operation(ctx, block, cast(Operation, object()), True)
    check_op_operand(ctx, op, cast(OpOperand, object()), 0)
    check_op_result(ctx, op, cast(Value, object()), 0)
    check_block_argument(ctx, block, 0, cast(Value, object()))
    assert len(ctx.errors) == 4
    assert all("Wrong type" in error for error in ctx.errors)
    assert not ctx.context


def test_verifier_rejects_values_in_wrong_producer_lists() -> None:
    block = Block()
    op = Operation(OperationName("op"))
    argument = block.add_argument(Type())
    result = op.add_result(Type())
    ctx = VerifyContext()
    check_op_result(ctx, op, argument, 0)
    check_block_argument(ctx, block, 0, result)
    assert len(ctx.errors) == 2
    assert all("Bad owner link" in error for error in ctx.errors)


def test_verifier_rejects_sentinels_as_definitions() -> None:
    block = Block()
    op = Operation(OperationName("op"))
    ctx = VerifyContext()
    check_op_result(ctx, op, INVALID_VALUE, 0)
    check_block_argument(ctx, block, 0, INVALID_VALUE)
    check_block(ctx, Region(None), INVALID_BLOCK, is_end=True)
    assert len(ctx.errors) == 3
    assert "Invalid value in results list" in ctx.errors[0]
    assert "Invalid value in arguments list" in ctx.errors[1]
    assert "Invalid block in region" in ctx.errors[2]


@pytest.mark.parametrize("producer", ["block", "operation"])
def test_verifier_reserves_block_opcode(producer: str) -> None:
    region = Region(None)
    block = make_block(region)
    if producer == "block":
        block.name = OperationName("other")
    else:
        block.operations.insert(0, Operation(BLOCK, block))
    errors = verify_region(region)
    assert len(errors) == 1 and "BLOCK opcode" in errors[0]


@pytest.mark.parametrize(
    ("damage", "message"), [("owner", "Bad owner link"), ("index", "Bad index")]
)
def test_block_argument_diagnostics(damage: str, message: str) -> None:
    region = Region(None)
    block = make_block(region)
    arg = block.add_argument(Type())
    if damage == "owner":
        arg.owner = Block()
    else:
        arg.number = 2
    errors = verify_region(region)
    assert len(errors) == 1 and message in errors[0]
    assert "Block ^block0: Block argument" in errors[0]


@pytest.mark.parametrize(
    ("damage", "message"),
    [
        ("missing_terminator", "Last instruction in block is not a terminator"),
        ("early_terminator", "Terminator must be last"),
        ("detached", "Bad block link; expected ^block0, got INVALID_BLOCK"),
        ("wrong_block", "Bad block link; expected ^block0, got <detached>"),
        ("listed_twice", "Operation ordinary is listed 2 times"),
    ],
)
def test_operation_structure_diagnostics(damage: str, message: str) -> None:
    region = Region(None)
    block = make_block(region)
    op = block.terminator()
    match damage:
        case "missing_terminator":
            op.name = OperationName("ordinary")
        case "early_terminator":
            block.operations.append(Operation(op.name, block))
        case "detached":
            op.block = INVALID_BLOCK
        case "wrong_block":
            op.block = Block()
        case "listed_twice":
            block.operations[:0] = [Operation(OperationName("ordinary"), block)] * 2
    errors = verify_region(region)
    assert len(errors) == 1 and message in errors[0]


def test_valid_operations_and_nested_error_context() -> None:
    region = Region(None)
    block = make_block(region)
    op = Operation(OperationName("producer"), block)
    block.operations.insert(0, op)
    result = op.add_result(Type())
    use = block.terminator().add_operand(result)
    assert not verify_region(region)
    use.number = 2
    errors = verify_region(region)
    assert errors == [
        "Block ^block0: Operation branch: OpOperand 2: "
        "Operand number 2 differs from index 0"
    ]


@pytest.mark.parametrize(
    ("is_end", "has_operations", "message"),
    [
        (False, False, "Block should not be empty"),
        (True, False, None),
        (True, True, "End block must be empty"),
    ],
)
def test_empty_and_end_blocks(
    is_end: bool, has_operations: bool, message: str | None
) -> None:
    region = Region(None)
    block = make_block(region)
    if not has_operations:
        block.operations.clear()
    ctx = VerifyContext()
    check_block(ctx, region, block, is_end=is_end)
    assert ctx.errors == ([f"Block ^block0: {message}"] if message else [])


def test_block_diagnostics_use_external_names() -> None:
    region = Region(None)
    block = make_block(region)
    other = Block()
    block.terminator().block = other
    names = {block: "entry", other: "elsewhere"}
    ctx = VerifyContext(block_name=names.__getitem__)
    check_block(ctx, region, block)
    assert ctx.errors == [
        "Block entry: Operation branch: Bad block link; expected entry, got elsewhere"
    ]


@pytest.mark.parametrize("direction", ["source", "dest"])
def test_edges_crossing_region_boundary(direction: str) -> None:
    region, other_region = Region(None), Region(None)
    source, dest = make_block(region), make_block(other_region)
    source.add_successor(dest)
    errors = verify_region(region if direction == "dest" else other_region)
    assert len(errors) == 1 and "different region" in errors[0]


@pytest.mark.parametrize("direction", ["ins", "outs"])
def test_wrong_edge_type_reports_error(direction: str) -> None:
    region = Region(None)
    block = make_block(region)
    edges = block.ins if direction == "ins" else block.outs
    edges.append(cast(BlockEdge, object()))
    errors = verify_region(region)
    assert len(errors) == 1 and "expected BlockEdge" in errors[0]


@pytest.mark.parametrize("endpoint", ["source", "dest"])
@pytest.mark.parametrize(
    "invalid", [cast(Block, object()), INVALID_BLOCK], ids=["wrong_type", "sentinel"]
)
def test_invalid_endpoint_reports_error(endpoint: str, invalid: Block) -> None:
    region = Region(None)
    block = make_block(region)
    if endpoint == "source":
        block.ins.append(BlockEdge(invalid, block))
    else:
        block.outs.append(BlockEdge(block, invalid))
    errors = verify_region(region)
    assert len(errors) == 1 and "not a valid block" in errors[0]


def test_wrong_edge_operand_type_reports_error() -> None:
    region = Region(None)
    source, dest = make_block(region), make_block(region)
    dest.add_argument(Type())
    edge = source.add_successor(dest)
    edge.operands.append(cast(BlockEdgeOperand, object()))
    errors = verify_region(region)
    assert len(errors) == 1 and "expected BlockEdgeOperand" in errors[0]


def test_error_reporting(monkeypatch: pytest.MonkeyPatch) -> None:
    out = StringIO()
    monkeypatch.setattr("ir.verify.stderr", out)
    ctx = VerifyContext()
    assert not print_verify_errors(ctx, "Verification failed")
    assert not out.getvalue()
    ctx.error("first")
    ctx.error("second")
    assert print_verify_errors(ctx, "Verification failed")
    assert out.getvalue() == "Verification failed\n  first\n  second\n"
