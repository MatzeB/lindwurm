"""Keep expensive constants whole for rematerialization until after allocation.

`MOVaddr` is a symbol's address (ADRP and ADD), `MOVi32imm` and
`MOVi64imm` an integer that takes two to four instructions (constants.py,
`materialize()`), as LLVM's pseudos of the same names. Without inputs the
scheduler places one at its reader, and the allocator rebuilds it instead
of spilling it. `expand_aarch64_moves()` writes the instructions after
allocation, next to each other and all into the final register, so that
MOVZ and MOVK stay adjacent and fuse.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, Operation, Value
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    WriteRegister,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import Register, assigned_register

from .constants import materialize
from .gen import instructions as i
from .gen import registers as r
from .operands import ImmediateOperand, LogicalImmediateOperand, PageOperand

MOVaddr = mioperation_name(
    "MOVaddr",
    None,
    i.ADRPProperties,
    (),
    namespace="aarch64",
    OP_label=PageOperand("label"),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)


@dataclass(slots=True, unsafe_hash=True)
class MoveImmediateProperties(MIOperationProperties):
    imm: int


MOVi32imm = mioperation_name(
    "MOVi32imm",
    None,
    MoveImmediateProperties,
    (),
    namespace="aarch64",
    OP_imm=ImmediateOperand("imm", 32),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR32),
)
MOVi64imm = mioperation_name(
    "MOVi64imm",
    None,
    MoveImmediateProperties,
    (),
    namespace="aarch64",
    OP_imm=ImmediateOperand("imm", 64),
    RES_Rd=WriteRegister("Rd", 0, r.CLS_GPR64),
)
MOVimm = (MOVi32imm, MOVi64imm)


def move_immediate_length(op: Operation) -> int:
    """The number of instructions a MOVi32imm or MOVi64imm expands to."""
    width = 32 if op.name is MOVi32imm else 64
    return len(materialize(op.props(MoveImmediateProperties).imm, width))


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
            elif op.name in MOVimm:
                expanded.extend(_expand_immediate(function, block, op))
                continue
            expanded.append(op)
        block.operations[:] = expanded


def _expand_immediate(
    function: MIFunction, block: Block, op: Operation
) -> list[Operation]:
    """The instructions of a MOVi32imm or MOVi64imm, the last of them the
    original operation with its result."""
    reg = assigned_register(op.results[0])
    assert reg is not None
    width = 32 if op.name is MOVi32imm else 64
    sub = r.AArch64SubReg.sub_32 if width == 32 else None
    zero = next(
        arg for arg in function.entry().arguments if assigned_register(arg) is r.R_XZR
    )
    moves = materialize(op.props(MoveImmediateProperties).imm, width)
    out: list[Operation] = []
    previous: Value | None = None
    for k, move in enumerate(moves):
        name = move.opcode
        if name in (i.I_ORRXrs, i.I_EORXrs, i.I_EONXrs):
            props = name.properties_type(shift=move.shift)
        elif isinstance(name.OP_imm, LogicalImmediateOperand):
            props = name.properties_type(imm=move.imm)
        else:
            props = name.properties_type(imm=move.imm, shift=move.shift)
        last = k == len(moves) - 1
        step = op if last else Operation(name, block, props)
        rd = name.RES_Rd
        assert isinstance(rd, WriteRegister)
        if last:
            step.name = name
            step.properties = props
        _read_registers(step, name, reg, sub, previous, zero)
        if not last:
            previous = step.add_result(
                FixedRegisterResult(reg, sub, tied_to=rd.tied_to)
            )
        out.append(step)
    return out


def _read_registers(
    op: Operation,
    name: MIOperationName,
    reg: Register,
    sub: r.AArch64SubReg | None,
    previous: Value | None,
    zero: Value,
) -> None:
    """The previous instruction's result for each register input, the zero
    register for the first one."""
    for spec in name.operands_results:
        if not isinstance(spec, ReadRegister):
            continue
        if previous is None:
            add_mi_operand(op, FixedRegisterOperand(r.R_XZR, sub), zero)
        else:
            add_mi_operand(op, FixedRegisterOperand(reg, sub), previous)
