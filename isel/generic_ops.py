"""Generic, target-independent operations before machine instruction selection.

The first frontend happens to map most LLVM instructions to these names.
Register constraints and target instructions arrive in later phases.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import TERMINATOR, OperationName
from mir.jump_table import JUMP_TABLE_DISPATCH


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
I_InlineAsm = _name("InlineAsm")
I_MetadataAsValue = _name("MetadataAsValue")

# ABI boundary copies stay generic until target instruction selection.
I_ABIImport = _name("ABIImport")
I_ABIExport = _name("ABIExport")
