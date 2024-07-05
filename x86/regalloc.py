from __future__ import annotations

from ir.mifunction import MIFunction
from ir.mioperation import (
    FixedRegisterConstraint,
    MIOperation,
    MIOperationProperties,
    RegisterClassConstraint,
)
from ir.mlir import Value
from regalloc.liveness import compute_liveness
from regalloc.regalloc import RegAllocContext, allocate_registers

from .instructions import I_MOV64rr
from .isel import add_regop, add_regres
from .registers import CLS_GR64, R_EIP, R_RSP, REGISTER_UNITS

RESERVED = (
    R_RSP,
    R_EIP,
)


def make_copy(before: MIOperation, value: Value) -> Value:
    block = before.block
    assert block is not None
    type = value.type
    assert isinstance(type, (FixedRegisterConstraint, RegisterClassConstraint))
    register = type.register
    assert register is not None
    register_unit_mask = register.register_unit_mask
    # TODO: other register classes
    assert (
        register_unit_mask & CLS_GR64.register_unit_mask
    ) == register_unit_mask
    properties = MIOperationProperties()
    operation = MIOperation(name=I_MOV64rr, block=block, properties=properties)
    add_regop(operation, I_MOV64rr.OP_src, value)
    result = add_regres(operation, I_MOV64rr.RES_dst)

    index = block.operations.index(before)
    assert index >= 0
    block.operations.insert(index, operation)

    return result


def x86_allocate_registers(function: MIFunction) -> None:
    reserved_mask = 0
    for register in RESERVED:
        reserved_mask |= register.register_unit_mask

    num_register_units = len(REGISTER_UNITS)
    all_mask = (1 << num_register_units) - 1

    allocatable_mask = all_mask & ~reserved_mask

    liveness = compute_liveness(function)
    ctx = RegAllocContext(
        liveness=liveness,
        allocatable_mask=allocatable_mask,
        make_copy=make_copy,
    )
    allocate_registers(ctx, function)
