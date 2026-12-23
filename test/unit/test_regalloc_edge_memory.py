"""Execute edge copies over physical registers and slots, including aliasing."""

from __future__ import annotations

import random
from collections.abc import Callable
from dataclasses import dataclass, field

import pytest

from ir.ir import Block, Operation, Value
from mir.mioperation import RegisterClassResult
from mir.mistack import StackObject
from mir.mistate import type_state
from mir.registers import Register, RegisterClass
from regalloc.context import AllocState, RegAllocContext, Transfer
from regalloc.liveness import BlockLiveness
from regalloc.reconcile import _reconcile_from, _reserved_registers, reconcile_edge
from test.unit.test_reconcile import ALL_REGISTERS, STUB_OP


@dataclass(slots=True)
class Machine:
    register_class: RegisterClass
    registers: dict[Register, Value] = field(default_factory=dict)
    slots: dict[StackObject, Value] = field(default_factory=dict)
    definitions: dict[Value, Value] = field(default_factory=dict)
    operations: list[Callable[[], None]] = field(default_factory=list)

    def value(self, register: Register | None = None) -> Value:
        constraint = RegisterClassResult(self.register_class)
        constraint._register = register
        return Block().add_argument(constraint)

    def read(self, value: Value) -> Value:
        constraint = value.type
        assert isinstance(constraint, RegisterClassResult)
        contents = self.registers[constraint.register]
        assert contents is self.definitions[value], "read an overwritten register"
        return contents

    def write(self, result: Value, contents: Value) -> None:
        constraint = result.type
        assert isinstance(constraint, RegisterClassResult)
        self.registers[constraint.register] = contents
        self.definitions[result] = contents

    def copy(
        self,
        _before: Operation,
        value: Value,
        _register_class: RegisterClass | None = None,
    ) -> Value:
        result = self.value()
        self.operations.append(lambda: self.write(result, self.read(value)))
        return result

    def spill(self, _before: Operation, value: Value, slot: StackObject) -> Value:
        self.operations.append(lambda: self.slots.__setitem__(slot, self.read(value)))
        return Block().add_argument(type_state)

    def reload(self, _before: Operation, slot: StackObject) -> Value:
        result = self.value()
        self.operations.append(lambda: self.write(result, self.slots[slot]))
        return result

    def context(self) -> RegAllocContext:
        return RegAllocContext(
            liveness={},
            unallocatable_units=0,
            unallocatable_modeled=set(),
            make_copy=self.copy,
            rematerialize=lambda *_: pytest.fail("unexpected remat"),
            can_commute=lambda _: (),
            make_spill_slot=lambda _: StackObject(8, 8),
            spill=self.spill,
            reload=self.reload,
            copy_register_class=lambda _: self.register_class,
        )

    def check(
        self,
        ctx: RegAllocContext,
        source: AllocState,
        target: AllocState,
        transfers: list[Transfer],
        reserved: set[Register] | None = None,
    ) -> None:
        self.registers.update(
            {register: value for value, register in source.register.items()}
        )
        self.definitions.update({t.source: t.source for t in transfers})
        self.definitions.update(
            {current: original for original, current in source.current.items()}
        )
        preserved = {
            r: self.registers[r] for r in reserved or () if r in self.registers
        }
        reconcile_edge(
            ctx, source, target, transfers, Operation(STUB_OP), reserved or set()
        )
        for operation in self.operations:
            operation()
        for transfer in transfers:
            if (register := target.register.get(transfer.target)) is not None:
                assert self.registers[register] is transfer.source, (
                    "wrong register contents"
                )
            if transfer.target in target.in_memory:
                assert (
                    self.slots[ctx.spill_infos[transfer.target]] is transfer.source
                ), "wrong slot contents"
        assert all(self.registers[r] is v for r, v in preserved.items())


def _machine(count: int = 4) -> Machine:
    registers = ALL_REGISTERS[:count]
    return Machine(
        RegisterClass(
            name="edge",
            register_units=sum(r.register_units for r in registers),
            allocatable=True,
            alignment=8,
            size_bits=64,
            members=registers,
        )
    )


def _slot(machine: Machine, ctx: RegAllocContext, value: Value) -> StackObject:
    slot = StackObject(8, 8)
    ctx.spill_infos[value] = slot
    machine.slots[slot] = value
    return slot


