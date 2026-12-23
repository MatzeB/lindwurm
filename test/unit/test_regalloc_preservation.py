"""Preservation copies must survive constraints and yield to deferred spills."""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field

import pytest

from analysis.register_pressure import PressureBank
from ir.ir import TERMINATOR, Block, Operation, Trait, Value
from mir.critical_edges import split_critical_edges
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
    remapped_operand_index,
)
from mir.mistack import StackObject
from mir.mistate import type_state
from mir.registers import Register, RegisterClass
from mir.verify import MIVerifyContext, check_function
from regalloc.context import RegAllocContext, get_register
from regalloc.liveness import compute_liveness
from regalloc.reconcile import _check_shared_branch_store
from regalloc.regalloc import allocate_registers

REGS = tuple(Register(f"r{i}", 1 << i, f"r{i}", {}) for i in range(4))
CLS = RegisterClass("regs", 15, True, 8, 64, REGS)


@dataclass(slots=True)
class Sources:
    """The operands of class CLS, which the test opcodes take any number of,
    as an address names its base and index."""

    indices: list[int] = field(default_factory=list)

    def operand_indices(self) -> Iterable[int]:
        return self.indices

    def operand_classes(self) -> Iterable[tuple[int, RegisterClass]]:
        return ((index, CLS) for index in self.indices)

    def remap_operands(self, mapping: Sequence[int | None]) -> None:
        self.indices = [remapped_operand_index(mapping, i) for i in self.indices]


@dataclass(slots=True, unsafe_hash=True)
class SourcesProperties(MIOperationProperties):
    sources: Sources = field(default_factory=Sources, hash=False)


@dataclass(slots=True, unsafe_hash=True)
class ClobberProperties(SourcesProperties):
    clobbers: int = 0


def _opcode(
    name: str,
    traits: tuple[Trait, ...] = (),
    properties: type = SourcesProperties,
    control_flow: ControlFlowShape = ControlFlowShape.NONE,
) -> MIOperationName:
    return mioperation_name(
        name,
        name,
        properties,
        traits,
        control_flow=control_flow,
        OP_sources=MIOperandSpec("sources"),
    )


COPY = _opcode("copy")
STORE = _opcode("store")
LOAD = _opcode("load")
USE = _opcode("use")
END = _opcode("end", (TERMINATOR,), control_flow=ControlFlowShape.NORETURN)
JUMP = _opcode("jump", (TERMINATOR,), control_flow=ControlFlowShape.JUMP)
BRANCH = _opcode("branch", (TERMINATOR,), control_flow=ControlFlowShape.CONDITIONAL)
CLOBBER = _opcode("clobber", (MI_CLOBBERS,), ClobberProperties)


def _op(block: Block, opcode: MIOperationName = USE) -> Operation:
    assert opcode in (USE, COPY, STORE, LOAD, END, JUMP, BRANCH, CLOBBER)
    operation = Operation(opcode, block, opcode.properties_type())
    block.operations.append(operation)
    return operation


def _jump(block: Block) -> Operation:
    return _op(block, JUMP)


def _input(
    operation: Operation,
    value: Value,
    fixed: Register | None = None,
    tied_to: int | None = None,
) -> None:
    if fixed is not None:
        add_mi_operand(operation, FixedRegisterOperand(fixed), value)
        return
    properties = operation.properties
    assert isinstance(properties, SourcesProperties)
    properties.sources.indices.append(len(operation.operands))
    add_mi_operand(operation, RegisterClassOperand(CLS, tied_to), value)


def _clobber(block: Block, units: int) -> Operation:
    operation = _op(block, CLOBBER)
    assert isinstance(operation.properties, ClobberProperties)
    operation.properties.clobbers = units
    return operation


def _function() -> tuple[MIFunction, Block, Value]:
    function = MIFunction(container=None)
    block = Block(parent=function)
    function.blocks.append(block)
    return function, block, block.add_argument(FixedRegisterResult(REGS[0]))


