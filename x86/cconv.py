from __future__ import annotations

from ir.types import FunctionType, IntegerType, PointerType, typ_void
from isel.cconv import CalleeSavedConstraints, CallingConvention
from isel.machine_context import MachineContext
from isel.mioperation import FixedRegisterConstraint
from target.registers import Register

from .registers import (
    R_R8,
    R_R9,
    R_RAX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
)


def decide_calling_conv(
    ctx: MachineContext, ir_function_type: FunctionType
) -> CallingConvention:
    callee_saved_registers: tuple[Register, ...] = ()
    # callee_saved_registers = (
    #    R_RBX,
    #    R_RBP,
    #    R_RSP,
    #    R_R12,
    #    R_R13,
    #    R_R14,
    #    R_R15,
    # )
    callee_saves: list[CalleeSavedConstraints] = []
    for register in callee_saved_registers:
        constraint = ctx.fixed_register_constraint(register)
        callee_saves.append(
            CalleeSavedConstraints(entry=constraint, exit=constraint)
        )

    unused_int_arg_regs = [R_R9, R_R8, R_RCX, R_RDX, R_RSI, R_RDI]

    ir_parameter_types = ir_function_type.parameter_types
    arguments: list[FixedRegisterConstraint] = []
    for ir_parameter_type in ir_parameter_types:
        if isinstance(ir_parameter_type, IntegerType):
            if ir_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
        elif isinstance(ir_parameter_type, PointerType):
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
        else:
            raise Exception("TODO")
        constraint = ctx.fixed_register_constraint(register)
        arguments.append(constraint)

    ir_return_type = ir_function_type.return_type
    return_values: list[FixedRegisterConstraint] = []
    return_register: Register | None
    if ir_return_type is typ_void:
        return_register = None
    elif isinstance(ir_return_type, IntegerType):
        if ir_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        return_register = R_RAX
    elif isinstance(ir_return_type, PointerType):
        return_register = R_RAX
    else:
        raise Exception("TODO: unhandle return type")

    if return_register is not None:
        constraint = ctx.fixed_register_constraint(return_register)
        return_values.append(constraint)

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )
