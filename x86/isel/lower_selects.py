"""Choose profitable conditional scalar FP computations in generic MIR,
the selects a profile predicts (LLVM's 99%), and those of a load only the
select reads (LLVM's x86-cmov-converter-force-mem-operand)."""

from __future__ import annotations

from ir.ir import Block, Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.lower_selects import SelectLoweringPolicy, lower_selects
from llvm_ir.types import typ_double, typ_float
from mir.mifunction import MIFunction

from ..policy import X86Policy


def _profitable(
    select: Operation,
    true_slice: tuple[Operation, ...],
    false_slice: tuple[Operation, ...],
) -> bool:
    if g.value_type(select.results[0]) not in (typ_float, typ_double):
        return False
    condition = select.operands[0].value
    while g.matches(condition, ops.I_Freeze):
        condition = g.input_value(condition, 0)
    if g.matches(condition, ops.I_FCmp):
        return False
    for arm, instructions in ((1, true_slice), (2, false_slice)):
        arithmetic = [
            op
            for op in instructions
            if op.name in (ops.I_FAdd, ops.I_FSub, ops.I_FMul, ops.I_FDiv)
        ]
        if not arithmetic:
            continue
        if len(arithmetic) >= 3 or any(op.name is ops.I_FDiv for op in arithmetic):
            return True
        other = select.operands[3 - arm].value
        if (
            isinstance(other.owner, Block)
            and other.owner is select.block
            and any(
                edge.operands[other.number].value is select.results[0]
                for edge in other.owner.ins
            )
            and any(
                operand.value is other for op in arithmetic for operand in op.operands
            )
        ):
            return True
    return False


def _fp_sibling(select: Operation) -> bool:
    """FP selects go along with a branch on their condition; an integer
    conditional move between general registers is cheap."""
    return g.value_type(select.results[0]) in (typ_float, typ_double)


def lower_x86_selects(function: MIFunction, policy: X86Policy) -> bool:
    """Keep small expressions and FP-conditioned patterns branchless."""
    return policy.select_diamonds and lower_selects(
        function,
        SelectLoweringPolicy(
            _profitable,
            predictable_percent=99,
            load_arms=True,
            siblings=_fp_sibling,
        ),
    )
