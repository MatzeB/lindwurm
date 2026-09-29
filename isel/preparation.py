"""Normalize LLVM IR for selection without introducing machine operations.

`isel_preparation()` lowers GEPs to byte `PtrAdd` chains, optionally expands
small memory intrinsics (`isel/memops.py`), then reduces the strength of loop
counters (`isel/strength_reduction.py`) or, without a target policy, rotates
their updates (`isel/induction.py`). The steps are target independent,
deterministic and idempotent.
"""

from __future__ import annotations

from copy import copy

from isel.induction import count_down_to_exits, rotate_induction_updates
from isel.lsr_formula import StrengthReductionPolicy
from isel.memops import MemoryLoweringPolicy, lower_memory_intrinsics
from isel.strength_reduction import strength_reduce
from llvm_ir.basic_block import Instruction
from llvm_ir.constants import (
    Constant,
    ConstantInt,
    GetElementPtrConstantExpr,
    PtrAddConstantExpr,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.gep import GEPOffset, decompose_gep
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    GetElementPtr,
    MetadataAsValue,
    Mul,
    PtrAdd,
    SExt,
    Trunc,
)
from llvm_ir.metadata import MDSpecializedNode, MDTuple, Metadata, ValueAsMetadata
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import IntegerType
from llvm_ir.values import Value


def _metadata_values(function: Function) -> list[ValueAsMetadata]:
    """Metadata references aren't represented in Value.uses."""
    seen: set[int] = set()
    values: list[ValueAsMetadata] = []

    def visit(metadata: Metadata | None) -> None:
        if metadata is None or id(metadata) in seen:
            return
        seen.add(id(metadata))
        if isinstance(metadata, ValueAsMetadata):
            values.append(metadata)
        elif isinstance(metadata, MDTuple):
            for operand in metadata.operands:
                visit(operand)
        elif isinstance(metadata, MDSpecializedNode):
            for _, operand in metadata.fields:
                visit(operand)

    for node in function.parent.metadata_nodes.values():
        visit(node)
    for named in function.parent.named_metadata:
        for node in named.operands:
            visit(node)
    for _, node in function.metadata:
        visit(node)
    for block in function:
        for instruction in block:
            for _, node in instruction.metadata:
                visit(node)
            for operand in instruction.operands:
                if isinstance(operand, MetadataAsValue):
                    visit(operand.metadata)
    return values


def isel_preparation(
    function: Function,
    data_layout: DataLayout,
    strength_reduction: StrengthReductionPolicy | None = None,
    *,
    memory: MemoryLoweringPolicy | None = None,
) -> bool:
    """Prepare `function` in place for selection; return whether IR changed.

    GEPs are lowered first, so that the arithmetic of an array index is plain
    integer code that uses the loop counter like any other user. With a
    `memory` policy, small memory intrinsics become ordinary loads/stores.
    With a target's `strength_reduction` policy, loop strength reduction follows
    (`isel/strength_reduction.py`); without, the two fixed rewrites of
    `isel/induction.py`.
    """
    lowered = lower_geps(function, data_layout)
    if memory is not None:
        lowered = lower_memory_intrinsics(function, data_layout, memory) or lowered
    if strength_reduction is not None:
        reduced = strength_reduce(function, strength_reduction)
        return lowered or reduced
    # Counting down first: a loop whose exit test then reads the new counter
    # has nothing left for the rotation to do.
    counted = count_down_to_exits(function)
    rotated = rotate_induction_updates(function)
    return lowered or counted or rotated


def lower_geps(function: Function, data_layout: DataLayout) -> bool:
    """Normalize GEPs in place to byte PtrAdds; return whether IR changed.

    The pass is target independent and idempotent. Vector-result and scalable
    GEPs are rejected; scalar pointer/index widths follow DataLayout. Index
    scalings keep the guarantees of `inbounds`/`nusw` and `nuw` as `nsw` and
    `nuw`, which strength reduction relies on; the PtrAdds are unflagged.
    Validate decomposition before mutating so a bad GEP doesn't half-lower a
    function. Constant graphs are copied, not changed in other functions or
    global initializers that happen to share them.
    """
    instructions = [inst for block in function for inst in block]
    plans: dict[GetElementPtr | GetElementPtrConstantExpr, GEPOffset] = {}
    visited: set[Value] = set()

    def validate(value: Value) -> None:
        if value in visited:
            return
        visited.add(value)
        if isinstance(value, (GetElementPtr, GetElementPtrConstantExpr)):
            plan = decompose_gep(value, data_layout)
            if isinstance(value, GetElementPtrConstantExpr) and plan.terms:
                raise LayoutError(
                    "GEP constant expression requires literal integer indices"
                )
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

    metadata_values = _metadata_values(function)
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
        new.metadata = [(kind, md) for kind, md in anchor.metadata if kind == "dbg"]
        insert_before(anchor, new)
        return new

    def constant(value: Value) -> Value:
        if value in replacements:
            return replacements[value]
        if not isinstance(value, Constant) or isinstance(value, GlobalValue):
            return value
        operands = [constant(operand) for operand in value.operands]
        if isinstance(value, GetElementPtrConstantExpr):
            plan = plans[value]
            result = operands[0]
            if plan.constant:
                result = PtrAddConstantExpr(
                    result, ConstantInt(type=plan.index_type, value=plan.constant)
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
        if not isinstance(instruction, GetElementPtr):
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
                    ConstantInt(type=plan.index_type, value=stride),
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
                PtrAdd(
                    None, base, ConstantInt(type=plan.index_type, value=plan.constant)
                ),
            )
        # Only the instructions emitted for this GEP can be the new result.
        if isinstance(base, Instruction) and base is not instruction.operands[0]:
            base.name = instruction.name
        replacements[instruction] = base
        replace_all_uses_with(instruction, base)
        erase_instruction(instruction)

    for metadata in metadata_values:
        while metadata.value in replacements:
            metadata.value = replacements[metadata.value]
    return True