def test_reserved_registers_follow_reconciled_parallel_edges() -> None:
    machine = _machine()
    ctx = machine.context()
    r0, r1, r2, _ = ALL_REGISTERS
    passing, original, other, representative = (
        machine.value(r0),
        machine.value(r1),
        machine.value(r2),
        machine.value(r1),
    )
    source, target, elsewhere = Block(), Block(), Block()
    source.operations.append(Operation(STUB_OP, source))
    result = target.add_argument(RegisterClassResult(machine.register_class))
    first = source.add_successor(target, (original,))
    source.add_successor(target, (other,))
    third = source.add_successor(elsewhere)
    ctx.liveness[target] = BlockLiveness({passing: None}, {})
    ctx.liveness[elsewhere] = BlockLiveness({}, {})
    ctx.exit_states[source] = AllocState(
        register={passing: r0, original: r1, other: r2},
        current={original: representative},
    )
    ctx.entry_states[target] = AllocState(register={result: r1, passing: r0})

    assert _reserved_registers(ctx, first) == {r0, r2}
    assert _reserved_registers(ctx, third) == {r0, r1, r2}
    _reconcile_from(ctx, first)
    assert first.operands[0].value is representative
    assert _reserved_registers(ctx, third) == {r0, r2}


@pytest.mark.parametrize("registers", [1, 2, 4])
@pytest.mark.parametrize("read_kind", ["load", "memory_move", "both"])
def test_read_old_slot_before_storing_next_phi_instance(
    registers: int, read_kind: str
) -> None:
    machine = _machine(registers)
    ctx = machine.context()
    r0 = ALL_REGISTERS[0]
    new, old = machine.value(r0), machine.value()
    next_old, next_new = machine.value(), machine.value()
    slot = _slot(machine, ctx, old)
    ctx.spill_infos[next_new] = slot
    ctx.spill_leader[next_new] = old
    if read_kind != "load":
        _slot(machine, ctx, next_old)
    source = AllocState(register={new: r0}, in_memory={old})
    target = AllocState(
        register={next_old: r0} if read_kind != "memory_move" else {},
        in_memory={next_new} | ({next_old} if read_kind != "load" else set()),
    )
    machine.check(
        ctx, source, target, [Transfer(new, next_new), Transfer(old, next_old)]
    )
    # With a spare register a memory chain needs no temporary slot/copy.
    if registers > 1 and read_kind == "memory_move":
        assert len(machine.operations) == 3


@pytest.mark.parametrize("registers", [1, 2, 4])
def test_demoted_phi_slot_swap(registers: int) -> None:
    machine = _machine(registers)
    ctx = machine.context()
    a, b = machine.value(), machine.value()
    _slot(machine, ctx, a)
    _slot(machine, ctx, b)
    machine.check(
        ctx,
        AllocState(in_memory={a, b}),
        AllocState(in_memory={a, b}),
        [Transfer(a, b), Transfer(b, a)],
    )


@pytest.mark.parametrize("relocated", [False, True])
@pytest.mark.parametrize("seed", range(100))
@pytest.mark.parametrize("registers", [1, 2, 4])
def test_parallel_register_and_slot_transfers(
    seed: int, registers: int, relocated: bool
) -> None:
    rng = random.Random(seed)  # noqa: S311 -- deterministic parallel copies
    machine = _machine(registers)
    ctx = machine.context()
    source, target = AllocState(), AllocState()
    values = []
    slot_owners: dict[StackObject, Value] = {}
    for register in machine.register_class:
        value = machine.value(register)
        values.append(value)
        source.register[value] = register
        if relocated:
            # The old definition is deliberately unassigned: every physical
            # read must go through the current representative instead.
            current = machine.value(register)
            source.current[value] = current
            assert isinstance(value.type, RegisterClassResult)
            value.type._register = None
        if rng.randrange(2):
            source.in_memory.add(value)
            slot_owners[_slot(machine, ctx, value)] = value
    for _ in range(3):
        value = machine.value()
        values.append(value)
        source.in_memory.add(value)
        slot_owners[_slot(machine, ctx, value)] = value
    available_registers = list(machine.register_class)
    available_slots = [*slot_owners, StackObject(8, 8)]
    rng.shuffle(available_registers)
    rng.shuffle(available_slots)
    transfers = []
    while available_registers or available_slots:
        value = rng.choice(values)
        destination = machine.value()
        if available_registers and (not available_slots or rng.randrange(2)):
            target.register[destination] = available_registers.pop()
        if available_slots and (destination not in target.register or rng.randrange(2)):
            slot = available_slots.pop()
            ctx.spill_infos[destination] = slot
            if slot in slot_owners:
                ctx.spill_leader[destination] = slot_owners[slot]
            target.in_memory.add(destination)
        transfers.append(Transfer(value, destination))
    rng.shuffle(transfers)
    machine.check(ctx, source, target, transfers)


