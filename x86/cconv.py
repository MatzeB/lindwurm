from __future__ import annotations

from collections.abc import Sequence

from isel.cconv import CallingConvention
from llvm_ir.types import ArrayType as LLVMArrayType
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import StructType as LLVMStructType
from llvm_ir.types import Type as LLVMType
from llvm_ir.types import typ_double, typ_float
from llvm_ir.types import typ_void as llvm_typ_void
from target.registers import Register, RegisterUnits

from .gen.registers import (
    CLS_GR64,
    CLS_VR128,
    R_EFLAGS,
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

GR_CALLEE_SAVED = (
    R_RSP,
    R_RBX,
    R_RBP,
    R_R12,
    R_R13,
    R_R14,
    R_R15,
)
GR_CALLEE_SAVED_UNITS: RegisterUnits = 0
for register in GR_CALLEE_SAVED:
    GR_CALLEE_SAVED_UNITS |= register.register_units

# What a call of the C convention may change.
CALL_CLOBBERS: RegisterUnits = (
    (CLS_GR64.register_units & ~GR_CALLEE_SAVED_UNITS)
    | R_EFLAGS.register_units
    | CLS_VR128.register_units
)

GR_PARAMETER_REGS = (R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9)
FP_PARAMETER_REGS = CLS_VR128.members[:8]
GR_RETURN_REGS = (R_RAX, R_RDX, R_RCX)
FP_RETURN_REGS = CLS_VR128.members[:2]


def decide_calling_conv(
    llvm_function_type: LLVMFunctionType,
    for_call: bool,
    argument_types: Sequence[LLVMType] | None = None,
) -> CallingConvention:
    """Register and stack locations used to pass arguments and return values.

    `argument_types` overrides the declared parameter types and has to be
    supplied at a call to a variadic function, whose function type does not
    describe the variadic part.
    """
    callee_saves: list[Register] = []
    if for_call:
        clobbers = CALL_CLOBBERS
    else:
        callee_saves.extend(GR_CALLEE_SAVED)
        clobbers = 0

    num_gr_parameter_regs = len(GR_PARAMETER_REGS)
    gr_parameter_index = 0
    fp_parameter_index = 0
    if argument_types is None:
        llvm_parameter_types: Sequence[LLVMType] = tuple(
            llvm_function_type.parameter_types
        )
    else:
        llvm_parameter_types = argument_types
    arguments: list[Register] = []
    argument_locations: list[Register | int] = []
    stack_offset = 0
    for llvm_parameter_type in llvm_parameter_types:
        if llvm_parameter_type in (typ_float, typ_double):
            if fp_parameter_index < len(FP_PARAMETER_REGS):
                register = FP_PARAMETER_REGS[fp_parameter_index]
                arguments.append(register)
                argument_locations.append(register)
                fp_parameter_index += 1
            else:
                argument_locations.append(stack_offset)
                stack_offset += 8
            continue
        if isinstance(llvm_parameter_type, LLVMIntegerType):
            if llvm_parameter_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
        elif isinstance(llvm_parameter_type, (LLVMPointerType, LLVMArrayType)):
            pass
        else:
            raise Exception(f"TODO: arg type {llvm_parameter_type}")
        if gr_parameter_index < num_gr_parameter_regs:
            register = GR_PARAMETER_REGS[gr_parameter_index]
            arguments.append(register)
            argument_locations.append(register)
        else:
            argument_locations.append(stack_offset)
            stack_offset += 8
        gr_parameter_index += 1

    llvm_return_type = llvm_function_type.return_type
    return_values: list[Register] = []
    if isinstance(llvm_return_type, LLVMStructType):
        # A struct of scalars returns member by member, as LLVM's
        # RetCC_X86_64_C does: integers and pointers in RAX, RDX and RCX,
        # float and double in XMM0 and XMM1. C's `_Complex double` is one.
        # LLVM returns a larger struct through memory instead.
        return_types: Sequence[LLVMType] = llvm_return_type.contained_types
    elif llvm_return_type is llvm_typ_void:
        return_types = ()
    else:
        return_types = (llvm_return_type,)
    gr_return_index = 0
    fp_return_index = 0
    for return_type in return_types:
        if return_type in (typ_float, typ_double):
            if fp_return_index >= len(FP_RETURN_REGS):
                raise Exception("TODO: return in memory")
            return_values.append(FP_RETURN_REGS[fp_return_index])
            fp_return_index += 1
            continue
        if isinstance(return_type, LLVMIntegerType):
            if return_type.bits > 64:
                # TODO: split long return types?
                raise Exception("TODO: lower large int")
        elif not isinstance(return_type, LLVMPointerType):
            raise Exception(f"TODO: return type {return_type}")
        if gr_return_index >= len(GR_RETURN_REGS):
            raise Exception("TODO: return in memory")
        return_values.append(GR_RETURN_REGS[gr_return_index])
        gr_return_index += 1

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
        clobbers=clobbers,
        argument_locations=argument_locations,
    )
