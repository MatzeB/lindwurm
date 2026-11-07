"""Target registration and the single observation of a parallel choice mask."""

from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from ir.ir import Operation, OperationName
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_rewrite import (
    GENERIC_REWRITES,
    R_XOR_PARALLEL_BIT_CHOICE,
    GenericRewriteContext,
)
from isel.rewrite import apply_rewrites, rewrites_of
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir
from x86.isel.lower_generic import x86_rewrites
from x86.policy import mir_policy

ROOT = Path(__file__).parents[1] / "x86" / "arith"


def _function(file: str, name: str) -> MIFunction:
    module = parse(StringIO((ROOT / file).read_text()))
    assert module is not None
    return transfer_to_mir(next(f for f in module.functions if f.name == name))


def _operations(function: MIFunction, name: OperationName) -> list[Operation]:
    return [op for block in function for op in block if op.name is name]


def _rewrite(function: MIFunction) -> bool:
    changed = apply_rewrites(
        rewrites_of(R_XOR_PARALLEL_BIT_CHOICE),
        GenericRewriteContext(function, function.data_layout),
    )
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, context.errors
    return changed


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("commutation", range(8))
def test_commuted_choice(bits: int, commutation: int) -> None:
    function = _function("bit_select.ll", f"choose{bits}_{commutation}")
    assert _rewrite(function)
    joined = _operations(function, ops.I_Or)[0]
    positive, negative = (g.operation(value) for value in g.data_inputs(joined))
    mask = positive.operands[1].value
    complement = g.operation(negative.operands[0].value)
    assert complement.name is ops.I_Xor
    assert complement.operands[0].value is mask
    assert g.int_constant(complement.operands[1].value) == -1
    assert mask.owner.name is ops.I_Freeze
    assert not joined.props(ops.BinOpProperties).flags
    assert not _rewrite(function)


@pytest.mark.parametrize(
    "name", ["shared_difference", "shared_masked", "constant_mask"]
)
def test_unprofitable_choices(name: str) -> None:
    assert not _rewrite(_function("bit_select.ll", name))


def test_target_opt_in() -> None:
    function = _function("bit_select.ll", "choose64_0")
    context = GenericRewriteContext(function, function.data_layout)
    assert not apply_rewrites(GENERIC_REWRITES, context)
    assert apply_rewrites(x86_rewrites(mir_policy(function)), context)
    function = _function("bit_select.ll", "no_bmi")
    assert not apply_rewrites(
        x86_rewrites(mir_policy(function)),
        GenericRewriteContext(function, function.data_layout),
    )


@pytest.mark.parametrize("name", ["direct_undef32", "direct_undef64"])
def test_undefined_masks(name: str) -> None:
    assert not _rewrite(_function("bit_select_undef.ll", name))


def test_poison_mask() -> None:
    assert not _rewrite(_function("parallel_bit_choice.ll", "poison_mask"))


@pytest.mark.parametrize("name", ["observed_mask", "defined_mask", "frozen_mask"])
def test_mask_observations(name: str) -> None:
    function = _function("parallel_bit_choice.ll", name)
    freezes = _operations(function, ops.I_Freeze)
    stores = _operations(function, ops.I_Store)
    original_store = g.data_inputs(stores[0])[0] if stores else None
    assert _rewrite(function)
    current = _operations(function, ops.I_Freeze)
    assert len(current) == (0 if name == "defined_mask" else 1)
    if freezes:
        assert current[0] is freezes[0]
    if stores:
        assert g.data_inputs(stores[0])[0] is original_store
