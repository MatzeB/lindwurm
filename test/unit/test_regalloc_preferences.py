"""Assignment quality and deferred-transfer safety in the two-phase allocator."""

from __future__ import annotations

from io import StringIO

import pytest

import x86.mutate as mutate
from analysis.block_frequency import BlockFrequencyInfo, BranchProbabilityInfo
from ir.ir import Block, Operation, Value
from mir.mifunction import REGISTERS_ASSIGNED, MIFunction
from mir.mioperation import FixedRegisterResult, RegisterClassResult
from mir.register import RegisterClass
from mir.registers import assigned_register
from mir.verify import MIVerifyContext, check_function
from regalloc.affinities import affinity_costs
from regalloc.constraints import assign
from regalloc.liveness import compute_liveness
from regalloc.preference import live_points, match, preferred_instruction_assignment
from regalloc.regalloc import CommutationInfo, RegAllocContext
from regalloc.transfers import Move, TransferQueue, parallel_moves
from test.mir.fixtures import parse_mir_fragment
from x86.gen.instructions import I_ADD32rr, I_MOV64rr, I_XCHG64rr
from x86.gen.registers import CLS_GR64, R_RAX, R_RBX, R_RCX, R_RSI, R_RSP
from x86.regalloc import RESERVED, x86_allocate_registers


def _parse(source: str) -> MIFunction:
    return next(iter(parse_mir_fragment(StringIO(source))))


def _make_copy(
    before: Operation, value: Value, register_class: RegisterClass | None = None
) -> Value:
    return mutate.make_copy(before, value, register_class=register_class)


def _context(function: MIFunction) -> RegAllocContext:
    return RegAllocContext(
        liveness=compute_liveness({R_RSP}, function),
        unallocatable_units=sum(r.register_units for r in RESERVED),
        unallocatable_modeled={R_RSP},
        make_copy=_make_copy,
        rematerialize=mutate.rematerialize,
        can_commute=mutate.can_commute,
        make_spill_slot=mutate.make_spill_slot,
        spill=mutate.spill,
        reload=mutate.reload,
        swap=mutate.swap,
        copy_register_class=mutate.copy_register_class,
    )


def _verify(function: MIFunction) -> None:
    function.add_property(REGISTERS_ASSIGNED)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors, "\n".join(ctx.errors)


def test_fixed_read_does_not_displace_an_unrelated_preferred_register() -> None:
    result = match(
        {0: (R_RAX,), 1: (R_RAX, R_RBX, R_RCX), 2: (R_RAX, R_RBX, R_RCX)},
        {1: R_RAX, 2: R_RBX},
    )
    assert result is not None
    assert result[1] is R_RCX
    assert result[2] is R_RBX


def test_matching_accounts_for_weighted_preferences() -> None:
    result = match(
        {0: (R_RAX, R_RBX), 1: (R_RAX, R_RBX)},
        costs={0: {R_RAX: 0.0, R_RBX: 10.0}, 1: {R_RAX: 0.0, R_RBX: 1.0}},
    )
    assert result == {0: R_RAX, 1: R_RBX}


def test_phi_affinities_favor_the_hot_fixed_use() -> None:
    function = MIFunction(container=None)
    entry, hot, cold = (Block(parent=function) for _ in range(3))
    function.blocks.extend((entry, hot, cold))
    source = entry.add_argument(RegisterClassResult(CLS_GR64))
    preferred = hot.add_argument(FixedRegisterResult(R_RAX))
    other = cold.add_argument(FixedRegisterResult(R_RBX))
    entry.add_successor(hot).add_operand(source)
    entry.add_successor(cold).add_operand(source)
    frequencies = BlockFrequencyInfo[Block](
        BranchProbabilityInfo[Block](
            {entry: (hot, cold), hot: (), cold: ()},
            {entry: (0.9, 0.1), hot: (), cold: ()},
        ),
        {entry: 1.0, hot: 0.9, cold: 0.1},
    )
    costs = affinity_costs(
        function,
        {},
        frequencies,
        {source: (R_RAX, R_RBX), preferred: (R_RAX,), other: (R_RBX,)},
    )
    assert costs[source][R_RAX] < costs[source][R_RBX]


