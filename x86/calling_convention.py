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
from llvm_ir.types import typ_double, typ_float, typ_x86_fp80
from llvm_ir.types import typ_void as llvm_typ_void
from mir.registers import Register, RegisterUnits

from .gen.registers import (
    CLS_GR64,
    CLS_RST,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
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
    R_ST0,
    R_ST1,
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
    | CLS_VR128X.register_units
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


def _wide_vector(typ: LLVMType, vector_bits: int) -> bool:
    """A vector of 17 to 32 bytes, of the element types of `_sse_vector()`:
    one YMM register, as CC_X86_64_C passes and RetCC_X86_64_C returns it
    where the function has AVX (`vector_bits` 256). Without AVX, LLVM
    splits it into XMM halves, and a wider vector into the registers it
    fills, which the boundary does not take apart yet: rejected, as is any
    wider vector."""
    if (
        not isinstance(typ, LLVMVectorType)
        or typ.scalable
        or _sse_vector(typ)
        or not (
            typ.element_type in (typ_float, typ_double)
            or (
                isinstance(typ.element_type, LLVMIntegerType)
                and typ.element_type.bits in (8, 16, 32, 64)
            )
        )
    ):
        return False
    element = typ.element_type
    bits = (
        element.bits
        if isinstance(element, LLVMIntegerType)
        else 32
        if element is typ_float
        else 64
    ) * typ.num_elements
    if bits > 256:
        raise ValueError(
            f"Unsupported vector argument or result {typ}: wider than a YMM "
            "register (TODO.md, Calling-convention boundaries)"
        )
    if vector_bits < 256:
        raise ValueError(
            f"Unsupported vector argument or result {typ} without AVX: LLVM "
            "passes it in XMM halves (TODO.md, Calling-convention boundaries)"
        )
    return True


def aggregate_members(typ: LLVMType) -> tuple[LLVMType, ...]:
    """The scalars a struct or array argument or result passes as, one after
    the other, as LLVM splits a first-class aggregate into its members
    before CC_X86_64_C assigns each of them; anything else is itself. Only
    one level: a member that is an aggregate itself is not supported. An
    integer wider than 128 bits passes as the i64 parts of its store size,
    as LLVM splits it before assigning each part like an i64."""
    if isinstance(typ, LLVMIntegerType) and typ.bits > 128:
        return (LLVMIntegerType(64),) * -(-typ.bits // 64)
    if isinstance(typ, LLVMStructType):
        members: tuple[LLVMType, ...] = typ.contained_types
    elif isinstance(typ, LLVMArrayType):
        members = (typ.element_type,) * typ.num_elements
    else:
        return (typ,)
    if any(
        isinstance(m, (LLVMStructType, LLVMArrayType))
        or (isinstance(m, LLVMIntegerType) and m.bits > 64)
        for m in members
    ):
        raise ValueError(f"Unsupported aggregate argument or result: {typ}")
    return members


GR_PARAMETER_REGS = (R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9)
FP_PARAMETER_REGS = CLS_VR128.members[:8]
GR_RETURN_REGS = (R_RAX, R_RDX, R_RCX)
FP_RETURN_REGS = CLS_VR128.members[:2]
# The YMM registers around FP_PARAMETER_REGS, for vectors of 256 bits.
YMM_PARAMETER_REGS = CLS_VR256.members[:8]


@dataclass(slots=True, frozen=True)
class ByvalArgument:
    """Byval size, destination ABI alignment and the source's promise.

    The ABI raises the destination alignment to at least eight; that does
    not strengthen an explicit smaller alignment of the source pointer.
    """

    size: int
    align: int
    source_alignment: int = 1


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
        result.append(
            ByvalArgument(max(layout.alloc_size(typ), 1), max(align, 8), align)
        )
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


def _return_registers(
    return_types: Sequence[LLVMType], vector_bits: int = 128
) -> list[Register] | None:
    """The registers of RetCC_X86_64_C for the members of a result, or None
    when they do not fit and the result goes to memory instead: more than
    three integer registers' worth, or more than four floating-point members.
    Extended results and a third/fourth float or double use ST0/ST1.
    Explicit bridges drain or populate the x87 stack at those boundaries.
    A vector of 256 bits returns in YMM0, with AVX."""
    if len(return_types) == 1 and _wide_vector(return_types[0], vector_bits):
        return [YMM_PARAMETER_REGS[0]]
    floating = sum(
        typ in (typ_float, typ_double) or _sse_vector(typ) for typ in return_types
    )
    extended = sum(typ is typ_x86_fp80 for typ in return_types)
    integer = sum(
        2 if isinstance(typ, LLVMIntegerType) and 64 < typ.bits <= 128 else 1
        for typ in return_types
        if typ is not typ_x86_fp80
        and not (typ in (typ_float, typ_double) or _sse_vector(typ))
    )
    if integer > len(GR_RETURN_REGS) or max(0, floating - 2) + extended > 2:
        return None
    return_values: list[Register] = []
    gr_return_index = 0
    fp_return_index = 0
    x87_return_index = 0
    for return_type in return_types:
        if return_type is typ_x86_fp80 or (
            return_type in (typ_float, typ_double)
            and fp_return_index >= len(FP_RETURN_REGS)
        ):
            return_values.append((R_ST0, R_ST1)[x87_return_index])
            x87_return_index += 1
            continue
        if return_type in (typ_float, typ_double) or _sse_vector(return_type):
            if fp_return_index >= len(FP_RETURN_REGS):
                return None
            return_values.append(FP_RETURN_REGS[fp_return_index])
            fp_return_index += 1
            continue
        if isinstance(return_type, LLVMIntegerType):
            if 64 < return_type.bits <= 128:
                if gr_return_index + 2 > len(GR_RETURN_REGS):
                    return None
                return_values.extend(
                    GR_RETURN_REGS[gr_return_index : gr_return_index + 2]
                )
                gr_return_index += 2
                continue
        elif not isinstance(return_type, LLVMPointerType):
            raise Exception(f"TODO: return type {return_type}")
        if gr_return_index >= len(GR_RETURN_REGS):
            return None
        return_values.append(GR_RETURN_REGS[gr_return_index])
        gr_return_index += 1
    return return_values


def decide_calling_conv(
    llvm_function_type: LLVMFunctionType,
    for_call: bool,
    argument_types: Sequence[LLVMType] | None = None,
    byval: Sequence[ByvalArgument | None] = (),
    *,
    returns_sret: bool = False,
    vector_bits: int = 128,
) -> CallingConvention:
    """Register and stack locations used to pass arguments and return values.

    `argument_types` overrides the declared parameter types and has to be
    supplied at a call to a variadic function, whose function type does not
    describe the variadic part. `byval` gives the memory the arguments pass
    whole, `memory_arguments()`: their pointer takes no register, and the
    caller copies the memory to the stack block of the location. A function
    defined with an `sret` argument, `returns_sret`, returns that pointer in
    RAX. `vector_bits` is the widest vector register of the function's
    features, as LLVM classifies by the caller's or callee's own features,
    whatever the other side has: 256 with AVX, where a vector of 256 bits
    passes in a YMM register, taking the floating-point register in turn.
    A vector of up to 16 bytes past the eighth register goes on the stack,
    in a 16-byte slot of its own alignment; one of 32 bytes would need a
    32-byte aligned area and is rejected.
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

    llvm_return_type = llvm_function_type.return_type
    if isinstance(llvm_return_type, (LLVMStructType, LLVMArrayType)) or (
        isinstance(llvm_return_type, LLVMIntegerType) and llvm_return_type.bits > 128
    ):
        # A struct or array of scalars returns member by member, as LLVM's
        # RetCC_X86_64_C does: integers and pointers in RAX, RDX and RCX,
        # float and double in XMM0 and XMM1. C's `_Complex double` is one.
        return_types: Sequence[LLVMType] = aggregate_members(llvm_return_type)
    elif llvm_return_type is llvm_typ_void:
        return_types = ()
    else:
        return_types = (llvm_return_type,)
    registers = _return_registers(return_types, vector_bits)
    # Ordinary ST live ranges never cross calls: explicit bridges populate
    # returns or drain call results. Only result-bearing calls expose the
    # x87 bank in MIR, including its unused physical stack registers.
    if (
        for_call
        and registers is not None
        and any(reg in (R_ST0, R_ST1) for reg in registers)
    ):
        clobbers |= CLS_RST.register_units
    return_pointer = registers is None
    if registers is None:
        # Too many members for the registers: LLVM demotes the result to an
        # sret argument in front of the others, which the callee returns in
        # RAX (CanLowerReturn, insertSRetIncomingArgument).
        arguments.append(GR_PARAMETER_REGS[0])
        argument_locations.append(GR_PARAMETER_REGS[0])
        gr_parameter_index = 1
        return_values = [R_RAX]
    else:
        return_values = registers
        if returns_sret and llvm_return_type is llvm_typ_void:
            return_values.append(R_RAX)
    for index, parameter_type in enumerate(llvm_parameter_types):
        memory = byval[index] if index < len(byval) else None
        if memory is not None:
            stack_offset = -(-stack_offset // memory.align) * memory.align
            argument_locations.append(
                StackBlock(stack_offset, memory.size, memory.align)
            )
            # The next argument's 8-byte slot comes after it.
            stack_offset = (stack_offset + memory.size + 7) & -8
            continue
        for llvm_parameter_type in aggregate_members(parameter_type):
            if llvm_parameter_type is typ_x86_fp80:
                stack_offset = (stack_offset + 15) & -16
                argument_locations.append(StackBlock(stack_offset, 16, 16))
                stack_offset += 16
                continue
            wide = _wide_vector(llvm_parameter_type, vector_bits)
            if wide or _sse_vector(llvm_parameter_type):
                if fp_parameter_index >= len(FP_PARAMETER_REGS):
                    if wide:
                        raise ValueError(
                            "Unsupported vector argument of 32 bytes on the stack: "
                            "it needs a 32-byte aligned area"
                        )
                    stack_offset = (stack_offset + 15) & -16
                    argument_locations.append(StackBlock(stack_offset, 16, 16))
                    stack_offset += 16
                    continue
                register = (YMM_PARAMETER_REGS if wide else FP_PARAMETER_REGS)[
                    fp_parameter_index
                ]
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
                if 64 < llvm_parameter_type.bits < 128:
                    # Nonstandard widths legalize as independent i64 pieces;
                    # unlike i128, they may straddle registers and the stack.
                    for _ in range(2):
                        if gr_parameter_index < num_gr_parameter_regs:
                            register = GR_PARAMETER_REGS[gr_parameter_index]
                            arguments.append(register)
                            argument_locations.append(register)
                            gr_parameter_index += 1
                        else:
                            argument_locations.append(stack_offset)
                            stack_offset += 8
                    continue
            elif isinstance(llvm_parameter_type, LLVMPointerType):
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

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
        clobbers=clobbers,
        argument_locations=argument_locations,
        return_pointer=return_pointer,
    )
