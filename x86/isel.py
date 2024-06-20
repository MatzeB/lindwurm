from __future__ import annotations

from sys import stderr
from typing import cast

from ir.basic_block import BasicBlock as IRBasicBlock
from ir.basic_block import Instruction as IRInstruction
from ir.function import Function as IRFunction
from ir.instructions import Add as IRAdd
from ir.instructions import Phi as IRPhi
from ir.instructions import Return as IRReturn
from ir.types import FunctionType as IRFunctionType
from ir.types import IntegerType as IRIntegerType
from ir.types import PointerType as IRPointerType
from ir.types import Type as IRType
from ir.values import IntegerConstant as IRIntegerConstant
from ir.values import Value as IRValue
from isel.isel import (
    ISelContext,
    isel_add_callee_save_return_operands,
    isel_add_operand,
    isel_begin_function,
    isel_block,
    isel_enqueue_instruction,
    isel_function_arguments,
    isel_get_state_pred,
    isel_map_value,
    isel_set,
    isel_set_or_enqueue,
    new_mi_operation,
)
from isel.machine_context import MachineContext
from isel.mimlir import MIFunction
from isel.mioperation import (
    ConstraintType,
    RegisterClassConstraint,
    add_mi_block_operand,
    add_mi_operand,
)
from isel.mlir import (
    BlockArgument,
    Operation,
    OpOperand,
    Value,
    type_state,
)
from target.registers import RegisterClass

from .cconv import decide_calling_conv
from .encoding import I32IMM
from .instructions import I_RET64, I_ADD32rr, I_MOV32ri, MOV32riProperties
from .registers import CLS_GR64


def _isel_integer_constant(
    ctx: ISelContext, ir_value: IRIntegerConstant
) -> Value:
    properties = MOV32riProperties(I32IMM(ir_value.value))
    entry = ctx.entry
    operation = new_mi_operation(
        ctx.ctx, name=I_MOV32ri, block=entry, properties=properties
    )
    return operation.results[0]


def _isel_add(ctx: ISelContext, ir_value: IRAdd) -> Value:
    assert ir_value.parent is not None
    block = isel_block(ctx, ir_value.parent)
    operation = new_mi_operation(ctx.ctx, name=I_ADD32rr, block=block)
    isel_set_or_enqueue(ctx, operation.operands[0], ir_value.operands[0])
    isel_set_or_enqueue(ctx, operation.operands[1], ir_value.operands[1])
    return operation.results[0]


def _isel_value(ctx: ISelContext, ir_value: IRValue) -> Value | None:
    if isinstance(ir_value, IRIntegerConstant):
        return _isel_integer_constant(ctx, ir_value)
    if isinstance(ir_value, IRAdd):
        return _isel_add(ctx, ir_value)
    stderr.write(f"No ISEL pattern for value {id(ir_value)} / {ir_value}\n")
    return None


def _isel_return(ctx: ISelContext, ir_instruction: IRReturn) -> Operation:
    ir_block = ir_instruction.parent
    assert ir_block is not None
    block = isel_block(ctx, ir_block)
    operation = new_mi_operation(ctx.ctx, name=I_RET64, block=block)

    add_mi_block_operand(operation, ctx.exit)

    assert ctx.exit_state.index == 0
    operand = add_mi_operand(operation, type_state)
    instructions = ir_block.instructions
    _set_or_enqueue_state_pred(ctx, operand, ir_block, len(instructions) - 2)

    assert len(ctx.return_values) == len(ir_instruction.operands)
    for block_arg, ir_value in zip(ctx.return_values, ir_instruction.operands):
        constraint = cast(ConstraintType, block_arg.type)
        isel_add_operand(ctx, operation, constraint, ir_value)

    isel_add_callee_save_return_operands(ctx, operation)
    return operation


def isel_instruction(
    ctx: ISelContext, ir_instruction: IRInstruction
) -> Operation | None:
    if isinstance(ir_instruction, IRReturn):
        return _isel_return(ctx, ir_instruction)
    stderr.write(f"No ISEL pattern for instruction {ir_instruction}\n")
    return None


def _type_to_register_class_constraint(
    ctx: MachineContext, ir_type: IRType
) -> RegisterClassConstraint:
    register_class: RegisterClass
    if isinstance(ir_type, IRIntegerType):
        assert ir_type.bits <= 64
        register_class = CLS_GR64
    elif isinstance(ir_type, IRPointerType):
        register_class = CLS_GR64
    else:
        raise Exception("TODO unhandled type")
    return ctx.register_class_constraint(register_class)


def _add_block_arguments(
    ctx: ISelContext, ir_block: IRBasicBlock
) -> BlockArgument:
    block = isel_block(ctx, ir_block)
    if block == ctx.entry:
        # already added arguments earlier
        return ctx.entry_state
    state_argument = block.add_argument(type_state)
    # Map phi instructions
    for ir_instruction in ir_block.instructions:
        if not isinstance(ir_instruction, IRPhi):
            break
        constraint = _type_to_register_class_constraint(
            ctx.ctx, ir_instruction.type
        )
        argument = block.add_argument(constraint)
        isel_map_value(ctx, ir_instruction, argument)
    return state_argument


def _set_or_enqueue_state_pred(
    ctx: ISelContext,
    operand: OpOperand,
    ir_block: IRBasicBlock,
    index: int,
) -> None:
    ir_instructions = ir_block.instructions
    pred = isel_get_state_pred(ir_instructions, index)
    if pred is not None:
        isel_enqueue_instruction(ctx, operand, pred)
        return

    # Reached beginning of basic block: map phis and state
    state_argument = _add_block_arguments(ctx, ir_block)
    operand.set(state_argument)


def build_x86_function(ir_function: IRFunction) -> MIFunction:
    machine_ctx = MachineContext()
    function_type = cast(IRFunctionType, ir_function.type)
    calling_convention = decide_calling_conv(machine_ctx, function_type)
    ctx = isel_begin_function(
        ctx=machine_ctx,
        calling_convention=calling_convention,
        entry_block=ir_function.basic_blocks[0],
    )
    isel_function_arguments(ctx, ir_function)

    for ir_block in ir_function:
        if len(ir_block.successors()) == 0:
            ir_terminator = ir_block.terminator()
            assert isinstance(ir_terminator, IRReturn)
            _isel_return(ctx, ir_terminator)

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