def _allocate(
    function: MIFunction,
    reserved: int = 0,
    pressure_banks: tuple[PressureBank, ...] = (),
) -> RegAllocContext:
    def insert(before: Operation, opcode: MIOperationName) -> Operation:
        operation = _op(before.block, opcode)
        before.block.operations.remove(operation)
        before.block.operations.insert(before.block.operations.index(before), operation)
        return operation

    def copy(
        before: Operation, value: Value, _register_class: RegisterClass | None = None
    ) -> Value:
        operation = insert(before, COPY)
        _input(operation, value)
        return operation.add_result(RegisterClassResult(CLS))

    def spill(before: Operation, value: Value, _slot: StackObject) -> Value:
        operation = insert(before, STORE)
        _input(operation, value)
        return operation.add_result(type_state)

    def reload(before: Operation, _slot: StackObject) -> Value:
        return insert(before, LOAD).add_result(RegisterClassResult(CLS))

    def rematerialize(before: Operation, value: Value) -> Value:
        assert isinstance(value.owner, Operation)
        assert not value.owner.operands
        assert isinstance(value.owner.name, MIOperationName)
        return insert(before, value.owner.name).add_result(RegisterClassResult(CLS))

    function.blocks.append(Block(parent=function))  # the empty ABI exit
    # As the pipeline does: allocation requires split critical edges.
    for block in split_critical_edges(function):
        _jump(block)
    context = RegAllocContext(
        liveness=compute_liveness(set(), function),
        unallocatable_units=reserved,
        unallocatable_modeled=set(),
        make_copy=copy,
        rematerialize=rematerialize,
        can_commute=lambda _: (),
        make_spill_slot=lambda _: StackObject(8, 8),
        spill=spill,
        reload=reload,
        copy_register_class=lambda _: CLS,
        pressure_banks=pressure_banks,
        carry_loop_invariants=False,
    )
    function.add_property(SCHEDULED)
    allocate_registers(context, function)
    function.add_property(REGISTERS_ASSIGNED)
    verification = MIVerifyContext()
    check_function(verification, function)
    assert not verification.errors, verification.errors
    return context


def test_call_argument_keeps_its_register_while_live_value_is_preserved() -> None:
    function, block, value = _function()
    call = _clobber(block, 1)
    _input(call, value, REGS[0])
    use = _op(block)
    _input(use, value)
    _op(block, END)
    context = _allocate(function)
    assert not context.spill_infos
    assert call.operands[0].value is value
    assert get_register(use.operands[0].value) is REGS[1]


@pytest.mark.parametrize("callee_save", [False, True])
def test_instruction_result_coalesces_with_a_call_crossing_phi(
    callee_save: bool,
) -> None:
    function, entry, base = _function()
    saved = entry.add_argument(FixedRegisterResult(REGS[3])) if callee_save else None
    load = _op(entry, LOAD)
    _input(load, base)
    value = load.add_result(RegisterClassResult(CLS))
    _op(entry, JUMP)
    join = Block(parent=function)
    function.blocks.append(join)
    argument = join.add_argument(RegisterClassResult(CLS))
    entry.add_successor(join).add_operand(value)
    _clobber(join, REGS[0].register_units)
    _input(_op(join), argument, REGS[0])
    if saved is not None:
        _input(_op(join), saved, REGS[3])
    _op(join, END)
    context = _allocate(function, REGS[1].register_units | REGS[2].register_units)
    assert get_register(value) is REGS[3]
    assert get_register(argument) is REGS[3]
    assert all(op.name is not COPY for op in entry)
    # Borrowing the surviving register can require saving its incoming value,
    # but does not introduce any spills of the loaded value or the phi itself.
    assert set(context.spill_infos) == ({saved} if saved is not None else set())


def test_dead_input_unused_result_and_reserved_alias_are_not_scratch() -> None:
    function, block, value = _function()
    dying = block.add_argument(FixedRegisterResult(REGS[1]))
    call = _clobber(block, 1)
    _input(call, dying, REGS[1])
    call.add_result(FixedRegisterResult(REGS[2]))  # unused, but still written
    use = _op(block)
    _input(use, value)
    _op(block, END)
    alias = Register("r3_alias", REGS[3].register_units, "alias", {})
    context = _allocate(function, alias.register_units)
    assert value in context.spill_infos
    assert all(operation.name is not COPY for operation in block.operations)


@pytest.mark.parametrize("victim_used_first", [False, True])
def test_preservation_does_not_evict_a_live_surviving_value(
    victim_used_first: bool,
) -> None:
    function, block, value = _function()
    saved = block.add_argument(FixedRegisterResult(REGS[3]))
    _clobber(block, REGS[0].register_units)
    first, second = (saved, value) if victim_used_first else (value, saved)
    _input(_op(block), first)
    _clobber(block, REGS[0].register_units)
    _input(_op(block), value)
    _input(_op(block), second)
    _op(block, END)
    context = _allocate(function, REGS[1].register_units | REGS[2].register_units)
    assert set(context.spill_infos) == {value}


