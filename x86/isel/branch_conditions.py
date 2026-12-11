"""The x86 policy for branching and selecting on the parts of an and/or
(`isel/branch_conditions.py`): X86TargetLowering's
getJumpConditionMergingParams() without CCMP, with operation latencies
approximating LLVM's TCK_Latency cost model for x86.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.branch_conditions import (
    R_SELECT_CONDITION_CHAIN,
    BranchSplitPolicy,
    split_branch_conditions,
)
from isel.generic_ext_ops import I_PtrAdd
from isel.rewrite import RewriteContext, apply_rewrites, rewrites_of
from llvm_ir.types import is_floating_point_type
from mir.mifunction import MIFunction

_FREE = frozenset(
    (
        ops.I_Trunc,
        ops.I_BitCast,
        ops.I_PtrToInt,
        ops.I_IntToPtr,
        ops.I_GetElementPtr,
        I_PtrAdd,
        ops.I_Freeze,
    )
)
_THREE = frozenset(
    (
        ops.I_Mul,
        ops.I_FAdd,
        ops.I_FSub,
        ops.I_FMul,
        ops.I_FPExt,
        ops.I_FPTrunc,
        ops.I_SIToFP,
        ops.I_UIToFP,
        ops.I_FPToSI,
        ops.I_FPToUI,
    )
)


def latency(operation: Operation) -> int:
    """Roughly what x86's TTI reports as TCK_Latency: 4 for a load (the
    generic estimate) and a floating-point comparison (`cmpsd`, also with
    AVX-512), 3 for floating-point arithmetic and selects and for
    integer multiplication, nothing for casts that need no instruction and
    addresses that fold into their users, 1 for the rest."""
    name = operation.name
    if name in _FREE:
        return 0
    if name is ops.I_Load or name is ops.I_FCmp:
        return 4
    if name in (ops.I_UDiv, ops.I_SDiv, ops.I_URem, ops.I_SRem):
        return 20
    if name in (ops.I_FDiv, ops.I_FRem):
        return 11
    if name in (*ops.NONTERMINATING_CALLS, ops.I_Invoke):
        return 40
    if name in _THREE:
        return 3
    if name is ops.I_Select and is_floating_point_type(
        g.value_type(operation.results[0])
    ):
        return 3
    return 1


# The x86-br-merging-* defaults.
BRANCH_SPLIT_POLICY = BranchSplitPolicy(latency=latency)


def split_x86_conditions(function: MIFunction) -> bool:
    """Select and branch on the parts of an and/or as LLVM's x86 lowering
    does."""
    selects = apply_rewrites(
        rewrites_of(R_SELECT_CONDITION_CHAIN), RewriteContext(function)
    )
    branches = split_branch_conditions(function, BRANCH_SPLIT_POLICY)
    return selects or branches
