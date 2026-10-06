from __future__ import annotations

from collections.abc import Mapping

import pytest

from graph.loops import compute_loopinfo
from ir.ir import (
    TERMINATOR,
    Block,
    Operation,
    OperationName,
    Type,
    Value,
    predecessor_blocks,
    successor_blocks,
)
from mir.mifunction import MIFunction, set_value_name
from regalloc.liveness import compute_liveness
from regalloc.nextuse import (
    LOOP_EXIT_PENALTY,
    NO_NEXT_USE,
    NextUseInfo,
    compute_next_uses,
    distances_at_exit,
)


def _function(
    graph: Mapping[str, tuple[str, ...]],
) -> tuple[MIFunction, dict[str, Block]]:
    function = MIFunction(container=None)
    blocks = {name: Block(parent=function) for name in graph}
    function.blocks.extend(blocks.values())
    branch = OperationName("branch")
    branch.traits.add(TERMINATOR)
    for name, successors in graph.items():
        block = blocks[name]
        set_value_name(block, name)
        terminator = Operation(branch, block)
        block.operations.append(terminator)
        for successor in successors:
            block.add_successor(blocks[successor])
    return function, blocks


def _use(block: Block, *values: Value) -> None:
    operation = Operation(OperationName("use"), block)
    for value in values:
        operation.add_operand(value)
    block.operations.insert(0, operation)


@pytest.mark.parametrize("distance", [7, NO_NEXT_USE - 3])
@pytest.mark.parametrize(
    ("source", "target", "penalty"),
    [
        ("entry", "outer", 0),
        ("outer", "a", 0),
        ("a", "a", 0),
        ("a", "b", LOOP_EXIT_PENALTY),
        ("a", "exit", LOOP_EXIT_PENALTY),
        ("b", "latch", LOOP_EXIT_PENALTY),
        ("latch", "outer", 0),
        ("latch", "exit", LOOP_EXIT_PENALTY),
        ("dead", "a", 0),
    ],
)
def test_exit_edge_penalty(
    source: str, target: str, penalty: int, distance: int
) -> None:
    function, blocks = _function(
        {
            "entry": ("outer",),
            "outer": ("a",),
            "a": ("a", "b", "exit"),
            "b": ("b", "latch"),
            "latch": ("outer", "exit"),
            "exit": (),
            "dead": ("a",),
        }
    )
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    value = function.entry().add_argument(Type())
    info = NextUseInfo({block: {} for block in function.blocks}, loops)
    info.block_entry_distances[blocks[target]][value] = distance

    result = distances_at_exit(info, blocks[source])
    assert result.get(value, NO_NEXT_USE) == min(distance + penalty, NO_NEXT_USE)
    # Applying a penalty must not modify the successor's stored distances.
    assert info.block_entry_distances[blocks[target]][value] == distance


def test_next_use_prioritizes_uses_inside_loop() -> None:
    function, blocks = _function(
        {
            "entry": ("loop",),
            "loop": ("body", "exit"),
            "body": ("loop",),
            "exit": (),
        }
    )
    inside = function.entry().add_argument(Type())
    outside = function.entry().add_argument(Type())
    both = function.entry().add_argument(Type())
    unused = function.entry().add_argument(Type())
    _use(blocks["body"], inside, both)
    _use(blocks["exit"], outside, both)
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)

    info = compute_next_uses(function, loops)
    assert info.loop_info is loops
    assert distances_at_exit(info, blocks["loop"]) == {
        inside: 0,
        outside: LOOP_EXIT_PENALTY,
        both: 0,
    }
    assert info.block_entry_distances[blocks["loop"]][outside] == LOOP_EXIT_PENALTY + 1
    assert distances_at_exit(info, blocks["entry"])[outside] == LOOP_EXIT_PENALTY + 1
    assert all(
        unused not in distances for distances in info.block_entry_distances.values()
    )


def test_penalties_accumulate_across_separate_loop_exits() -> None:
    function, blocks = _function(
        {"entry": ("a",), "a": ("a", "b"), "b": ("b", "exit"), "exit": ()}
    )
    value = function.entry().add_argument(Type())
    _use(blocks["exit"], value)
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)

    info = compute_next_uses(function, loops)
    assert distances_at_exit(info, blocks["b"])[value] == LOOP_EXIT_PENALTY
    assert distances_at_exit(info, blocks["a"])[value] == 2 * LOOP_EXIT_PENALTY + 1


def test_terminator_result_is_live_on_edge_but_not_before_definition() -> None:
    function, blocks = _function({"entry": ("tail",), "tail": ("exit",), "exit": ()})
    incoming = function.entry().add_argument(Type())
    tail = blocks["tail"].terminator()
    tail.add_operand(incoming)
    result = tail.add_result(Type())
    blocks["exit"].add_argument(Type())
    blocks["tail"].outs[0].add_operand(result)

    liveness = compute_liveness(set(), function)
    assert liveness[blocks["tail"]].live_out.keys() == {result}
    assert liveness[blocks["tail"]].live_in.keys() == {incoming}
    assert liveness[function.entry()].live_out.keys() == {incoming}

    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    next_uses = compute_next_uses(function, loops)
    assert distances_at_exit(next_uses, blocks["tail"]) == {result: 0}
    assert next_uses.block_entry_distances[blocks["tail"]] == {incoming: 0}
