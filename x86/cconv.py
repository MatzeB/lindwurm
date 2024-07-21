from __future__ import annotations

from ir.mioperation import FixedRegisterConstraint
from isel.cconv import CalleeSavedConstraints, CallingConvention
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
    callee_saved_registers: tuple[Register, ...] = ()
    callee_saves: list[CalleeSavedConstraints] = []
    if add_callee_saves:
        for register in callee_saved_registers:
            constraint = FixedRegisterConstraint(register)
            callee_saves.append(
                CalleeSavedConstraints(entry=constraint, exit=constraint)
            )

    gr_parameter_index = 0
    num_gr_parameter_regs = len(GR_PARAMETER_REGS)

    llvm_parameter_types = llvm_function_type.parameter_types
    arguments: list[FixedRegisterConstraint] = []
    for llvm_parameter_type in llvm_parameter_types:
        if isinstance(llvm_parameter_type, LLVMIntegerType):
            if llvm_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
            assert gr_parameter_index < num_gr_parameter_regs
            register = GR_PARAMETER_REGS[gr_parameter_index]
            gr_parameter_index += 1
        elif isinstance(llvm_parameter_type, LLVMPointerType):
            assert gr_parameter_index < num_gr_parameter_regs
            register = GR_PARAMETER_REGS[gr_parameter_index]
            gr_parameter_index += 1
        else:
            raise Exception("TODO")
        constraint = FixedRegisterConstraint(register)
        arguments.append(constraint)

    llvm_return_type = llvm_function_type.return_type
    return_values: list[FixedRegisterConstraint] = []
    return_register: Register | None
    if llvm_return_type is llvm_typ_void:
        return_register = None
    elif isinstance(llvm_return_type, LLVMIntegerType):
        if llvm_return_type.bits > 64:
            # TODO: split long return types?
            raise Exception("TODO: lower large int")
        return_register = GR_RETURN_REGS[0]
    elif isinstance(llvm_return_type, LLVMPointerType):
        return_register = GR_RETURN_REGS[0]
    else:
        raise Exception("TODO: unhandle return type")

    if return_register is not None:
        constraint = FixedRegisterConstraint(return_register)
        return_values.append(constraint)

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )
