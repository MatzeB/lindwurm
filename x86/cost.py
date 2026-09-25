"""A small, configurable MIR cost model for comparing allocation decisions."""

from __future__ import annotations

from dataclasses import dataclass, replace
from math import isfinite

from analysis.block_frequency import (
    compute_block_frequencies,
    compute_branch_probabilities,
)
from analysis.function_cost import FunctionCost, estimate_function_cost
from graph.loops import compute_loopinfo
from ir.ir import Operation, OperationName, predecessor_blocks, successor_blocks
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction, operation_function
from mir.mioperation import MI_OPERATION, ControlFlowShape, MIOperationName
from mir.mistack import FRAME_SETUP

from .emit import epilogue_cost, prologue_cost
from .instructions import I_JMP_1
from .traits import MAY_LOAD, MAY_STORE


@dataclass(slots=True, frozen=True)
class X86CostModel:
    """Base instruction cost plus additive memory-read and memory-write costs.

    Defaults give ordinary instructions 1, loads/stores 2, and instructions with
    both memory traits 3. Before block layout, every jump has its ordinary cost.
    Once BLOCKS_LAYOUTED is set, branch costs reflect fallthrough elimination
    and conditional expansion. Non-machine operations cost zero.
    Traits describe possible effects;
    they do not estimate cache misses, latency, or callee execution time.

    FrameSetup is priced once frame layout determines its size. Per-operation
    snapshots omit implicit frame teardown; estimate_layout_cost() adds it
    on each exit. opcode_cost() prices an instruction without layout discounts.
    """

    instruction: float = 1.0
    load: float = 1.0
    store: float = 1.0

    def __post_init__(self) -> None:
        if any(
            not isfinite(cost) or cost < 0
            for cost in (self.instruction, self.load, self.store)
        ):
            raise ValueError("cost model weights must be finite and nonnegative")

    def __call__(self, operation: Operation) -> float:
        if operation.name is FRAME_SETUP:
            function = operation_function(operation)
            assert function is not None
            return sum(self.opcode_cost(name) for name in prologue_cost(function))
        cost = self.opcode_cost(operation.name)
        name = operation.name
        if not isinstance(name, MIOperationName) or name.control_flow not in (
            ControlFlowShape.JUMP,
            ControlFlowShape.CONDITIONAL,
            ControlFlowShape.CONDITIONAL_FIXED,
        ):
            return cost
        function = operation_function(operation)
        if function is None or not function.has_property(BLOCKS_LAYOUTED):
            return cost
        block = operation.block
        index = function.blocks.index(block) + 1
        next_block = (
            function.blocks[index] if index < len(function.blocks) - 1 else None
        )
        targets = [edge.dest for edge in block.outs]
        jump_cost = self.opcode_cost(I_JMP_1)
        if name.control_flow is ControlFlowShape.JUMP:
            return 0.0 if targets[0] is next_block else cost
        if name.control_flow is ControlFlowShape.CONDITIONAL_FIXED:
            return cost + (0.0 if targets[1] is next_block else jump_cost)
        if targets[0] is targets[1]:
            return 0.0 if targets[0] is next_block else jump_cost
        return cost + (0.0 if next_block in targets else jump_cost)

    def opcode_cost(self, name: OperationName) -> float:
        """Also price emitted instructions that have no corresponding MIR op."""
        if not name.has_trait(MI_OPERATION):
            return 0.0
        return (
            self.instruction
            + self.load * name.has_trait(MAY_LOAD)
            + self.store * name.has_trait(MAY_STORE)
        )


def estimate_layout_cost(
    function: MIFunction, model: X86CostModel | None = None
) -> FunctionCost:
    """Cost laid-out MIR, including FrameSetup and implicit epilogues.

    Recompute frequencies after layout's CFG edits. Charge the prologue once
    at its operation and an epilogue on each return or tail-call path; traps do not
    restore the frame. The ABI exit itself emits no instructions.
    """
    assert function.has_property(BLOCKS_LAYOUTED)
    if model is None:
        model = X86CostModel()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(
        loops, compute_branch_probabilities(loops, successor_blocks)
    )
    cost = estimate_function_cost(function, frequencies, model)
    blocks = {block: cost.blocks[block] for block in function.blocks[:-1]}
    if function.frame_size:
        return_cost = sum(model.opcode_cost(name) for name in epilogue_cost(function))
        for block, snapshot in blocks.items():
            extra = 0.0
            name = block.terminator().name
            assert isinstance(name, MIOperationName)
            if name.control_flow is ControlFlowShape.EXIT:
                extra += return_cost
            blocks[block] = replace(snapshot, static=snapshot.static + extra)
    return FunctionCost(blocks)
