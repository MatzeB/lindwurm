"""Worklists and value mappings for generic MIR to constrained machine MIR.

The source is the existing generic MIR function.
The context builds a separate output function; target rules select demanded
values and map explicit state results. No LLVM instruction graph is rebuilt or
traversed. Data worklist entries hold MIR Values; state entries hold Operations.
LLVM constants remain operation payloads and never enter these queues. Generic
expansions finish before this context is created.

Function-level layout queries require an owning MIR module.
"""

from __future__ import annotations

from collections import deque
from dataclasses import dataclass, field, replace

from ir.ir import (
    INVALID_VALUE,
    Block,
    BlockEdge,
    Operand,
    Operation,
    Value,
)
from isel import matchers as g
from llvm_ir.data_layout import DataLayout
from mir.mifunction import (
    COLD,
    HOT_ENTRY,
    NEVER_ENTERED,
    PROFILED,
    MIFunction,
    block_address,
    get_value_name,
    has_no_edge_hoist,
    is_abnormal_entry,
    is_landing_pad,
    landing_pad_actions,
    set_abnormal_entry,
    set_block_address,
    set_landing_pad,
    set_no_edge_hoist,
    set_value_name,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    RegisterValueType,
)
from mir.mistate import type_state
from mir.pseudo_probe import block_probes, set_block_probes
from mir.registers import Register, RegisterClass

from .calling_convention import CallingConvention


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
    """Select this source MIR value instead, for either data or state."""

    source_value: Value


@dataclass(slots=True, frozen=True)
class WorklistItem:
    pass


@dataclass(slots=True, frozen=True)
class WorklistSSAValue(WorklistItem):
    operand: Operand
    source_value: Value


@dataclass(slots=True, frozen=True)
class WorklistStateValue(WorklistItem):
    operand: Operand | None
    instruction: Operation


@dataclass(slots=True, frozen=True)
class CalleeSaved:
    entry: Value
    exit: Value


@dataclass(slots=True)
class ISelContext:
    """The state of selecting one function. A target subclasses it for state
    of its own, with a default for every field it adds, so that
    `isel_begin_function()` can make the subclass without knowing them."""

    function: MIFunction
    source: MIFunction
    data_layout: DataLayout
    calling_convention: CallingConvention
    worklist: deque[WorklistItem]
    low_priority_worklist: deque[WorklistItem]
    value_map: dict[Value | Block, Value | Block]
    # None for a selected terminator that hands on no state.
    state_map: dict[Operation, Value | Forward | None]

    entry: Block
    exit: Block

    entry_state: Value
    exit_state: Value
    arguments: list[Value]
    return_values: list[Value]
    callee_saves: list[CalleeSaved]
    # Scalar parts of logical values: struct members (including landing
    # pads), wide integer words, and block arguments carrying either.
    aggregate_parts: dict[Value, tuple[Value, ...]] = field(
        default_factory=dict, repr=False
    )
    # The function's ARBITRARY_STATE, once selection needs it
    # (mir/arbitrary.py).
    arbitrary_state: Value | None = field(default=None, repr=False)
    # The flags of an instruction that computed a value in memory only,
    # updating it in place, for the comparisons of that value.
    memory_flags: dict[Value, Value] = field(default_factory=dict, repr=False)
    state_joins: dict[Value, Value] = field(default_factory=dict, repr=False)


def _copy_function_metadata(source: MIFunction, selected: MIFunction) -> None:
    """Carry the declaration, source metadata and profile through selection."""
    selected.name = source.name
    selected.declaration = source.declaration
    selected.attributes = source.attributes
    selected.section_prefix = source.section_prefix
    selected.personality = source.personality
    selected.block_addresses = source.block_addresses
    selected.debug = source.debug
    selected.profile_counts = source.profile_counts
    for profile_property in (PROFILED, NEVER_ENTERED, HOT_ENTRY, COLD):
        if source.has_property(profile_property):
            selected.add_property(profile_property)


