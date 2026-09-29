"""Profitability of select diamonds for scalar x86 floating-point code.

Integer-conditioned FP selects otherwise use GPR CMOVs. Prefer conditional
computation for loop-carried arithmetic updates, division, or larger arms.
Small non-recurrent expressions and FCmp's XMM patterns stay branchless.
This is a bounded static heuristic, not a branch-prediction model.
"""

from __future__ import annotations

from isel.selects import SelectLoweringPolicy
from llvm_ir.basic_block import Instruction
from llvm_ir.instructions import FAdd, FCmp, FDiv, FMul, Freeze, FSub, Phi, Select
from llvm_ir.types import typ_double, typ_float
from x86.policy import X86Policy


def _profitable(
    select: Select,
    true_slice: tuple[Instruction, ...],
    false_slice: tuple[Instruction, ...],
) -> bool:
    if select.type not in (typ_float, typ_double):
        return False
    condition = select.operands[0]
    while isinstance(condition, Freeze):
        condition = condition.operands[0]
    if isinstance(condition, FCmp):
        return False
    for arm, instructions in ((1, true_slice), (2, false_slice)):
        arithmetic = [
            inst for inst in instructions if isinstance(inst, (FAdd, FSub, FMul, FDiv))
        ]
        if not arithmetic:
            continue
        if len(arithmetic) >= 3 or any(isinstance(inst, FDiv) for inst in arithmetic):
            return True
        other = select.operands[3 - arm]
        # A phi fed by this select is an actual recurrence. Bypassing its
        # arithmetic and the GPR round trip shortens the unchanged path.
        if (
            isinstance(other, Phi)
            and other.parent is select.parent
            and any(value is select for value in other.operands[::2])
            and any(other in inst.operands for inst in arithmetic)
        ):
            return True
    return False


def select_lowering_policy(policy: X86Policy) -> SelectLoweringPolicy | None:
    return SelectLoweringPolicy(_profitable) if policy.select_diamonds else None
