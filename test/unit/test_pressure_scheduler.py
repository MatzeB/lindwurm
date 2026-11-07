"""Local pressure search preserves dependencies, flags, and bank maxima."""

from __future__ import annotations

from dataclasses import dataclass
from io import StringIO
from itertools import permutations
from random import Random

import pytest

from analysis.register_pressure import PressureBank, compute_register_pressure
from cg_test import CGContext, cg_function
from ir.ir import TERMINATOR, Block, Operation, Value
from llvm_parse.parser import parse
from mir.mifunction import SCHEDULED, MIFunction
from mir.mioperation import (
    MI_CLOBBERS,
    ControlFlowShape,
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationProperties,
    RegisterClassOperand,
    RegisterClassResult,
    add_mi_operand,
    mioperation_name,
)
from mir.register import Register, RegisterClass
from scheduler.pressure import (
    PressureScheduleOptions,
    PressureScheduleStatistics,
    schedule_pressure,
)
from x86.gen.registers import CLS_GR64, CLS_VR128, R_EFLAGS, R_RAX, R_RDX
from x86.policy import DEFAULT_POLICY, decide_frame_pointer
from x86.regalloc import UNSPILLABLE_REGISTERS
from x86.register_pressure import x86_pressure_banks, x86_register_pressure

OP = mioperation_name("op", "", MIOperationProperties, ())
JUMP = mioperation_name(
    "jump", "", MIOperationProperties, (TERMINATOR,), control_flow=ControlFlowShape.JUMP
)


@dataclass(slots=True)
class _ClobberProperties(MIOperationProperties):
    clobbers: int = 0


def _block() -> tuple[MIFunction, Block]:
    fn = MIFunction(None)
    fn.add_property(SCHEDULED)
    fn.policy = decide_frame_pointer(fn, DEFAULT_POLICY)
    block = Block(parent=fn)
    fn.blocks.append(block)
    return fn, block


def _op(
    block: Block, *inputs: Value, cls: RegisterClass | None = CLS_GR64
) -> Operation:
    op = Operation(OP, block, MIOperationProperties())
    block.operations.append(op)
    for value in inputs:
        if isinstance(value.type, FixedRegisterResult):
            add_mi_operand(op, FixedRegisterOperand(value.type.register), value)
        else:
            assert isinstance(value.type, RegisterClassResult)
            add_mi_operand(op, RegisterClassOperand(value.type.register_class), value)
    if cls is not None:
        op.add_result(RegisterClassResult(cls))
    return op


def test_closes_lifetimes_instead_of_frontloading_definitions() -> None:
    fn, block = _block()
    defs = [_op(block) for _ in range(4)]
    uses = [_op(block, op.results[0], cls=None) for op in defs]
    original_ops = set(block.operations)
    assert x86_register_pressure(fn).maximum["GPR"] == 4
    stats = schedule_pressure(fn, x86_pressure_banks(fn))
    assert stats.blocks_changed == 1
    assert x86_register_pressure(fn).maximum["GPR"] == 1
    assert set(block.operations) == original_ops
    for define, use in zip(defs, uses, strict=True):
        assert block.operations.index(define) < block.operations.index(use)


def test_flags_are_not_clobbered_by_reordering() -> None:
    fn, block = _block()
    data = _op(block)
    flags = _op(block, cls=None).add_result(FixedRegisterResult(R_EFLAGS))
    use = _op(block, data.results[0], flags, cls=None)
    clobber = _op(block, cls=None)
    clobber.add_result(FixedRegisterResult(R_EFLAGS))
    schedule_pressure(fn, x86_pressure_banks(fn), UNSPILLABLE_REGISTERS)
    positions = {op: i for i, op in enumerate(block.operations)}
    assert isinstance(flags.owner, Operation)
    assert not positions[flags.owner] < positions[clobber] < positions[use]


