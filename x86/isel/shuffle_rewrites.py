"""Expose sharing between paired native YMM shuffle plans.

The ordinary planner minimizes one output at a time. A pair of full-vector
interleaves instead shares its within-lane unpacks, then concatenates their
low or high halves. Selection recognizes all four shuffles independently.
"""

from __future__ import annotations

from ir.ir import Block, Operation, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_build import build_constant, build_value, function_of
from isel.generic_rewrite import GenericRewriteContext
from isel.rewrite import RewriteRule
from isel.rewrite_utils import replace_pure
from llvm_ir.constants import ConstantInt, ConstantVector
from llvm_ir.types import IntegerType, VectorType
from mir.mioperation import MIOperationProperties
from x86.isel.vector import element_bits


def _shuffle(
    block: Block,
    first: Value,
    second: Value,
    typ: VectorType,
    mask: tuple[int, ...],
) -> Value:
    i32 = IntegerType(32)
    constant = ConstantVector(
        VectorType(i32, len(mask)), [ConstantInt(i32, i) for i in mask]
    )
    operation = build_value(
        block,
        ops.I_ShuffleVector,
        typ,
        (first, second, build_constant(function_of(block), constant)),
        MIOperationProperties(),
        simplify=False,
    )
    return operation


def _shared_ymm_interleaves(_ctx: GenericRewriteContext, operation: Operation) -> bool:
    """Two complementary interleaves share two in-lane unpacks.

    Forward to combinespec: for fixed 256-bit a/b of 8/16/32/64-bit lanes,
    zip their low and high halves using unpacklo/unpackhi in each 128-bit
    lane, then concatenate the low/high halves of those common values.
    Require both fully-defined shuffle masks in one block: each output is
    three instructions alone, but four rather than six together. Lane-wise
    composition preserves poison/undef without reading an unselected lane.
    """
    first, second = g.data_inputs(operation)[:2]
    typ = g.value_type(first)
    if (
        not isinstance(typ, VectorType)
        or typ.scalable
        or g.value_type(second) != typ
        or g.value_type(operation.results[0]) != typ
        or first is second
    ):
        return False
    width = element_bits(typ)
    lanes = typ.num_elements
    if width not in (8, 16, 32, 64) or width * lanes != 256:
        return False
    half = lanes // 2
    low_mask = tuple(lane for i in range(half) for lane in (i, lanes + i))
    high_mask = tuple(lane + half for lane in low_mask)
    mask = g.vector_mask(operation.results[0])
    if mask not in (low_mask, high_mask):
        return False
    other_mask = high_mask if mask == low_mask else low_mask
    companion = None
    for use in first.uses:
        if not isinstance(use, OpOperand) or use.number != 0:
            continue
        candidate = use.owner
        if (
            isinstance(candidate, Operation)
            and candidate.name is ops.I_ShuffleVector
            and candidate.block is operation.block
            and candidate.operands[1].value is second
            and g.vector_mask(candidate.results[0]) == other_mask
        ):
            companion = candidate
            break
    if companion is None:
        return False
    low, high = (operation, companion) if mask == low_mask else (companion, operation)
    block = operation.block
    unpack_low = tuple(
        lane
        for start in (0, half)
        for i in range(start, start + half // 2)
        for lane in (i, lanes + i)
    )
    unpack_high = tuple(lane + half // 2 for lane in unpack_low)
    left = _shuffle(block, first, second, typ, unpack_low)
    right = _shuffle(block, first, second, typ, unpack_high)
    concatenate = tuple(range(half)) + tuple(range(lanes, lanes + half))
    lower = _shuffle(block, left, right, typ, concatenate)
    upper = _shuffle(block, left, right, typ, tuple(i + half for i in concatenate))
    replace_pure(low, lower)
    replace_pure(high, upper)
    return True


R_SHARED_YMM_INTERLEAVES = RewriteRule(
    _shared_ymm_interleaves, operations=(ops.I_ShuffleVector,)
)
