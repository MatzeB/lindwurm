"""Cached physical-register liveness agrees with an instruction-level solve."""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from io import StringIO

import pytest

from ir.ir import Block, Operation, Value
from ir.mutate import invalidate_operation
from mir.arbitrary import ARBITRARY, ArbitraryProperties, is_arbitrary
from mir.mifunction import MIFunction, set_value_name
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import Register, RegisterUnits, assigned_register, step_backward
from mir.verify import MIVerifyContext, check_function
from scheduler import edge_moves
from test.mir.fixtures import parse_mir_fragment
from x86.gen.registers import R_EAX, R_RAX, R_RBX, R_RCX, R_RDX, R_XMM0, R_XMM1


@dataclass(slots=True)
class _ClobberProperties(MIOperationProperties):
    clobbers: RegisterUnits = 0


OP = mioperation_name("op", "", _ClobberProperties, (MI_CLOBBERS,))


def _function(*names: str) -> tuple[MIFunction, list[Block]]:
    function = MIFunction(None)
    for name in names:
        block = Block(parent=function)
        set_value_name(block, name)
        function.blocks.append(block)
    return function, function.blocks


def _op(
    block: Block,
    reads: tuple[Value, ...] = (),
    writes: tuple[Register, ...] = (),
    clobbers: RegisterUnits = 0,
) -> Operation:
    operation = Operation(OP, block, _ClobberProperties(clobbers=clobbers))
    block.operations.append(operation)
    for value in reads:
        register = assigned_register(value)
        assert register is not None
        add_mi_operand(operation, FixedRegisterOperand(register), value)
    for register in writes:
        operation.add_result(FixedRegisterResult(register))
    return operation


def _units(value: Value) -> RegisterUnits:
    register = assigned_register(value)
    return 0 if register is None else register.register_units


def _reference_transfer(block: Block, live: RegisterUnits) -> RegisterUnits:
    for edge in block.outs:
        for operand in edge.operands:
            if not is_arbitrary(operand.value):
                live |= _units(operand.value)
    for operation in reversed(block.operations):
        live = step_backward(operation, live)
    for argument in block.arguments:
        live &= ~_units(argument)
    return live


def _reference_live_in(function: MIFunction) -> dict[Block, RegisterUnits]:
    """The original whole-function, instruction-by-instruction fixed point."""
    live_in: dict[Block, RegisterUnits] = dict.fromkeys(function.blocks, 0)
    changed = True
    while changed:
        changed = False
        for block in reversed(function.blocks):
            live = 0
            for edge in block.outs:
                live |= live_in[edge.dest]
            live = _reference_transfer(block, live)
            if live != live_in[block]:
                live_in[block] = live
                changed = True
    return live_in


def test_transfer_handles_kills_clobbers_reads_arguments_and_edge_uses() -> None:
    _, (entry, block, exit_block) = _function("entry", "effects", "exit")
    rbx = entry.add_argument(FixedRegisterResult(R_RBX))
    rdx = entry.add_argument(FixedRegisterResult(R_RDX))
    local = block.add_argument(FixedRegisterResult(R_XMM0))
    # Uncommitted: in the block whose edge alone reads it.
    arbitrary = Operation(ARBITRARY, block, ArbitraryProperties())
    block.operations.append(arbitrary)
    arbitrary_value = arbitrary.add_result(FixedRegisterResult(R_XMM1))
    _op(block, (local, rbx, rdx), (R_RDX,), R_RCX.register_units)
    # A narrow write kills the overlapping full register, even if unused.
    _op(block, writes=(R_EAX,))
    # Edge reads occur after the final instruction's results become defined.
    result = _op(block, writes=(R_RBX,)).results[0]
    exit_block.add_argument(FixedRegisterResult(R_RBX))
    exit_block.add_argument(FixedRegisterResult(R_XMM1))
    block.add_successor(exit_block, values=(result, arbitrary_value))
    transfer = edge_moves._register_transfer(block)
    assert transfer.generated == R_RBX.register_units | R_RDX.register_units
    registers = (R_RAX, R_RBX, R_RCX, R_RDX, R_XMM0, R_XMM1)
    for subset in range(1 << len(registers)):
        live = 0
        for index, register in enumerate(registers):
            if subset & (1 << index):
                live |= register.register_units
        assert transfer.generated | (live & transfer.preserved) == _reference_transfer(
            block, live
        )


@pytest.mark.parametrize("reverse_order", [False, True])
def test_closed_loop_liveness_and_removing_its_last_use(reverse_order: bool) -> None:
    function, (entry, first, second, other) = _function(
        "entry", "first", "second", "other"
    )
    value = entry.add_argument(FixedRegisterResult(R_RAX))
    entry.add_successor(first)
    entry.add_successor(other)
    first.add_successor(second)
    second.add_successor(first)
    other.add_successor(second)
    use = _op(second, (value,))
    if reverse_order:
        function.blocks[1:] = reversed(function.blocks[1:])
    transfers = {
        block: edge_moves._register_transfer(block) for block in function.blocks
    }
    live = edge_moves._live_in_units(function, transfers)
    assert live == _reference_live_in(function)
    assert live == {
        entry: 0,
        first: R_RAX.register_units,
        second: R_RAX.register_units,
        other: R_RAX.register_units,
    }
    invalidate_operation(use)
    edge_moves._refresh_live_in((second,), transfers, live)
    assert live == _reference_live_in(function) == dict.fromkeys(function.blocks, 0)


