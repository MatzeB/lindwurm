from __future__ import annotations

import random
from dataclasses import dataclass
from unittest.mock import patch

import pytest

from ir.ir import INVALID_BLOCK, Block, Operation
from mir.mifunction import REGISTERS_ASSIGNED, SCHEDULED, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    add_mi_operand,
    mioperation_name,
)
from mir.registers import assigned_register, step_backward
from regalloc.post_regalloc_liveness import RegisterLivenessQuery
from target.registers import Register

LOW = Register("low", 1, "low", {})
HIGH = Register("high", 2, "high", {})
PAIR = Register("pair", 3, "pair", {})
OTHER = Register("other", 4, "other", {})


@dataclass(slots=True)
class ClobberProperties(MIOperationProperties):
    clobbers: int = 0


def _operation(clobbers: int = 0) -> Operation:
    opcode = mioperation_name("op", "", ClobberProperties, (MI_CLOBBERS,))
    return Operation(opcode, INVALID_BLOCK, ClobberProperties(clobbers=clobbers))


def _read(operation: Operation, register: Register) -> None:
    add_mi_operand(
        operation,
        FixedRegisterOperand(register),
        Block().add_argument(FixedRegisterResult(register)),
    )


def test_unused_write_kills_only_its_units() -> None:
    operation = _operation()
    operation.add_result(FixedRegisterResult(LOW))
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 6


def test_overlapping_read_is_added_after_writes() -> None:
    operation = _operation()
    operation.add_result(FixedRegisterResult(PAIR))
    _read(operation, LOW)
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 5


def test_clobbers_kill_crossing_values_but_keep_arguments() -> None:
    operation = _operation(PAIR.register_units)
    operation.add_result(FixedRegisterResult(OTHER))
    _read(operation, HIGH)
    assert step_backward(operation, PAIR.register_units | OTHER.register_units) == 2


def test_backward_walk_tracks_definitions_and_reads() -> None:
    define = _operation()
    define.add_result(FixedRegisterResult(PAIR))
    use = _operation()
    _read(use, LOW)
    live = step_backward(use, OTHER.register_units)
    assert live == LOW.register_units | OTHER.register_units
    live = step_backward(define, live)
    assert live == OTHER.register_units


def _graph(edges: list[tuple[int, ...]]) -> tuple[MIFunction, list[Block]]:
    function = MIFunction(container=None)
    function.properties.update((SCHEDULED, REGISTERS_ASSIGNED))
    blocks = [Block(parent=function) for _ in edges]
    function.blocks.extend(blocks)
    for block, successors in zip(blocks, edges, strict=True):
        for index in successors:
            block.add_successor(blocks[index])
    return function, blocks


def _append(
    block: Block,
    reads: tuple[Register, ...] = (),
    writes: tuple[Register, ...] = (),
    clobbers: int = 0,
) -> Operation:
    operation = _operation(clobbers)
    operation.block = block
    block.operations.append(operation)
    for register in reads:
        _read(operation, register)
    for register in writes:
        operation.add_result(FixedRegisterResult(register))
    return operation


def _dense_registers(function: MIFunction) -> dict[Block, int]:
    ins = dict.fromkeys(function.blocks, 0)
    outs = ins.copy()
    changed = True
    while changed:
        changed = False
        for block in reversed(function.blocks):
            live = 0
            for edge in block.outs:
                live |= ins[edge.dest]
                for operand in edge.operands:
                    register = assigned_register(operand.value)
                    if register is not None:
                        live |= register.register_units
            out = live
            for operation in reversed(block.operations):
                live = step_backward(operation, live)
            for argument in block.arguments:
                register = assigned_register(argument)
                if register is not None:
                    live &= ~register.register_units
            if (ins[block], outs[block]) != (live, out):
                ins[block], outs[block] = live, out
                changed = True
    return outs


@pytest.mark.parametrize("seed", range(30))
def test_queries_match_dense_register_dataflow(seed: int) -> None:
    # Exercise physical-register transfer functions independently of SSA,
    # including irreducible cycles and disconnected components.
    rng = random.Random(seed)  # noqa: S311 -- reproducible dataflow graphs
    count = 24
    function, blocks = _graph(
        [tuple(rng.sample(range(count), rng.randrange(3))) for _ in range(count)]
    )
    registers = (LOW, HIGH, PAIR, OTHER)
    for block in blocks:
        for _ in range(rng.randrange(5)):
            _append(
                block,
                tuple(rng.sample(registers, rng.randrange(3))),
                tuple(rng.sample(registers, rng.randrange(3))),
                rng.randrange(8),
            )
        if rng.randrange(3) == 0:
            block.add_argument(FixedRegisterResult(rng.choice(registers)))
        for edge in block.outs:
            if rng.randrange(3) == 0:
                edge.add_operand(
                    Block().add_argument(FixedRegisterResult(rng.choice(registers)))
                )
    expected = _dense_registers(function)
    for requested in ((), (LOW,), (PAIR,), (HIGH, OTHER), registers):
        query = RegisterLivenessQuery(function, frozenset(requested))
        mask = 0
        for register in requested:
            mask |= register.register_units
        rng.shuffle(blocks)
        for block in blocks:
            assert query.live_out(block) == expected[block] & mask
            assert query.live_out(block) == expected[block] & mask
            live = expected[block]
            for operation in reversed(block.operations):
                assert query.live_after(operation) == live & mask
                assert query.live_after(operation) == live & mask
                live = step_backward(operation, live)


