from __future__ import annotations

from ir.types import FunctionType, IntegerType, PointerType
from isel.cconv import CalleeSaved, CallingConvention
from isel.graph import ISelBlockIn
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


def decide_calling_conv(ir_function_type: FunctionType) -> CallingConvention:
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
    callee_saves: list[CalleeSaved] = []
    for register in callee_saved_registers:
        entry_arg = ISelBlockIn(out_constraints=(register,))
        exit_arg = ISelBlockIn(out_constraints=(register,))
        callee_saves.append(CalleeSaved(entry_arg=entry_arg, exit_arg=exit_arg))

    unused_int_arg_regs = [R_R9, R_R8, R_RCX, R_RDX, R_RSI, R_RDI]

    ir_parameter_types = ir_function_type.parameter_types
    arguments: list[ISelBlockIn] = []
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
        argument = ISelBlockIn(out_constraints=(register,))
        arguments.append(argument)

    ir_return_type = ir_function_type.return_type
    return_values: list[ISelBlockIn] = []
    if isinstance(ir_return_type, IntegerType):
        if ir_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        register = R_RAX
    elif isinstance(ir_return_type, PointerType):
        register = R_RAX
    else:
        raise Exception("TODO: unhandle return type")
    argument = ISelBlockIn(out_constraints=(register,))
    return_values.append(argument)

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )
