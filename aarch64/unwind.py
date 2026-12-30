"""CFI for fixed frames. The prologue and each teardown fit in one block.

The frame table names each register saved by the prologue and the offset
of its slot from the body's SP. Match those accesses by their CFA-relative
offset, which stays the same across a split stack adjustment.
"""

from __future__ import annotations

from typing import cast

from asm_emit.cfi import CFIDirective, CFIKind, CFIRows
from ir.ir import Block, Operation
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


def _entry_depths(function: MIFunction) -> dict[Block, int]:
    """A block starts with either the whole frame or none of it.

    A jump can leave the frame. Blocks adjacent in the assembly need
    not be adjacent on any path through the function.
    """
    depths = {function.entry(): 0}
    pending = [function.entry()]
    while pending:
        block = pending.pop()
        depth = depths[block]
        for op in block:
            if (
                op.name in (i.I_SUBXri, i.I_ADDXri)
                and assigned_register(op.results[0]) is r.R_SP
            ):
                depth += _amount(op) * (1 if op.name is i.I_SUBXri else -1)
        assert depth in (0, function.frame_size)
        for edge in block.outs:
            if edge.dest in depths:
                assert depths[edge.dest] == depth, "inconsistent stack depth at join"
            else:
                depths[edge.dest] = depth
                pending.append(edge.dest)
    return depths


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
    caller = [CFIDirective(CFIKind.DEF_CFA, r.R_SP, 0)]
    caller.extend(CFIDirective(CFIKind.RESTORE, reg) for reg in saved)
    depths = _entry_depths(function)
    previous = 0
    for block in function.blocks[:-1]:
        depth = depths[block]
        if previous != depth:
            rows.at_top[block] = body if depth else caller
            if not policy.async_unwind:
                # All calls see the same frame. A body block can appear
                # before the prologue in assembly order.
                return rows
        entering = depth == 0
        using_fp = fp and not entering
        remaining = len(saved) if entering else 0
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
                break
        previous = depth
    return rows
