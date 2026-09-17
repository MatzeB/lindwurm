from __future__ import annotations

from dataclasses import dataclass
from typing import cast

from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    OpOperand,
    OpResult,
    Region,
    Value,
)
from ir.mutate import invalidate_operation, replace_uses_with
from isel.isel import new_mi_operation
from mir.mioperation import (
    AntiDependencyState,
    MIOperandSpec,
    ReadRegister,
    ReadState,
    WriteRegister,
    WriteState,
)
from mir.traits import KEEP
from scheduler.schedule import block_rpo
from x86.isel import add_reg_op, add_reg_res

from .instructions import (
    CMP32riProperties,
    I_CMP32ri,
    I_CMP32rr,
    I_CMP64ri32,
    I_CMP64rr,
    I_MOV32ri,
    I_NEG32r,
    I_SUB32ri,
    I_SUB32rr,
    I_SUB64ri32,
    I_SUB64rr,
    I_TEST32rr,
    I_TEST64rr,
    MOV32riProperties,
    SUB32riProperties,
    SUB64ri32Properties,
)
from .mutate import invert_ccode_uses

DEBUG = False


@dataclass(slots=True)
class CombineContext:
    iteration: int


def operand_value(operation: Operation, spec: MIOperandSpec) -> Value:
    assert isinstance(spec, (ReadRegister, ReadState))
    value = operation.operands[spec.operand_index].value
    assert isinstance(value, Value)
    return value


def result(operation: Operation, spec: MIOperandSpec) -> OpResult:
    assert isinstance(spec, (WriteRegister, WriteState, AntiDependencyState))
    return operation.results[spec.result_index]


def _combine_sub32ri(operation: Operation) -> Operation | None:
    op = I_SUB32ri
    result_value = result(operation, op.RES_dst)
    if result_value.uses:
        return None

    properties = cast(SUB32riProperties, operation.properties)
    src1 = operand_value(operation, op.OP_src1)
    result_flags = result(operation, op.RES_EFLAGS)

    # Attempt to merge with inverted SUB
    for use in src1.uses:
        if not isinstance(use, OpOperand):
            continue
        owner = use.owner
        if owner.name is I_SUB32rr:
            owner_src1 = operand_value(owner, I_SUB32rr.OP_src1)
            owner_src2 = operand_value(owner, I_SUB32rr.OP_src2)
            if isinstance(owner_src1, OpResult):
                owner_src1_owner = owner_src1.owner
                if owner_src1_owner.name is I_MOV32ri:
                    assert owner_src2 is src1
                    src1_properties = cast(
                        MOV32riProperties, owner_src1_owner.properties
                    )
                    if src1_properties.src == properties.src2:
                        owner_result_flags = result(owner, I_SUB32rr.RES_EFLAGS)
                        invert_ccode_uses(result_flags)
                        replace_uses_with(result_flags, owner_result_flags)
                        invalidate_operation(operation)
                        # TODO: Shouldn't we better create a special value to
                        # identify merged nodes?
                        return owner

    block = operation.block
    if properties.src2 == 0:
        new_op = I_TEST32rr
        new_operation = new_mi_operation(new_op, block)
        add_reg_op(new_operation, new_op.OP_src1, src1)
        add_reg_op(new_operation, new_op.OP_src2, src1)
        new_result_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
        replace_uses_with(result_flags, new_result_flags)
        invalidate_operation(operation)
        return new_operation

    new_op = I_CMP32ri
    new_properties = CMP32riProperties(src2=properties.src2)
    new_operation = new_mi_operation(new_op, block, new_properties)
    add_reg_op(new_operation, new_op.OP_src1, src1)
    new_result_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
    replace_uses_with(result_flags, new_result_flags)
    invalidate_operation(operation)
    return new_operation


