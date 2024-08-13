from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import TypeAlias

from ir.mifunction import MIFunction, get_value_name
from ir.mioperation import FixedRegisterOperand, MIOperation
from ir.mlir import Block, Value
from target.registers import Register

ValueSet: TypeAlias = set[Value]


@dataclass(slots=True)
class BlockLiveness:
    live_in: ValueSet
    live_out: ValueSet


LivenessInfo: TypeAlias = dict[Block, BlockLiveness]


def liveness_step_backward(
    exclude: set[Register],
    operation: MIOperation,
    live_values: ValueSet,
) -> None:
    for result in operation.results:
        live_values.discard(result)
    for operand in operation.operands:
        value = operand.value
        if isinstance(value, Value):
            value_type = value.type
            if (
                isinstance(value_type, FixedRegisterOperand)
                and value_type.expected_register in exclude
            ):
                continue
            live_values.add(value)


def _simulate_block(
    exclude: set[Register], block: Block, live_at_end: ValueSet
) -> ValueSet:
    live_values = ValueSet(live_at_end)
    for operation in reversed(block.operations):
        assert isinstance(operation, MIOperation)
        liveness_step_backward(exclude, operation, live_values)

    for argument in block.arguments:
        live_values.discard(argument)

    return live_values


def _rpo_step(result: list[Block], seen: set[Block], block: Block) -> None:
    seen.add(block)
    for predecessor in block.predecessors():
        if predecessor in seen:
            continue
        _rpo_step(result, seen, predecessor)
    result.append(block)


def reverse_cfg_rpo(function: MIFunction) -> list[Block]:
    result: list[Block] = []
    seen: set[Block] = set()

    exit = function.exit()
    assert isinstance(exit, Block)
    _rpo_step(result, seen, exit)
    return list(reversed(result))


def _merge_succ_liveness(liveness: LivenessInfo, block: Block) -> ValueSet:
    result: ValueSet = set()
    for successor in block.successors():
        info = liveness.get(successor)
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


def compute_liveness(
    exclude: set[Register], function: MIFunction
) -> LivenessInfo:
    liveness: LivenessInfo = {}
    worklist: deque[Block] = deque()
    in_worklist: set[Block] = set()

    exit = function.exit()
    worklist.append(exit)
    in_worklist.add(exit)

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

        for predecessor in block.predecessors():
            if predecessor in in_worklist:
                continue
            in_worklist.add(predecessor)
            worklist.append(predecessor)

    return liveness