def test_fixed_input_permutation_uses_a_free_scratch_register() -> None:
    function, block, a = _function()
    b = block.add_argument(FixedRegisterResult(REGS[1]))
    use = _op(block)
    _input(use, a, REGS[1])
    _input(use, b, REGS[0])
    _op(block, END)
    context = _allocate(function)
    assert not context.spill_infos
    assert get_register(use.operands[0].value) is REGS[1]
    assert get_register(use.operands[1].value) is REGS[0]


@pytest.mark.parametrize("intervening_use", [False, True])
def test_later_spill_uses_first_preservation_point(intervening_use: bool) -> None:
    function, block, value = _function()
    first = _clobber(block, 1)
    if intervening_use:
        _input(_op(block), value)
    _clobber(block, 2)
    _clobber(block, 15)  # eventually no compatible surviving register remains
    _input(_op(block), value)
    _op(block, END)
    context = _allocate(function)
    stores = [operation for operation in block.operations if operation.name is STORE]
    copies = [operation for operation in block.operations if operation.name is COPY]
    assert len(stores) == 1
    assert stores[0].operands[0].value is value
    assert block.operations.index(stores[0]) < block.operations.index(first)
    assert len(copies) == int(intervening_use)
    assert len(context.spill_points[value]) == 1


def test_fixed_live_out_value_gets_a_flexible_surviving_location() -> None:
    function, block, value = _function()
    _clobber(block, 1)
    _op(block, JUMP)
    successor = Block(parent=function)
    function.blocks.append(successor)
    block.add_successor(successor)
    use = _op(successor)
    _input(use, value)
    _op(successor, END)
    context = _allocate(function)
    assert not context.spill_infos
    assert get_register(use.operands[0].value) is REGS[1]
    copies = [operation for operation in block.operations if operation.name is COPY]
    assert len(copies) == 1
    assert copies[0].operands[0].value is value


@pytest.mark.parametrize("early_clobber", [False, True])
@pytest.mark.parametrize("shared_use", [False, True])
def test_preservation_waits_for_clobber_and_reconciles_join(
    early_clobber: bool, shared_use: bool
) -> None:
    function, entry, value = _function()
    slow, fast, join = (Block(parent=function) for _ in range(3))
    function.blocks.extend((slow, fast, join))
    prefix = _op(entry)
    _input(prefix, value)
    if early_clobber:
        _clobber(entry, 1)
    _op(entry, BRANCH)
    entry.add_successor(slow)
    entry.add_successor(fast)
    _clobber(slow, 1)
    use = _op(slow)
    _input(use, value)
    _op(slow, JUMP)
    slow.add_successor(join)
    _op(fast, JUMP)
    fast.add_successor(join)
    if shared_use:
        _input(_op(join), value)
    _op(join, END)
    context = _allocate(function)
    assert not context.spill_infos
    copies = [op for block in function.blocks for op in block if op.name is COPY]
    assert prefix.operands[0].value is value
    if early_clobber:
        assert len(copies) == 1
        assert copies[0].block is entry
        assert entry.operations.index(copies[0]) > entry.operations.index(prefix)
    else:
        assert len(copies) == (2 if shared_use else 1)
        assert copies[0].block is slow
        if shared_use:
            # The slow predecessor chooses r1 at the join. The fast edge
            # supplies the same register without moving the prefix read.
            assert copies[1].block is fast
            assert copies[1].operands[0].value is value
            assert get_register(copies[1].results[0]) is get_register(
                copies[0].results[0]
            )


def test_fixed_copy_stays_outside_a_new_loop() -> None:
    function, entry, value = _function()
    before, loop, done = (Block(parent=function) for _ in range(3))
    function.blocks.extend((before, loop, done))
    _input(_op(entry), value)
    _op(entry, JUMP)
    entry.add_successor(before)
    _op(before, JUMP)
    before.add_successor(loop)
    _clobber(loop, 1)
    _input(_op(loop), value)
    _op(loop, BRANCH)
    loop.add_successor(loop)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert not context.spill_infos
    copies = [op for block in function.blocks for op in block if op.name is COPY]
    assert len(copies) == 1
    assert copies[0].block is before


