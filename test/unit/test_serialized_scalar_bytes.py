"""The byte-serialization value identity, independent of x86 emission."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Operation, OperationName
from isel import generic_ops as ops
from isel.rewrite import RewriteContext, apply_rewrites, rewrites_of
from llvm_ir.instructions import FLAG_EXACT, FLAG_NSW, FLAG_NUW
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir
from x86.isel.vector_legalize import R_SERIALIZED_SCALAR_BYTES

INPUT = Path(__file__).with_name("inputs") / "serialized_scalar_bytes_contract.ll"


def _function(name: str, little: bool) -> MIFunction:
    text = INPUT.read_text()
    if not little:
        text = text.replace('"e-m:', '"E-m:')
    module = parse(StringIO(text))
    assert module is not None
    source = next(f for f in module.functions if f.name == name)
    return transfer_to_mir(source)


def _ops(function: MIFunction, name: OperationName) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def _rewrite(function: MIFunction) -> bool:
    result = apply_rewrites(
        rewrites_of(R_SERIALIZED_SCALAR_BYTES), RewriteContext(function)
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    return result


@pytest.mark.parametrize("little", [True, False])
@pytest.mark.parametrize("bits", [16, 32, 64])
@pytest.mark.parametrize("order", ["increasing", "decreasing"])
def test_complete_byte_orders(little: bool, bits: int, order: str) -> None:
    function = _function(f"serialize{bits}_{order}", little)
    scalar = _ops(function, ops.I_InsertElement)[0].operands[1].value
    output_type = _ops(function, ops.I_Trunc)[0].results[0].type
    assert _rewrite(function)
    bitcast = _ops(function, ops.I_BitCast)[0]
    assert bitcast.results[0].type == output_type
    swaps = _ops(function, ops.I_BSwap)
    swapped = (order == "increasing") != little
    assert len(swaps) == int(swapped)
    if swapped:
        assert swaps[0].operands[0].value is scalar
        assert bitcast.operands[0].value is swaps[0].results[0]
    else:
        assert bitcast.operands[0].value is scalar
    assert not _rewrite(function)


@pytest.mark.parametrize("little", [True, False])
@pytest.mark.parametrize(
    "name",
    [
        "source_promises",
        "existing_freeze",
        "retained_readers",
        "nonzero_insert",
        "second_source",
        "undef_scalar",
        "poison_scalar",
    ],
)
def test_flags_freezes_and_retained_readers(little: bool, name: str) -> None:
    function = _function(name, little)
    scalar = _ops(function, ops.I_InsertElement)[0].operands[1].value
    shift = _ops(function, ops.I_LShr)[0]
    shift_flags = shift.props(ops.BinOpProperties).flags
    if name == "source_promises":
        assert shift_flags & FLAG_EXACT
        assert _ops(function, ops.I_Trunc)[0].props(ops.CastProperties).flags == (
            FLAG_NUW | FLAG_NSW
        )
    freezes = _ops(function, ops.I_Freeze)
    positions = [(op, op.block, op.block.operations.index(op)) for op in freezes]
    stores = _ops(function, ops.I_Store)
    operands = [tuple(v.value for v in op.operands) for op in stores]
    properties = [op.properties for op in stores]
    old_bytes = _ops(function, ops.I_Trunc)[0].results[0]
    assert _rewrite(function)
    bitcast = _ops(function, ops.I_BitCast)[0]
    word = bitcast.operands[0].value
    if not little:
        word = _ops(function, ops.I_BSwap)[0].operands[0].value
    assert word is scalar
    assert bitcast.props(ops.CastProperties).flags == 0
    assert shift.props(ops.BinOpProperties).flags == shift_flags
    assert _ops(function, ops.I_Freeze) == freezes
    for op, block, index in positions:
        assert op.block is block and block.operations.index(op) == index
    for store, original, props in zip(stores, operands, properties, strict=True):
        assert store.properties is props
        expected = tuple(bitcast.results[0] if v is old_bytes else v for v in original)
        assert tuple(v.value for v in store.operands) == expected
    assert len(_ops(function, ops.I_BSwap)) == int(not little)
    assert not _rewrite(function)


@pytest.mark.parametrize("bits", [16, 32, 64])
@pytest.mark.parametrize("order", ["increasing", "decreasing"])
def test_big_endian_store_fixture(bits: int, order: str) -> None:
    path = INPUT.with_name("serialized_scalar_bytes_big_endian.ll")
    module = parse(StringIO(path.read_text()))
    assert module is not None
    source = next(f for f in module.functions if f.name == f"serialize{bits}_{order}")
    function = transfer_to_mir(source)
    store = _ops(function, ops.I_Store)[0]
    properties = store.properties
    state = store.operands[-1].value
    assert _rewrite(function)
    assert len(_ops(function, ops.I_BSwap)) == int(order == "increasing")
    assert store.properties is properties and store.operands[-1].value is state


@pytest.mark.parametrize("little", [True, False])
@pytest.mark.parametrize(
    "name",
    [
        "repeated",
        "permuted",
        "incomplete",
        "undefined_count",
        "poison_count",
        "out_of_range",
        "arithmetic_shift",
        "undefined_lane",
        "poison_lane",
        "missing_scalar_lane",
        "different_scalars",
        "partial_store",
        "scalable",
        "incomplete_word",
    ],
)
def test_incomplete_or_unrelated_patterns_are_unchanged(
    little: bool, name: str
) -> None:
    function = _function(name, little)
    original = [
        (op, tuple(v.value for v in op.operands), op.properties)
        for block in function
        for op in block
    ]
    assert not _rewrite(function)
    assert [
        (op, tuple(v.value for v in op.operands), op.properties)
        for block in function
        for op in block
    ] == original
