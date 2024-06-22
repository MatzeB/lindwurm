from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import cast

from ir.basic_block import (
    BasicBlock as IRBasicBlock,
)
from ir.basic_block import (
    Instruction as IRInstruction,
)
from ir.function import Function as IRFunction
from ir.instructions import (
    Call as IRCall,
)
from ir.instructions import (
    Load as IRLoad,
)
from ir.instructions import (
    Phi as IRPhi,
)
from ir.instructions import (
    Store as IRStore,
)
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
    RegisterClassConstraint,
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
    type_state,
)


def constraint_to_type(
    ctx: MachineContext, constraint: RegisterConstraint
) -> ConstraintType:
    if isinstance(constraint, Register):
        return ctx.fixed_register_constraint(constraint)
    assert isinstance(constraint, RegisterClass)
    return RegisterClassConstraint(constraint)


@dataclass(slots=True, frozen=True)
class WorklistItem:
    operation: Operation | None
    operand_number: int
    ir_value: IRValue
    state_dep: bool


@dataclass(slots=True, frozen=True)
class CalleeSaved:
    entry: BlockArgument
    exit: BlockArgument


@dataclass(slots=True)
class ISelContext:
    function: MIFunction
    worklist: deque[WorklistItem]
    value_map: dict[int, Value | Block]
    instructions_seen: set[int]
    names: set[str]
    ctx: MachineContext

    entry: Block
    exit: Block

    entry_state: BlockArgument
    exit_state: BlockArgument
    arguments: list[BlockArgument]
    return_values: list[BlockArgument]
    callee_saves: list[CalleeSaved]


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

    value_map: dict[int, Value | Block] = {
        id(entry_block): entry,
    }

    entry_state = entry.add_argument(type_state)
    entry_state.name = "state"

    exit_state = exit.add_argument(type_state)
    exit_state.name = "state"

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
        worklist=deque(),
        value_map=value_map,
        instructions_seen=set(),
        names=names,
        ctx=ctx,
        entry=entry,
        exit=exit,
        entry_state=entry_state,
        exit_state=exit_state,
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )


def isel_map_value(
    ctx: ISelContext, ir_value: IRValue, value: Value | Block
) -> None:
    ir_value_id = id(ir_value)
    ctx.value_map[ir_value_id] = value


def isel_function_arguments(ctx: ISelContext, ir_function: IRFunction) -> None:
    ir_arguments = ir_function.arguments
    arguments = ctx.arguments
    assert len(ir_arguments) == len(arguments)
    for ir_argument in ir_arguments:
        index = ir_argument.number
        argument = arguments[index]
        isel_map_value(ctx, ir_argument, argument)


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
    value_map = ctx.value_map
    ir_block_id = id(ir_block)
    block = value_map.get(ir_block_id)
    if block is None:
        block = Block(parent=ctx.function)
        block.name = isel_unique_name(ctx, prefix=ir_block.name or "")
        ctx.function.blocks.insert(-1, block)
        value_map[ir_block_id] = block
    else:
        assert isinstance(block, Block)
    return block


def isel_parent(ctx: ISelContext, ir_instruction: IRInstruction) -> Block:
    ir_block = ir_instruction.parent
    assert ir_block is not None
    return isel_block(ctx, ir_block)


def isel_enqueue_instruction(
    ctx: ISelContext, operand: Operand | None, ir_instruction: IRInstruction
) -> None:
    # TODO do we need a map / cache this?
    worklist = ctx.worklist
    if operand is None:
        item = WorklistItem(None, -1, ir_instruction, True)
    else:
        item = WorklistItem(operand.owner, operand.number, ir_instruction, True)
    worklist.append(item)


def ir_instruction_needs_state(ir_instruction: IRInstruction) -> bool:
    return isinstance(ir_instruction, (IRLoad, IRStore, IRCall))


def isel_get_state_pred(
    ir_instructions: list[IRInstruction], index: int
) -> IRInstruction | None:
    index -= 1
    while index >= 0:
        ir_instruction = ir_instructions[index]
        if isinstance(ir_instruction, IRPhi):
            break

        if ir_instruction_needs_state(ir_instruction):
            return ir_instruction
        index -= 1
    return None


def isel_set_or_enqueue(
    ctx: ISelContext, operand: Operand, ir_value: IRValue
) -> None:
    assert operand.value is None
    value_map = ctx.value_map
    value = value_map.get(id(ir_value))
    if value is not None:
        if isinstance(operand, OpOperand):
            assert isinstance(value, Value)
            operand.set(value)
        else:
            assert isinstance(operand, BlockOperand)
            assert isinstance(value, Block)
            operand.set(value)
    else:
        worklist = ctx.worklist
        worklist.append(
            WorklistItem(operand.owner, operand.number, ir_value, False)
        )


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
    ctx: ISelContext,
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

    machine_ctx = ctx.ctx
    for constraint in name.out_constraints:
        if constraint is None:
            continue
        type = constraint_to_type(machine_ctx, constraint)
        operation.add_result(type)

    for constraint in name.in_constraints:
        if constraint is None:
            continue
        type = constraint_to_type(machine_ctx, constraint)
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
