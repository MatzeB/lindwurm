"""Operation names, value types, and properties for generic MIR.

The first frontend happens to map most LLVM instructions to these names.
Register constraints and target instructions arrive in later phases. Semantic
types and source records retain LLVM information required by those phases;
SSA operands and control flow belong to MIR.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from ir.ir import TERMINATOR, OperationName
from llvm_ir.constants import Constant, PoisonValue, UndefValue
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import Predicate
from llvm_ir.linkage import Linkage
from llvm_ir.types import IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value as LLVMValue
from llvm_ir.visibility import Visibility
from mir.jump_table import JUMP_TABLE_DISPATCH
from mir.mioperation import MIOperationProperties, RegisterValueType

from .abi_extensions import ABIExtension


def _name(operation: str, *, terminator: bool = False) -> OperationName:
    name = OperationName(f"I_{operation}")
    if terminator:
        name.traits.add(TERMINATOR)
    return name


I_Alloca = _name("Alloca")
I_Return = _name("Return", terminator=True)
I_Unreachable = _name("Unreachable", terminator=True)
I_Br = _name("Br", terminator=True)
I_Switch = _name("Switch", terminator=True)
# The index is in range; entries in the block's MIJumpTable name successor slots.
I_JumpTable = _name("JumpTable", terminator=True)
I_JumpTable.traits.add(JUMP_TABLE_DISPATCH)
# Integer bit test, returning i1. The index is taken modulo the word width.
I_BitTest = _name("BitTest")
# Reverse bytes within the logical integer width, independently of its carrier.
I_BSwap = _name("BSwap")
I_Load = _name("Load")
I_Store = _name("Store")
I_AtomicCmpXchg = _name("AtomicCmpXchg")
I_AtomicRMW = _name("AtomicRMW")
I_Fence = _name("Fence")
I_DbgRecord = _name("DbgRecord")
I_Call = _name("Call")
I_Invoke = _name("Invoke", terminator=True)
I_CallBr = _name("CallBr", terminator=True)
I_LandingPad = _name("LandingPad")
I_Resume = _name("Resume", terminator=True)
I_IndirectBr = _name("IndirectBr", terminator=True)
I_CatchSwitch = _name("CatchSwitch", terminator=True)
I_CatchPad = _name("CatchPad")
I_CleanupPad = _name("CleanupPad")
I_CatchRet = _name("CatchRet", terminator=True)
I_CleanupRet = _name("CleanupRet", terminator=True)
I_GetElementPtr = _name("GetElementPtr")
I_PtrAdd = _name("PtrAdd")
I_ExtractElement = _name("ExtractElement")
I_InsertElement = _name("InsertElement")
I_ShuffleVector = _name("ShuffleVector")
I_Select = _name("Select")
I_ICmp = _name("ICmp")
I_FCmp = _name("FCmp")
I_FNeg = _name("FNeg")
I_Freeze = _name("Freeze")
I_VAArg = _name("VAArg")
I_ExtractValue = _name("ExtractValue")
I_InsertValue = _name("InsertValue")
I_Trunc = _name("Trunc")
I_SExt = _name("SExt")
I_ZExt = _name("ZExt")
I_FPTrunc = _name("FPTrunc")
I_FPExt = _name("FPExt")
I_UIToFP = _name("UIToFP")
I_SIToFP = _name("SIToFP")
I_FPToUI = _name("FPToUI")
I_FPToSI = _name("FPToSI")
I_IntToPtr = _name("IntToPtr")
I_PtrToInt = _name("PtrToInt")
I_PtrToAddr = _name("PtrToAddr")
I_BitCast = _name("BitCast")
I_AddrSpaceCast = _name("AddrSpaceCast")
I_Add = _name("Add")
I_Sub = _name("Sub")
I_FAdd = _name("FAdd")
I_FSub = _name("FSub")
I_Mul = _name("Mul")
I_FMul = _name("FMul")
I_UDiv = _name("UDiv")
I_SDiv = _name("SDiv")
I_FDiv = _name("FDiv")
I_URem = _name("URem")
I_SRem = _name("SRem")
I_FRem = _name("FRem")
I_Shl = _name("Shl")
I_LShr = _name("LShr")
I_AShr = _name("AShr")
I_And = _name("And")
I_Or = _name("Or")
I_Xor = _name("Xor")

# Undef and poison have no payload; their result carries their type.
I_UndefValue = _name("UndefValue")
I_PoisonValue = _name("PoisonValue")
I_IntConstant = _name("IntConstant")
I_FloatConstant = _name("FloatConstant")


@dataclass(slots=True, frozen=True)
class IntConstant:
    """Signed integer value to materialize in the result's carrier type.

    Narrow iN constants retain their signed source value (i1 stays 0 or 1),
    making their carrier extension explicit without an LLVM constant payload.
    """

    value: int


@dataclass(slots=True, frozen=True)
class FloatConstant:
    """Exact encoding; the result type identifies the floating-point format."""

    bits: int


# Other constants and globals remain opaque definitions in the entry block.
I_Constant = _name("Constant")
I_Global = _name("Global")
# The address of a thread-local variable in the running thread, its payload
# the variable as for I_Global. Unlike a global's, this is no link-time
# constant, and targets expand it into their TLS access sequences before
# selection. It is pure: a thread's variables stay where they are while a
# function runs (LLVM's llvm.threadlocal.address is the same value).
I_ThreadLocal = _name("ThreadLocal")
I_InlineAsm = _name("InlineAsm")
I_MetadataAsValue = _name("MetadataAsValue")


@dataclass(slots=True, frozen=True)
class LLVMValueType(RegisterValueType):
    """A logical type, optionally constrained to an ABI register."""

    llvm_type: LLVMType
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True, frozen=True)
class LegalizedScalarType(RegisterValueType):
    """An integer register carrier retaining its logical integer/pointer type.

    Integer carriers define the low source-width bits; other bits may be
    unspecified. Pointer address spaces remain part of source_type, with
    pointer and index widths determined independently by the data layout.
    """

    source_type: IntegerType | PointerType
    carrier_bits: int
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True)
class LLVMSource:
    """Information not represented by MIR's SSA operands and CFG edges."""

    value: LLVMValue = field(repr=False)


@dataclass(slots=True)
class GeneratedSource:
    """A generic rewrite result with the original LLVM location and flags."""

    origin: LLVMValue | None = field(repr=False)
    flags: int = 0
    predicate: Predicate | None = None
    operation_bits: int | None = None
    memory_bits: int | None = None


@dataclass(slots=True)
class GenericAttributes(MIOperationProperties):
    attributes: dict[str, Any] = field(default_factory=dict)
    source: object = field(default=None, repr=False)


DEFAULT_ATTRIBUTES = {
    "flags": 0,
    "metadata": (),
    "attributes": (),
    "attribute_groups": (),
    "align": None,
    "volatile": False,
    "ordering": None,
}


DEFAULT_GLOBAL_ATTRIBUTES = {
    "linkage": Linkage.EXTERNAL,
    "visibility": Visibility.DEFAULT,
    "dll_storage_class": DLLStorageClass.DEFAULT,
    "dso_local": False,
    "unnamed_addr": UnnamedAddr.NONE,
}


def constant_operation_name(value: Constant) -> OperationName:
    if isinstance(value, PoisonValue):
        return I_PoisonValue
    if isinstance(value, UndefValue):
        return I_UndefValue
    if isinstance(value, GlobalValue):
        if getattr(value, "thread_local_mode", None) is not None:
            return I_ThreadLocal
        return I_Global
    return I_Constant