def test_rare_clobber_preserves_only_on_the_path_needing_it() -> None:
    function, entry, value = _function()
    body, call, use_block, fast, skip = (Block(parent=function) for _ in range(5))
    function.blocks.extend((body, call, use_block, fast, skip))
    _input(_op(entry), value)
    _op(entry, BRANCH)
    entry.add_successor(body)
    entry.add_successor(fast)
    _op(body, BRANCH)
    body.add_successor(call)
    body.add_successor(skip)
    _clobber(call, 1)
    _op(call, JUMP)
    call.add_successor(use_block)
    _input(_op(use_block), value)
    for block in (use_block, fast, skip):
        _op(block, END)
    context = _allocate(function)
    assert not context.spill_infos
    copies = [op for block in function.blocks for op in block if op.name is COPY]
    assert len(copies) == 1
    assert copies[0].block is call
    assert use_block.operations[0].operands[0].value is copies[0].results[0]


@pytest.mark.parametrize("from_call", [False, True])
@pytest.mark.parametrize("clobbers", [1, 3, 15])
def test_fixed_value_crosses_call_and_block_boundary(
    from_call: bool, clobbers: int
) -> None:
    function, block, value = _function()
    if from_call:
        value = _clobber(block, 15).add_result(FixedRegisterResult(REGS[0]))
    call = _clobber(block, clobbers)
    _op(block, JUMP)
    successor = Block(parent=function)
    function.blocks.append(successor)
    block.add_successor(successor)
    use = _op(successor)
    _input(use, value)
    _op(successor, END)
    context = _allocate(function)
    if clobbers == 15:
        assert value in context.spill_infos
        assert all(op.name is not COPY for op in block.operations)
    else:
        assert not context.spill_infos
        assert not get_register(use.operands[0].value).register_units & clobbers
        copies = [op for op in block.operations if op.name is COPY]
        assert len(copies) == 1
        assert block.operations.index(copies[0]) < block.operations.index(call)


def test_deferred_spill_reads_the_representative_inherited_from_predecessor() -> None:
    function, entry, value = _function()
    _clobber(entry, 1)
    _op(entry, JUMP)
    second = Block(parent=function)
    function.blocks.append(second)
    entry.add_successor(second)
    _clobber(second, 15)
    _input(_op(second), value)
    _op(second, END)
    context = _allocate(function)
    saved = next(op.results[0] for op in entry if op.name is COPY)
    stores = [op for op in second if op.name is STORE]
    assert len(stores) == 1
    assert stores[0].operands[0].value is saved
    assert context.origin[saved] is value
    assert set(context.spill_infos) == {value}


def test_original_phi_keeps_its_own_identity_after_preservation() -> None:
    function, entry, value = _function()
    _op(entry, JUMP)
    join, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((join, done))
    argument = join.add_argument(RegisterClassResult(CLS))
    entry.add_successor(join).add_operand(value)
    # A fixed use makes the phi arrive in r0; the subsequent clobber moves it.
    _input(_op(join), argument, REGS[0])
    _clobber(join, 1)
    _op(join, JUMP)
    join.add_successor(done)
    use = _op(done)
    _input(use, argument)
    _op(done, END)
    context = _allocate(function)
    assert argument not in context.origin
    assert context.origin.get(use.operands[0].value, use.operands[0].value) is argument
    assert value is not argument


def test_join_inherits_the_more_frequent_incoming_edge() -> None:
    function, entry, value = _function()
    route, cold, hot, skip, join = (Block(parent=function) for _ in range(5))
    function.blocks.extend((route, cold, hot, skip, join))
    _op(entry, BRANCH)
    entry.add_successor(route)
    entry.add_successor(hot)
    _op(route, BRANCH)
    route.add_successor(cold)
    route.add_successor(skip)
    _clobber(cold, REGS[0].register_units)
    _op(cold, JUMP)
    cold.add_successor(join)  # First incoming edge, but only half as frequent.
    _op(hot, JUMP)
    hot.add_successor(join)
    _op(skip, END)
    _input(_op(join), value)
    _op(join, END)
    context = _allocate(function)
    assert context.exit_states[cold].register[value] is not REGS[0]
    assert context.exit_states[hot].register[value] is REGS[0]
    assert context.entry_states[join].register[value] is REGS[0]


