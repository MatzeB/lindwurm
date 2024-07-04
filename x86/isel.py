from __future__ import annotations

from sys import stderr
from typing import cast

from ir.mifunction import MIFunction
from ir.mioperation import (
    ConstraintType,
    FixedRegisterConstraint,
    MIOperandSpec,
    MIOperation,
    ReadRegister,
    RegisterClassConstraint,
    WriteRegister,
    add_mi_block_operand,
    add_mi_operand,
    operand_constraints,
)
from ir.mlir import (
    BlockArgument,
    Operation,
    OpOperand,
    OpResult,
    Value,
    type_state,
)
from isel.isel import (
    ISelContext,
    constraint_to_type,
    isel_add_callee_save_return_operands,
    isel_add_operand,
    isel_begin_function,
    isel_block,
    isel_enqueue_instruction,
    isel_function_arguments,
    isel_get_state_pred,
    isel_map_value,
    isel_parent,
    isel_set,
    isel_set_or_enqueue,
    new_mi_operation,
)
from llvm_ir.basic_block import BasicBlock as LLVMBasicBlock
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.instructions import Add as LLVMAdd
from llvm_ir.instructions import Br as LLVMBr
from llvm_ir.instructions import ICmp as LLVMICmp
from llvm_ir.instructions import Phi as LLVMPhi
from llvm_ir.instructions import Predicate as LLVMPredicate
from llvm_ir.instructions import Return as LLVMReturn
from llvm_ir.instructions import SRem as LLVMSRem
from llvm_ir.instructions import Sub as LLVMSub
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.values import IntegerConstant as LLVMIntegerConstant
from llvm_ir.values import Value as LLVMValue
from target.registers import RegisterClass

from .cconv import decide_calling_conv
from .encoding import CCODE
from .instructions import (
    I_CDQ,
    I_JCC_1,
    I_JMP_1,
    I_RET64,
    I_ADD32rr,
    I_DIV32r,
    I_MOV32ri,
    I_SUB32rr,
    JCC_1Properties,
    MOV32riProperties,
)
from .registers import CLS_GR32, CLS_GR64, X86SubReg


def _adjust_regop_constraint(type: ConstraintType) -> None:
    if (
        not isinstance(type, RegisterClassConstraint)
        or type.register_class is not CLS_GR32
    ):
        return
    type.register_class = CLS_GR64
    type.subregister_index = X86SubReg.sub_32bit


def _isel_regop(
    ctx: ISelContext,
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    ir_value: LLVMValue,
) -> None:
    assert isinstance(operand_spec, ReadRegister)
    assert operand_spec.operand_index == len(operation.operands)
    type = constraint_to_type(operand_spec.constraint)
    _adjust_regop_constraint(type)
    operand = add_mi_operand(operation, type)
    isel_set_or_enqueue(ctx, operand, ir_value)


def _add_regop(
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    value: Value,
) -> OpOperand:
    assert isinstance(operand_spec, ReadRegister)
    assert operand_spec.operand_index == len(operation.operands)
    type = constraint_to_type(operand_spec.constraint)
    _adjust_regop_constraint(type)
    operand = add_mi_operand(operation, type)
    operand.set(value)

    return operand


def _isel_regres(
    operation: MIOperation, operand_spec: MIOperandSpec
) -> OpResult:
    assert isinstance(operand_spec, WriteRegister)
    assert operand_spec.result_index == len(operation.results)
    type = constraint_to_type(operand_spec.constraint)
    if (
        isinstance(type, RegisterClassConstraint)
        and type.register_class is CLS_GR32
    ):
        type.register_class = CLS_GR64
        type.subregister_index = X86SubReg.sub_32bit

    result = operation.add_result(type)
    tied_to = operand_spec.tied_to
    if tied_to is not None:
        constraints = operand_constraints(operation)
        operand_constraint = constraints[tied_to]
        assert isinstance(
            operand_constraint,
            (FixedRegisterConstraint, RegisterClassConstraint),
        )
        operand_constraint.tied_to = result.result_number
        assert isinstance(
            type, (FixedRegisterConstraint, RegisterClassConstraint)
        )
        type.tied_to = tied_to
    return result


