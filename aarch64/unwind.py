"""CFI for fixed frames. Only the prologue and returns can change SP.

The frame table names each register saved by the prologue and the offset
of its slot from the body's SP. Match those accesses by their CFA-relative
offset, which stays the same across a split stack adjustment.
"""

from __future__ import annotations

from typing import cast

from asm_emit.cfi import CFIDirective, CFIKind, CFIRows
from ir.ir import Operation
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, ReadRegister
from mir.registers import Register, assigned_register

from .gen import instructions as i
from .gen import registers as r
from .operands import Displacement
from .policy import AArch64Policy


def register_name(reg: Register) -> str:
    return reg.sub_registers[r.AArch64SubReg.sub_32].asmname


def _amount(op: Operation) -> int:
    props = op.props(
        i.ADDXriProperties if op.name is i.I_ADDXri else i.SUBXriProperties
    )
    assert isinstance(props.imm, int)
    return props.imm << props.shift


def cfi_rows(function: MIFunction) -> CFIRows:
    rows = CFIRows()
    size = function.frame_size
    if not size:
        return rows
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    saved = {
        slot.pushed: slot.offset - size
        for slot in function.stack_objects
        if slot.pushed is not None and slot.offset is not None
    }
    fp = r.R_FP in saved
    body = [
        CFIDirective(CFIKind.DEF_CFA, r.R_FP, -saved[r.R_FP])
        if fp
        else CFIDirective(CFIKind.DEF_CFA_OFFSET, offset=size)
    ]
    body.extend(
        CFIDirective(CFIKind.OFFSET, reg, offset)
        for reg, offset in sorted(saved.items(), key=lambda item: -item[1])
    )
    restore = False
    for block in function.blocks[:-1]:
        if restore:
            rows.at_top[block] = body
        restore = False
        entering = block is function.entry()
        depth = 0 if entering else size
        using_fp = fp and not entering
        remaining = len(saved) if entering else 0
        if not entering and (
            not policy.async_unwind or block.terminator().name is not i.I_RET
        ):
            continue
        for op in block:
            changes: list[CFIDirective] = []
            if op.name in (i.I_SUBXri, i.I_ADDXri):
                dst = assigned_register(op.results[0])
                if dst is r.R_SP:
                    depth += _amount(op) * (1 if op.name is i.I_SUBXri else -1)
                    if not using_fp:
                        changes.append(
                            CFIDirective(CFIKind.DEF_CFA_OFFSET, offset=depth)
                        )
                elif dst is r.R_FP:
                    using_fp = True
                    changes.append(body[0])
            elif op.name in (i.I_STPXi, i.I_STRXui, i.I_LDPXi, i.I_LDRXui):
                load = op.name in (i.I_LDPXi, i.I_LDRXui)
                pair = op.name in (i.I_STPXi, i.I_LDPXi)
                assert isinstance(op.name, MIOperationName)
                rn = op.name.OP_Rn
                assert isinstance(rn, ReadRegister)
                if (
                    load == entering
                    or assigned_register(op.operands[rn.operand_index].value)
                    is not r.R_SP
                ):
                    continue
                displacement = cast(
                    Displacement, op.props(op.name.properties_type)
                ).offset
                if not isinstance(displacement, int):
                    continue
                for index in range(2 if pair else 1):
                    reg = assigned_register(
                        op.results[index] if load else op.operands[index].value
                    )
                    offset = displacement - depth + 8 * index
                    if reg is None or saved.get(reg) != offset:
                        continue
                    if load:
                        if reg is r.R_FP:
                            using_fp = False
                            changes.append(CFIDirective(CFIKind.DEF_CFA, r.R_SP, depth))
                        changes.append(CFIDirective(CFIKind.RESTORE, reg))
                    else:
                        remaining -= 1
                        changes.append(CFIDirective(CFIKind.OFFSET, reg, offset))
            if changes and policy.async_unwind:
                rows.after[op] = changes
            if entering and depth == size and not remaining and fp == using_fp:
                entering = False
                if not policy.async_unwind:
                    rows.after[op] = body
                    return rows
            if not entering and depth == 0:
                restore = True
                break
    return rows
