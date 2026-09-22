from __future__ import annotations

from dataclasses import dataclass
from typing import cast

from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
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
    I_MOV32ri,
    I_NEG32r,
    I_SUB32rr,
    MOV32riProperties,
)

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

    return None


def _combine_operation(ctx: CombineContext, operation: Operation) -> Operation | None:
    op = operation.name
    if op is I_SUB32rr:
        return _combine_sub32rr(ctx, operation)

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
