from __future__ import annotations

from sys import stderr
from typing import cast

from ir.basic_block import Instruction
from ir.function import Function
from ir.instructions import Add, Return
from ir.types import FunctionType
from ir.values import IntegerConstant
from ir.values import Value as IRValue
from isel.isel import (
    ISelContext,
    isel_add_callee_save_return_operands,
    isel_add_operand,
    isel_begin_function,
    isel_block,
    isel_function_arguments,
    isel_set,
    isel_set_or_enqueue,
    new_mi_operation,
)
from isel.machine_context import MachineContext
from isel.mimlir import MIFunction
from isel.mioperation import ConstraintType, add_mi_block_operand
from isel.mlir import Operation, OpOperand, Value

from .cconv import decide_calling_conv
from .encoding import I32IMM
from .instructions import I_RET64, I_ADD32rr, I_MOV32ri, MOV32riProperties


def _isel_integer_constant(
    ctx: ISelContext, ir_value: IntegerConstant
) -> Value:
    properties = MOV32riProperties(I32IMM(ir_value.value))
    entry = ctx.entry
    operation = new_mi_operation(
        ctx.ctx, name=I_MOV32ri, block=entry, properties=properties
    )
    return operation.results[0]


def _isel_add(ctx: ISelContext, ir_value: Add) -> Value:
    assert ir_value.parent is not None
    block = isel_block(ctx, ir_value.parent)
    operation = new_mi_operation(ctx.ctx, name=I_ADD32rr, block=block)
    isel_set_or_enqueue(ctx, operation.operands[0], ir_value.operands[0])
    isel_set_or_enqueue(ctx, operation.operands[1], ir_value.operands[1])
    return operation.results[0]


def _isel_value(ctx: ISelContext, ir_value: IRValue) -> Value | None:
    if isinstance(ir_value, IntegerConstant):
        return _isel_integer_constant(ctx, ir_value)
    if isinstance(ir_value, Add):
        return _isel_add(ctx, ir_value)
    stderr.write(f"No ISEL pattern for value {id(ir_value)} / {ir_value}\n")
    return None


def _isel_return(ctx: ISelContext, instruction: Return) -> Operation:
    bb = instruction.parent
    assert bb is not None
    block = isel_block(ctx, bb)
    operation = new_mi_operation(ctx.ctx, name=I_RET64, block=block)

    add_mi_block_operand(operation, ctx.exit)

    assert len(ctx.return_values) == len(instruction.operands)
    for block_arg, ir_value in zip(ctx.return_values, instruction.operands):
        constraint = cast(ConstraintType, block_arg.type)
        isel_add_operand(ctx, operation, constraint, ir_value)

    isel_add_callee_save_return_operands(ctx, operation)
    return operation


def isel_instruction(
    ctx: ISelContext, instruction: Instruction
) -> Operation | None:
    if isinstance(instruction, Return):
        return _isel_return(ctx, instruction)
    stderr.write(f"No ISEL pattern for instruction {instruction}\n")
    return None


def build_x86_function(ir_function: Function) -> MIFunction:
    machine_ctx = MachineContext()
    function_type = cast(FunctionType, ir_function.type)
    calling_convention = decide_calling_conv(machine_ctx, function_type)
    ctx = isel_begin_function(
        ctx=machine_ctx,
        calling_convention=calling_convention,
        entry_block=ir_function.basic_blocks[0],
    )
    isel_function_arguments(ctx, ir_function)

    for bb in ir_function:
        if len(bb.successors()) == 0:
            ir_terminator = bb.terminator()
            isel_instruction(ctx, ir_terminator)

    worklist = ctx.worklist
    while worklist:
        item = worklist.popleft()
        ir_value = item.ir_value

        value = _isel_value(ctx, ir_value)
        if value is None:
            continue

        operand = item.operation.operands[item.operand_number]
        assert isinstance(operand, OpOperand)
        isel_set(ctx, operand, ir_value, value)

    return ctx.function
