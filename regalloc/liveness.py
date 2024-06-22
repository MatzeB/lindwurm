from __future__ import annotations

from collections import deque
from dataclasses import dataclass
from typing import TypeAlias

from isel.mimlir import MIFunction, get_value_name
from isel.mioperation import MIOperation
from isel.mlir import Block, Value

ValueSet: TypeAlias = set[Value]


@dataclass(slots=True)
class BlockLiveness:
    live_in: ValueSet
    live_out: ValueSet


LivenessInfo: TypeAlias = dict[int, BlockLiveness]


def liveness_step_backward(
    operation: MIOperation, live_values: ValueSet
) -> None:
    # TODO: early-clobbers?
    for result in operation.results:
        live_values.discard(result)
    for operand in operation.operands:
        value = operand.value
        if value is None or isinstance(value, Block):
            continue
        live_values.add(value)


def simulate_block(block: Block, live_at_end: ValueSet) -> ValueSet:
    live_values = ValueSet(live_at_end)
    for operation in reversed(block.operations):
        assert isinstance(operation, MIOperation)
        liveness_step_backward(operation, live_values)

    for argument in block.arguments:
        live_values.discard(argument)

    return live_values


def _rpo_step(result: list[Block], seen: set[int], block: Block) -> None:
    block_id = id(block)
    seen.add(block_id)
    for predecessor in block.predecessors():
        predecessor_id = id(predecessor)
        if predecessor_id in seen:
            continue
        _rpo_step(result, seen, predecessor)
    result.append(block)


def reverse_cfg_rpo(function: MIFunction) -> list[Block]:
    result: list[Block] = []
    seen: set[int] = set()

    exit = function.exit()
    assert isinstance(exit, Block)
    _rpo_step(result, seen, exit)
    return list(reversed(result))


def _merge_succ_liveness(liveness: LivenessInfo, block: Block) -> ValueSet:
    result = set()
    for successor in block.successors():
        successor_id = id(successor)
        info = liveness.get(successor_id)
        if info is None:
            continue
        result.update(info.live_in)
    return result


def compute(function: MIFunction) -> LivenessInfo:
    liveness: LivenessInfo = {}
    worklist: deque[Block] = deque()
    in_worklist: set[int] = set()

    exit = function.exit()
    worklist.append(exit)
    in_worklist.add(id(exit))

    while worklist:
        block = worklist.popleft()
        block_id = id(block)
        block_info = liveness.get(block_id)

        live_out = _merge_succ_liveness(liveness, block)
        if block_info is not None:
            if live_out == block_info.live_out:
                continue
            block_info.live_out = live_out

        live_in = simulate_block(block, live_out)
        if block_info is None:
            block_info = BlockLiveness(live_in, live_out)
            liveness[block_id] = block_info
        elif block_info.live_in == live_in:
            continue
        else:
            block_info.live_in = live_in

        for predecessor in block.predecessors():
            predecessor_id = id(predecessor)
            if predecessor_id in in_worklist:
                continue
            in_worklist.add(predecessor_id)
            worklist.append(predecessor)

    print("Liveness: ")
    for block in function.blocks:
        print(f"- {block.name}")
        block_info = liveness[id(block)]
        live_in = block_info.live_in
        print(f"  - livein: {' '.join(get_value_name(v) for v in live_in)}")
        print(f"  - liveout: {' '.join(get_value_name(v) for v in live_out)}")

    return liveness
