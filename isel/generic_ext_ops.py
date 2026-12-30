"""Target-independent extension operations for generic MIR.

These operations have no direct LLVM IR instruction or intrinsic form.
Lowering introduces them only where a target opts into the corresponding
representation (for example WideIntegerPolicy carry chains, vector in-register
extensions, prepared byte GEPs, switch dispatch or a masked-gather legality
hook). Targets select or further lower them before emission. They retain the
generic dialect and stable textual spellings, semantic value types and the
existing typed property contracts.

AddCarry and SubBorrow are LLVM SelectionDAG's UADDO_CARRY/USUBO_CARRY,
with the semantics of combinespec's extended adc/sbb: low integer result and
unsigned carry/borrow result, and an i1 carry/borrow input. The names in MIR
remain add_carry/sub_borrow; the spec vocabulary does not change those spellings.
LLVM intrinsics such as byte swap and frontend value definitions stay in
isel/generic_ops.py, which also supplies the shared CastProperties,
IndicesProperties and opcode constructor. GatherProperties belongs here alone.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import TERMINATOR, OperationName
from isel.generic_ops import (
    COMPARE_PREDICATES,
    CastProperties,
    CompareProperties,
    IndicesProperties,
    _name,
)
from llvm_ir.instructions import Predicate
from mir.jump_table import JUMP_TABLE_DISPATCH
from mir.mioperation import ControlFlowShape, MIOperationProperties


@dataclass(slots=True)
class GatherProperties(MIOperationProperties):
    """Lane address scale and alignment of the selected masked accesses."""

    scale: int
    align: int = 0


@dataclass(slots=True)
class ScatterProperties(GatherProperties):
    """Constant active lanes, in order from the least significant bit."""

    mask: int = 0


@dataclass(slots=True)
class FMAProperties(MIOperationProperties):
    """Signs of the product and addend, applied before the single rounding,
    and fast-math flags (`FLAG_REASSOC`, ...)."""

    negate_product: bool = False
    negate_addend: bool = False
    flags: int = 0


# Round ((-1)^negate_product * a * b + (-1)^negate_addend * c) once.
I_FMA = _name("fma", properties_type=FMAProperties)


# The index is in range; entries in the block's MIJumpTable name successor slots.
I_JumpTable = _name(
    "jump_table",
    (TERMINATOR, JUMP_TABLE_DISPATCH),
    control_flow=ControlFlowShape.INDIRECT,
)


# Integer bit test, returning i1. The index is taken modulo the word width.
I_BitTest = _name("bit_test")


# A prepared, unflagged byte GEP; the offset has the address-space index width.
I_PtrAdd = _name("ptr_add")


# A masked gather the target selects as it is (isel/gather.py): lane i loads
# from `base + sext(index[i]) * scale` where the mask is set.
I_Gather = _name("gather", properties_type=GatherProperties, state=(4, 1))
# A masked scatter with a constant mask: base, index, stored value, state.
I_Scatter = _name("scatter", properties_type=ScatterProperties, state=(3, 0))


# Little-endian integer parts, retained at CFG and calling-convention boundaries.
I_JoinIntegers = _name("join_integers")
I_ExtractInteger = _name("extract_integer", properties_type=IndicesProperties)


# Upper half of the unsigned product of two equal-width integer operands.
I_UMulHigh = _name("umul_high")
# The same of the signed product, for a target whose wide-integer policy
# says it selects it (`WideIntegerPolicy.signed_high`).
I_SMulHigh = _name("smul_high")


# A link of a carry chain, LLVM's UADDO_CARRY and USUBO_CARRY: `a + b +
# carry` and `a - b - borrow` of equal-width integers, with an i1 carry or
# borrow in as the third operand and out as the second result. Only a target
# that selects them gets them (isel/wide_integers.py, WideIntegerPolicy).
I_AddCarry = _name("add_carry")
I_SubBorrow = _name("sub_borrow")


# An ordered comparison of two integers given as equal numbers of limbs, the
# first operand's low first, then the second's: LLVM SelectionDAG's SETCCCARRY
# chain, a comparison of the low limbs and a subtraction with borrow of each
# limb above, whose last borrow, or sign against overflow, is the i1 result.
# The predicate is ULT, UGE, SLT or SGE; only the top limbs are signed. Only a
# target that selects carry operations gets it (isel/wide_integers.py).
I_WideCompare = _name("wide_compare", properties_type=CompareProperties)
COMPARE_PREDICATES[I_WideCompare] = frozenset(
    (Predicate.ULT, Predicate.UGE, Predicate.SLT, Predicate.SGE)
)


# The low lanes of an integer vector extended to as many lanes of the
# result's wider type, where the source has more lanes than the result:
# LLVM's ZERO_EXTEND_VECTOR_INREG and SIGN_EXTEND_VECTOR_INREG, which vector
# legalization makes of an extension whose source chunk would be narrower
# than a register (isel/vector_legalize.py).
I_ZExtInReg = _name("zext_in_reg", properties_type=CastProperties)
I_SExtInReg = _name("sext_in_reg", properties_type=CastProperties)


GENERIC_EXTENSION_OPERATION_NAMES = {
    value.name: value
    for value in vars().values()
    if isinstance(value, OperationName) and value.namespace == "generic"
}
