"""Recognize scalar carried updates already materialized for a branch test.

`is_tested_carried_add()` requires a constant add fed back into the argument
it increments and a same-block comparison consumed by the block's branch.
It is a syntactic SSA query, not loop or liveness analysis. Reassociation
and address matching can retain that update without forcing an otherwise
conditional update onto an exit path.
"""

from __future__ import annotations

from ir.ir import Block, BlockEdgeOperand, OpOperand, Value
from isel import generic_ops as ops
from isel import matchers as g
from llvm_ir.types import IntegerType


def is_tested_carried_add(value: Value) -> bool:
    """Whether a branch tests a scalar constant update of its carried argument."""
    if not g.matches(value, ops.I_Add) or not isinstance(
        g.value_type(value), IntegerType
    ):
        return False
    operation = g.operation(value)
    left, right = g.data_inputs(operation)
    if g.int_constant(right) is None:
        left, right = right, left
    if not isinstance(left.owner, Block) or g.int_constant(right) in (None, 0):
        return False
    carried = tested = False
    for use in value.uses:
        if isinstance(use, BlockEdgeOperand):
            carried |= use.owner.dest.arguments[use.number] is left
        elif (
            isinstance(use, OpOperand)
            and use.owner.name is ops.I_ICmp
            and use.owner.block is operation.block
        ):
            for reader in g.result_value(use.owner).uses:
                if (
                    isinstance(reader, OpOperand)
                    and reader.owner.name is ops.I_Br
                    and reader.owner.block is operation.block
                ):
                    tested = True
                    break
        if carried and tested:
            return True
    return False
