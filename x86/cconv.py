from __future__ import annotations

from ir.types import FunctionType, IntegerType, PointerType
from isel.cconv import CallingConvention, make_func_inout_arg
from isel.graph import ISelArgument
from target.registers import Register

from .registers import (
    CLS_GR64,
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
    callee_saved_in: list[ISelArgument] = []
    callee_saved_out: list[ISelArgument] = []
    for register in callee_saved_registers:
        callee_saved_in.append(make_func_inout_arg(CLS_GR64, register))
        callee_saved_out.append(make_func_inout_arg(CLS_GR64, register))

    unused_int_arg_regs = [R_R9, R_R8, R_RCX, R_RDX, R_RSI, R_RDI]

    ir_parameter_types = ir_function_type.parameter_types
    arguments: list[ISelArgument] = []
    for ir_parameter_type in ir_parameter_types:
        if isinstance(ir_parameter_type, IntegerType):
            if ir_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
            arguments.append(make_func_inout_arg(CLS_GR64, register))
        elif isinstance(ir_parameter_type, PointerType):
            assert len(unused_int_arg_regs) > 0
            register = unused_int_arg_regs.pop()
            arguments.append(make_func_inout_arg(CLS_GR64, register))

    ir_return_type = ir_function_type.return_type
    return_values: list[ISelArgument] = []
    if isinstance(ir_return_type, IntegerType):
        if ir_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        return_values.append(make_func_inout_arg(CLS_GR64, R_RAX))
    elif isinstance(ir_return_type, PointerType):
        return_values.append(make_func_inout_arg(CLS_GR64, R_RAX))
    else:
        raise Exception("TODO: unhandle return type")

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saved_in=callee_saved_in,
        callee_saved_out=callee_saved_out,
    )
