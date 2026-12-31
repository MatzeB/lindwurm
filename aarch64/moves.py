"""Keep expensive constants whole for rematerialization until after allocation.

`MOVaddr` is a symbol's address (ADRP and ADD), `MOVi32imm` and
`MOVi64imm` an integer that takes two to four instructions (constants.py,
`materialize()`), as LLVM's pseudos of the same names, or one that reads
the zero register: the zero itself, an ORR of it, and a logical immediate,
which as instructions the allocator could not rebuild. Without inputs the
scheduler places one at its reader, and the allocator rebuilds it instead
of spilling it. `expand_aarch64_moves()` writes the instructions after
allocation, next to each other and all into the final register, so that
MOVZ and MOVK stay adjacent and fuse. It also drops a Q register copy
that selection wrote and allocation left in its source's register.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation, replace_uses_with
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    MIOperationProperties,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import RegisterClass, assigned_register

from .constants import Move, materialize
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
        for op in list(block.operations):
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
            elif _same_register_copy(op):
                # A copy selection wrote (inline asm's x into V0 to V15)
                # that allocation left in its source's register.
                replace_uses_with(op.results[0], op.operands[0].value)
                invalidate_operation(op)
                continue
            expanded.append(op)
        block.operations[:] = expanded


def _same_register_copy(op: Operation) -> bool:
    if op.name is not i.I_ORRv16i8:
        return False
    source, other = (operand.value for operand in op.operands)
    return source is other and assigned_register(op.results[0]) is assigned_register(
        source
    )


def _expand_immediate(
    function: MIFunction, block: Block, op: Operation
) -> list[Operation]:
    """The instructions of a MOVi32imm or MOVi64imm, the last of them the
    original operation with its result. Each is built as selection builds
    it, with its declared classes and tie, and holds the register allocation
    gave the pseudo, as an allocated instruction does."""
    reg = assigned_register(op.results[0])
    assert reg is not None
    width = 32 if op.name is MOVi32imm else 64
    zero = next(
        arg for arg in function.entry().arguments if assigned_register(arg) is r.R_XZR
    )
    imm = op.props(MoveImmediateProperties).imm
    # The zero is an ORR of the zero register, as LLVM writes it.
    moves = (
        (Move(i.I_ORRWrs if width == 32 else i.I_ORRXrs, 0),)
        if not imm
        else materialize(imm, width)
    )
    out: list[Operation] = []
    previous: Value | None = None
    for k, move in enumerate(moves):
        name = move.opcode
        if name in (i.I_ORRWrs, i.I_ORRXrs, i.I_EORXrs, i.I_EONXrs):
            props = name.properties_type(shift=move.shift)
        elif isinstance(name.OP_imm, LogicalImmediateOperand):
            props = name.properties_type(imm=move.imm)
        else:
            props = name.properties_type(imm=move.imm, shift=move.shift)
        rd = name.RES_Rd
        assert isinstance(rd, WriteRegister)
        assert isinstance(rd.constraint, RegisterClass)
        last = k == len(moves) - 1
        if last:
            step = op
            step.name = name
            step.properties = props
            result_type = step.results[0].type
            assert isinstance(result_type, RegisterClassResult)
            result_type.tied_to = rd.tied_to
        else:
            step = Operation(name, block, props)
        _read_registers(step, name, rd, previous, zero)
        if not last:
            result_type = RegisterClassResult(_container(rd.constraint), rd.tied_to)
            if rd.constraint.size_bits == 32:
                result_type.subregister_index = r.AArch64SubReg.sub_32
            result_type._register = reg
            previous = step.add_result(result_type)
        out.append(step)
    return out


def _container(cls: RegisterClass) -> RegisterClass:
    """The class allocation takes a register of: the X class for a W one."""
    if cls is r.CLS_GPR32:
        return r.CLS_GPR64
    if cls is r.CLS_GPR32sp:
        return r.CLS_GPR64sp
    return cls


def _read_registers(
    op: Operation,
    name: MIOperationName,
    rd: WriteRegister,
    previous: Value | None,
    zero: Value,
) -> None:
    """The previous instruction's result for each register input, tied as
    declared, the zero register for the first instruction's."""
    for spec in name.operands_results:
        if not isinstance(spec, ReadRegister):
            continue
        cls = spec.constraint
        assert isinstance(cls, RegisterClass)
        sub = r.AArch64SubReg.sub_32 if cls.size_bits == 32 else None
        if previous is None:
            add_mi_operand(op, FixedRegisterOperand(r.R_XZR, sub), zero)
            continue
        constraint = RegisterClassOperand(_container(cls))
        constraint.subregister_index = sub
        if rd.tied_to == spec.operand_index:
            constraint.tied_to = rd.result_index
        add_mi_operand(op, constraint, previous)