@pytest.mark.parametrize("phi_first", [False, True])
@pytest.mark.parametrize("fixed_hint", [False, True])
def test_loop_entry_preserves_pending_incoming_locations(
    phi_first: bool, fixed_hint: bool
) -> None:
    function, entry, early = _function()
    late = entry.add_argument(FixedRegisterResult(REGS[1]))
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    loop_input = early if phi_first else late
    entry.add_successor(loop).add_operand(loop_input)
    first, second = (argument, late) if phi_first else (early, argument)
    _clobber(loop, REGS[0].register_units)
    _input(_op(loop), first, REGS[1] if fixed_hint else None)
    _input(_op(loop), second)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    state = context.entry_states[loop]
    if fixed_hint:
        # The reservation must not outweigh a surviving body-use preference.
        assert state.register[first] is REGS[1]
        assert state.register[second] is not REGS[1]
    else:
        # r2 is just as suitable for the first value as r1, without moving
        # the later value out of its incoming r1 location.
        assert state.register[first] is REGS[2]
        assert state.register[second] is REGS[1]


@pytest.mark.parametrize("phi_first", [False, True])
def test_loop_entry_ranks_phi_and_live_through_by_next_use(phi_first: bool) -> None:
    function, entry, through = _function()
    initial = entry.add_argument(FixedRegisterResult(REGS[1]))
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(initial)
    first, second = (argument, through) if phi_first else (through, argument)
    _input(_op(loop), first, REGS[0])
    _input(_op(loop), second)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert context.entry_states[loop].register[first] is REGS[0]
    assert context.entry_states[loop].register[second] is not REGS[0]


@pytest.mark.parametrize("phi_first", [False, True])
@pytest.mark.parametrize("use_in_header", [False, True])
def test_loop_entry_used_values_bypass_pressure_budget(
    phi_first: bool, use_in_header: bool
) -> None:
    function, entry, through = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(through)
    body = loop
    if not use_in_header:
        body = Block(parent=function)
        function.blocks.insert(function.blocks.index(done), body)
        _op(loop, JUMP)
        loop.add_successor(body)
    temporaries = [
        _op(body, LOAD).add_result(RegisterClassResult(CLS)) for _ in range(3)
    ]
    first, second = (argument, through) if phi_first else (through, argument)
    _input(_op(body), first)
    use = _op(body)
    for value in temporaries:
        _input(use, value)
    _input(_op(body), second)
    _op(body, BRANCH)
    body.add_successor(loop).add_operand(argument)
    body.add_successor(done)
    _op(done, END)
    context = _allocate(function, pressure_banks=(PressureBank("test", REGS),))
    # Both values have uses inside the loop, despite its high peak pressure.
    assert first in context.entry_states[loop].register
    assert second in context.entry_states[loop].register


def test_loop_phi_prefers_next_use_over_preheader_assignment() -> None:
    function, entry, initial = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(initial)
    use = _op(loop)
    _input(use, argument, REGS[2])
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert get_register(initial) is REGS[0]
    assert context.entry_states[loop].register[argument] is REGS[2]
    assert use.operands[0].value is argument
    assert not any(operation.name is COPY for operation in loop)


@pytest.mark.parametrize("resident", (False, True))
def test_loop_entry_does_not_reload_values_only_used_after_exit(resident: bool) -> None:
    function, entry, value = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    if not resident:
        _clobber(entry, sum(register.register_units for register in REGS))
    _op(entry, JUMP)
    entry.add_successor(loop)
    _op(loop, BRANCH)
    loop.add_successor(loop)
    loop.add_successor(done)
    _input(_op(done), value)
    _op(done, END)
    context = _allocate(function)
    state = context.entry_states[loop]
    assert (value in state.register) is resident
    if not resident:
        assert value in state.in_memory
        assert not any(operation.name is LOAD for operation in loop)