def test_tied_read_commutes_to_dying_operand() -> None:
    function = _parse(
        "func @commute scheduled {\n"
        " ^entry(%a:x.rdi, %b:x.rsi):\n"
        "   %sum:x.gr64<sub_32bit>, %flags:x.eflags = x.ADD32rr "
        "%a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>\n"
        "   x.RET64\n"
        "   > ^exit %sum, %a\n"
        "   ^exit(%result:x.rsi, %keep:x.rdi):\n"
        "}\n"
    )
    x86_allocate_registers(function, allocator="two-phase")
    _verify(function)
    addition = next(op for op in function.entry().operations if op.name is I_ADD32rr)
    assert assigned_register(addition.results[0]) is R_RSI
    assert assigned_register(addition.operands[0].value) is R_RSI
    assert not any(op.name is I_MOV64rr for op in function.entry().operations)


def test_non_tied_compare_does_not_probe_condition_code_commutation() -> None:
    function = _parse("""
func @compare scheduled {
 ^entry(%a:x.rdi, %b:x.rsi):
   %flags:x.eflags = x.CMP32rr %a:x.gr64<sub_32bit>, %b:x.gr64<sub_32bit>
   x.RET64
   > ^exit
   ^exit():
}
""")
    ctx = _context(function)

    def no_probe(_operation: Operation) -> tuple[CommutationInfo, ...]:
        pytest.fail("non-tied compares cannot improve destructive-input assignment")

    ctx.can_commute = no_probe
    preferred_instruction_assignment(ctx, function.entry().operations[0], {}, {})


@pytest.mark.parametrize("blocker", ["none", "live", "write"])
def test_deferred_transfer_retargets_only_an_available_producer_destination(
    blocker: str,
) -> None:
    function = _parse("""
func @retarget scheduled {
 ^entry(%a:x.rdi, %busy:x.rbx):
   x.RET64
   > ^exit %a, %busy
   ^exit(%result:x.rbx, %keep:x.rcx):
}
""")
    block = function.entry()
    ctx = _context(function)
    before = block.terminator()
    a, busy = block.arguments
    if blocker != "live":
        # Kill the original RBX value before the producer under consideration.
        early = ctx.make_copy(before, busy, None)
        assign(early, R_RCX)
        busy = early
    produced = ctx.make_copy(before, a, None)
    assign(produced, R_RAX)
    if blocker == "write":
        # An unused result still overwrites the physical register, even though
        # value liveness alone cannot see it after its definition.
        unused = ctx.make_copy(before, a, None)
        assign(unused, R_RBX)
    queue = TransferQueue()
    outputs = queue.add(ctx, before, [Move(0, produced, R_RBX), Move(1, busy, R_RCX)])
    edge = block.outs[0]
    for index, operand in enumerate(edge.operands):
        operand.set(outputs[index])
    _, after = live_points(ctx, function)
    queue.lower(ctx, function, after)
    _verify(function)
    assert assigned_register(produced) is (R_RBX if blocker == "none" else R_RAX)
    assert not any(op.name.name == "TwoPhaseTransfer" for op in block.operations)


def test_long_cycle_uses_swaps_when_all_registers_are_occupied() -> None:
    function = _parse("""
func @cycle scheduled {
 ^entry(%a:x.rax, %b:x.rbx, %c:x.rcx):
   x.RET64
   > ^exit %a, %b, %c
   ^exit(%x:x.rbx, %y:x.rcx, %z:x.rax):
}
""")
    ctx = _context(function)
    for reg in CLS_GR64:
        if reg not in (R_RAX, R_RBX, R_RCX):
            ctx.unallocatable_units |= reg.register_units
    block = function.entry()
    result = parallel_moves(
        ctx,
        block.terminator(),
        [
            Move(i, v, r)
            for i, (v, r) in enumerate(
                zip(block.arguments, (R_RBX, R_RCX, R_RAX), strict=True)
            )
        ],
    )
    for i, operand in enumerate(block.outs[0].operands):
        operand.set(result[i])
    _verify(function)
    swaps = [op for op in block.operations if op.name is I_XCHG64rr]
    assert len(swaps) == 2
    # Symbolically execute the emitted swaps, checking simultaneous semantics.
    values: dict[Value, int] = {v: i for i, v in enumerate(block.arguments)}
    for op in swaps:
        values[op.results[0]] = values[op.operands[1].value]
        values[op.results[1]] = values[op.operands[0].value]
    assert [values[o.value] for o in block.outs[0].operands] == [0, 1, 2]