def test_register_cycle_cannot_reuse_a_slot_overwritten_by_a_phi() -> None:
    machine = _machine(2)
    ctx = machine.context()
    r0, r1 = ALL_REGISTERS[:2]
    a, b = machine.value(r0), machine.value(r1)
    slot = _slot(machine, ctx, a)
    next_a, next_b, stored = machine.value(), machine.value(), machine.value()
    ctx.spill_infos[stored] = slot
    ctx.spill_leader[stored] = a
    machine.check(
        ctx,
        AllocState(register={a: r0, b: r1}, in_memory={a}),
        AllocState(register={next_a: r1, next_b: r0}, in_memory={stored}),
        [Transfer(b, stored), Transfer(a, next_a), Transfer(b, next_b)],
    )


def test_parked_live_through_register_gets_a_new_ssa_definition() -> None:
    machine = _machine(2)
    ctx = machine.context()
    r0, r1 = ALL_REGISTERS[:2]
    a, b, memory = machine.value(r0), machine.value(r1), machine.value()
    slot = _slot(machine, ctx, a)
    _slot(machine, ctx, memory)
    stored, moved = machine.value(), machine.value()
    ctx.spill_infos[stored] = slot
    ctx.spill_leader[stored] = a
    operand = Block().add_successor(Block()).add_operand(a)
    machine.check(
        ctx,
        AllocState(register={a: r0, b: r1}, in_memory={a, memory}),
        AllocState(register={a: r0, b: r1}, in_memory={stored, moved}),
        [
            Transfer(a, a, operand),
            Transfer(b, b),
            Transfer(b, stored),
            Transfer(memory, moved),
        ],
    )
    assert operand.value is not a
    assert machine.definitions[operand.value] is a


def test_scratch_eviction_respects_reserved_register_aliases() -> None:
    machine = _machine(2)
    ctx = machine.context()
    r0, r1 = ALL_REGISTERS[:2]
    alias = Register(
        name="low", register_units=r0.register_units, asmname="low", sub_registers={}
    )
    keep, new, old = machine.value(r0), machine.value(r1), machine.value()
    slot = _slot(machine, ctx, old)
    stored, moved = machine.value(), machine.value()
    ctx.spill_infos[stored] = slot
    ctx.spill_leader[stored] = old
    machine.check(
        ctx,
        AllocState(register={keep: r0, new: r1}, in_memory={old}),
        AllocState(register={keep: r0}, in_memory={stored, moved}),
        [Transfer(keep, keep), Transfer(new, stored), Transfer(old, moved)],
        reserved={alias},
    )


def test_register_cycle_prefers_scratch_to_target_swap() -> None:
    machine = _machine(3)
    ctx = machine.context()
    ctx.swap = lambda *_: pytest.fail("swap chosen despite a free scratch register")
    r0, r1 = ALL_REGISTERS[:2]
    a, b = machine.value(r0), machine.value(r1)
    x, y = machine.value(), machine.value()
    machine.check(
        ctx,
        AllocState(register={a: r0, b: r1}),
        AllocState(register={x: r1, y: r0}),
        [Transfer(a, x), Transfer(b, y)],
    )
    assert len(machine.operations) == 3
    assert not machine.slots


@pytest.mark.parametrize("cycle_size", [2, 3])
def test_register_cycle_borrows_deferred_load_destination(cycle_size: int) -> None:
    machine = _machine(cycle_size + 1)
    ctx = machine.context()
    ctx.swap = lambda *_: pytest.fail("deferred load destination is free scratch")
    registers = ALL_REGISTERS[:cycle_size]
    values = [machine.value(r) for r in registers]
    targets = [machine.value() for _ in registers]
    loaded, load_target = machine.value(), machine.value()
    _slot(machine, ctx, loaded)
    source = AllocState(
        register=dict(zip(values, registers, strict=False)), in_memory={loaded}
    )
    target = AllocState(
        register=dict(zip(targets, (*registers[1:], registers[0]), strict=False))
    )
    target.register[load_target] = ALL_REGISTERS[cycle_size]
    transfers = list(map(Transfer, values, targets))
    transfers.append(Transfer(loaded, load_target))
    machine.check(ctx, source, target, transfers)
    # One save, one move per cycle member, then the deferred reload. No spill.
    assert len(machine.operations) == cycle_size + 2
    assert len(machine.slots) == 1