@pytest.mark.parametrize("phi", (False, True))
@pytest.mark.parametrize("clobber_in_loop", (False, True))
def test_loop_entry_ignores_clobbers_after_its_exit(
    phi: bool, clobber_in_loop: bool
) -> None:
    function, entry, initial = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    value = loop.add_argument(RegisterClassResult(CLS)) if phi else initial
    _op(entry, JUMP)
    edge = entry.add_successor(loop)
    if phi:
        edge.add_operand(initial)
    _input(_op(loop), value)
    if clobber_in_loop:
        _clobber(loop, REGS[0].register_units)
        _input(_op(loop), value)
    _op(loop, BRANCH)
    edge = loop.add_successor(loop)
    if phi:
        edge.add_operand(value)
    loop.add_successor(done)
    _clobber(done, REGS[0].register_units)
    _input(_op(done), value)
    _op(done, END)
    context = _allocate(function)
    register = context.entry_states[loop].register[value]
    assert (register is REGS[0]) is not clobber_in_loop


def test_loop_entry_prefers_survival_over_a_fixed_use_hint() -> None:
    function, entry, initial = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(initial)
    _input(_op(loop), argument, REGS[0])
    _clobber(loop, REGS[0].register_units)
    _input(_op(loop), argument)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert context.entry_states[loop].register[argument] is not REGS[0]


@pytest.mark.parametrize("self_carried", (False, True))
def test_loop_backedge_does_not_turn_entry_assignment_into_body_hint(
    self_carried: bool,
) -> None:
    function, entry, initial = _function()
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(initial)
    _clobber(loop, REGS[0].register_units)
    _input(_op(loop), argument)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument if self_carried else initial)
    loop.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert context.entry_states[loop].register[argument] is not REGS[0]


def test_loop_live_through_budget_leaves_room_for_internal_pressure() -> None:
    function, entry, first = _function()
    values = [first, *(entry.add_argument(FixedRegisterResult(r)) for r in REGS[1:])]
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(first)
    temporaries = [
        _op(loop, LOAD).add_result(RegisterClassResult(CLS)) for _ in range(2)
    ]
    use = _op(loop)
    for value in (argument, *temporaries):
        _input(use, value)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    for value in values:
        _input(_op(done), value)
    _op(done, END)
    context = _allocate(function, pressure_banks=(PressureBank("test", REGS),))
    entry_state = context.entry_states[loop]
    assert argument in entry_state.register
    # Four live-through values plus a phi and two temporaries produce a peak
    # of seven. Internal demand is three, leaving only one invariant register.
    assert len(entry_state.register.keys() & set(values)) == 1
    assert len(entry_state.in_memory & set(values)) == 3


@pytest.mark.parametrize("fixed_use", [False, True])
def test_loop_live_through_ties_satisfy_available_use_preferences_first(
    fixed_use: bool,
) -> None:
    function, entry, first = _function()
    values = [first, *(entry.add_argument(FixedRegisterResult(r)) for r in REGS[1:])]
    loop, done = (Block(parent=function) for _ in range(2))
    function.blocks.extend((loop, done))
    argument = loop.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(loop).add_operand(first)
    _input(_op(loop), argument, REGS[0] if fixed_use else None)
    _op(loop, BRANCH)
    loop.add_successor(loop).add_operand(argument)
    loop.add_successor(done)
    use = _op(done)
    for value, register in zip(values, REGS, strict=True):
        _input(use, value, register)
    _op(done, END)
    context = _allocate(function, pressure_banks=(PressureBank("test", REGS),))
    state = context.entry_states[loop]
    assert state.register[argument] is REGS[0]
    assert first not in state.register
    assert first in state.in_memory
    for value, register in zip(values[1:], REGS[1:], strict=True):
        assert state.register[value] is register


def test_sibling_edges_share_a_restored_live_through_definition() -> None:
    function, entry, value = _function()
    loop, body, after, left, right = (Block(parent=function) for _ in range(5))
    function.blocks.extend((loop, body, after, left, right))
    _op(entry, JUMP)
    entry.add_successor(loop)
    _op(loop, BRANCH)
    loop.add_successor(body)
    loop.add_successor(after)
    _clobber(body, 15)
    _op(body, JUMP)
    body.add_successor(loop)
    _op(after, BRANCH)
    after.add_successor(left)
    after.add_successor(right)
    uses = []
    for block in (left, right):
        use = _op(block)
        _input(use, value, REGS[0])
        uses.append(use)
        _op(block, END)
    _allocate(function)
    # Loop cleanup makes the value arrive in memory at the shared branch.
    # Both outgoing edges want r0; two distinct reload definitions there would
    # overlap even though they read the same slot and have identical bits.
    restores = [operation for operation in after if operation.name is LOAD]
    assert len(restores) == 1
    assert uses[0].operands[0].value is uses[1].operands[0].value


