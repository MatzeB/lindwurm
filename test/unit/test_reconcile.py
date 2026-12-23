"""Reconcile parallel edge transfers with target-independent stub registers.

The trace checks the emitted copies, spills, reloads and rematerializations;
operand checks ensure the new SSA definitions retain the target registers.
The helpers also support other allocator unit tests.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field

import pytest

from ir.ir import Block, BlockEdgeOperand, Operation, OperationName, Value
from mir.mioperation import RegisterClassResult
from mir.mistack import StackObject
from mir.registers import Register, RegisterClass, assigned_register
from regalloc.context import AllocState, CommutationInfo, RegAllocContext, Transfer
from regalloc.reconcile import reconcile_edge


def _register(name: str, unit: int) -> Register:
    return Register(name=name, register_units=1 << unit, asmname=name, sub_registers={})


R0 = _register("r0", 0)
R1 = _register("r1", 1)
R2 = _register("r2", 2)
R3 = _register("r3", 3)
ALL_REGISTERS = (R0, R1, R2, R3)

CLS = RegisterClass(
    name="cls",
    register_units=sum(register.register_units for register in ALL_REGISTERS),
    allocatable=True,
    alignment=8,
    size_bits=64,
    members=ALL_REGISTERS,
)

STUB_OP = OperationName("stub")


@dataclass(slots=True)
class Trace:
    """Names for the values in play and the instructions emitted so far."""

    names: dict[Value, str] = field(default_factory=dict)
    emitted: list[str] = field(default_factory=list)
    slots: dict[StackObject, str] = field(default_factory=dict)
    created: int = 0

    def new_slot(self, stack_object: StackObject, name: str | None = None) -> None:
        self.created += 1
        self.slots[stack_object] = name or f"slot{self.created}"

    def value(self, name: str, register: Register | None = None) -> Value:
        constraint = RegisterClassResult(CLS)
        if register is not None:
            constraint._register = register
        value = Block().add_argument(constraint)
        self.names[value] = name
        return value

    def rematerializable_value(self, name: str) -> Value:
        operation = Operation(STUB_OP)
        value = operation.add_result(RegisterClassResult(CLS))
        self.names[value] = name
        return value

    def new_value(self, prefix: str) -> Value:
        self.created += 1
        return self.value(f"{prefix}{self.created}")

    def name(self, value: Value) -> str:
        return "%" + self.names.get(value, "?")

    def slot(self, stack_object: StackObject) -> str:
        return self.slots.get(stack_object, "?")

    def register(self, value: Value) -> str:
        value_type = value.type
        assert isinstance(value_type, RegisterClassResult)
        register = value_type._register
        return "$" + register.name if register is not None else "-"


def _context(trace: Trace, *, can_swap: bool = True) -> RegAllocContext:
    def make_copy(
        before: Operation, value: Value, register_class: RegisterClass | None = None
    ) -> Value:
        del before, register_class
        copy = trace.new_value("c")
        trace.emitted.append(
            f"mov {trace.name(copy)}, {trace.name(value)}:{trace.register(value)}"
        )
        return copy

    def make_spill_slot(value: Value) -> StackObject:
        del value
        stack_object = StackObject(size_bytes=8, alignment=8)
        trace.new_slot(stack_object)
        return stack_object

    def spill(before: Operation, value: Value, stack_object: StackObject) -> Value:
        del before
        trace.emitted.append(
            f"store {trace.slot(stack_object)}, "
            f"{trace.name(value)}:{trace.register(value)}"
        )
        return trace.new_value("s")

    def reload(before: Operation, stack_object: StackObject) -> Value:
        del before
        loaded = trace.new_value("l")
        trace.emitted.append(f"load {trace.name(loaded)}, {trace.slot(stack_object)}")
        return loaded

    def rematerialize(before: Operation, value: Value) -> Value:
        del before
        rematerialized = trace.new_value("r")
        trace.emitted.append(f"remat {trace.name(rematerialized)}, {trace.name(value)}")
        return rematerialized

    def can_commute(operation: Operation) -> tuple[CommutationInfo, ...]:
        del operation
        return ()

    def swap(before: Operation, first: Value, second: Value) -> tuple[Value, Value]:
        del before
        first_moved = trace.new_value("x")
        second_moved = trace.new_value("x")
        trace.emitted.append(
            f"swap {trace.name(first_moved)} {trace.name(second_moved)}, "
            f"{trace.name(first)}:{trace.register(first)} "
            f"{trace.name(second)}:{trace.register(second)}"
        )
        return first_moved, second_moved

    ctx = RegAllocContext(
        liveness={},
        unallocatable_units=0,
        unallocatable_modeled=set(),
        make_copy=make_copy,
        rematerialize=rematerialize,
        can_commute=can_commute,
        make_spill_slot=make_spill_slot,
        spill=spill,
        reload=reload,
    )
    if can_swap:
        ctx.swap = swap
    return ctx


def _in_memory(ctx: RegAllocContext, trace: Trace, value: Value) -> Value:
    """Give `value` a slot, as if it had been spilled earlier."""
    stack_object = StackObject(size_bytes=8, alignment=8)
    trace.new_slot(stack_object, f"slot.{trace.names[value]}")
    ctx.spill_infos[value] = stack_object
    return value


type Edge = tuple[AllocState, AllocState, list[Transfer], set[Register]]
"""The two ends of an edge, what has to cross it, and untouchable registers."""

type Case = Callable[[RegAllocContext, Trace], Edge]


def _operand(value: Value) -> BlockEdgeOperand:
    """An edge operand pointing at `value`, to watch it get repointed."""
    return Block().add_successor(Block()).add_operand(value)


def case_nothing_to_do(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    a = trace.value("a", R0)
    b = trace.value("b", R1)
    source = AllocState(register={a: R0, b: R1})
    target = AllocState(register={a: R0, b: R1})
    return source, target, [Transfer(a, a), Transfer(b, b)], set()


def case_store_and_load(ctx: RegAllocContext, trace: Trace) -> Edge:
    # %a goes to an argument with a slot of its own, which the edge stores.
    # Into the slot %a itself has, the edge would only record that the slot
    # is needed and leave the store to deferred placement
    # (test_deferred_edge_store_records_where_the_slot_is_needed).
    a = trace.value("a", R0)
    argument = trace.value("arg")
    b = trace.value("b", R1)
    _in_memory(ctx, trace, b)
    source = AllocState(register={a: R0}, in_memory={b})
    target = AllocState(register={b: R1}, in_memory={argument})
    return source, target, [Transfer(a, argument), Transfer(b, b)], set()


def case_already_in_memory(ctx: RegAllocContext, trace: Trace) -> Edge:
    a = trace.value("a", R0)
    _in_memory(ctx, trace, a)
    # In a register and in its slot; the successor only wants the slot, and a
    # value is written once, so the store can be skipped.
    source = AllocState(register={a: R0}, in_memory={a})
    target = AllocState(in_memory={a})
    return source, target, [Transfer(a, a)], set()


def case_block_argument_move(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    outgoing = trace.value("out", R0)
    argument = trace.value("arg", R1)
    source = AllocState(register={outgoing: R0})
    target = AllocState(register={argument: R1})
    transfer = Transfer(outgoing, argument, _operand(outgoing))
    return source, target, [transfer], set()


def case_block_argument_demoted(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    outgoing = trace.value("out", R0)
    argument = trace.value("arg")
    source = AllocState(register={outgoing: R0})
    target = AllocState(in_memory={argument})
    # A demoted argument has no operand left; the store is all that is needed.
    return source, target, [Transfer(outgoing, argument)], set()


def case_swap(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    a = trace.value("a", R0)
    b = trace.value("b", R1)
    arg_a = trace.value("arg.a", R1)
    arg_b = trace.value("arg.b", R0)
    source = AllocState(register={a: R0, b: R1})
    target = AllocState(register={arg_a: R1, arg_b: R0})
    transfers = [
        Transfer(a, arg_a, _operand(a)),
        Transfer(b, arg_b, _operand(b)),
    ]
    return source, target, transfers, set()


def case_swap_without_scratch(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    # r2 and r3 hold values that stay where they are, so no register is free
    # to take one of a and b out of the way.
    a = trace.value("a", R0)
    b = trace.value("b", R1)
    c = trace.value("c", R2)
    d = trace.value("d", R3)
    arg_a = trace.value("arg.a", R1)
    arg_b = trace.value("arg.b", R0)
    source = AllocState(register={a: R0, b: R1, c: R2, d: R3})
    target = AllocState(register={arg_a: R1, arg_b: R0, c: R2, d: R3})
    transfers = [
        Transfer(a, arg_a, _operand(a)),
        Transfer(b, arg_b, _operand(b)),
        Transfer(c, c),
        Transfer(d, d),
    ]
    return source, target, transfers, set()


def case_chain_and_cycle(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    a = trace.value("a", R0)
    b = trace.value("b", R1)
    c = trace.value("c", R2)
    # a -> r3 is free, so the chain resolves by itself; b and c form a cycle,
    # which r0 breaks once a has left it.
    arg_a = trace.value("arg.a", R3)
    arg_b = trace.value("arg.b", R2)
    arg_c = trace.value("arg.c", R1)
    source = AllocState(register={a: R0, b: R1, c: R2})
    target = AllocState(register={arg_a: R3, arg_b: R2, arg_c: R1})
    transfers = [
        Transfer(a, arg_a, _operand(a)),
        Transfer(b, arg_b, _operand(b)),
        Transfer(c, arg_c, _operand(c)),
    ]
    return source, target, transfers, set()


def case_memory_to_memory(ctx: RegAllocContext, trace: Trace) -> Edge:
    outgoing = trace.value("out")
    argument = trace.value("arg")
    _in_memory(ctx, trace, outgoing)
    a = trace.value("a", R0)
    source = AllocState(register={a: R0}, in_memory={outgoing})
    target = AllocState(register={a: R0}, in_memory={argument})
    transfers = [Transfer(a, a), Transfer(outgoing, argument)]
    return source, target, transfers, set()


def case_rematerialize(ctx: RegAllocContext, trace: Trace) -> Edge:
    del ctx
    outgoing = trace.rematerializable_value("constant")
    argument = trace.value("arg", R1)
    source = AllocState()
    target = AllocState(register={argument: R1})
    return (
        source,
        target,
        [Transfer(outgoing, argument, _operand(outgoing))],
        set(),
    )


def case_memory_to_memory_without_scratch(ctx: RegAllocContext, trace: Trace) -> Edge:
    outgoing = trace.value("out")
    argument = trace.value("arg")
    _in_memory(ctx, trace, outgoing)
    # Every register holds a value another transfer still has to read, so the
    # memory to memory move has to free one first.
    values = [
        trace.value(f"v{index}", register)
        for index, register in enumerate(ALL_REGISTERS)
    ]
    targets = [
        trace.value(f"t{index}", ALL_REGISTERS[(index + 1) % len(ALL_REGISTERS)])
        for index in range(len(ALL_REGISTERS))
    ]
    source = AllocState(
        register=dict(zip(values, ALL_REGISTERS, strict=True)), in_memory={outgoing}
    )
    target = AllocState(
        register={
            target_value: ALL_REGISTERS[(index + 1) % len(ALL_REGISTERS)]
            for index, target_value in enumerate(targets)
        },
        in_memory={argument},
    )
    transfers = [Transfer(outgoing, argument)]
    transfers += [
        Transfer(values[index], targets[index], _operand(values[index]))
        for index in range(len(ALL_REGISTERS))
    ]
    return source, target, transfers, set()


def case_reserved_register(ctx: RegAllocContext, trace: Trace) -> Edge:
    outgoing = trace.value("out")
    argument = trace.value("arg")
    _in_memory(ctx, trace, outgoing)
    # r0 has to survive for another successor, so the scratch register for the
    # memory to memory move must not be r0.
    return (
        AllocState(in_memory={outgoing}),
        AllocState(in_memory={argument}),
        [Transfer(outgoing, argument)],
        {R0},
    )


@pytest.mark.parametrize(
    ("build", "can_swap", "expected"),
    [
        pytest.param(case_nothing_to_do, True, (), id="nothing-to-do"),
        pytest.param(
            case_store_and_load,
            True,
            ("store slot2, %a:$r0", "load %l4, slot.b"),
            id="store-one-load-the-other",
        ),
        pytest.param(case_already_in_memory, True, (), id="already-in-its-slot"),
        pytest.param(
            case_block_argument_move,
            True,
            ("mov %c1, %out:$r0",),
            id="block-argument-changes-register",
        ),
        pytest.param(
            case_block_argument_demoted,
            True,
            ("store slot1, %out:$r0",),
            id="block-argument-demoted-to-memory",
        ),
        pytest.param(
            case_swap,
            True,
            ("mov %c1, %a:$r0", "mov %c2, %b:$r1", "mov %c3, %c1:$r2"),
            id="two-block-arguments-swap-registers",
        ),
        pytest.param(
            case_swap_without_scratch,
            True,
            ("swap %x1 %x2, %a:$r0 %b:$r1",),
            id="a-swap-with-no-free-register",
        ),
        pytest.param(
            case_swap_without_scratch,
            False,
            ("store slot1, %a:$r0", "mov %c3, %b:$r1", "load %l4, slot1"),
            id="a-swap-with-no-free-register-no-swap-instruction",
        ),
        pytest.param(
            case_chain_and_cycle,
            True,
            (
                "mov %c1, %a:$r0",
                "mov %c2, %b:$r1",
                "mov %c3, %c:$r2",
                "mov %c4, %c2:$r0",
            ),
            id="a-chain-and-a-cycle",
        ),
        pytest.param(
            case_memory_to_memory,
            True,
            ("load %l3, slot.out", "store slot2, %l3:$r1"),
            id="memory-to-memory",
        ),
        pytest.param(
            case_rematerialize,
            True,
            ("remat %r1, %constant",),
            id="rematerialize-into-a-block-argument",
        ),
        pytest.param(
            case_memory_to_memory_without_scratch,
            True,
            (
                "store slot3, %v0:$r0",
                "load %l5, slot.out",
                "store slot2, %l5:$r0",
                "mov %c7, %v3:$r3",
                "mov %c8, %v2:$r2",
                "mov %c9, %v1:$r1",
                "load %l10, slot3",
            ),
            id="memory-to-memory-with-no-free-register",
        ),
        pytest.param(
            case_reserved_register,
            True,
            ("load %l3, slot.out", "store slot2, %l3:$r1"),
            id="memory-to-memory-with-a-reserved-register",
        ),
    ],
)
def test_reconcile(build: Case, can_swap: bool, expected: tuple[str, ...]) -> None:
    trace = Trace()
    ctx = _context(trace, can_swap=can_swap)
    source, target, transfers, reserved = build(ctx, trace)
    reconcile_edge(ctx, source, target, transfers, Operation(STUB_OP), reserved)
    assert tuple(trace.emitted) == expected
    for transfer in transfers:
        if transfer.operand is not None:
            assert (
                assigned_register(transfer.operand.value)
                is target.register[transfer.target]
            )
