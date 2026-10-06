"""Sparse SSA liveness at block boundaries.

Instruction uses propagate backwards through predecessors to their definition;
edge operands are uses after their source terminator, even if the destination
argument has no users. Each value/block boundary is visited at most once.
Requires valid SSA definitions and edges; it does not inspect physical-register
contents or mutable spill slots. See doc/regalloc.md for the analysis contract.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Block, BlockArgument, OpResult, Value
from mir.arbitrary import is_arbitrary
from mir.mifunction import MIFunction, get_value_name
from mir.mioperation import FixedRegisterOperand, MIOperation
from target.registers import Register

type ValueSet = set[Value]

# Live values in an order that depends on the function alone, as a dict
# without values. A set of values iterates in the order of their addresses,
# which differ from one run to the next, and so would the code of everything
# that walks one: edge moves, reloads, spill decisions.
type LiveValues = dict[Value, None]


@dataclass(slots=True)
class BlockLiveness:
    live_in: LiveValues
    live_out: LiveValues


type LivenessInfo = dict[Block, BlockLiveness]


def liveness_step_backward(
    exclude: set[Register],
    operation: MIOperation,
    live_values: LiveValues,
) -> None:
    for result in operation.results:
        live_values.pop(result, None)
    for operand in operation.operands:
        value = operand.value
        # An ARBITRARY value is never live (mir/arbitrary.py).
        if isinstance(value, Value) and not is_arbitrary(value):
            value_type = value.type
            if (
                isinstance(value_type, FixedRegisterOperand)
                and value_type.expected_register in exclude
            ):
                continue
            live_values[value] = None


def print_liveness(function: MIFunction, liveness: LivenessInfo) -> None:
    print("Liveness: ")
    for block in function.blocks:
        print(f"- {get_value_name(block)}")
        block_info = liveness[block]
        live_in = block_info.live_in
        live_out = block_info.live_out
        print(f"  - livein: {' '.join(get_value_name(v) for v in live_in)}")
        print(f"  - liveout: {' '.join(get_value_name(v) for v in live_out)}")


def _propagate(
    value: Value,
    block: Block,
    at_end: bool,
    liveness: LivenessInfo,
    predecessors: dict[Block, list[Block]],
) -> None:
    if is_arbitrary(value):
        return
    if isinstance(value, BlockArgument):
        definition = value.owner
    elif isinstance(value, OpResult):
        definition = value.owner.block
    else:
        definition = None
    if at_end:
        pending = [block]
    else:
        if block is definition or value in liveness[block].live_in:
            return
        liveness[block].live_in[value] = None
        pending = list(predecessors[block])
    while pending:
        current = pending.pop()
        info = liveness[current]
        if value in info.live_out:
            continue
        info.live_out[value] = None
        if current is definition or value in info.live_in:
            continue
        info.live_in[value] = None
        pending.extend(predecessors[current])


def compute_liveness(exclude: set[Register], function: MIFunction) -> LivenessInfo:
    """Compute live-in/out sets without repeatedly simulating instructions.

    Local uses need no boundary facts. Other uses seed a predecessor walk,
    stopped by the SSA definition or an already visited boundary. Scan uses
    in deterministic program order, not mutable use-list or set order. Bare
    Values are treated as external definitions, as in the instruction walk.
    """
    liveness = {block: BlockLiveness({}, {}) for block in function.blocks}
    predecessors = {
        block: [edge.source for edge in block.ins] for block in function.blocks
    }

    # Edges read terminator results, so an edge use in the definition block
    # still needs live_out. Its destination argument is a separate definition.
    # Visit all blocks: traps, closed cycles and disconnected components too.
    for block in reversed(function.blocks):
        for edge in block.outs:
            for operand in edge.operands:
                _propagate(operand.value, block, True, liveness, predecessors)
        for operation in reversed(block.operations):
            for operand in operation.operands:
                value = operand.value
                value_type = value.type
                if (
                    isinstance(value_type, FixedRegisterOperand)
                    and value_type.expected_register in exclude
                ):
                    continue
                _propagate(value, block, False, liveness, predecessors)
    return liveness