@pytest.mark.parametrize("phi", (False, True))
def test_single_predecessor_does_not_follow_future_register_hints(phi: bool) -> None:
    function, entry, initial = _function()
    body = Block(parent=function)
    function.blocks.append(body)
    value = body.add_argument(RegisterClassResult(CLS)) if phi else initial
    _op(entry, JUMP)
    edge = entry.add_successor(body)
    if phi:
        edge.add_operand(initial)
    _clobber(body, REGS[0].register_units)
    _input(_op(body), value, REGS[2])
    _op(body, END)
    context = _allocate(function)
    assert context.entry_states[body].register[value] is REGS[0]


def test_join_does_not_reload_a_phi_spilled_on_every_predecessor() -> None:
    function, entry, value = _function()
    left, right, join = (Block(parent=function) for _ in range(3))
    function.blocks.extend((left, right, join))
    argument = join.add_argument(RegisterClassResult(CLS))
    _op(entry, BRANCH)
    entry.add_successor(left)
    entry.add_successor(right)
    for predecessor in (left, right):
        _clobber(predecessor, 15)
        _op(predecessor, JUMP)
        predecessor.add_successor(join).add_operand(value)
    _input(_op(join), argument)
    _op(join, END)
    context = _allocate(function)
    assert argument not in context.entry_states[join].register
    assert argument in context.entry_states[join].in_memory
    assert argument in context.demoted_arguments


@pytest.mark.parametrize("read_in_header", [False, True])
def test_loop_header_admission_and_single_predecessor_inheritance(
    read_in_header: bool,
) -> None:
    function, entry, initial = _function()
    header, body, route1, route2, cold, latch, done = (
        Block(parent=function) for _ in range(7)
    )
    skips = [Block(parent=function) for _ in range(3)]
    function.blocks.extend((header, body, route1, route2, cold, *skips, latch, done))
    value = header.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(header).add_operand(initial)
    if read_in_header:
        _input(_op(header), value)
    _op(header, BRANCH)
    header.add_successor(body)
    header.add_successor(done)
    for predecessor, successor, skip in zip(
        (body, route1, route2), (route1, route2, cold), skips, strict=True
    ):
        _op(predecessor, BRANCH)
        predecessor.add_successor(successor)
        predecessor.add_successor(skip)
        _op(skip, JUMP)
        skip.add_successor(latch)
    _clobber(cold, 15)
    _input(_op(cold), value)
    _op(cold, JUMP)
    cold.add_successor(latch)
    _op(latch, JUMP)
    latch.add_successor(header).add_operand(value)
    _op(done, END)
    context = _allocate(function)
    if read_in_header:
        # The header needs the register, and its single successor inherits it
        # despite the only subsequent use being rare and after a clobber.
        assert (
            context.entry_states[body].register[value]
            is context.exit_states[header].register[value]
        )
    else:
        assert value not in context.entry_states[header].register
        assert value in context.entry_states[header].in_memory
        assert value in context.demoted_arguments