def _isel_jumptarget(
    ctx: ISelContext,
    operation: Operation,
    ir_block: LLVMBasicBlock,
    ir_dest: LLVMBasicBlock,
) -> None:
    _add_block_arguments(ctx, ir_dest)
    dest = isel_block(ctx, ir_dest)
    assert len(dest.arguments) > 0
    add_mi_block_operand(operation, dest)
    state_operand = add_mi_operand(operation, type_state)
    _set_or_enqueue_state_pred(
        ctx, state_operand, ir_block, len(ir_block.instructions) - 2
    )
    for phi in ir_dest.instructions:
        if not isinstance(phi, LLVMPhi):
            break
        value = phi.get_operand_for(ir_block)
        constraint = _type_to_register_class_constraint(value.type)
        operand = add_mi_operand(operation, constraint)
        isel_set_or_enqueue(ctx, operand, value)


def _type_to_register_class_constraint(
    ir_type: LLVMType,
) -> RegisterClassConstraint:
    register_class: RegisterClass
    if isinstance(ir_type, LLVMIntegerType):
        assert ir_type.bits <= 64
        register_class = CLS_GR64
    elif isinstance(ir_type, LLVMPointerType):
        register_class = CLS_GR64
    else:
        raise Exception("TODO unhandled type")
    return RegisterClassConstraint(register_class)


def _schedule_predecessors(ctx: ISelContext, ir_block: LLVMBasicBlock) -> None:
    for ir_pred_block in ir_block.predecessors():
        ir_terminator = ir_pred_block.terminator()
        isel_enqueue_instruction(ctx, None, ir_terminator)


def _add_block_arguments(
    ctx: ISelContext, ir_block: LLVMBasicBlock
) -> BlockArgument:
    block = isel_block(ctx, ir_block)
    # Already added arguments?
    if len(block.arguments) > 0:
        if block == ctx.entry:
            return ctx.entry_state
        return block.arguments[0]
    state_argument = block.add_argument(type_state)
    # Map phi instructions
    for ir_phi in ir_block.instructions:
        if not isinstance(ir_phi, LLVMPhi):
            break
        constraint = _type_to_register_class_constraint(ir_phi.type)
        argument = block.add_argument(constraint)
        isel_map_value(ctx, ir_phi, argument)
    return state_argument


def _set_or_enqueue_state_pred(
    ctx: ISelContext,
    operand: OpOperand,
    ir_block: LLVMBasicBlock,
    index: int,
) -> None:
    ir_instructions = ir_block.instructions
    ir_state_pred = isel_get_state_pred(ir_instructions, index)
    if ir_state_pred is not None:
        isel_enqueue_instruction(ctx, operand, ir_state_pred)
        return

    # Reached beginning of basic block: map phis and state
    state_argument = _add_block_arguments(ctx, ir_block)
    operand.set(state_argument)
    _schedule_predecessors(ctx, ir_block)


LLVM_PREDICATE_TO_CCODE: dict[LLVMPredicate, CCODE] = {
    LLVMPredicate.EQ: CCODE.EQUAL,
    LLVMPredicate.NE: CCODE.NOT_EQUAL,
    LLVMPredicate.SLT: CCODE.LESS,  # Note: use SIGN for nsw variant!
    LLVMPredicate.SGT: CCODE.GREATER,
    LLVMPredicate.SLE: CCODE.LESS_EQUAL,
    LLVMPredicate.SGE: CCODE.GREATER_EQUAL,  # Note: use NOT_SIGN for nsw!
    LLVMPredicate.ULT: CCODE.BELOW,
    LLVMPredicate.UGT: CCODE.ABOVE,
    LLVMPredicate.ULE: CCODE.BELOW_EQUAL,
    LLVMPredicate.UGE: CCODE.ABOVE_EQUAL,
}


def _isel_condition(
    ctx: ISelContext, ir_cond: LLVMValue
) -> tuple[CCODE, Value]:
    if isinstance(ir_cond, LLVMICmp):
        pred = ir_cond.pred
        ccode = LLVM_PREDICATE_TO_CCODE[pred]
        block = isel_parent(ctx, ir_cond)
        operation = new_mi_operation(I_SUB32rr, block)
        _isel_regop(ctx, operation, I_SUB32rr.OP_src1, ir_cond.operands[0])
        _isel_regop(ctx, operation, I_SUB32rr.OP_src2, ir_cond.operands[1])
        _result_dst = _isel_regres(operation, I_SUB32rr.RES_dst)
        result_flags = _isel_regres(operation, I_SUB32rr.RES_EFLAGS)
        return ccode, result_flags
    raise Exception("TODO: non ICmp condition")


def _isel_br(ctx: ISelContext, ir_instruction: LLVMBr) -> None:
    ir_block = ir_instruction.parent
    assert ir_block is not None
    block = isel_block(ctx, ir_block)

    ir_operands = ir_instruction.operands
    if len(ir_operands) == 1:
        operation = new_mi_operation(I_JMP_1, block)
        ir_dest = ir_operands[0]
        assert isinstance(ir_dest, LLVMBasicBlock)
        _isel_jumptarget(ctx, operation, ir_block=ir_block, ir_dest=ir_dest)
    else:
        assert len(ir_operands) == 3
        ir_cond = ir_operands[0]
        ir_true_block = ir_operands[1]
        ir_false_block = ir_operands[2]
        assert isinstance(ir_true_block, LLVMBasicBlock)
        assert isinstance(ir_false_block, LLVMBasicBlock)
        ccode, value = _isel_condition(ctx, ir_cond)

        properties = JCC_1Properties(ccode)
        operation = new_mi_operation(I_JCC_1, block, properties)
        operand = operation.operands[0]
        assert isinstance(operand, OpOperand)
        operand.set(value)

        _isel_jumptarget(
            ctx, operation, ir_block=ir_block, ir_dest=ir_true_block
        )
        _isel_jumptarget(
            ctx, operation, ir_block=ir_block, ir_dest=ir_false_block
        )

    ctx.instructions_seen.add(id(ir_instruction))


def _isel_return(ctx: ISelContext, ir_instruction: LLVMReturn) -> None:
    ir_block = ir_instruction.parent
    assert ir_block is not None
    block = isel_block(ctx, ir_block)
    operation = new_mi_operation(I_RET64, block)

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
    ctx.instructions_seen.add(id(ir_instruction))


def _isel_integer_constant(
    ctx: ISelContext, ir_value: LLVMIntegerConstant
) -> Value:
    properties = MOV32riProperties(ir_value.value)
    entry = ctx.entry
    operation = new_mi_operation(I_MOV32ri, entry, properties)
    result_dst = _isel_regres(operation, I_MOV32ri.RES_dst)
    return result_dst


def _isel_add(ctx: ISelContext, ir_value: LLVMAdd) -> Value:
    block = isel_parent(ctx, ir_value)
    operation = new_mi_operation(I_ADD32rr, block)
    _isel_regop(ctx, operation, I_ADD32rr.OP_src1, ir_value.operands[0])
    _isel_regop(ctx, operation, I_ADD32rr.OP_src2, ir_value.operands[1])
    result_dst = _isel_regres(operation, I_ADD32rr.RES_dst)
    _isel_regres(operation, I_ADD32rr.RES_EFLAGS)
    return result_dst


def _isel_sub(ctx: ISelContext, ir_value: LLVMSub) -> Value:
    block = isel_parent(ctx, ir_value)
    operation = new_mi_operation(I_SUB32rr, block)
    _isel_regop(ctx, operation, I_SUB32rr.OP_src1, ir_value.operands[0])
    _isel_regop(ctx, operation, I_SUB32rr.OP_src2, ir_value.operands[1])
    result_dst = _isel_regres(operation, I_SUB32rr.RES_dst)
    _isel_regres(operation, I_SUB32rr.RES_EFLAGS)
    return result_dst


def _isel_srem(ctx: ISelContext, ir_value: LLVMSRem) -> Value:
    ir_lhs, ir_rhs = ir_value.operands

    block = isel_parent(ctx, ir_value)
    operation_cdq = new_mi_operation(I_CDQ, block)
    _isel_regop(ctx, operation_cdq, I_CDQ.OP_EAX, ir_lhs)

    isel_set_or_enqueue(ctx, operation_cdq.operands[0], ir_lhs)
    result_cdq_low = _isel_regres(operation_cdq, I_CDQ.RES_EAX)
    result_cdq_high = _isel_regres(operation_cdq, I_CDQ.RES_EDX)

    operation_div = new_mi_operation(I_DIV32r, block)
    _add_regop(operation_div, I_DIV32r.OP_EAX, result_cdq_low)
    _add_regop(operation_div, I_DIV32r.OP_EDX, result_cdq_high)
    _isel_regop(ctx, operation_div, I_DIV32r.OP_src1, ir_rhs)
    _result_div = _isel_regres(operation_div, I_DIV32r.RES_EAX)
    result_mod = _isel_regres(operation_div, I_DIV32r.RES_EDX)
    return result_mod


def _isel_phi(ctx: ISelContext, ir_value: LLVMPhi) -> Value:
    ir_block = ir_value.parent
    assert ir_block is not None
    _add_block_arguments(ctx, ir_block)
    value = ctx.value_map.get(id(ir_value))
    assert isinstance(value, Value)
    return value


def _isel_value(
    ctx: ISelContext, ir_value: LLVMValue, state_dep: bool
) -> Value | None:
    if state_dep:
        if isinstance(ir_value, LLVMBr):
            _isel_br(ctx, ir_value)
            return None
        if isinstance(ir_value, LLVMReturn):
            _isel_return(ctx, ir_value)
            return None
    else:
        if isinstance(ir_value, LLVMIntegerConstant):
            return _isel_integer_constant(ctx, ir_value)
        if isinstance(ir_value, LLVMAdd):
            return _isel_add(ctx, ir_value)
        if isinstance(ir_value, LLVMSub):
            return _isel_sub(ctx, ir_value)
        if isinstance(ir_value, LLVMSRem):
            return _isel_srem(ctx, ir_value)
        if isinstance(ir_value, LLVMPhi):
            return _isel_phi(ctx, ir_value)
    stderr.write(f"No ISEL pattern for value {id(ir_value)} / {ir_value}\n")
    return None


def x86_select_instructions(ir_function: LLVMFunction) -> MIFunction:
    function_type = cast(LLVMFunctionType, ir_function.type)
    calling_convention = decide_calling_conv(function_type)
    ctx = isel_begin_function(
        calling_convention=calling_convention,
        entry_block=ir_function.basic_blocks[0],
    )
    isel_function_arguments(ctx, ir_function)

    for ir_block in ir_function:
        if len(ir_block.successors()) == 0:
            ir_terminator = ir_block.terminator()
            isel_enqueue_instruction(ctx, None, ir_terminator)

    worklist = ctx.worklist
    while worklist:
        item = worklist.popleft()
        ir_value = item.ir_value
        ir_value_id = id(ir_value)

        if ir_value_id in ctx.instructions_seen:
            continue

        value = ctx.value_map.get(id(ir_value))
        if value is None:
            value = _isel_value(ctx, ir_value, item.state_dep)
            if value is None:
                continue

        operation = item.operation
        if operation is not None:
            operand = operation.operands[item.operand_number]
            assert isinstance(operand, OpOperand)
            assert isinstance(value, Value)
            isel_set(ctx, operand, ir_value, value)

    return ctx.function