def _combine_sub32rr(ctx: CombineContext, operation: Operation) -> Operation | None:
    op = I_SUB32rr
    result_value = result(operation, op.RES_dst)

    if ctx.iteration >= 1:
        src1 = operand_value(operation, op.OP_src1)
        if isinstance(src1, OpResult):
            src1_owner = src1.owner
            if (
                src1_owner.name is I_MOV32ri
                and cast(MOV32riProperties, src1_owner.properties).src == 0
            ):
                src2 = operand_value(operation, op.OP_src2)
                result_flags = result(operation, op.RES_EFLAGS)
                block = operation.block
                new_op = I_NEG32r
                new_operation = new_mi_operation(new_op, block)
                add_reg_op(new_operation, new_op.OP_src1, src2)
                new_result_value = add_reg_res(new_operation, new_op.RES_dst)
                new_result_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
                replace_uses_with(result_value, new_result_value)
                replace_uses_with(result_flags, new_result_flags)
                invalidate_operation(operation)
                return new_operation

    if result_value.uses:
        return None
    result_flags = result(operation, op.RES_EFLAGS)
    new_op = I_CMP32rr
    block = operation.block
    new_operation = new_mi_operation(new_op, block)
    src1 = operand_value(operation, op.OP_src1)
    src2 = operand_value(operation, op.OP_src2)
    add_reg_op(new_operation, new_op.OP_src1, src1)
    add_reg_op(new_operation, new_op.OP_src2, src2)
    new_result_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
    replace_uses_with(result_flags, new_result_flags)
    invalidate_operation(operation)
    return new_operation


def _combine_sub64(operation: Operation) -> Operation | None:
    """A flags-only subtraction must not force a destructive register write."""
    op = operation.name
    assert op is I_SUB64ri32 or op is I_SUB64rr
    if result(operation, op.RES_dst).uses:
        return None
    lhs = operand_value(operation, op.OP_src1)
    flags = result(operation, op.RES_EFLAGS)
    if op is I_SUB64ri32:
        immediate = cast(SUB64ri32Properties, operation.properties).src2
        if immediate == 0:
            new_op = I_TEST64rr
            new_operation = new_mi_operation(new_op, operation.block)
            add_reg_op(new_operation, new_op.OP_src1, lhs)
            add_reg_op(new_operation, new_op.OP_src2, lhs)
        else:
            new_op = I_CMP64ri32
            new_operation = new_mi_operation(
                new_op, operation.block, new_op.properties_type(src2=immediate)
            )
            add_reg_op(new_operation, new_op.OP_src1, lhs)
    else:
        new_op = I_CMP64rr
        new_operation = new_mi_operation(new_op, operation.block)
        add_reg_op(new_operation, new_op.OP_src1, lhs)
        add_reg_op(new_operation, new_op.OP_src2, operand_value(operation, op.OP_src2))
    new_flags = add_reg_res(new_operation, new_op.RES_EFLAGS)
    replace_uses_with(flags, new_flags)
    invalidate_operation(operation)
    return new_operation


def _combine_operation(ctx: CombineContext, operation: Operation) -> Operation | None:
    op = operation.name
    if op is I_SUB32rr:
        return _combine_sub32rr(ctx, operation)
    if op is I_SUB32ri:
        return _combine_sub32ri(operation)
    if op is I_SUB64ri32 or op is I_SUB64rr:
        return _combine_sub64(operation)

    no_use = True
    for result in operation.results:
        if result.uses:
            no_use = False
            break
    if no_use and not operation.has_trait(TERMINATOR) and not operation.has_trait(KEEP):
        assert operation._block is not None
        if DEBUG:
            print(f"Removing unused {operation.name}")
        invalidate_operation(operation)
        # TODO: return marker about operation removal
        return None

    return None


def _combine_block(block: Block) -> None:
    # TODO: better strategy than just 3 rounds...

    ctx = CombineContext(0)
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)

    ctx.iteration += 1
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)

    ctx.iteration += 1
    operations = block_rpo(block.operations)
    for operation in operations:
        _combine_operation(ctx, operation)


def x86_combine(region: Region) -> None:
    for block in region.blocks:
        _combine_block(block)
