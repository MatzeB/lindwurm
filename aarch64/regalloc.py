"""Integer register allocation for scheduled leaves without stack slots."""

from __future__ import annotations

from typing import Never

from ir.ir import Operation, Value
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction, operation_function
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
)
from mir.registers import RegisterClass, assigned_register
from passes.refusal import RefusedInputError
from regalloc.check import Move, ValueFlowHooks, check_value_flow, snapshot_value_flow
from regalloc.context import NoRegisterError, RegAllocContext
from regalloc.liveness import compute_liveness
from regalloc.regalloc import allocate_registers

from .gen import instructions as i
from .gen import registers as r
from .policy import RESERVED


def _copy_class(value: Value) -> RegisterClass | None:
    typ = value.type
    if isinstance(typ, RegisterClassResult):
        return typ.register_class
    if isinstance(typ, FixedRegisterResult):
        for cls in (r.CLS_GPR32, r.CLS_GPR64):
            if typ.register in cls:
                return cls
    return None


def _copy(before: Operation, value: Value, cls: RegisterClass | None) -> Value:
    cls = cls or _copy_class(value)
    if cls is r.CLS_GPR32sp:
        cls = r.CLS_GPR32
    elif cls is r.CLS_GPR64sp:
        cls = r.CLS_GPR64
    function = operation_function(before)
    assert function is not None
    zero = next(
        (
            arg
            for arg in function.entry().arguments
            if assigned_register(arg) is r.R_XZR
        ),
        None,
    )
    if cls is None or cls not in (r.CLS_GPR32, r.CLS_GPR64) or zero is None:
        raise RefusedInputError(
            f"@{function.name}: AArch64 copy requires a GPR and incoming XZR"
        )
    typ = value.type
    sub = (
        typ.subregister_index
        if isinstance(typ, (FixedRegisterResult, RegisterClassResult))
        else None
    )
    narrow = cls is r.CLS_GPR32 or sub is r.AArch64SubReg.sub_32
    opcode = i.I_ORRWrs if narrow else i.I_ORRXrs
    op = Operation(opcode, before.block, opcode.properties_type(shift=0))
    add_mi_operand(
        op,
        FixedRegisterOperand(r.R_XZR, r.AArch64SubReg.sub_32 if narrow else None),
        zero,
    )
    read = RegisterClassOperand(cls)
    read.subregister_index = sub
    add_mi_operand(op, read, value)
    before.block.operations.insert(before.block.operations.index(before), op)
    result = RegisterClassResult(cls)
    result.subregister_index = sub
    return op.add_result(result)


def _transfer(op: Operation) -> Move | None:
    if (
        op.name in (i.I_ORRWrs, i.I_ORRXrs)
        and op.props(
            i.ORRWrsProperties if op.name is i.I_ORRWrs else i.ORRXrsProperties
        ).shift
        == 0
        and assigned_register(op.operands[0].value) is r.R_XZR
    ):
        return Move(((1, 0),))
    return None


VALUE_FLOW = ValueFlowHooks(classify=_transfer)


class _SpillRequiredError(Exception):
    pass


def _no_spill(*_args: object) -> Never:
    raise _SpillRequiredError


def aarch64_allocate_registers(function: MIFunction, *, check: bool = False) -> None:
    snapshot = snapshot_value_flow(function, VALUE_FLOW) if check else None
    units = 0
    for reg in RESERVED:
        units |= reg.register_units
    modeled = {r.R_SP, r.R_XZR, r.R_FP, r.R_LR}
    ctx = RegAllocContext(
        liveness=compute_liveness(modeled, function),
        unallocatable_units=units,
        unallocatable_modeled=modeled,
        make_copy=_copy,
        copy_register_class=_copy_class,
        classify=_transfer,
        can_commute=lambda _: (),
        make_spill_slot=_no_spill,
        spill=_no_spill,
        reload=_no_spill,
        rematerialize=_no_spill,
    )
    try:
        allocate_registers(ctx, function)
    except NoRegisterError as error:
        raise RefusedInputError(
            f"@{function.name}: {error.operation.name.name}: {error}"
        ) from None
    except _SpillRequiredError:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 spill"
        ) from None
    function.add_property(REGISTERS_ASSIGNED)
    if snapshot is not None and (
        errors := check_value_flow(function, snapshot, VALUE_FLOW)
    ):
        raise ValueError(f"@{function.name}: value flow check failed: {errors}")