def test_partial_write_does_not_kill_other_units() -> None:
    function, (entry, use) = _graph([(1,), ()])
    _append(use, writes=(LOW,))
    _append(use, reads=(PAIR,))
    assert RegisterLivenessQuery(function, frozenset({PAIR})).live_out(entry) == 2


def test_tied_read_precedes_clobber_and_unused_write() -> None:
    function, (entry, use) = _graph([(1,), ()])
    _append(use, reads=(LOW,), writes=(PAIR,), clobbers=7)
    assert RegisterLivenessQuery(function, frozenset({PAIR})).live_out(entry) == 1


def test_edge_read_after_terminator_and_argument_definition() -> None:
    function, (entry, end) = _graph([(1,), ()])
    value = _append(entry, writes=(LOW,)).results[0]
    entry.outs[0].add_operand(value)
    end.add_argument(FixedRegisterResult(HIGH))
    _append(end, reads=(HIGH,))
    query = RegisterLivenessQuery(function, frozenset({PAIR}))
    assert query.live_out(entry) == 1
    assert query.live_out(end) == 0


def test_search_stops_at_first_read() -> None:
    function, (entry, use, tail) = _graph([(1,), (2,), ()])
    _append(use, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    assert query.live_out(entry) == 1
    assert tail not in query._summaries


def test_search_stops_at_first_write() -> None:
    function, (entry, define, tail) = _graph([(1,), (2,), ()])
    _append(define, writes=(LOW,))
    _append(tail, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    assert query.live_out(entry) == 0
    assert tail not in query._summaries


@pytest.mark.parametrize("read", [False, True])
def test_long_closed_cycle_is_iterative(read: bool) -> None:
    count = 3000
    function, blocks = _graph([((index + 1) % count,) for index in range(count)])
    if read:
        _append(blocks[-1], reads=(HIGH,))
    query = RegisterLivenessQuery(function, frozenset({PAIR}))
    assert query.live_out(blocks[0]) == (2 if read else 0)


def test_query_requires_allocated_schedule() -> None:
    function = MIFunction(container=None)
    with pytest.raises(ValueError, match="scheduled, allocated"):
        RegisterLivenessQuery(function, frozenset({LOW}))


@pytest.mark.parametrize("read", [False, True])
def test_later_queries_reuse_reachability_proofs(read: bool) -> None:
    function, (first, middle, last, second) = _graph([(1,), (2,), (1,), (1,)])
    if read:
        _append(last, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    expected = 1 if read else 0
    assert query.live_out(first) == expected
    facts = query._live_in if read else query._dead_in
    assert facts[middle] == 1
    # Drop local summaries to ensure the second root can use the previously
    # proven entry fact without rebuilding or traversing the cycle again.
    query._summaries.clear()
    assert query.live_out(second) == expected
    assert not query._summaries


def test_early_success_does_not_cache_unsearched_branch_as_dead() -> None:
    function, (root, left, right, use) = _graph([(1, 2), (3,), (), ()])
    _append(right, reads=(LOW,))
    _append(use, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    assert query.live_out(root) == 1
    assert query.live_out(left) == 1


def test_instruction_queries_share_one_lazy_backward_scan() -> None:
    function, (block,) = _graph([()])
    first = _append(block, writes=(PAIR,))
    middle = _append(block, reads=(LOW,))
    last = _append(block, reads=(HIGH,))
    query = RegisterLivenessQuery(function, frozenset({PAIR}))
    with patch(
        "regalloc.post_regalloc_liveness.step_backward", wraps=step_backward
    ) as step:
        assert query.live_after(last) == 0
        step.assert_not_called()
        assert query.live_after(middle) == 2
        assert query.live_after(middle) == 2
        assert step.call_count == 1
        assert query.live_after(first) == 3
        assert step.call_count == 2


def test_changing_blocks_resets_cursor_but_retains_exit_cache() -> None:
    function, (first, second) = _graph([(1,), ()])
    define = _append(first, writes=(LOW,))
    use = _append(second, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    assert query.live_after(define) == 1
    assert query.live_after(use) == 0
    with patch.object(RegisterLivenessQuery, "_edge_reads", side_effect=AssertionError):
        assert query.live_after(define) == 1


def test_forward_query_requires_explicit_cursor_reset() -> None:
    function, (block,) = _graph([()])
    first = _append(block, writes=(LOW,))
    last = _append(block, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({LOW}))
    assert query.live_after(first) == 1
    with pytest.raises(ValueError, match="reverse schedule order"):
        query.live_after(last)
    query.reset_cursor()
    assert query.live_after(last) == 0


def test_cursor_steps_across_current_replacement() -> None:
    function, (block,) = _graph([()])
    define = _append(block, writes=(PAIR,))
    original = _append(block, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({PAIR}))
    assert query.live_after(original) == 0
    replacement = _operation()
    replacement.block = block
    _read(replacement, HIGH)
    block.operations[-1] = replacement
    assert query.live_after(replacement) == 0
    assert query.live_after(define) == 2


def test_instruction_count_change_restarts_cursor() -> None:
    function, (block,) = _graph([()])
    define = _append(block, writes=(PAIR,))
    _append(block, reads=(LOW,))
    query = RegisterLivenessQuery(function, frozenset({PAIR}))
    assert query.live_after(define) == 1
    _append(block, reads=(HIGH,))
    assert query.live_after(define) == 3
