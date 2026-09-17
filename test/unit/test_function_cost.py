from __future__ import annotations

from io import StringIO
from pathlib import Path

import pytest

from analysis.block_frequency import (
    BlockFrequencyInfo,
    compute_block_frequencies,
    compute_branch_probabilities,
)
from analysis.function_cost import estimate_function_cost, print_cost_comparison
from cg_test import CGContext, cg_function
from graph.loops import compute_loopinfo
from ir.ir import Block, Operation, OperationName, predecessor_blocks, successor_blocks
from ir.mutate import set_edge_destination
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import ANY_STATE_OP
from x86.cost import X86CostModel
from x86.instructions import (
    I_JCC_1,
    I_JMP_1,
    I_JMP_2,
    I_JMP_4,
    I_RET64,
    I_ADD64mr,
    I_LEA64r,
    I_MOV32rr,
    I_MOV64mr,
    I_MOV64rm,
)


def _function(
    graph: dict[str, tuple[str, ...]],
) -> tuple[MIFunction, dict[str, Block], BlockFrequencyInfo[Block]]:
    function = MIFunction(container=None)
    blocks = {name: Block(parent=function) for name in graph}
    function.blocks.extend(blocks.values())
    for name, targets in graph.items():
        block = blocks[name]
        # Zero-cost non-machine terminators keep the arithmetic in these tests
        # focused on the operations being compared; no codegen is done here.
        terminator = Operation(OperationName("branch"), block)
        block.operations.append(terminator)
        for target in targets:
            block.add_successor(blocks[target])
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    branches = compute_branch_probabilities(loops, successor_blocks)
    return function, blocks, compute_block_frequencies(loops, branches)


def _insert(block: Block, name: OperationName) -> None:
    block.operations.insert(-1, Operation(name, block))


def test_cost_model_uses_memory_traits_and_ignores_bookkeeping() -> None:
    model = X86CostModel()
    assert model(Operation(I_MOV32rr)) == 1
    assert model(Operation(I_MOV64rm)) == 2
    assert model(Operation(I_MOV64mr)) == 2
    assert model(Operation(I_ADD64mr)) == 3
    assert model(Operation(I_LEA64r)) == 1  # An address operand is not a load.
    assert model(Operation(ANY_STATE_OP)) == 0
    for jump in (I_JMP_1, I_JMP_2, I_JMP_4):
        assert model(Operation(jump)) == 0
        assert X86CostModel(instruction=5)(Operation(jump)) == 0
    assert model(Operation(I_JCC_1)) == 1
    assert model(Operation(I_RET64)) == 1
    assert X86CostModel(instruction=2, load=3, store=4)(Operation(I_ADD64mr)) == 9
    with pytest.raises(ValueError, match="weights"):
        X86CostModel(load=-1)


def test_hot_and_cold_changes_and_before_snapshot() -> None:
    function, blocks, frequencies = _function(
        {"entry": ("loop",), "loop": ("loop", "exit"), "exit": (), "dead": ()}
    )
    _insert(blocks["entry"], I_MOV64rm)  # Existing program load counts too.
    _insert(blocks["loop"], I_MOV32rr)
    model = X86CostModel()
    before = estimate_function_cost(function, frequencies, model)
    assert before.static == 3
    assert before.weighted == pytest.approx(13)

    _insert(blocks["loop"], I_MOV64rm)
    _insert(blocks["exit"], I_MOV64mr)
    _insert(blocks["dead"], I_MOV64rm)
    after = estimate_function_cost(function, frequencies, model)
    assert before.static == 3
    assert before.weighted == pytest.approx(13)
    assert after.static - before.static == 6
    assert after.weighted - before.weighted == pytest.approx(24)
    assert after.blocks[blocks["dead"]].weighted == 0


def test_removing_instructions_can_improve_the_score() -> None:
    function, blocks, frequencies = _function({"entry": ()})
    _insert(blocks["entry"], I_MOV64rm)
    before = estimate_function_cost(function, frequencies, X86CostModel())
    blocks["entry"].operations.pop(0)
    after = estimate_function_cost(function, frequencies, X86CostModel())
    assert after.weighted - before.weighted == -2


def test_closed_loop_costs_are_finite_and_report_the_cap() -> None:
    function, blocks, frequencies = _function({"entry": ("loop",), "loop": ("loop",)})
    _insert(blocks["loop"], I_MOV32rr)
    before = estimate_function_cost(
        function, frequencies, X86CostModel(), maximum_frequency=100
    )
    _insert(blocks["loop"], I_MOV64mr)
    after = estimate_function_cost(
        function, frequencies, X86CostModel(), maximum_frequency=100
    )
    assert before.weighted == 100
    assert after.weighted == 300
    report = StringIO()
    print_cost_comparison("forever", before, after, report)
    assert "100.000 -> 300.000 (+200.000)" in report.getvalue()
    assert "frequency cap applied to 1 blocks before, 1 after" in report.getvalue()


def test_rejects_changed_cfg_and_invalid_instruction_cost() -> None:
    function, blocks, frequencies = _function({"entry": ("exit",), "exit": ()})
    with pytest.raises(ValueError, match="instruction costs"):
        estimate_function_cost(function, frequencies, lambda _: float("nan"))
    set_edge_destination(blocks["entry"].outs[0], blocks["entry"])
    with pytest.raises(ValueError, match="CFG changed"):
        estimate_function_cost(function, frequencies, X86CostModel())


def test_codegen_reports_costs_separately_from_assembly() -> None:
    with (Path(__file__).parents[1] / "euclid.ll").open(encoding="utf-8") as source:
        module = parse(source)
    assert module is not None
    assembly, report = StringIO(), StringIO()
    ctx = CGContext(assembly, None, {}, regalloc_cost_out=report)
    cg_function(ctx, module.functions[0], 0)
    assert "Register allocation cost for gcd (heuristic units):" in report.getvalue()
    # The report is independent of the allocator's particular register choices.
    # Numeric weighting and deltas are covered by the cost-model tests above.
    assert "  static:" in report.getvalue()
    assert "  weighted per entry:" in report.getvalue()
    assert "Register allocation cost" not in assembly.getvalue()
    assert "idivl" in assembly.getvalue()
