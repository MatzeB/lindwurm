from __future__ import annotations

from sys import stderr
from typing import cast

from ir.function import Function
from ir.instruction import Instruction, Return
from ir.types import FunctionType
from ir.values import IntegerConstant
from ir.values import Value as IRValue
from isel.isel import (
    ISelContext,
    isel_add_callee_save_return_operands,
    isel_add_register_operand,
    isel_begin_function,
    isel_block,
    isel_set,
    new_mi_operation,
)
from isel.machine_context import MachineContext
from isel.mimlir import MIFunction
from isel.mlir import Operation, OpOperand, Value

from .cconv import decide_calling_conv
from .encoding import I32IMM
from .instructions import I_RET64, D_MOV32ri, I_MOV32ri


def _isel_integer_constant(
    ctx: ISelContext, ir_value: IntegerConstant
) -> Value:
    data = D_MOV32ri(I32IMM(ir_value.value))
    entry = ctx.entry
    operation = new_mi_operation(
        ctx.ctx, kind=I_MOV32ri, block=entry, data=data
    )
    return operation.results[0]


def _isel_value(ctx: ISelContext, ir_value: IRValue) -> Value | None:
    if isinstance(ir_value, IntegerConstant):
        return _isel_integer_constant(ctx, ir_value)
    stderr.write(f"No ISEL pattern for value {ir_value}\n")
    return None


def _isel_return(ctx: ISelContext, instruction: Return) -> Operation:
    bb = instruction.parent
    assert bb is not None
    block = isel_block(ctx, bb)
    operation = new_mi_operation(ctx.ctx, kind=I_RET64, block=block)

    operation.add_block_operand(ctx.exit)

    assert len(ctx.return_values) == len(instruction.operands)
    for block_arg, ir_value in zip(ctx.return_values, instruction.operands):
        isel_add_register_operand(ctx, operation, block_arg.type, ir_value)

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

    for bb in ir_function:
        if len(bb.successors) == 0:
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
