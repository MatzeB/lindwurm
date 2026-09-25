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
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction
from mir.mistate import ANY_STATE_OP
from passes.run import PassRunContext, pass_name
from scheduler.block_layout import layout_blocks
from x86.cost import X86CostModel
from x86.emit import epilogue_cost, prologue_cost
from x86.instructions import (
    I_JCC_1,
    I_JMP_1,
    I_JMP_2,
    I_JMP_4,
    I_RET64,
    I_ADD64mr,
    I_ADD64ri32,
    I_LEA64r,
    I_MOV32rr,
    I_MOV64mr,
    I_MOV64rm,
    I_SUB64ri32,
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
        assert model(Operation(jump)) == 1
        assert X86CostModel(instruction=5)(Operation(jump)) == 5
    assert model(Operation(I_JCC_1)) == 1
    assert model(Operation(I_RET64)) == 1
    assert X86CostModel(instruction=2, load=3, store=4)(Operation(I_ADD64mr)) == 9
    with pytest.raises(ValueError, match="weights"):
        X86CostModel(load=-1)


@pytest.mark.parametrize("shape", ["jump", "conditional", "same_targets"])
@pytest.mark.parametrize("following", ["taken", "not_taken", "elsewhere"])
def test_branch_costs_discount_fallthrough_only_after_layout(
    shape: str, following: str
) -> None:
    targets = ("taken",) if shape == "jump" else ("taken", "not_taken")
    if shape == "same_targets":
        targets = ("taken", "taken")
    function, blocks, _ = _function(
        {"entry": targets, "taken": (), "not_taken": (), "elsewhere": (), "exit": ()}
    )
    branch = blocks["entry"].terminator()
    branch.name = I_JMP_1 if shape == "jump" else I_JCC_1
    function.blocks.remove(blocks[following])
    function.blocks.insert(1, blocks[following])
    model = X86CostModel(instruction=3)
    assert model(branch) == 3
    function.add_property(BLOCKS_LAYOUTED)
    if shape in ("jump", "same_targets"):
        expected = 0 if following == "taken" else 3
    else:
        expected = 6 if following == "elsewhere" else 3
    assert model(branch) == expected
    # Emission prices each actual opcode and must not apply the discount twice.
    assert model.opcode_cost(branch.name) == 3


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
    ctx = CGContext(assembly, {}, regalloc_cost_out=report)
    cg_function(ctx, module.functions[0], 0)
    assert "Register allocation cost for gcd (heuristic units):" in report.getvalue()
    # The report is independent of the allocator's particular register choices.
    # Numeric weighting and deltas are covered by the cost-model tests above.
    assert "  static:" in report.getvalue()
    assert "  weighted per entry:" in report.getvalue()
    assert "Register allocation cost" not in assembly.getvalue()
    assert "idivl" in assembly.getvalue()


@pytest.mark.parametrize(
    ("name", "static", "weighted"),
    [("leaf", 2, 2), ("framed", 7, 7), ("split_return", 12, 9), ("framed_tail", 6, 6)],
)
def test_layout_cost_reports_implicit_frames_before_emission(
    name: str, static: int, weighted: int
) -> None:
    with (Path(__file__).parents[1] / "emit_cost.ll").open(encoding="utf-8") as source:
        module = parse(source)
    assert module is not None
    function = next(function for function in module.functions if function.name == name)
    output, report = StringIO(), StringIO()
    ctx = CGContext(
        output,
        {},
        pass_context=PassRunContext(stop_after=pass_name(layout_blocks)),
        emit_cost_out=report,
    )
    cg_function(ctx, function, 0)
    assert "blocks_layouted" in output.getvalue()
    assert ".globl" not in output.getvalue()
    assert f"Function cost after block layout for {name}" in report.getvalue()
    assert f"  static: {static:.3f}\n" in report.getvalue()
    assert f"  weighted per entry: {weighted:.3f}\n" in report.getvalue()


def test_prologue_and_epilogue_helpers_describe_implicit_opcodes() -> None:
    function = MIFunction(container=None)
    model = X86CostModel(instruction=5)
    assert prologue_cost(function) == ()
    assert epilogue_cost(function) == ()
    function.frame_size = 8
    assert prologue_cost(function) == (I_SUB64ri32,)
    assert epilogue_cost(function) == (I_ADD64ri32,)
    assert sum(model.opcode_cost(name) for name in prologue_cost(function)) == 5
    assert sum(model.opcode_cost(name) for name in epilogue_cost(function)) == 5