def test_clobber_footprint_and_two_banks_match_the_reporter() -> None:
    fn, block = _block()
    gprs = [_op(block) for _ in range(3)]
    xmms = [_op(block, cls=CLS_VR128) for _ in range(3)]
    for op in [*gprs, *xmms]:
        _op(block, op.results[0], cls=None)
    fixed = _op(block, cls=None)
    value = gprs[0].results[0]
    add_mi_operand(fixed, FixedRegisterOperand(R_RAX), value)
    fixed.add_result(FixedRegisterResult(R_RDX))
    before = x86_register_pressure(fn).maximum
    schedule_pressure(fn, x86_pressure_banks(fn))
    after = x86_register_pressure(fn).maximum
    assert all(after[name] <= before[name] for name in before)
    assert after["GPR"] >= 2
    assert after["XMM"] == 1


def test_terminator_result_on_edge_is_not_a_dependency_cycle() -> None:
    fn, block = _block()
    successor = Block(parent=fn)
    fn.blocks.append(successor)
    op = _op(block)
    _op(block, op.results[0], cls=None)
    jump = Operation(JUMP, block, MIOperationProperties())
    block.operations.append(jump)
    result = jump.add_result(RegisterClassResult(CLS_GR64))
    successor.add_argument(RegisterClassResult(CLS_GR64))
    block.add_successor(successor).add_operand(result)
    schedule_pressure(fn, x86_pressure_banks(fn))
    assert block.operations[-1] is jump


def test_search_budget_and_large_block_fallback_preserve_input() -> None:
    for options in (
        PressureScheduleOptions(max_evaluations=1),
        PressureScheduleOptions(max_operations=1),
    ):
        fn, block = _block()
        defs = [_op(block) for _ in range(3)]
        for op in defs:
            _op(block, op.results[0], cls=None)
        original = list(block.operations)
        stats = schedule_pressure(fn, x86_pressure_banks(fn), options=options)
        assert block.operations == original
        assert stats.budget_exhaustions or stats.oversized_blocks


def _retry_graph(
    options: PressureScheduleOptions, registers: int = 3, *, clobber: bool = False
) -> tuple[tuple[int, ...], int, PressureScheduleStatistics]:
    # Several overlapping expression trees: the narrow beam misses an order
    # that closes the later trees before reopening the first one's values.
    edges = (
        (),
        (0,),
        (0, 1),
        (0,),
        (0, 3),
        (0,),
        (),
        (0, 1, 3),
        (),
        (6, 7, 8),
        (),
        (6, 7),
        (0, 1, 4),
        (10, 12),
    )
    regs = tuple(Register(f"r{i}", 1 << i, f"r{i}", {}) for i in range(registers))
    mask = (1 << registers) - 1
    cls = RegisterClass("retry", mask, True, registers, 64, regs)
    bank = PressureBank("R", regs)
    fn, block = _block()
    ops: list[Operation] = []
    for inputs in edges:
        ops.append(_op(block, *(ops[i].results[0] for i in inputs), cls=cls))
    if clobber:
        name = mioperation_name("clobber", "", _ClobberProperties, (MI_CLOBBERS,))
        operation = Operation(name, block, _ClobberProperties(clobbers=mask))
        block.operations.append(operation)
        ops.append(operation)
    stats = schedule_pressure(fn, (bank,), options=options)
    return (
        tuple(ops.index(op) for op in block.operations),
        compute_register_pressure(fn, (bank,)).maximum["R"],
        stats,
    )


def test_adaptive_retry_reduces_unresolved_pressure() -> None:
    _, narrow_peak, _ = _retry_graph(PressureScheduleOptions(retry_beam_width=0))
    order, peak, stats = _retry_graph(PressureScheduleOptions())
    assert peak < narrow_peak
    assert stats.blocks_retried == stats.retry_improvements == 1
    assert 0 < stats.retry_evaluations < stats.candidate_evaluations <= 20_000
    assert order == _retry_graph(PressureScheduleOptions())[0]


def test_healthy_blocks_keep_the_ordinary_order() -> None:
    ordinary, _, _ = _retry_graph(PressureScheduleOptions(retry_beam_width=0), 8)
    order, peak, stats = _retry_graph(PressureScheduleOptions(), 8)
    assert peak <= 8
    assert order == ordinary
    assert stats.blocks_retried == stats.retry_evaluations == 0


