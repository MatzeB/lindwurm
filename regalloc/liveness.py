from __future__ import annotations

from collections import deque
from dataclasses import dataclass

from ir.ir import Block, Value, predecessor_blocks
from mir.implicit_def import is_implicit_def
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
        # An IMPLICIT_DEF is never live: each read of it gets a copy of its
        # own in front of the reader (mir/implicit_def.py).
        if isinstance(value, Value) and not is_implicit_def(value):
            value_type = value.type
            if (
                isinstance(value_type, FixedRegisterOperand)
                and value_type.expected_register in exclude
            ):
                continue
            live_values[value] = None


def _simulate_block(
    exclude: set[Register], block: Block, live_at_end: LiveValues
) -> LiveValues:
    live_values = dict(live_at_end)
    for operation in reversed(block.operations):
        liveness_step_backward(exclude, operation, live_values)

    for argument in block.arguments:
        live_values.pop(argument, None)

    return live_values


def _merge_succ_liveness(liveness: LivenessInfo, block: Block) -> LiveValues:
    result: LiveValues = {}
    for edge in block.outs:
        # An edge operand without defined bits transfers nothing and keeps
        # nothing alive.
        for operand in edge.operands:
            if not is_implicit_def(operand.value):
                result[operand.value] = None
        info = liveness.get(edge.dest)
        if info is None:
            continue
        result.update(info.live_in)
    return result


def print_liveness(function: MIFunction, liveness: LivenessInfo) -> None:
    print("Liveness: ")
    for block in function.blocks:
        print(f"- {block.name}")
        block_info = liveness[block]
        live_in = block_info.live_in
        live_out = block_info.live_out
        print(f"  - livein: {' '.join(get_value_name(v) for v in live_in)}")
        print(f"  - liveout: {' '.join(get_value_name(v) for v in live_out)}")


def compute_liveness(exclude: set[Register], function: MIFunction) -> LivenessInfo:
    liveness: LivenessInfo = {}
    worklist: deque[Block] = deque()
    in_worklist: set[Block] = set()

    # Seed every block, including closed cycles that cannot reach an exit or
    # trap. Reverse order usually brings successor facts to predecessors first.
    for block in reversed(function.blocks):
        worklist.append(block)
        in_worklist.add(block)

    while worklist:
        block = worklist.popleft()
        in_worklist.remove(block)
        block_info = liveness.get(block)

        live_out = _merge_succ_liveness(liveness, block)
        if block_info is not None:
            if live_out == block_info.live_out:
                continue
            block_info.live_out = live_out

        live_in = _simulate_block(exclude, block, live_out)

        if block_info is None:
            block_info = BlockLiveness(live_in, live_out)
            liveness[block] = block_info
        elif block_info.live_in == live_in:
            continue
        else:
            block_info.live_in = live_in

        for predecessor in predecessor_blocks(block):
            if predecessor in in_worklist:
                continue
            in_worklist.add(predecessor)
            worklist.append(predecessor)

    return liveness
