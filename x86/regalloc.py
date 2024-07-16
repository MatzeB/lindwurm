from __future__ import annotations

from ir.mifunction import REGISTERS_ASSIGNED, MIFunction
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
from .isel import add_reg_op, add_reg_res
from .registers import CLS_GR64, R_EIP, R_RSP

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
    register_units = register.register_units
    # TODO: other register classes
    assert (register_units & CLS_GR64.register_units) == register_units
    properties = MIOperationProperties()
    operation = MIOperation(name=I_MOV64rr, block=block, properties=properties)
    add_reg_op(operation, I_MOV64rr.OP_src, value)
    result = add_reg_res(operation, I_MOV64rr.RES_dst)

    index = block.operations.index(before)
    assert index >= 0
    block.operations.insert(index, operation)

    return result


def x86_allocate_registers(function: MIFunction) -> None:
    unallocatable_units = 0
    for register in RESERVED:
        unallocatable_units |= register.register_units

    liveness = compute_liveness(function)
    ctx = RegAllocContext(
        liveness=liveness,
        unallocatable_units=unallocatable_units,
        make_copy=make_copy,
    )
    allocate_registers(ctx, function)
    function.add_property(REGISTERS_ASSIGNED)
