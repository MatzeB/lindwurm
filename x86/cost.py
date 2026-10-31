"""A small, configurable MIR cost model for comparing allocation decisions."""

from __future__ import annotations

from dataclasses import dataclass
from math import isfinite

from analysis.block_frequency import (
    compute_block_frequencies,
)
from analysis.function_cost import BlockCost, FunctionCost, estimate_function_cost
from graph.loops import compute_loopinfo
from ir.ir import Block, Operation, OperationName, predecessor_blocks, successor_blocks
from mir.branch_probability import mir_branch_probabilities
from mir.mifunction import BLOCKS_LAYOUTED, MIFunction, operation_function
from mir.mioperation import MI_OPERATION, ControlFlowShape, MIOperationName
from mir.traits import NO_CODE, UNSCHEDULED

from . import fp80, fp80_call, fp80_expression, fp80_regions
from .gen.instructions import I_JMP_1
from .operands import AddressOperand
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

    Unscheduled and NO_CODE operations cost zero. Prologue and epilogue costs
    are included once lowered to ordinary instructions. opcode_cost() prices
    an instruction without layout discounts.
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
        name = operation.name
        if isinstance(operation.properties, fp80_expression.ExpressionProperties):
            assert isinstance(name, MIOperationName)
            return self._expansion_cost(
                name, fp80_expression.assembly(operation.properties.program)
            )
        cost = self.opcode_cost(name)
        if not isinstance(name, MIOperationName) or name.control_flow not in (
            ControlFlowShape.JUMP,
            ControlFlowShape.ALWAYS,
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
        if name.control_flow is ControlFlowShape.ALWAYS:
            return 0.0 if targets[0] is next_block else jump_cost
        if name.control_flow is ControlFlowShape.CONDITIONAL_FIXED:
            return cost + (0.0 if targets[1] is next_block else jump_cost)
        if targets[0] is targets[1]:
            return 0.0 if targets[0] is next_block else jump_cost
        return cost + (0.0 if next_block in targets else jump_cost)

    def _expansion_cost(self, name: MIOperationName, template: str) -> float:
        memory = tuple(
            spec.name
            for spec in name.operands_results
            if isinstance(spec, AddressOperand) and spec.name is not None
        )
        instructions, loads, stores = fp80.expansion_counts(template, memory)
        cost = self.instruction * instructions + self.load * loads + self.store * stores
        if fp80_call.is_call(name):
            cost += self.load + self.store  # native call's implicit memory effects
        return cost

    def opcode_cost(self, name: OperationName) -> float:
        """Also price emitted instructions that have no corresponding MIR op."""
        if (
            not name.has_trait(MI_OPERATION)
            or name.has_trait(UNSCHEDULED)
            or name.has_trait(NO_CODE)
        ):
            return 0.0
        if name in fp80.OPCODES or (
            isinstance(name, MIOperationName) and fp80_call.is_call(name)
        ):
            assert isinstance(name, MIOperationName)
            assert name.asmstring is not None
            return self._expansion_cost(name, name.asmstring)
        return (
            self.instruction
            + self.load * name.has_trait(MAY_LOAD)
            + self.store * name.has_trait(MAY_STORE)
        )


def estimate_layout_cost(
    function: MIFunction,
    model: X86CostModel | None = None,
    *,
    fp80_stack_regions: bool = True,
) -> FunctionCost:
    """Cost laid-out MIR using frequencies recomputed after layout's CFG edits.

    Prologue and epilogue instructions are included like other instructions.
    The ABI exit itself emits no instructions.
    """
    assert function.has_property(BLOCKS_LAYOUTED)
    if model is None:
        model = X86CostModel()
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    frequencies = compute_block_frequencies(loops, mir_branch_probabilities(loops))
    cost = estimate_function_cost(function, frequencies, model)
    blocks = {block: cost.blocks[block] for block in function.blocks[:-1]}
    if fp80_stack_regions:
        region = fp80_regions.plan(function)
        for block, old in tuple(blocks.items()):
            delta = 0.0
            for operation in block.operations:
                name = operation.name
                template = region.templates.get(operation)
                if template is not None:
                    assert isinstance(name, MIOperationName)
                    delta += model._expansion_cost(name, template) - model(operation)
                prefix = region.before.get(operation)
                if prefix:
                    delta += model.instruction
            # Redirecting a fallthrough to an edge trampoline can add a jump.
            index = function.blocks.index(block) + 1
            next_block = (
                function.blocks[index] if index < len(function.blocks) - 1 else None
            )
            for edge_index, edge in enumerate(block.outs):
                if edge not in region.drops:
                    continue
                if edge.dest is next_block:
                    delta += model.instruction
                frequency = frequencies.edge_frequency(block, edge_index)
                weight = (
                    old.weight * frequencies.branches.probabilities[block][edge_index]
                )
                blocks[Block()] = BlockCost(2 * model.instruction, frequency, weight)
            blocks[block] = BlockCost(old.static + delta, old.frequency, old.weight)
    return FunctionCost(blocks)
