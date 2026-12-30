"""Normalize LLVM IR for selection without introducing machine operations.

`isel_preparation()` lowers GEPs to byte `PtrAdd` chains, then reduces the
strength of loop counters (`llvm_transform/strength_reduction.py`) or,
without a target policy, rotates their updates (`llvm_transform/induction.py`).
The transformations are target independent; policies decide which expansions
are worthwhile.
"""

from __future__ import annotations

from copy import copy

from isel.metadata import MetadataValueIndex
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import (
    Constant,
    GetElementPtrConstantExpr,
    PtrAddConstantExpr,
)
from llvm_ir.data_layout import LayoutError
from llvm_ir.function import Function
from llvm_ir.gep import GEPOffset, decompose_gep
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    GetElementPtr,
    Load,
    Mul,
    PtrAdd,
    SExt,
    Store,
    Trunc,
)
from llvm_ir.metadata_kinds import MD_DBG
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import IntegerType, PointerType, VectorType
from llvm_ir.values import Value
from llvm_transform.induction import count_down_to_exits, rotate_induction_updates
from llvm_transform.lsr_formula import StrengthReductionPolicy
from llvm_transform.strength_reduction import strength_reduce


def isel_preparation(
    function: Function,
    strength_reduction: StrengthReductionPolicy | None = None,
) -> bool:
    """Prepare `function` in place for selection; return whether IR changed.

    GEPs are lowered first, so that the arithmetic of an array index is plain
    integer code that uses the loop counter like any other user. With a target's
    `strength_reduction` policy, loop strength reduction follows
    (`llvm_transform/strength_reduction.py`); without, the two fixed
    rewrites of `llvm_transform/induction.py`. Select lowering runs
    separately on generic MIR.
    """
    lowered = lower_geps(function)
    if strength_reduction is not None:
        reduced = strength_reduce(function, strength_reduction)
    else:
        # Counting down first: a loop whose exit test then reads the new counter
        # has nothing left for the rotation to do.
        counted = count_down_to_exits(function)
        rotated = rotate_induction_updates(function)
        reduced = counted or rotated
    return lowered or reduced


def record_object_offsets(
    function: Function,
    plans: dict[GetElementPtr | GetElementPtrConstantExpr, GEPOffset] | None = None,
) -> None:
    """Keep the inbounds proof on the access before its pointer is rewritten.

    Use the existing decomposition when lowering GEPs. Functions without
    loop preparation need only decompose addresses of ordinary accesses.
    """
    layout = function.parent.data_layout
    for block in function:
        for inst in block:
            if (
                not isinstance(inst, (Load, Store))
                or inst.volatile
                or inst.ordering is not None
            ):
                continue
            ptr = inst.operands[inst.OP_ptr]
            if (
                not isinstance(ptr, (GetElementPtr, GetElementPtrConstantExpr))
                or not ptr.inbounds
            ):
                continue
            if not isinstance(ptr.type, PointerType) or ptr.type.address_space_id:
                continue
            try:
                plan = (
                    plans.get(ptr) if plans is not None else decompose_gep(ptr, layout)
                )
            except LayoutError:
                continue
            if plan is not None:
                inst.min_object_offset = plan.min_object_offset