@pytest.mark.parametrize("use_at_join", [False, True])
@pytest.mark.parametrize("clobber_before_use", [False, True])
def test_join_does_not_reload_a_partly_resident_phi_for_a_rare_use(
    use_at_join: bool,
    clobber_before_use: bool,
) -> None:
    function, entry, initial = _function()
    header, choose, left, right, other, join, route1, route2, cold, latch, done = (
        Block(parent=function) for _ in range(11)
    )
    skips = [Block(parent=function) for _ in range(3)]
    function.blocks.extend(
        (
            header,
            choose,
            left,
            right,
            other,
            join,
            route1,
            route2,
            cold,
            *skips,
            latch,
            done,
        )
    )
    argument = join.add_argument(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(header)
    _op(header, BRANCH)
    header.add_successor(choose)
    header.add_successor(right)
    _op(choose, BRANCH)
    choose.add_successor(left)
    choose.add_successor(other)
    _clobber(right, 15)
    _clobber(other, 15)
    for predecessor in (left, right, other):
        _op(predecessor, JUMP)
        predecessor.add_successor(join).add_operand(initial)
    if use_at_join:
        _input(_op(join), argument)
    for predecessor, successor, skip in zip(
        (join, route1, route2), (route1, route2, cold), skips, strict=True
    ):
        _op(predecessor, BRANCH)
        predecessor.add_successor(successor)
        predecessor.add_successor(skip)
        _op(skip, JUMP)
        skip.add_successor(latch)
    if clobber_before_use:
        _clobber(cold, 15)
    _input(_op(cold), argument)
    _op(cold, JUMP)
    cold.add_successor(latch)
    _op(latch, BRANCH)
    latch.add_successor(header)
    latch.add_successor(done)
    _op(done, END)
    context = _allocate(function)
    assert initial in context.exit_states[left].register
    assert initial not in context.exit_states[right].register
    if use_at_join:
        assert argument in context.entry_states[join].register
    else:
        assert argument not in context.entry_states[join].register
        assert argument in context.entry_states[join].in_memory
        assert argument in context.demoted_arguments


@pytest.mark.parametrize("bypass_first", [False, True])
@pytest.mark.parametrize("keep_old_live", [False, True])
@pytest.mark.parametrize("tied_update", [False, True])
def test_hammock_result_prefers_bypass_register(
    bypass_first: bool, keep_old_live: bool, tied_update: bool
) -> None:
    function, entry, old = _function()
    arm, bypass, join = (Block(parent=function) for _ in range(3))
    function.blocks.extend((arm, bypass, join))
    argument = join.add_argument(RegisterClassResult(CLS))
    _op(entry, BRANCH)
    for block in (bypass, arm) if bypass_first else (arm, bypass):
        entry.add_successor(block)
    _op(bypass, JUMP)
    bypass.add_successor(join).add_operand(old)
    temporary = _op(arm).add_result(RegisterClassResult(CLS))
    definition = _op(arm)
    # Like LEA, both inputs may die and neither is tied to the result.
    _input(definition, temporary)
    _input(definition, old)
    result = definition.add_result(RegisterClassResult(CLS))
    if tied_update:
        update = _op(arm)
        _input(update, result, tied_to=0)
        result = update.add_result(RegisterClassResult(CLS, tied_to=0))
    if keep_old_live:
        _input(_op(arm), old)
    _op(arm, JUMP)
    arm.add_successor(join).add_operand(result)
    _input(_op(join), argument)
    _op(join, END)
    _allocate(function)
    if keep_old_live:
        assert get_register(result) is not REGS[0]
    else:
        assert get_register(result) is REGS[0]
        assert get_register(argument) is REGS[0]
        assert not any(
            op.name is COPY for block in function.blocks for op in block.operations
        )


def test_store_in_front_of_a_shared_branch_must_not_reach_a_sibling() -> None:
    """A store that edge code or a deferred spill puts in front of a branch
    runs on every path: allocation refuses it where another successor reads
    the slot as a different value. Allocation makes no block for an edge, so
    the answer is a split edge; whether the slot is shared through a block
    argument or the same value's, slots compare by spill leader and values
    by origin."""
    function, entry, value = _function()
    after, left, right = (Block(parent=function) for _ in range(3))
    function.blocks.extend((after, left, right))
    other = _op(entry).add_result(RegisterClassResult(CLS))
    _op(entry, JUMP)
    entry.add_successor(after)
    _op(after, BRANCH)
    to_left = after.add_successor(left)
    to_right = after.add_successor(right)
    argument = right.add_argument(RegisterClassResult(CLS))
    to_right.add_operand(value)
    for block, read in ((left, other), (right, argument)):
        _input(_op(block), read)
        _op(block, END)
    context = _allocate(function)

    # The sibling finds `value` in its slot, live through.
    context.entry_states[right].in_memory.add(value)
    _check_shared_branch_store(context, after, value, value, to_left)
    with pytest.raises(AssertionError, match="needs a block of its own"):
        _check_shared_branch_store(context, after, other, value, to_left)
    with pytest.raises(AssertionError, match="needs a block of its own"):
        _check_shared_branch_store(context, after, other, value, None)
    # The store of the edge to the sibling itself is its own business.
    _check_shared_branch_store(context, after, other, value, to_right)

    # A shared phi slot: the sibling's argument expects what its edge passes.
    context.entry_states[right].in_memory = {argument}
    context.spill_leader[argument] = value
    _check_shared_branch_store(context, after, value, value, to_left)
    with pytest.raises(AssertionError, match="needs a block of its own"):
        _check_shared_branch_store(context, after, other, value, to_left)
