"""The caller's values of callee-saved registers, for saving them in a prologue.

The allocator treats what a callee-saved register held on entry like any other
value: it stays in its register until pressure spills it, and a reload brings
it back before a return. Where a spill slot only ever holds that value, the
prologue can save the register there instead and every epilogue restore it
(x86 pushes and pops, which also move the stack pointer).

This module finds such slots (`callee_saves()`), and once the saves and
restores are in place removes the spills, reloads and copies they replace
(`remove_spills()`, `remove_unused()`). What it needs to know of the target's
instructions and registers comes in `CalleeSaveHooks`. The target's frame
layout decides which slots are saved; its prologue/epilogue lowering emits
the instructions. The x86 design is in doc/x86_isel.md, "Pushing
callee-saved registers".
"""

from __future__ import annotations

from collections import defaultdict
from collections.abc import Callable, Iterable
from dataclasses import dataclass, field

from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OpOperand,
    Value,
)
from ir.mutate import invalidate_operation, remove_block_argument, replace_uses_with
from mir.mifunction import MIFunction
from mir.mistack import StackObject
from mir.mistate import input_state, state_result
from mir.registers import Register, assigned_register


@dataclass(frozen=True, slots=True)
class CalleeSaveHooks:
    """What the walk needs to know of a target."""

    # The callee-saved registers a function may save, in the order its
    # prologue saves them.
    order: tuple[Register, ...]
    # Whether a value occupies a whole register of those, so that it can
    # hold the caller's value of one.
    whole_register: Callable[[Value], bool]
    # The value a register-to-register copy reads, or None for an operation
    # that is no such copy.
    copy_source: Callable[[Operation], Value | None]
    # The value a spill of a whole register stores, and the value a reload
    # of one defines.
    stored_value: Callable[[Operation], Value]
    reloaded_value: Callable[[Operation], Value]


def saved_registers(
    function: MIFunction, hooks: CalleeSaveHooks
) -> frozenset[Register]:
    """The registers of `hooks.order` that `function` keeps for its caller:
    those its exit block takes back. Calling conventions choose: x86's C
    convention keeps all of them, preserve_none RBP alone."""
    kept = {assigned_register(argument) for argument in function.exit().arguments}
    return frozenset(register for register in hooks.order if register in kept)


@dataclass(slots=True)
class SpillSlot:
    """The spills filling a slot and the reloads reading it."""

    stores: list[Operation] = field(default_factory=list)
    loads: list[Operation] = field(default_factory=list)


@dataclass(slots=True)
class CalleeSave:
    """A callee-saved register, the slot the allocator saves its caller's
    value in, and every value holding that caller's value."""

    register: Register
    slot: StackObject
    values: set[Value] = field(repr=False)
    contents: Value | None = field(default=None, repr=False)


def overlaps(value: Value, register: Register) -> bool:
    assigned = assigned_register(value)
    return assigned is not None and bool(
        assigned.register_units & register.register_units
    )


type _CopyNode = Value | StackObject


def _value_inputs(
    function: MIFunction, slots: dict[StackObject, SpillSlot], hooks: CalleeSaveHooks
) -> dict[_CopyNode, list[_CopyNode | None]]:
    """The values each copy-like value takes its bits from: a copy its source,
    a block argument what each incoming edge feeds it, and a reload its
    slot. Each slot takes its bits from all its stores. None stands for
    an edge lacking the operand."""
    inputs: dict[_CopyNode, list[_CopyNode | None]] = {}
    entry = function.entry()
    for block in function.blocks:
        if block is not entry:
            for argument in block.arguments:
                if hooks.whole_register(argument):
                    inputs[argument] = [
                        edge.operands[argument.number].value
                        if argument.number < len(edge.operands)
                        else None
                        for edge in block.ins
                    ]
        for operation in block.operations:
            source = hooks.copy_source(operation)
            if source is not None and hooks.whole_register(operation.results[0]):
                inputs[operation.results[0]] = [source]
    for object_, spill in slots.items():
        if not spill.loads:
            continue
        inputs[object_] = [hooks.stored_value(store) for store in spill.stores]
        for load in spill.loads:
            inputs[hooks.reloaded_value(load)] = [object_]
    return inputs


