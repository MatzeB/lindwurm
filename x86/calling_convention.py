from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass
from typing import cast

from isel.calling_convention import CallingConvention, StackBlock
from llvm_ir.attributes import Attribute
from llvm_ir.calling_convention import (
    CALLING_CONVENTION_NAMES,
    COLD,
    FAST,
    PRESERVE_ALL,
    PRESERVE_MOST,
    PRESERVE_NONE,
    X86_64_SYSV,
    C,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import ArrayType as LLVMArrayType
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import StructType as LLVMStructType
from llvm_ir.types import Type as LLVMType
from llvm_ir.types import VectorType as LLVMVectorType
from llvm_ir.types import (
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_x86_fp80,
)
from llvm_ir.types import typ_void as llvm_typ_void
from mir.registers import Register, RegisterUnits

from .gen.registers import (
    CLS_GR64,
    CLS_RST,
    CLS_VK64,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR512,
    R_EFLAGS,
    R_R8,
    R_R9,
    R_R10,
    R_R11,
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

# What a call of the C convention may change: the mask registers of
# AVX-512 too, which no convention preserves.
CALL_CLOBBERS: RegisterUnits = (
    (CLS_GR64.register_units & ~GR_CALLEE_SAVED_UNITS)
    | R_EFLAGS.register_units
    | CLS_VR128X.register_units
    | CLS_VK64.register_units
)

# preserve_none saves RBP alone (LLVM's CSR_64_NoneRegs): a call of it
# changes RBX and R12 to R15 too.
PRESERVE_NONE_CALLEE_SAVED = (R_RSP, R_RBP)
PRESERVE_NONE_CALL_CLOBBERS: RegisterUnits = CALL_CLOBBERS
for register in GR_CALLEE_SAVED:
    if register not in PRESERVE_NONE_CALLEE_SAVED:
        PRESERVE_NONE_CALL_CLOBBERS |= register.register_units

# The conventions that CC_X86_64 and RetCC_X86_64 assign as C and whose
# callees save C's registers: C, fastcc (which changes the ABI only under
# -tailcallopt) and x86_64_sysvcc.
_AS_C = frozenset((C, FAST, X86_64_SYSV))
# Assigned as C, but their callees save more than C's registers (coldcc
# CSR_64_MostRegs, preserve_most and preserve_all theirs): a call may take
# them for C, and keeps less in registers than it could; a definition
# would change registers its callers expect it to keep.
_AS_C_CALLS = frozenset((COLD, PRESERVE_MOST, PRESERVE_ALL))


def supported_convention(convention: int, *, for_call: bool) -> bool:
    """Whether `convention_rules()` knows the convention."""
    return (
        convention in _AS_C
        or (for_call and convention in _AS_C_CALLS)
        or convention == PRESERVE_NONE
    )


def convention_rules(convention: int, *, for_call: bool) -> int:
    """The convention whose rules `decide_calling_conv()` applies for an
    LLVM calling convention number: C or PRESERVE_NONE. A convention with
    other rules is refused."""
    if convention in _AS_C or (for_call and convention in _AS_C_CALLS):
        return C
    if convention == PRESERVE_NONE:
        return PRESERVE_NONE
    name = CALLING_CONVENTION_NAMES.get(convention, f"cc {convention}")
    raise ValueError(
        f"Unsupported calling convention {name}"
        + (" in a definition" if convention in _AS_C_CALLS else "")
    )


# The scalars SysV passes and returns in the low bits of an XMM register:
# `half` and `bfloat` in the low 16, as LLVM does since its f16 ABI.
_SSE_SCALARS = (typ_half, typ_bfloat, typ_float, typ_double)


def _float_bits(element: LLVMType) -> int | None:
    return {typ_half: 16, typ_bfloat: 16, typ_float: 32, typ_double: 64}.get(element)


def promoted_mask(typ: LLVMType) -> LLVMType:
    """The vector a mask `<N x i1>` passes and returns as: lanes that fill an
    XMM register, bytes at least, as CC_X86_64_C promotes one; the bits above
    the lowest of each lane mean nothing. Any other type is itself."""
    if (
        isinstance(typ, LLVMVectorType)
        and not typ.scalable
        and typ.element_type == LLVMIntegerType(1)
        and typ.num_elements in (2, 4, 8, 16, 32, 64)
    ):
        lanes = typ.num_elements
        return LLVMVectorType(LLVMIntegerType(max(8, 128 // lanes)), lanes)
    return typ


def _sse_vector(typ: LLVMType) -> bool:
    """A vector of up to 16 bytes, of floats, doubles or integers of whole
    bytes, or an fp128: SysV's SSE class, one XMM register, as LLVM's
    CC_X86_64_C passes and RetCC_X86_64_C returns it."""
    if typ is typ_fp128:
        return True
    if not isinstance(typ, LLVMVectorType) or typ.scalable:
        return False
    element = typ.element_type
    if (float_bits := _float_bits(element)) is not None:
        bits = float_bits
    elif isinstance(element, LLVMIntegerType) and element.bits in (8, 16, 32, 64):
        bits = element.bits
    else:
        return False
    return bits * typ.num_elements <= 128


def _wide_vector(typ: LLVMType, vector_bits: int) -> tuple[Register, ...]:
    """The argument registers of a vector of 17 to 64 bytes, of the element
    types of `_sse_vector()`, empty for any other type: the YMM registers up
    to 32 bytes, the ZMM ones above, as CC_X86_64_C passes and
    RetCC_X86_64_C returns it where the function has such registers
    (`vector_bits`). Otherwise LLVM splits it into the registers it fills,
    which the boundary does not take apart yet: rejected, as is any wider
    vector."""
    if (
        not isinstance(typ, LLVMVectorType)
        or typ.scalable
        or _sse_vector(typ)
        or not (
            _float_bits(typ.element_type) is not None
            or (
                isinstance(typ.element_type, LLVMIntegerType)
                and typ.element_type.bits in (8, 16, 32, 64)
            )
        )
    ):
        return ()
    element = typ.element_type
    bits = (
        element.bits
        if isinstance(element, LLVMIntegerType)
        else _float_bits(element) or 64
    ) * typ.num_elements
    if bits > 512:
        raise ValueError(
            f"Unsupported vector argument or result {typ}: wider than a ZMM "
            "register (TODO.md, Calling-convention boundaries)"
        )
    if bits > 256 and vector_bits < 512:
        raise ValueError(
            f"Unsupported vector argument or result {typ} without 512-bit "
            "vectors: LLVM passes it in YMM halves (TODO.md, "
            "Calling-convention boundaries)"
        )
    if vector_bits < 256:
        raise ValueError(
            f"Unsupported vector argument or result {typ} without AVX: LLVM "
            "passes it in XMM halves (TODO.md, Calling-convention boundaries)"
        )
    return ZMM_PARAMETER_REGS if bits > 256 else YMM_PARAMETER_REGS


def check_boundary_lanes(typ: LLVMType) -> None:
    """Reject a vector of one integer or pointer lane. LLVM passes and returns
    it as that scalar, in an integer register; its value is in an XMM register
    here, and the boundary does not move it yet. One floating-point lane is in
    an XMM register either way. The lanes of a vector of i8 or i16 below 64
    bits go in an integer register each if their number is no power of two."""
    if (
        isinstance(typ, LLVMVectorType)
        and not typ.scalable
        and typ.num_elements == 1
        and isinstance(typ.element_type, (LLVMIntegerType, LLVMPointerType))
    ):
        raise ValueError(
            f"Unsupported vector argument or result {typ} of one lane: LLVM "
            "passes the scalar (TODO.md, Calling-convention boundaries)"
        )
    if (
        isinstance(typ, LLVMVectorType)
        and not typ.scalable
        and isinstance(typ.element_type, LLVMIntegerType)
        and typ.element_type.bits in (8, 16)
        and typ.num_elements & (typ.num_elements - 1)
        and typ.element_type.bits * typ.num_elements < 64
    ):
        raise ValueError(
            f"Unsupported vector argument or result {typ}: LLVM passes each "
            "lane as a scalar (TODO.md, Calling-convention boundaries)"
        )


def aggregate_leaves(typ: LLVMType) -> tuple[LLVMType, ...]:
    """The scalars and vectors in a struct or array in memory order, those of
    members that are aggregates too; anything else is itself."""
    if isinstance(typ, LLVMStructType):
        members: Sequence[LLVMType] = typ.contained_types
    elif isinstance(typ, LLVMArrayType):
        return aggregate_leaves(typ.element_type) * typ.num_elements
    else:
        return (typ,)
    return tuple(leaf for member in members for leaf in aggregate_leaves(member))


def aggregate_members(typ: LLVMType) -> tuple[LLVMType, ...]:
    """The scalars a struct or array argument or result passes as, one after
    the other, as LLVM splits a first-class aggregate into its members
    before CC_X86_64_C assigns each of them, down to the scalars in members
    that are aggregates; anything else is itself. An integer wider than 128
    bits passes as the i64 parts of its store size, as LLVM splits it before
    assigning each part like an i64."""
    if isinstance(typ, LLVMIntegerType) and typ.bits > 128:
        return (LLVMIntegerType(64),) * -(-typ.bits // 64)
    if not isinstance(typ, (LLVMStructType, LLVMArrayType)):
        return (typ,)
    members = aggregate_leaves(typ)
    if any(isinstance(m, LLVMIntegerType) and m.bits > 64 for m in members):
        raise ValueError(f"Unsupported aggregate argument or result: {typ}")
    return members


GR_PARAMETER_REGS = (R_RDI, R_RSI, R_RDX, R_RCX, R_R8, R_R9)
# CC_X86_64_Preserve_None's registers for i32 and i64, pointers included:
# the ones C's callees save first, so that a preserve_none function can call
# C ones without saving its arguments; neither RBP (the frame pointer), R10
# (`nest`) nor RBX (a base pointer). Narrower integers fall through to C's
# rules, which promote them to i32 and give them the first of
# GR_PARAMETER_REGS still free, everything else C's.
PRESERVE_NONE_GR_PARAMETER_REGS = (
    R_R12,
    R_R13,
    R_R14,
    R_R15,
    R_RDI,
    R_RSI,
    R_RDX,
    R_RCX,
    R_R8,
    R_R9,
    R_R11,
    R_RAX,
)
FP_PARAMETER_REGS = CLS_VR128.members[:8]
GR_RETURN_REGS = (R_RAX, R_RDX, R_RCX)
FP_RETURN_REGS = CLS_VR128.members[:4]
X87_RETURN_REGS = (R_ST0, R_ST1)
# The YMM registers around FP_PARAMETER_REGS, for vectors of 256 bits.
YMM_PARAMETER_REGS = CLS_VR256.members[:8]
# The ZMM registers around those, for vectors of 512 bits.
ZMM_PARAMETER_REGS = CLS_VR512.members[:8]
# Any of the three: what a variadic call counts in AL.
VECTOR_PARAMETER_REGS: frozenset[Register] = frozenset(
    (*FP_PARAMETER_REGS, *YMM_PARAMETER_REGS, *ZMM_PARAMETER_REGS)
)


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


def nest_index(attributes: Sequence[tuple[Attribute, ...]]) -> int | None:
    """The parameter carrying the static-chain pointer."""
    index = None
    for position, group in enumerate(attributes):
        if any(not a.is_string and a.name == "nest" for a in group):
            if index is not None:
                raise ValueError("Multiple nest parameters")
            index = position
    return index


def _return_candidates(typ: LLVMType, convention: int) -> Sequence[Register]:
    """The registers one member of a result may return in, best first."""
    if typ is typ_x86_fp80:
        return X87_RETURN_REGS
    if typ is typ_float or typ is typ_double:
        registers = FP_RETURN_REGS[: 3 if convention == FAST else 2]
        return (*registers, *X87_RETURN_REGS)
    if typ is typ_half or typ is typ_bfloat:
        return FP_RETURN_REGS[:3]
    if _sse_vector(typ):
        return FP_RETURN_REGS
    if isinstance(typ, (LLVMIntegerType, LLVMPointerType)):
        return GR_RETURN_REGS
    raise Exception(f"TODO: return type {typ}")


def _return_registers(
    return_types: Sequence[LLVMType], vector_bits: int = 128, convention: int = C
) -> list[Register] | None:
    """The registers of RetCC_X86_64_C for the members of a result, or None
    when they do not fit and the result goes to memory instead. Each member
    takes the first register left for its type: RAX, RDX and RCX for
    integers, XMM0 and XMM1 for float and double, then ST0 and ST1, and XMM0
    to XMM2 for half and bfloat, to XMM3 for a vector of up to 128 bits.
    fastcc also returns a float or double in XMM2.
    Explicit bridges drain or populate the x87 stack at those boundaries.
    A vector of 256 bits returns in YMM0, with AVX, one of 512 in ZMM0,
    with 512-bit vectors."""
    return_types = [promoted_mask(typ) for typ in return_types]
    for typ in return_types:
        check_boundary_lanes(typ)
    if len(return_types) == 1 and (wide := _wide_vector(return_types[0], vector_bits)):
        return [wide[0]]
    taken: set[Register] = set()
    return_values: list[Register] = []
    for typ in return_types:
        pair = isinstance(typ, LLVMIntegerType) and 64 < typ.bits <= 128
        for _ in range(2 if pair else 1):
            register = _first_free(_return_candidates(typ, convention), taken)
            if register is None:
                return None
            return_values.append(register)
    return return_values


def _first_free(registers: Sequence[Register], taken: set[Register]) -> Register | None:
    """The first of `registers` no earlier argument took, which it takes,
    as CCAssignToReg allocates."""
    for register in registers:
        if register not in taken:
            taken.add(register)
            return register
    return None


def _integer_registers(typ: LLVMType, preserve_none: bool) -> Sequence[Register]:
    """The registers an integer or pointer part may take: C's, or with
    preserve_none those of i32 and i64 (pointers and integers of 17 to 64
    bits, which promote to them) or C's for narrower ones."""
    if preserve_none and (not isinstance(typ, LLVMIntegerType) or typ.bits > 16):
        return PRESERVE_NONE_GR_PARAMETER_REGS
    return GR_PARAMETER_REGS


def decide_calling_conv(
    llvm_function_type: LLVMFunctionType,
    for_call: bool,
    argument_types: Sequence[LLVMType] | None = None,
    byval: Sequence[ByvalArgument | None] = (),
    *,
    returns_sret: bool = False,
    nest: int | None = None,
    vector_bits: int = 128,
    convention: int = C,
) -> CallingConvention:
    """Register and stack locations used to pass arguments and return values.

    `argument_types` overrides the declared parameter types and has to be
    supplied at a call to a variadic function, whose function type does not
    describe the variadic part. `byval` gives the memory the arguments pass
    whole, `memory_arguments()`: their pointer takes no register, and the
    caller copies the memory to the stack block of the location. A function
    defined with an `sret` argument, `returns_sret`, returns that pointer in
    RAX. The `nest` parameter carries the static-chain pointer in R10
    independently of the ordinary integer argument registers.
    `vector_bits` is the widest vector register of the function's
    features, as LLVM classifies by the caller's or callee's own features,
    whatever the other side has: 256 with AVX, where a vector of 256 bits
    passes in a YMM register, taking the floating-point register in turn,
    and 512 where LLVM makes vectors of that width legal, one in a ZMM
    register. A vector of up to 16 bytes past the eighth register goes on
    the stack, in a 16-byte slot of its own alignment; a wider one would
    need an area aligned to its size and is rejected, and so is any wider one
    of a variadic function, which never goes into a register.

    `convention` is the LLVM calling convention (`convention_rules()`).
    preserve_none passes integers in PRESERVE_NONE_GR_PARAMETER_REGS, the
    two words of an i128 each on its own, and returns as C; its callee
    saves RBP alone.
    """
    preserve_none = convention_rules(convention, for_call=for_call) == PRESERVE_NONE
    if preserve_none and llvm_function_type.variable_arguments:
        raise ValueError("Unsupported variadic preserve_none function")
    callee_saves: list[Register] = []
    if for_call:
        clobbers = PRESERVE_NONE_CALL_CLOBBERS if preserve_none else CALL_CLOBBERS
    else:
        callee_saves.extend(
            PRESERVE_NONE_CALLEE_SAVED if preserve_none else GR_CALLEE_SAVED
        )
        clobbers = 0

    taken: set[Register] = set()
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
    registers = _return_registers(return_types, vector_bits, convention)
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
        pointer = _first_free(
            _integer_registers(LLVMPointerType(0), preserve_none), taken
        )
        assert pointer is not None
        arguments.append(pointer)
        argument_locations.append(pointer)
        return_values = [R_RAX]
    else:
        return_values = registers
        if returns_sret and llvm_return_type is llvm_typ_void:
            return_values.append(R_RAX)
    for index, parameter_type in enumerate(llvm_parameter_types):
        memory = byval[index] if index < len(byval) else None
        if index == nest:
            if memory is not None or not isinstance(parameter_type, LLVMPointerType):
                raise ValueError("The nest parameter must be a pointer without byval")
            taken.add(R_R10)
            arguments.append(R_R10)
            argument_locations.append(R_R10)
            continue
        if memory is not None:
            stack_offset = -(-stack_offset // memory.align) * memory.align
            argument_locations.append(
                StackBlock(stack_offset, memory.size, memory.align)
            )
            # The next argument's 8-byte slot comes after it.
            stack_offset = (stack_offset + memory.size + 7) & -8
            continue
        # Vector legalization gives a mask this type
        # (`_promote_boundary_vectors()` in x86/isel/vector_legalize.py).
        parameter_type = promoted_mask(parameter_type)
        for llvm_parameter_type in aggregate_members(parameter_type):
            if llvm_parameter_type is typ_x86_fp80:
                stack_offset = (stack_offset + 15) & -16
                argument_locations.append(StackBlock(stack_offset, 16, 16))
                stack_offset += 16
                continue
            check_boundary_lanes(llvm_parameter_type)
            wide = _wide_vector(llvm_parameter_type, vector_bits)
            if wide and llvm_function_type.variable_arguments:
                raise ValueError(
                    "Unsupported vector argument of 32 bytes or more of a "
                    "variadic function: LLVM passes it on the stack, in an area "
                    "aligned to its size (TODO.md, Calling-convention boundaries)"
                )
            if wide or _sse_vector(llvm_parameter_type):
                if fp_parameter_index >= len(FP_PARAMETER_REGS):
                    if wide:
                        raise ValueError(
                            "Unsupported vector argument of 32 bytes or more on "
                            "the stack: it needs an area aligned to its size"
                        )
                    if (
                        isinstance(llvm_parameter_type, LLVMVectorType)
                        and llvm_parameter_type.num_elements == 1
                    ):
                        # One floating-point lane, passed as the scalar.
                        argument_locations.append(stack_offset)
                        stack_offset += 8
                        continue
                    stack_offset = (stack_offset + 15) & -16
                    argument_locations.append(StackBlock(stack_offset, 16, 16))
                    stack_offset += 16
                    continue
                register = (wide or FP_PARAMETER_REGS)[fp_parameter_index]
                arguments.append(register)
                argument_locations.append(register)
                fp_parameter_index += 1
                continue
            if llvm_parameter_type in _SSE_SCALARS:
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
                if llvm_parameter_type.bits == 128 and preserve_none:
                    # Each word takes a register of its own, as the i64
                    # rule of CC_X86_64_Preserve_None comes first. Words
                    # that find none fall through to CC_X86_64_I128, which
                    # puts both in a 16-byte block on the stack.
                    words = [
                        _first_free(PRESERVE_NONE_GR_PARAMETER_REGS, taken)
                        for _ in range(2)
                    ]
                    if words[0] is not None and words[1] is None:
                        # The low word in RAX, the high one on the stack:
                        # llc 23 crashes on it, so there is no ABI to match.
                        raise ValueError(
                            "Unsupported preserve_none i128 argument split "
                            "between RAX and the stack"
                        )
                    if words[0] is None:
                        stack_offset = (stack_offset + 15) & -16
                        argument_locations.extend((stack_offset, stack_offset + 8))
                        stack_offset += 16
                    else:
                        arguments.extend(cast(list[Register], words))
                        argument_locations.extend(cast(list[Register], words))
                    continue
                if llvm_parameter_type.bits == 128:
                    # CC_X86_64_I128: the pair is wholly in registers or wholly
                    # on a 16-byte-aligned stack slot. Keep a leftover register
                    # available for a later scalar argument.
                    free = [r for r in GR_PARAMETER_REGS if r not in taken]
                    if len(free) >= 2:
                        pair = free[:2]
                        taken.update(pair)
                        arguments.extend(pair)
                        argument_locations.extend(pair)
                    else:
                        stack_offset = (stack_offset + 15) & -16
                        argument_locations.extend((stack_offset, stack_offset + 8))
                        stack_offset += 16
                    continue
                if 64 < llvm_parameter_type.bits < 128:
                    # Nonstandard widths legalize as independent i64 pieces;
                    # unlike i128, they may straddle registers and the stack.
                    for _ in range(2):
                        register = _first_free(
                            _integer_registers(LLVMIntegerType(64), preserve_none),
                            taken,
                        )
                        if register is not None:
                            arguments.append(register)
                            argument_locations.append(register)
                        else:
                            argument_locations.append(stack_offset)
                            stack_offset += 8
                    continue
            elif isinstance(llvm_parameter_type, LLVMPointerType):
                pass
            else:
                raise Exception(f"TODO: arg type {llvm_parameter_type}")
            register = _first_free(
                _integer_registers(llvm_parameter_type, preserve_none), taken
            )
            if register is not None:
                arguments.append(register)
                argument_locations.append(register)
            else:
                argument_locations.append(stack_offset)
                stack_offset += 8

    return CallingConvention(
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
        clobbers=clobbers,
        argument_locations=argument_locations,
        return_pointer=return_pointer,
    )