def test_retry_shares_the_ordinary_search_budget_and_keeps_its_incumbent() -> None:
    ordinary, peak, normal = _retry_graph(PressureScheduleOptions(retry_beam_width=0))
    for extra in (0, 1):
        options = PressureScheduleOptions(
            max_evaluations=normal.candidate_evaluations + extra
        )
        order, actual_peak, stats = _retry_graph(options)
        assert order == ordinary
        assert actual_peak == peak
        assert stats.candidate_evaluations <= options.max_evaluations
        assert stats.retry_evaluations == extra
        assert stats.retry_improvements == 0
        if extra:
            assert stats.budget_exhaustions == 1


def test_retry_respects_the_small_block_limit() -> None:
    options = PressureScheduleOptions(beam_max_operations=13)
    order, _, stats = _retry_graph(options)
    ordinary, _, _ = _retry_graph(
        PressureScheduleOptions(beam_max_operations=13, retry_beam_width=0)
    )
    assert order == ordinary
    assert stats.blocks_retried == 0


def test_bank_clobbers_keep_the_ordinary_search() -> None:
    order, peak, stats = _retry_graph(PressureScheduleOptions(), clobber=True)
    ordinary, _, _ = _retry_graph(
        PressureScheduleOptions(retry_beam_width=0), clobber=True
    )
    assert peak > 3
    assert order == ordinary
    assert stats.blocks_retried == 0


def test_small_dags_against_independent_exhaustive_pressure_oracle() -> None:
    # Single interchangeable bank, one output per node, no fixed constraints.
    # Exhaustive permutations and direct lifetime intervals deliberately avoid
    # the scheduler's graph and pressure implementation.
    regs = tuple(Register(f"r{i}", 1 << i, f"r{i}", {}) for i in range(8))
    cls = RegisterClass("all", 255, True, 8, 64, regs)
    bank = PressureBank("R", regs)
    random = Random(917)  # noqa: S311 -- deterministic test graphs
    for _ in range(12):
        count = 6
        edges = {
            (i, j)
            for i in range(count)
            for j in range(i + 1, count)
            if random.random() < 0.3
        }
        successors = [{j for source, j in edges if source == i} for i in range(count)]
        best = count
        for order in permutations(range(count)):
            position = {node: i for i, node in enumerate(order)}
            if any(position[a] >= position[b] for a, b in edges):
                continue
            live: set[int] = set()
            peak = 0
            for i, node in enumerate(order):
                before = len(live)
                live = {v for v in live if any(position[u] > i for u in successors[v])}
                # Dead results still write; a dying read can supply the slot.
                peak = max(peak, before, len(live) + 1)
                if successors[node]:
                    live.add(node)
            best = min(best, peak)
        fn, block = _block()
        ops: list[Operation] = []
        for node in range(count):
            ops.append(
                _op(
                    block,
                    *(ops[i].results[0] for i in range(node) if (i, node) in edges),
                    cls=cls,
                )
            )
        schedule_pressure(
            fn,
            (bank,),
            options=PressureScheduleOptions(
                beam_width=1024, ready_limit=64, max_evaluations=100_000
            ),
        )
        assert compute_register_pressure(fn, (bank,)).maximum["R"] == best


@pytest.mark.parametrize(
    ("filename", "allocator"),
    [
        (filename, allocator)
        for filename in (
            "test/inputs/euclid.ll",
            "test/inputs/queens.ll",
            "test/x86/regalloc/regalloc_swap.ll",
            "test/x86/regalloc/regalloc_preserve.ll",
            "test/inputs/isel_narrow_ops.ll",
            "test/x86/frame_layout/dynamic_alloca.ll",
            "test/x86/calls/invoke.ll",
            "test/x86/calls/invoke_lea_flags.ll",
        )
        for allocator in ("current", "two-phase")
        # Invoke support is an independent two-phase allocator limitation.
        if allocator == "current" or "invoke" not in filename
    ],
)
def test_experimental_pipeline_verifies(allocator: str, filename: str) -> None:
    with open(filename, encoding="utf-8") as fp:
        module = parse(fp)
    assert module is not None
    ctx = CGContext(StringIO(), {}, scheduler="pressure")
    assert allocator in ("current", "two-phase")
    ctx.regalloc = allocator
    for i, fn in enumerate(module.functions):
        if fn:
            cg_function(ctx, fn, i)