def incoming_values(
    function: MIFunction, slots: dict[StackObject, SpillSlot], hooks: CalleeSaveHooks
) -> dict[Register, set[Value]]:
    """For each callee-saved register, the values holding what it held on
    entry: the entry argument, copies of such values, block arguments every
    edge feeds one, and reloads of slots only such values are stored to.

    Found optimistically -- every candidate qualifies until one of its inputs
    does not -- so that a value carried round a loop, through a block argument
    the back edge feeds itself, qualifies too.
    """
    inputs = _value_inputs(function, slots, hooks)
    users: dict[_CopyNode, list[_CopyNode]] = defaultdict(list)
    for value, sources in inputs.items():
        for source in sources:
            if source is not None:
                users[source].append(value)
    result: dict[Register, set[Value]] = {}
    saved = saved_registers(function, hooks)
    for argument in function.entry().arguments:
        register = assigned_register(argument)
        if register not in saved:
            continue
        # Every copy-like value starts in, whichever register it is in.
        members = set(inputs)
        members.add(argument)
        worklist = [
            value
            for value, sources in inputs.items()
            if not sources or any(source not in members for source in sources)
        ]
        while worklist:
            value = worklist.pop()
            if value not in members:
                continue
            members.discard(value)
            worklist.extend(users.get(value, ()))
        assert register is not None
        result[register] = {member for member in members if isinstance(member, Value)}
    return result


def callee_saves(
    function: MIFunction, slots: dict[StackObject, SpillSlot], hooks: CalleeSaveHooks
) -> list[CalleeSave]:
    """The callee-saved registers, in save order, with the one slot the
    allocator stores nothing but their caller's value to."""
    values = incoming_values(function, slots, hooks)
    result: list[CalleeSave] = []
    for register in hooks.order:
        members = values.get(register)
        if not members:
            continue
        owned = [
            slot
            for slot, spill in slots.items()
            if spill.stores
            and all(hooks.stored_value(store) in members for store in spill.stores)
        ]
        if len(owned) == 1:
            result.append(CalleeSave(register, owned[0], members))
    return result


def saved_value(save: CalleeSave, live: Iterable[Value]) -> Value | None:
    """The value holding the caller's value of `save.register` in that very
    register, among the values `live` at some point; None when another value
    occupies it or none does."""
    occupants = [value for value in live if overlaps(value, save.register)]
    if not occupants or any(value not in save.values for value in occupants):
        return None
    return occupants[0]


def remove_spills(slot: SpillSlot) -> None:
    """Delete the stores filling a slot the prologue now saves into."""
    for store in slot.stores:
        replace_uses_with(state_result(store), input_state(store))
        invalidate_operation(store)


def remove_unused(
    function: MIFunction, values: set[Value], hooks: CalleeSaveHooks
) -> None:
    """Delete the reloads, copies and block arguments among `values` that
    nothing needs once the epilogues restore the registers at the returns.

    Needed is what an instruction other than such a copy reads, what an edge
    feeds to a block argument outside the set or to the exit, and what feeds
    something needed. Block arguments carrying the value round a loop keep
    each other alive otherwise. The arguments of the entry and the exit are
    the ABI's and stay.
    """
    fixed = (function.entry(), function.exit())
    removable = {
        value
        for value in values
        if not (isinstance(value.owner, Block) and value.owner in fixed)
    }
    needed: set[Value] = set()
    worklist: list[Value] = []

    def need(value: Value) -> None:
        if value in removable and value not in needed:
            needed.add(value)
            worklist.append(value)

    for value in removable:
        if isinstance(value.owner, Operation) and any(
            result.uses for result in value.owner.results if result is not value
        ):
            need(value)
        for use in value.uses:
            if isinstance(use, OpOperand):
                owner = use.owner
                if not (
                    hooks.copy_source(owner) is not None
                    and owner.results[0] in removable
                ):
                    need(value)
            else:
                assert isinstance(use, BlockEdgeOperand)
                arguments = use.owner.dest.arguments
                if (
                    use.number >= len(arguments)
                    or arguments[use.number] not in removable
                ):
                    need(value)
    while worklist:
        value = worklist.pop()
        if isinstance(value.owner, Block):
            for edge in value.owner.ins:
                need(edge.operands[value.number].value)
        else:
            assert isinstance(value.owner, Operation)
            source = hooks.copy_source(value.owner)
            if source is not None:
                need(source)

    dead = removable - needed
    for value in dead:
        if isinstance(value.owner, Block):
            remove_block_argument(value)
    pending = {value.owner for value in dead if isinstance(value.owner, Operation)}
    while pending:
        unused = [
            operation
            for operation in pending
            if not any(result.uses for result in operation.results)
        ]
        assert unused, "dead copies still in use"
        for operation in unused:
            invalidate_operation(operation)
            pending.remove(operation)