def test_fixed_point_does_not_rescan_instructions(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    function, (entry, first, second) = _function("entry", "first", "second")
    value = entry.add_argument(FixedRegisterResult(R_RAX))
    entry.add_successor(second)
    second.add_successor(first)
    first.add_successor(second)
    for _ in range(100):
        _op(first, (value,))
    expected = _reference_live_in(function)
    transfers = {
        block: edge_moves._register_transfer(block) for block in function.blocks
    }

    def unexpected_scan(_operation: Operation, _live: RegisterUnits) -> RegisterUnits:
        pytest.fail("the fixed point must only evaluate cached block transfers")

    monkeypatch.setattr(edge_moves, "step_backward", unexpected_scan)
    assert edge_moves._live_in_units(function, transfers) == expected


def test_hoist_and_argument_removal_refresh_transfers(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    refresh = edge_moves._refresh_live_in
    argument_counts: list[int] = []

    def checked_refresh(
        changed: tuple[Block, ...],
        transfers: dict[Block, edge_moves._RegisterTransfer],
        live_in: dict[Block, RegisterUnits],
    ) -> Iterable[Block]:
        refreshed = refresh(changed, transfers, live_in)
        argument_counts.append(sum(len(block.arguments) for block in function.blocks))
        assert transfers == {
            block: edge_moves._register_transfer(block) for block in function.blocks
        }
        assert live_in == _reference_live_in(function)
        return refreshed

    monkeypatch.setattr(edge_moves, "_refresh_live_in", checked_refresh)
    function = parse_mir_fragment(
        StringIO("""func @moves scheduled registers_assigned {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %flags:x.eflags = x.TEST32rr %a:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
    x.JCC_1 [$x.equal] %flags:x.eflags
    > ^left %s, %a
    > ^right %s, %b
  ^left(%sl:state, %x:x.rdi):
    %copied_x:x.rax = x.MOV64rr %x:x.gr64
    x.JMP_1
    > ^join %sl
  ^right(%sr:state, %y:x.rsi):
    %copied_y:x.rcx = x.MOV64rr %y:x.gr64
    x.JMP_1
    > ^join %sr
  ^join(%sj:state):
    x.RET64
    > ^exit %sj
    ^exit(%end:state):
}
""")
    )[0]
    verification = MIVerifyContext()
    check_function(verification, function)
    assert not verification.errors
    edge_moves.hoist_edge_moves(function)
    check_function(verification, function)
    assert not verification.errors
    assert argument_counts == [8, 7]


def test_insertion_around_clobbers() -> None:
    _, (block,) = _function("test")
    call = _op(block, writes=(R_RAX,), clobbers=R_RCX.register_units)
    branch = _op(block, reads=(call.results[0],))
    assert (
        edge_moves._insertion_point(block, branch, [], R_RCX.register_units) is branch
    )
    assert edge_moves._insertion_point(block, branch, [], R_RBX.register_units) is call


@pytest.mark.parametrize("same", [True, False])
def test_expensive_prefix_needs_every_path(same: bool) -> None:
    # Price MOV as expensive here. The left source is an edge argument.
    source = "%a" if same else "%b"
    function = parse_mir_fragment(
        StringIO(
            """func @moves scheduled registers_assigned {
  ^entry(%s:state, %a:x.rdi, %b:x.rsi):
    %flags:x.eflags = x.TEST32rr %a:x.gr64<sub_32bit>, %a:x.gr64<sub_32bit>
    x.JCC_1 [$x.equal] %flags:x.eflags
    > ^left %s, %a
    > ^right %s
  ^left(%sl:state, %x:x.rdi):
    %l:x.rax = x.MOV64rr %x:x.gr64
    x.JMP_1
    > ^join %sl, %l
  ^right(%sr:state):
    %r:x.rax = x.MOV64rr %source:x.gr64
    x.JMP_1
    > ^join %sr, %r
  ^join(%sj:state, %v:x.rax):
    x.RET64
    > ^exit %sj, %v
    ^exit(%end:state, %res:x.rax):
}
""".replace("%source", source)
        )
    )[0]
    entry, left, right, *_ = function.blocks
    move = left.operations[0].name
    edge_moves.hoist_edge_moves(function, no_speculation=(move,))
    assert [
        sum(op.name is move for op in b.operations) for b in (entry, left, right)
    ] == ([1, 0, 0] if same else [0, 1, 1])
