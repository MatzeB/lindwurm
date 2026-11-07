"""Address relations require seeds and every incoming edge to agree."""

from __future__ import annotations

import pytest

from ir.ir import Block, Operation, Value
from isel import generic_ops as ops
from isel.generic_ext_ops import I_PtrAdd
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION as POLICY
from isel.memory_disambiguate import pointer_difference
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType, PointerType

LAYOUT = DataLayout(b"e-p:64:64-p1:64:64:64:32")


def _add(block: Block, pointer: Value, amount: int) -> Value:
    constant = Operation(ops.I_IConst, block, ops.IConstProperties(amount))
    offset = constant.add_result(ops.LLVMValueType(IntegerType(64)))
    operation = Operation(I_PtrAdd, block)
    operation.add_operand(pointer)
    operation.add_operand(offset)
    return operation.add_result(pointer.type)


def _arguments(address_space: int = 0) -> tuple[Block, Block, Value, Value, Value]:
    entry, loop = Block(), Block()
    typ = ops.LLVMValueType(PointerType(address_space))
    pointer = entry.add_argument(typ)
    first, second = loop.add_argument(typ), loop.add_argument(typ)
    return entry, loop, pointer, first, second


@pytest.mark.parametrize("delta", [0, 4, -32, (1 << 64) - 8])
@pytest.mark.parametrize("step", [0, 8, -8])
def test_seeded_equal_steps(delta: int, step: int) -> None:
    entry, loop, pointer, a, b = _arguments()
    entry.add_successor(loop, (pointer, _add(entry, pointer, delta)))
    loop.add_successor(loop, (_add(loop, a, step), _add(loop, b, step)))
    assert pointer_difference(a, b, LAYOUT, POLICY) == delta % (1 << 64)
    assert pointer_difference(
        _add(loop, a, 12), _add(loop, b, -20), LAYOUT, POLICY
    ) == (delta - 32) % (1 << 64)


def test_unequal_steps() -> None:
    entry, loop, pointer, a, b = _arguments()
    entry.add_successor(loop, (pointer, _add(entry, pointer, 4)))
    loop.add_successor(loop, (_add(loop, a, 4), _add(loop, b, 8)))
    assert pointer_difference(a, b, LAYOUT, POLICY) is None


def test_all_seeds_must_agree() -> None:
    entry, loop, pointer, a, b = _arguments()
    entry.add_successor(loop, (pointer, _add(entry, pointer, 4)))
    entry.add_successor(loop, (pointer, _add(entry, pointer, 8)))
    loop.add_successor(loop, (_add(loop, a, 4), _add(loop, b, 4)))
    assert pointer_difference(a, b, LAYOUT, POLICY) is None


def test_unseeded_cycle_is_not_a_proof() -> None:
    _, loop, _, a, b = _arguments()
    loop.add_successor(loop, (_add(loop, a, 4), _add(loop, b, 4)))
    assert pointer_difference(a, b, LAYOUT, POLICY) is None


def test_unknown_seed() -> None:
    entry, loop, pointer, a, b = _arguments()
    other = entry.add_argument(pointer.type)
    entry.add_successor(loop, (pointer, other))
    loop.add_successor(loop, (_add(loop, a, 4), _add(loop, b, 4)))
    assert pointer_difference(a, b, LAYOUT, POLICY) is None


def test_narrow_indices_do_not_prove_a_full_pointer_displacement() -> None:
    entry, loop, pointer, a, b = _arguments(1)
    entry.add_successor(loop, (pointer, _add(entry, pointer, 4)))
    loop.add_successor(loop, (_add(loop, a, 4), _add(loop, b, 4)))
    assert pointer_difference(a, b, LAYOUT, POLICY) is None
