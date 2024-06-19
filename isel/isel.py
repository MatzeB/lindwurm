from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import Any

from ir.basic_block import BasicBlock
from ir.values import Value as IRValue
from target.instructions import (
    InstructionKind,
)
from target.instructions import (
    RegisterConstraint as InstructionRegisterConstraint,
)
from target.registers import Register, RegisterClass

from .cconv import CallingConvention
from .machine_context import MachineContext
from .mimlir import (
    MIFunction,
    MIOperation,
)
from .mlir import (
    Block,
    BlockArgument,
    Operation,
    OperationName,
    OpOperand,
    OpResult,
    Type,
    Value,
)


def constraint_to_type(
    ctx: MachineContext, constraint: InstructionRegisterConstraint
) -> Type:
    if isinstance(constraint, Register):
        return ctx.fixed_register_constraint(constraint)
    assert isinstance(constraint, RegisterClass)
    return ctx.register_constraint(constraint)


mi_op = OperationName("mi_op")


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
    ir_block_map: dict[BasicBlock, Block]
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
    entry_block: BasicBlock,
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
        arguments.append(argument)

    return_values: list[BlockArgument] = []
    for constraint in calling_convention.return_values:
        argument = exit.add_argument(constraint)
        return_values.append(argument)

    callee_saves: list[CalleeSaved] = []
    for callee_saved in calling_convention.callee_saves:
        entry_argument = entry.add_argument(callee_saved.entry)
        exit_argument = exit.add_argument(callee_saved.exit)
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


def isel_unique_name(ctx: ISelContext, prefix: str) -> str:
    names = ctx.names
    name = prefix
    idx = 0
    while name in names:
        name = f"{name}.{idx}"
        idx += 1
    names.add(name)
    return name


def isel_block(ctx: ISelContext, bb: BasicBlock) -> Block:
    ir_block_map = ctx.ir_block_map
    block = ir_block_map.get(bb)
    if block is None:
        block = Block(parent=ctx.function)
        block.name = isel_unique_name(ctx, prefix=bb.name or "")
        ir_block_map[bb] = block
    return block


def isel_set_or_enqueu(
    ctx: ISelContext, operand: OpOperand, ir_value: IRValue
) -> None:
    assert operand.value is None
    value_map = ctx.value_map
    value = value_map.get(id(ir_value))
    if value is not None:
        operand.set(value)
    else:
        worklist = ctx.worklist
        worklist.append(WorklistItem(operand.owner, operand.number, ir_value))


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
    kind: InstructionKind,
    block: Block,
    data: Any | None = None,
) -> MIOperation:
    node = MIOperation(name=mi_op, kind=kind, block=block, data=data)
    block.operations.append(node)
    results = node.results
    for index, constraint in enumerate(kind.out_constraints):
        type = constraint_to_type(ctx, constraint)
        result = OpResult(type=type, owner=node, result_number=index)
        results.append(result)
    operand_constraints = node.operand_constraints
    operands = node.operands
    for index, constraint in enumerate(kind.in_constraints):
        operand = OpOperand(owner=node, value=None, number=index)
        operands.append(operand)
        type = constraint_to_type(ctx, constraint)
        operand_constraints.append(type)
    return node


def isel_add_callee_save_return_operands(
    ctx: ISelContext, operation: MIOperation
) -> None:
    for callee_saved in ctx.callee_saves:
        entry_arg = callee_saved.entry
        exit_arg = callee_saved.exit

        constraint = exit_arg.type
        operation.add_register_operand(constraint, entry_arg)


def isel_add_register_operand(
    ctx: ISelContext,
    operation: MIOperation,
    constraint: Type,
    ir_value: IRValue,
) -> OpOperand:
    operand = operation.add_register_operand(constraint)
    isel_set_or_enqueu(ctx, operand, ir_value)
    return operand
