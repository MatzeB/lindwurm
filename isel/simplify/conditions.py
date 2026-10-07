"""Conditions known where an operation is: what dominating branches imply.

`dominating_condition()` is LLVM's getDomPredecessorCondition: the branch
condition of the single predecessor of the context block, and whether the
block is on its true edge. `dominating_equal()` is the test of LLVM's
simplifyByDomEq: whether that condition proves two terms equal.
"""

from __future__ import annotations

from ir.ir import Value
from isel.generic_ops import I_Br, I_ICmp
from llvm_ir.instructions import Predicate

from .context import (
    RECURSION_LIMIT,
    SimplifyContext,
    Term,
    producer,
    property_predicate,
    same,
)


def dominating_condition(ctx: SimplifyContext) -> tuple[Value, bool] | None:
    """The condition the only way into the context block branched on, and
    whether it was true there; None without such a branch."""
    block = ctx.block
    if block is None or len(block.ins) != 1:
        return None
    edge = block.ins[0]
    source = edge.source
    branch = source.terminator()
    if branch.name is not I_Br or len(source.outs) != 2:
        return None
    true_edge, false_edge = source.outs
    if true_edge.dest is false_edge.dest:
        return None
    return branch.operands[0].value, edge is true_edge


def dominating_equal(ctx: SimplifyContext, left: Term, right: Term) -> bool:
    """Whether a dominating condition proves `left == right`, at the top
    level only: as LLVM's simplifyByDomEq, a recursive query gains nothing
    from it."""
    if ctx.recurse != RECURSION_LIMIT:
        return False
    condition = dominating_condition(ctx)
    if condition is None:
        return False
    value, is_true = condition
    compare = producer(value, I_ICmp)
    if compare is None:
        return False
    first, second = (operand.value for operand in compare.operands)
    if not (
        (same(first, left) and same(second, right))
        or (same(first, right) and same(second, left))
    ):
        return False
    predicate = property_predicate(compare.properties)
    return predicate is (Predicate.EQ if is_true else Predicate.NE)
