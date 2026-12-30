"""Keep expensive constants whole for rematerialization until after allocation."""

from __future__ import annotations

from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    WriteRegister,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import assigned_register

from .gen import instructions as i
from .gen import registers as r
from .operands import PageOperand

MOVaddr = mioperation_name(
    "MOVaddr",
    None,
    i.ADRPProperties,
    (),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)


def expand_aarch64_moves(function: MIFunction) -> None:
    """Write the final destination throughout each sequence. Preserve the
    original operation and its result as the final instruction."""
    for block in function.blocks:
        expanded: list[Operation] = []
        for op in block.operations:
            if op.name is MOVaddr:
                reg = assigned_register(op.results[0])
                assert reg is not None
                ref = op.props(i.ADRPProperties).label
                page = Operation(i.I_ADRP, block, op.properties)
                expanded.append(page)
                value = page.add_result(FixedRegisterResult(reg))
                op.name = i.I_ADDXri
                op.properties = i.ADDXriProperties(ref, 0)
                add_mi_operand(op, FixedRegisterOperand(reg), value)
            expanded.append(op)
        block.operations[:] = expanded