def lower_geps(
    function: Function,
    *,
    scalar_only: bool = False,
    keep_object_offsets: bool = False,
    metadata_index: MetadataValueIndex | None = None,
) -> bool:
    """Normalize GEPs in place to byte PtrAdds; return whether IR changed.

    The pass is target independent and idempotent. Vector-result and scalable
    GEPs are rejected; with `scalar_only`, vector-result GEPs are left for
    vector legalization instead. Scalar pointer/index widths follow DataLayout. Index
    scalings keep the guarantees of `inbounds`/`nusw` and `nuw` as `nsw` and
    `nuw`, which strength reduction relies on; the PtrAdds are unflagged.
    Validate decomposition before mutating so a bad GEP doesn't half-lower a
    function. Constant graphs are copied, not changed in other functions or
    global initializers that happen to share them. GEP constant expressions
    with symbolic indices stay typed GEPs until MIR can expose their arithmetic.
    """
    data_layout = function.parent.data_layout
    constants = function.parent.constants
    instructions = [inst for block in function for inst in block]
    plans: dict[GetElementPtr | GetElementPtrConstantExpr, GEPOffset] = {}
    visited: set[Value] = set()

    def validate(value: Value) -> None:
        if value in visited:
            return
        visited.add(value)
        if isinstance(value, (GetElementPtr, GetElementPtrConstantExpr)) and not (
            scalar_only and isinstance(value.type, VectorType)
        ):
            plan = decompose_gep(value, data_layout)
            # LLVM constant expressions cannot spell the sext/mul needed for
            # symbolic indices. Keep their typed GEP until MIR expansion can
            # introduce ordinary SSA operations, including on phi inputs.
            if not isinstance(value, GetElementPtrConstantExpr) or not plan.terms:
                plans[value] = plan
        if isinstance(value, Constant) and not isinstance(value, GlobalValue):
            for operand in value.operands:
                validate(operand)

    for instruction in instructions:
        validate(instruction)
        for operand in instruction.operands:
            validate(operand)
    if not plans:
        return False
    if keep_object_offsets:
        record_object_offsets(function, plans)

    if metadata_index is None:
        metadata_index = MetadataValueIndex()
    metadata_refs = metadata_index.in_function(function)
    names = {
        value.name
        for value in [*function.arguments, *function.basic_blocks, *instructions]
    }
    serial = 0
    replacements: dict[Value, Value] = {}

    def emit(anchor: Instruction, new: Instruction) -> Instruction:
        nonlocal serial
        while (name := f"gep.prep.{serial}") in names:
            serial += 1
        serial += 1
        names.add(name)
        new.name = name
        new.metadata = [(kind, md) for kind, md in anchor.metadata if kind == MD_DBG]
        insert_before(anchor, new)
        return new

    def constant(value: Value) -> Value:
        if value in replacements:
            return replacements[value]
        if not isinstance(value, Constant) or isinstance(value, GlobalValue):
            return value
        operands = [constant(operand) for operand in value.operands]
        if isinstance(value, GetElementPtrConstantExpr) and value in plans:
            plan = plans[value]
            result = operands[0]
            if plan.constant:
                result = PtrAddConstantExpr(
                    result, constants.integer(plan.index_type, plan.constant)
                )
        elif any(a is not b for a, b in zip(operands, value.operands, strict=True)):
            result = copy(value)
            result.uses = []
            result.operands = operands
            result.__post_init__()
        else:
            return value
        replacements[value] = result
        return result

    for instruction in instructions:
        for index, operand in enumerate(instruction.operands):
            set_operand(instruction, index, constant(operand))
        if not isinstance(instruction, GetElementPtr) or instruction not in plans:
            continue
        plan = plans[instruction]
        base = instruction.operands[0]
        for index, stride in plan.terms:
            index = replacements.get(index, index)
            if index.type != plan.index_type:
                # Decomposition already established that this is an integer.
                assert isinstance(index.type, IntegerType)
                cast = SExt if index.type.bits < plan.index_type.bits else Trunc
                index = emit(instruction, cast(plan.index_type, None, index))
            if stride != 1:
                scaled = Mul(
                    None,
                    plan.index_type,
                    index,
                    constants.integer(plan.index_type, stride),
                )
                # `inbounds` and `nusw` promise that scaling an index does
                # not wrap signed, `nuw` that it does not wrap unsigned.
                if instruction.inbounds or instruction.nusw:
                    scaled.flags |= FLAG_NSW
                if instruction.nuw:
                    scaled.flags |= FLAG_NUW
                index = emit(instruction, scaled)
            base = emit(instruction, PtrAdd(None, base, index))
        if plan.constant:
            base = emit(
                instruction,
                PtrAdd(None, base, constants.integer(plan.index_type, plan.constant)),
            )
        # Only the instructions emitted for this GEP can be the new result.
        if isinstance(base, Instruction) and base is not instruction.operands[0]:
            base.name = instruction.name
        replacements[instruction] = base
        replace_all_uses_with(instruction, base)
        erase_instruction(instruction)

    metadata_index.replace(metadata_refs, replacements)
    return True
