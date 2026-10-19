from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass

from isel.calling_convention import CallingConvention, StackBlock
from llvm_ir.attributes import Attribute
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import ArrayType as LLVMArrayType
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import StructType as LLVMStructType
from llvm_ir.types import Type as LLVMType
from llvm_ir.types import VectorType as LLVMVectorType
from llvm_ir.types import typ_double, typ_float
from llvm_ir.types import typ_void as llvm_typ_void
from mir.register import Register, RegisterUnits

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


def _sse_vector(typ: LLVMType) -> bool:
    """A vector of up to 16 bytes, of floats, doubles or integers of whole
    bytes: SysV's SSE class, one XMM register, as LLVM's CC_X86_64_C passes
    and RetCC_X86_64_C returns it."""
    if not isinstance(typ, LLVMVectorType) or typ.scalable:
        return False
    element = typ.element_type
    if element is typ_float or element is typ_double:
        bits = 32 if element is typ_float else 64
    elif isinstance(element, LLVMIntegerType) and element.bits in (8, 16, 32, 64):
        bits = element.bits
    else:
        return False
    return bits * typ.num_elements <= 128


GR_PARAMETER_REGS = (R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9)
FP_PARAMETER_REGS = CLS_VR128.members[:8]
GR_RETURN_REGS = (R_RAX, R_RDX, R_RCX)
FP_RETURN_REGS = CLS_VR128.members[:2]


@dataclass(slots=True, frozen=True)
class ByvalArgument:
    """The size and alignment of the memory a `byval` argument passes."""

    size: int
    align: int


def memory_arguments(
    attributes: Sequence[tuple[Attribute, ...]], layout: DataLayout
) -> tuple[ByvalArgument | None, ...]:
    """What each argument with these attributes passes in memory: the
    `byval` type's allocation size, at least 8 bytes aligned as LLVM's
    CC_X86_64_C (`CCPassByVal<8, 8>`) places it, or more as its `align`
    attribute, else the type's ABI alignment, asks."""
    result: list[ByvalArgument | None] = []
    for group in attributes:
        byval = next((a for a in group if not a.is_string and a.name == "byval"), None)
        if byval is None:
            result.append(None)
            continue
        typ = byval.argument
        if not isinstance(typ, LLVMType):
            raise ValueError("byval without a type")
        align = next(
            (a.argument for a in group if not a.is_string and a.name == "align"),
            None,
        )
        if not isinstance(align, int):
            align = layout.abi_alignment(typ)
        result.append(ByvalArgument(max(layout.alloc_size(typ), 1), max(align, 8)))
    return tuple(result)


def sret_index(attributes: Sequence[tuple[Attribute, ...]]) -> int | None:
    """The argument carrying the `sret` pointer, which SysV returns in RAX."""
    return next(
        (
            index
            for index, group in enumerate(attributes)
            if any(not a.is_string and a.name == "sret" for a in group)
        ),
        None,
    )


def decide_calling_conv(
    llvm_function_type: LLVMFunctionType,
    for_call: bool,
    argument_types: Sequence[LLVMType] | None = None,
    byval: Sequence[ByvalArgument | None] = (),
    *,
    returns_sret: bool = False,
) -> CallingConvention:
    """Register and stack locations used to pass arguments and return values.

    `argument_types` overrides the declared parameter types and has to be
    supplied at a call to a variadic function, whose function type does not
    describe the variadic part. `byval` gives the memory the arguments pass
    whole, `memory_arguments()`: their pointer takes no register, and the
    caller copies the memory to the stack block of the location. A function
    defined with an `sret` argument, `returns_sret`, returns that pointer in
    RAX.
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
    argument_locations: list[Register | int | StackBlock] = []
    stack_offset = 0
    for index, llvm_parameter_type in enumerate(llvm_parameter_types):
        memory = byval[index] if index < len(byval) else None
        if memory is not None:
            stack_offset = -(-stack_offset // memory.align) * memory.align
            argument_locations.append(
                StackBlock(stack_offset, memory.size, memory.align)
            )
            # The next argument's 8-byte slot comes after it.
            stack_offset = (stack_offset + memory.size + 7) & -8
            continue
        if _sse_vector(llvm_parameter_type):
            if fp_parameter_index >= len(FP_PARAMETER_REGS):
                raise Exception("TODO: vector arguments on the stack")
            register = FP_PARAMETER_REGS[fp_parameter_index]
            arguments.append(register)
            argument_locations.append(register)
            fp_parameter_index += 1
            continue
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
            if llvm_parameter_type.bits == 128:
                # CC_X86_64_I128: the pair is wholly in registers or wholly
                # on a 16-byte-aligned stack slot. Keep a leftover register
                # available for a later scalar argument.
                if gr_parameter_index + 2 <= num_gr_parameter_regs:
                    pair = GR_PARAMETER_REGS[
                        gr_parameter_index : gr_parameter_index + 2
                    ]
                    arguments.extend(pair)
                    argument_locations.extend(pair)
                    gr_parameter_index += 2
                else:
                    stack_offset = (stack_offset + 15) & -16
                    argument_locations.extend((stack_offset, stack_offset + 8))
                    stack_offset += 16
                continue
            if llvm_parameter_type.bits > 64:
                raise ValueError("Integer arguments wider than 64 bits require i128")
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
    if returns_sret and llvm_return_type is llvm_typ_void:
        return_values.append(R_RAX)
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
        if return_type in (typ_float, typ_double) or _sse_vector(return_type):
            if fp_return_index >= len(FP_RETURN_REGS):
                raise Exception("TODO: return in memory")
            return_values.append(FP_RETURN_REGS[fp_return_index])
            fp_return_index += 1
            continue
        if isinstance(return_type, LLVMIntegerType):
            if return_type.bits == 128:
                if gr_return_index + 2 > len(GR_RETURN_REGS):
                    raise ValueError("TODO: return in memory")
                return_values.extend(
                    GR_RETURN_REGS[gr_return_index : gr_return_index + 2]
                )
                gr_return_index += 2
                continue
            if return_type.bits > 64:
                raise ValueError("Integer returns wider than 64 bits require i128")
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
