from __future__ import annotations

from isel.cconv import CallingConvention
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import typ_void as llvm_typ_void
from target.registers import Register

from .registers import (
    R_R8,
    R_R9,
    R_R12,
    R_R13,
    R_R14,
    R_R15,
    R_RAX,
    R_RBP,
    R_RBX,
    R_RCX,
    R_RDI,
    R_RDX,
    R_RSI,
    R_RSP,
)

GR_CALLEE_SAVED = (R_RBX, R_RBP, R_RSP, R_R12, R_R13, R_R14, R_R15)

GR_PARAMETER_REGS = (R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9)
GR_RETURN_REGS = (R_RAX, R_RDX)


def decide_calling_conv(
    llvm_function_type: LLVMFunctionType, add_callee_saves: bool = True
) -> CallingConvention:
    callee_saved_registers: tuple[Register, ...] = ()  # TODO: Enable
    callee_saves: list[Register] = []
    if add_callee_saves:
        callee_saves.extend(callee_saved_registers)

    num_gr_parameter_regs = len(GR_PARAMETER_REGS)
    gr_parameter_index = 0
    llvm_parameter_types = llvm_function_type.parameter_types
    arguments: list[Register] = []
    for llvm_parameter_type in llvm_parameter_types:
        if isinstance(llvm_parameter_type, LLVMIntegerType):
            if llvm_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
            assert gr_parameter_index < num_gr_parameter_regs
            register = GR_PARAMETER_REGS[gr_parameter_index]
            gr_parameter_index += 1
            arguments.append(register)
        elif isinstance(llvm_parameter_type, LLVMPointerType):
            assert gr_parameter_index < num_gr_parameter_regs
            register = GR_PARAMETER_REGS[gr_parameter_index]
            gr_parameter_index += 1
            arguments.append(register)
        else:
            raise Exception("TODO")

    llvm_return_type = llvm_function_type.return_type
    return_values: list[Register] = []
    if llvm_return_type is llvm_typ_void:
        pass
    elif isinstance(llvm_return_type, LLVMIntegerType):
        if llvm_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        return_values.append(GR_RETURN_REGS[0])
    elif isinstance(llvm_return_type, LLVMPointerType):
        return_values.append(GR_RETURN_REGS[0])
    else:
        raise Exception("TODO: unhandle return type")

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )
