from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import cast

from ir.basic_block import BasicBlock as IRBasicBlock
from ir.function import Function as IRFunction
from ir.values import Value as IRValue
from target.registers import Register, RegisterClass

from .cconv import CallingConvention
from .machine_context import MachineContext
from .mimlir import MIFunction
from .mioperation import (
    ConstraintType,
    MIOperation,
    MIOperationName,
    MIOperationProperties,
    RegisterConstraint,
    add_mi_operand,
)
from .mlir import (
    TERMINATOR,
    Block,
    BlockArgument,
    BlockOperand,
    Operand,
    Operation,
    OpOperand,
    Value,
)


def constraint_to_type(
    ctx: MachineContext, constraint: RegisterConstraint
) -> ConstraintType:
    if isinstance(constraint, Register):
        return ctx.fixed_register_constraint(constraint)
    assert isinstance(constraint, RegisterClass)
    return ctx.register_class_constraint(constraint)


@dataclass(slots=True, frozen=True)
class WorklistItem:
    operation: Operation
    operand_number: int
    ir_value: IRValue


@dataclass(slots=True, frozen=True)
class CalleeSaved:
    entry: BlockArgument
    exit: BlockArgument


@dataclass(slots=True)
class ISelContext:
    function: MIFunction
    ir_block_map: dict[IRBasicBlock, Block]
    worklist: deque[WorklistItem]
    value_map: dict[int, Value]
    names: set[str]

    ctx: MachineContext
    arguments: list[BlockArgument]
    return_values: list[BlockArgument]
    callee_saves: list[CalleeSaved]

    entry: Block
    exit: Block


def isel_begin_function(
    ctx: MachineContext,
    calling_convention: CallingConvention,
    entry_block: IRBasicBlock,
) -> ISelContext:
    function = MIFunction()

    names = {"entry", "exit"}

    entry = Block(parent=function)
    entry.name = "entry"
    function.blocks.append(entry)

    exit = Block(parent=function)
    exit.name = "exit"
    function.blocks.append(exit)

    ir_block_map = {entry_block: entry}

    arguments: list[BlockArgument] = []
    for constraint in calling_convention.arguments:
        argument = entry.add_argument(constraint)
        argument.name = constraint.register.name
        arguments.append(argument)

    return_values: list[BlockArgument] = []
    for constraint in calling_convention.return_values:
        argument = exit.add_argument(constraint)
        argument.name = constraint.register.name
        return_values.append(argument)

    callee_saves: list[CalleeSaved] = []
    for callee_saved in calling_convention.callee_saves:
        entry_argument = entry.add_argument(callee_saved.entry)
        exit_argument = exit.add_argument(callee_saved.exit)
        entry_argument.name = callee_saved.entry.register.name
        exit_argument.name = callee_saved.exit.register.name
        callee_saves.append(
            CalleeSaved(entry=entry_argument, exit=exit_argument)
        )

    return ISelContext(
        function=function,
        ir_block_map=ir_block_map,
        worklist=deque(),
        value_map={},
        names=names,
        ctx=ctx,
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
        entry=entry,
        exit=exit,
    )


def isel_function_arguments(ctx: ISelContext, ir_function: IRFunction) -> None:
    ir_arguments = ir_function.arguments
    arguments = ctx.arguments
    value_map = ctx.value_map
    assert len(ir_arguments) == len(arguments)
    for ir_argument in ir_arguments:
        index = ir_argument.number
        value = arguments[index]
        value_map[id(ir_argument)] = value


def isel_unique_name(ctx: ISelContext, prefix: str) -> str:
    names = ctx.names
    name = prefix
    idx = 0
    while name in names:
        name = f"{name}.{idx}"
        idx += 1
    names.add(name)
    return name


def isel_block(ctx: ISelContext, ir_block: IRBasicBlock) -> Block:
    ir_block_map = ctx.ir_block_map
    block = ir_block_map.get(ir_block)
    if block is None:
        block = Block(parent=ctx.function)
        block.name = isel_unique_name(ctx, prefix=ir_block.name or "")
        ir_block_map[ir_block] = block

        # for predecessor in ir_block.predecessors:
        # isel_set_or_enqueue_block(
    return block


def isel_set_or_enqueue(
    ctx: ISelContext, operand: Operand, ir_value: IRValue
) -> None:
    assert operand.value is None
    value_map = ctx.value_map
    value = value_map.get(id(ir_value))
    if value is not None:
        if isinstance(operand, OpOperand):
            operand.set(value)
        else:
            raise Exception("TODO")
    else:
        worklist = ctx.worklist
        worklist.append(WorklistItem(operand.owner, operand.number, ir_value))


def isel_set_or_enqueue_block(
    ctx: ISelContext, operand: BlockOperand, ir_block: IRBasicBlock
) -> None:
    print(ctx)
    print(operand)
    print(ir_block)
    raise Exception("TODO")


def isel_set(
    ctx: ISelContext, operand: OpOperand, ir_value: IRValue, value: Value
) -> None:
    assert operand.value is None
    value_map = ctx.value_map
    ir_value_id = id(ir_value)
    assert ir_value_id not in value_map or value_map[ir_value_id] is value
    value_map[ir_value_id] = value
    operand.set(value)


def new_mi_operation(
    ctx: MachineContext,
    name: MIOperationName,
    block: Block,
    properties: MIOperationProperties | None = None,
) -> MIOperation:
    if properties is None:
        properties = MIOperationProperties()
    operation = MIOperation(name=name, block=block, properties=properties)
    operations = block.operations
    if name.has_trait(TERMINATOR):
        operations.append(operation)
    else:
        operations.insert(-1, operation)

    for constraint in name.out_constraints:
        type = constraint_to_type(ctx, constraint)
        operation.add_result(type)

    for constraint in name.in_constraints:
        type = constraint_to_type(ctx, constraint)
        add_mi_operand(operation, type)

    return operation


def isel_add_callee_save_return_operands(
    ctx: ISelContext, operation: MIOperation
) -> None:
    for callee_saved in ctx.callee_saves:
        entry_arg = callee_saved.entry
        exit_arg = callee_saved.exit

        constraint = cast(ConstraintType, exit_arg.type)
        add_mi_operand(operation, constraint, entry_arg)


def isel_add_operand(
    ctx: ISelContext,
    operation: MIOperation,
    constraint: ConstraintType,
    ir_value: IRValue,
) -> OpOperand:
    operand = add_mi_operand(operation, constraint)
    isel_set_or_enqueue(ctx, operand, ir_value)
    return operand
