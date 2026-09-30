"""Worklists and value mappings for generic MIR to constrained machine MIR.

A source Graph borrows existing generic operands, block parameters, and edges.
The context builds a separate output function; target rules select demanded
values and map explicit state results. No LLVM instruction graph is rebuilt or
traversed. Scratch generic expansions use the same pattern accessors.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field

from ir.ir import (
    Block,
    BlockArgument,
    BlockEdge,
    IROperand,
    Value,
)
from isel.extension import KnownExtensions
from isel.mir_patterns import BasicBlock as GenericBasicBlock
from isel.mir_patterns import Graph as SourceGraph
from isel.mir_patterns import Instruction as GenericInstruction
from isel.mir_patterns import Switch as GenericSwitch
from isel.mir_patterns import Value as GenericValue
from isel.mir_patterns import erase_instruction
from isel.mir_state import StatePlan
from isel.switch import SwitchPlan
from llvm_ir.data_layout import DataLayout
from mir.mifunction import MIFunction
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
)
from mir.mistate import type_state
from target.registers import Register, RegisterClass

from .cconv import CallingConvention


def make_operand_constraint(
    constraint: Register | RegisterClass,
) -> FixedRegisterOperand | RegisterClassOperand:
    if isinstance(constraint, Register):
        return FixedRegisterOperand(constraint)
    assert isinstance(constraint, RegisterClass)
    return RegisterClassOperand(constraint)


def make_result_constraint(
    constraint: Register | RegisterClass,
) -> FixedRegisterResult | RegisterClassResult:
    if isinstance(constraint, Register):
        return FixedRegisterResult(constraint)
    assert isinstance(constraint, RegisterClass)
    return RegisterClassResult(constraint)


@dataclass(slots=True, frozen=True)
class Forward:
    source_value: GenericValue


@dataclass(slots=True, frozen=True)
class WorklistItem:
    pass


@dataclass(slots=True, frozen=True)
class WorklistSSAValue(WorklistItem):
    operand: IROperand
    source_value: GenericValue


@dataclass(slots=True, frozen=True)
class WorklistStateValue(WorklistItem):
    operand: IROperand | None
    instruction: GenericInstruction


@dataclass(slots=True, frozen=True)
class CalleeSaved:
    entry: BlockArgument
    exit: BlockArgument


@dataclass(slots=True)
class ISelContext:
    """The state of selecting one function. A target subclasses it for state
    of its own, with a default for every field it adds, so that
    `isel_begin_function()` can make the subclass without knowing them."""

    function: MIFunction
    source: SourceGraph
    data_layout: DataLayout
    calling_convention: CallingConvention
    worklist: deque[WorklistItem]
    low_priority_worklist: deque[WorklistItem]
    value_map: dict[GenericValue | GenericBasicBlock, Value | Block]
    state_map: dict[GenericInstruction, Value | Forward]
    names: set[str]

    entry: Block
    exit: Block

    entry_state: Value
    exit_state: BlockArgument
    arguments: list[BlockArgument]
    return_values: list[BlockArgument]
    callee_saves: list[CalleeSaved]
    # Replacement expressions/calls, outside the input function's block list.
    temporary_blocks: list[GenericBasicBlock] = field(default_factory=list, repr=False)
    # What selected values hold above their bits, if the target says
    # (isel/extension.py).
    extensions: KnownExtensions | None = None
    switch_plans: dict[GenericSwitch, SwitchPlan] = field(
        default_factory=dict, repr=False
    )
    # The members of struct values, which select to one value each: a
    # landing pad's exception pointer and selector, and phis of them.
    aggregate_parts: dict[GenericValue, tuple[Value, ...]] = field(
        default_factory=dict, repr=False
    )
    predecessor_map: dict[GenericBasicBlock, tuple[GenericBasicBlock, ...]] | None = (
        field(default=None, repr=False)
    )
    # The one ARBITRARY value of each register class (mir/arbitrary.py), and
    # under None the one of the state type.
    arbitrary: dict[RegisterClass | None, Value] = field(
        default_factory=dict, repr=False
    )
    # The flags of an instruction that computed a value in memory only,
    # updating it in place, for the comparisons of that value.
    memory_flags: dict[GenericValue, Value] = field(default_factory=dict, repr=False)
    state_plan: StatePlan = field(default_factory=StatePlan, repr=False)
    state_joins: dict[Value, Value] = field(default_factory=dict, repr=False)


def isel_begin_function[Context: ISelContext](
    context_type: type[Context],
    calling_convention: CallingConvention,
    source: SourceGraph,
    data_layout: DataLayout,
) -> Context:
    """A `context_type` for selecting `source`, with the function's
    entry and exit blocks and their arguments made. The fields a subclass
    adds keep their defaults; the target sets them afterwards."""
    function = MIFunction(container=None)

    names = {"entry", "exit"}

    entry = Block(parent=function)
    entry.name = "entry"
    function.blocks.append(entry)

    exit = Block(parent=function)
    exit.name = "exit"
    function.blocks.append(exit)

    value_map: dict[GenericValue | GenericBasicBlock, Value | Block] = {
        source.basic_blocks[0]: entry,
    }

    entry_state = entry.add_argument(type_state)
    entry_state.name = "state"

    exit_state = exit.add_argument(type_state)
    exit_state.name = "state"

    arguments: list[BlockArgument] = []
    for argument_register in calling_convention.arguments:
        constraint = FixedRegisterResult(argument_register)
        argument = entry.add_argument(constraint)
        argument.name = constraint.register.name
        arguments.append(argument)

    return_values: list[BlockArgument] = []
    for return_value_register in calling_convention.return_values:
        constraint = FixedRegisterResult(return_value_register)
        argument = exit.add_argument(constraint)
        argument.name = constraint.register.name
        return_values.append(argument)

    callee_saves: list[CalleeSaved] = []
    for callee_saved_register in calling_convention.callee_saves:
        entry_constraint = FixedRegisterResult(callee_saved_register)
        exit_constraint = FixedRegisterResult(callee_saved_register)
        entry_argument = entry.add_argument(entry_constraint)
        exit_argument = exit.add_argument(exit_constraint)
        register_name = callee_saved_register.name
        entry_argument.name = register_name
        exit_argument.name = register_name
        callee_saves.append(CalleeSaved(entry=entry_argument, exit=exit_argument))

    return context_type(
        function=function,
        source=source,
        data_layout=data_layout,
        calling_convention=calling_convention,
        worklist=deque(),
        low_priority_worklist=deque(),
        value_map=value_map,
        state_map={},
        names=names,
        entry=entry,
        exit=exit,
        entry_state=entry_state,
        exit_state=exit_state,
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )


def isel_map_value(
    ctx: ISelContext, source_value: GenericValue, value: Value | Block
) -> None:
    ctx.value_map[source_value] = value


def isel_map_state(
    ctx: ISelContext, instruction: GenericInstruction, value: Value | Forward
) -> None:
    ctx.state_map[instruction] = value


def isel_unique_name(ctx: ISelContext, prefix: str) -> str:
    names = ctx.names
    name = prefix
    idx = 0
    while name in names:
        name = f"{name}.{idx}"
        idx += 1
    names.add(name)
    return name


def isel_block(ctx: ISelContext, source_block: GenericBasicBlock) -> Block:
    value_map = ctx.value_map
    block = value_map.get(source_block)
    if block is None:
        block = Block(parent=ctx.function)
        block.name = isel_unique_name(ctx, prefix=source_block.name or "")
        ctx.function.blocks.insert(-1, block)
        value_map[source_block] = block
    else:
        assert isinstance(block, Block)
    return block


def isel_parent(ctx: ISelContext, instruction: GenericInstruction) -> Block:
    source_block = instruction.parent
    assert source_block is not None
    return isel_block(ctx, source_block)


def isel_temporary_block(
    ctx: ISelContext, anchor: GenericInstruction
) -> GenericBasicBlock:
    """Own temporary instructions selected into the same MIR block as anchor.

    Append instructions in dependency order. These blocks have no terminator
    or CFG membership, so do not put phis in them. Pure expressions can use the
    ordinary value worklist. Replacement calls must be selected explicitly with
    their original instruction as state anchor, never through the state walk.
    Operand uses are real during selection and removed by cleanup afterwards.
    """
    block = ctx.source.block(Block(parent=ctx.source.function))
    ctx.temporary_blocks.append(block)
    ctx.value_map[block] = isel_parent(ctx, anchor)
    return block


def isel_clear_temporary_blocks(ctx: ISelContext) -> None:
    """Erase the scratch instructions of `isel_temporary_block()`, also after
    a failed selection. Dropping the context is not enough: their operands
    are values of the source MIR function, whose use lists would
    keep them: later passes over the function would see uses in none of its
    blocks."""
    for block in reversed(ctx.temporary_blocks):
        for instruction in reversed(block.instructions.copy()):
            erase_instruction(instruction)
        ctx.value_map.pop(block, None)
    ctx.temporary_blocks.clear()


def isel_enqueue_state_value(
    ctx: ISelContext, operand: IROperand, instruction: GenericInstruction
) -> None:
    worklist = ctx.low_priority_worklist
    worklist.append(WorklistStateValue(operand, instruction))


def isel_enqueue_terminator(ctx: ISelContext, instruction: GenericInstruction) -> None:
    worklist = ctx.worklist
    worklist.append(WorklistStateValue(None, instruction))


def isel_set_or_enqueue(
    ctx: ISelContext, operand: IROperand, source_value: GenericValue
) -> None:
    assert operand._value is None
    value_map = ctx.value_map
    value = value_map.get(source_value)
    if value is not None:
        assert isinstance(value, Value)
        operand.set(value)
        return
    worklist = ctx.worklist
    worklist.append(WorklistSSAValue(operand, source_value))


def isel_set(
    ctx: ISelContext, operand: IROperand, source_value: GenericValue, value: Value
) -> None:
    assert operand._value is None
    value_map = ctx.value_map
    assert source_value not in value_map or value_map[source_value] is value
    value_map[source_value] = value
    operand.set(value)


def isel_add_callee_save_return_operands(ctx: ISelContext, edge: BlockEdge) -> None:
    for callee_saved in ctx.callee_saves:
        edge.add_operand(callee_saved.entry)