def isel_begin_function[Context: ISelContext](
    context_type: type[Context],
    calling_convention: CallingConvention,
    source: MIFunction,
) -> Context:
    """A `context_type` for selecting `source`, with the function's
    metadata and profile preserved and the entry and exit blocks made.
    The fields a subclass adds keep their defaults.
    The target sets them afterwards."""
    data_layout = source.data_layout
    function = MIFunction(container=None)
    _copy_function_metadata(source, function)

    entry = Block(parent=function)
    set_value_name(entry, "entry")
    set_block_probes(entry, block_probes(source.entry()))
    function.blocks.append(entry)

    exit = Block(parent=function)
    set_value_name(exit, "exit")
    function.blocks.append(exit)

    value_map: dict[Value | Block, Value | Block] = {source.entry(): entry}

    entry_state = entry.add_argument(type_state)

    exit_state = exit.add_argument(type_state)

    arguments: list[Value] = []
    for argument_register in calling_convention.arguments:
        constraint = FixedRegisterResult(argument_register)
        argument = entry.add_argument(constraint)
        arguments.append(argument)

    return_values: list[Value] = []
    for index, return_value_register in enumerate(
        calling_convention.return_values, start=1
    ):
        constraint = FixedRegisterResult(return_value_register)
        source_type = (
            source.exit().arguments[index].type
            if index < len(source.exit().arguments)
            else None
        )
        if (
            isinstance(source_type, RegisterValueType)
            and source_type.register_constraint is not None
        ):
            constraint = replace(source_type.register_constraint)
        argument = exit.add_argument(constraint)
        return_values.append(argument)

    callee_saves: list[CalleeSaved] = []
    for callee_saved_register in calling_convention.callee_saves:
        entry_constraint = FixedRegisterResult(callee_saved_register)
        exit_constraint = FixedRegisterResult(callee_saved_register)
        entry_argument = entry.add_argument(entry_constraint)
        exit_argument = exit.add_argument(exit_constraint)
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
        entry=entry,
        exit=exit,
        entry_state=entry_state,
        exit_state=exit_state,
        arguments=arguments,
        return_values=return_values,
        callee_saves=callee_saves,
    )


def isel_map_value(
    ctx: ISelContext, source_value: Value | Operation, value: Value | Block
) -> None:
    ctx.value_map[g.result_value(source_value)] = value


def isel_map_state(
    ctx: ISelContext, instruction: Operation, value: Value | Forward | None
) -> None:
    ctx.state_map[instruction] = value


def isel_block(ctx: ISelContext, source_block: Block) -> Block:
    value_map = ctx.value_map
    block = value_map.get(source_block)
    if block is None:
        block = Block(parent=ctx.function)
        set_value_name(block, get_value_name(source_block))
        if has_no_edge_hoist(source_block):
            set_no_edge_hoist(block)
        if (label := block_address(source_block)) is not None:
            set_block_address(block, label)
        if is_landing_pad(source_block):
            set_landing_pad(block, landing_pad_actions(source_block))
        if is_abnormal_entry(source_block):
            set_abnormal_entry(block)
        set_block_probes(block, block_probes(source_block))
        ctx.function.blocks.insert(-1, block)
        value_map[source_block] = block
    else:
        assert isinstance(block, Block)
    return block


def isel_parent(ctx: ISelContext, instruction: Operation) -> Block:
    source_block = instruction.block
    return isel_block(ctx, source_block)


def isel_enqueue_state_value(
    ctx: ISelContext, operand: Operand, instruction: Operation
) -> None:
    worklist = ctx.low_priority_worklist
    worklist.append(WorklistStateValue(operand, instruction))


def isel_enqueue_terminator(ctx: ISelContext, instruction: Operation) -> None:
    worklist = ctx.worklist
    worklist.append(WorklistStateValue(None, instruction))


def isel_set_or_enqueue(
    ctx: ISelContext, operand: Operand, source_value: Value
) -> None:
    assert operand.value is INVALID_VALUE
    value_map = ctx.value_map
    value = value_map.get(source_value)
    if value is not None:
        assert isinstance(value, Value)
        operand.set(value)
        return
    worklist = ctx.worklist
    worklist.append(WorklistSSAValue(operand, source_value))


def isel_set(
    ctx: ISelContext, operand: Operand, source_value: Value, value: Value
) -> None:
    assert operand.value is INVALID_VALUE
    value_map = ctx.value_map
    assert source_value not in value_map or value_map[source_value] is value
    value_map[source_value] = value
    operand.set(value)


def isel_add_callee_save_return_operands(ctx: ISelContext, edge: BlockEdge) -> None:
    for callee_saved in ctx.callee_saves:
        edge.add_operand(callee_saved.entry)
