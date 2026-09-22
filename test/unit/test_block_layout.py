from __future__ import annotations

import random

import pytest

from ir.ir import TERMINATOR, Block, Operation
from mir.block_layout import forwarding_blocks, layout_blocks
from mir.mifunction import MIFunction
from mir.mioperation import ControlFlowShape, MIOperationProperties, mioperation_name

WORK = mioperation_name("WORK", "", MIOperationProperties, ())
SHAPES = {
    shape: mioperation_name(
        shape.name, "", MIOperationProperties, (TERMINATOR,), control_flow=shape
    )
    for shape in (
        ControlFlowShape.JUMP,
        ControlFlowShape.CONDITIONAL,
        ControlFlowShape.EXIT,
    )
}


def _function(
    graph: dict[str, tuple[str, ...]], empty: tuple[str, ...] = ()
) -> MIFunction:
    """Blocks in the order given, the first the entry, plus an exit block.

    A block with one successor ends in a jump, with two in a conditional
    branch (taken target first), with none in a return. Every block does some
    work first, but those named in `empty`, which hold only their jump.
    """
    function = MIFunction(container=None)
    blocks: dict[str, Block] = {}
    for name in (*graph, "exit"):
        block = Block(parent=function)
        block.name = name
        blocks[name] = block
        function.blocks.append(block)
    for name, successors in graph.items():
        block = blocks[name]
        if name not in empty:
            block.operations.append(Operation(WORK, block, MIOperationProperties()))
        shape = {
            0: ControlFlowShape.EXIT,
            1: ControlFlowShape.JUMP,
            2: ControlFlowShape.CONDITIONAL,
        }[len(successors)]
        block.operations.append(
            Operation(SHAPES[shape], block, MIOperationProperties())
        )
        for successor in successors or ("exit",):
            block.add_successor(blocks[successor])
    return function


def _order(function: MIFunction) -> list[str | None]:
    return [block.name for block in layout_blocks(function).order]


def test_loop_is_rotated_and_exits_by_falling_through() -> None:
    function = _function(
        {
            "entry": ("header",),
            "header": ("done", "latch"),
            "latch": ("header",),
            "done": (),
        }
    )
    # The latch falls through into the header, and the header's exit falls
    # through into `done`: the only branch taken on every iteration is the
    # header's back into the latch.
    assert _order(function) == ["entry", "latch", "header", "done"]


def test_empty_blocks_are_forwarded() -> None:
    function = _function(
        {
            "entry": ("split.a", "split.b"),
            "split.a": ("join",),
            "split.b": ("join",),
            "join": (),
        },
        empty=("split.a",),
    )
    blocks = {block.name: block for block in function.blocks}
    layout = layout_blocks(function)
    assert layout.forward == {blocks["split.a"]: blocks["join"]}
    assert layout.target(blocks["split.a"]) is blocks["join"]
    assert "split.a" not in [block.name for block in layout.order]


def test_ring_of_empty_blocks_stays() -> None:
    function = _function({"entry": ("a",), "a": ("b",), "b": ("a",)}, empty=("a", "b"))
    assert forwarding_blocks(function) == {}
    assert set(_order(function)[1:]) == {"a", "b"}


def test_one_exit_per_loop_falls_through() -> None:
    # Two exits from one loop: only one of them can come right after it.
    function = _function(
        {
            "entry": ("header",),
            "header": ("out.a", "body"),
            "body": ("out.b", "latch"),
            "latch": ("header",),
            "out.a": (),
            "out.b": (),
        }
    )
    order = _order(function)
    assert order[0] == "entry"
    loop = {"header", "body", "latch"}
    after_loop = [
        order[index + 1]
        for index, name in enumerate(order[:-1])
        if name in loop and order[index + 1] not in loop
    ]
    assert len(after_loop) == 1


@pytest.mark.parametrize("seed", range(100))
def test_every_block_is_placed_once(seed: int) -> None:
    rng = random.Random(seed)  # noqa: S311
    count = rng.randint(1, 12)
    names = ["entry", *(f"b{index}" for index in range(1, count))]
    graph: dict[str, tuple[str, ...]] = {}
    for name in names:
        successors = rng.sample(names[1:], min(len(names) - 1, rng.choice((0, 1, 2))))
        graph[name] = tuple(successors)
    empty = tuple(
        name for name in names[1:] if len(graph[name]) == 1 and rng.random() < 0.3
    )
    function = _function(graph, empty)
    layout = layout_blocks(function)
    order = layout.order
    assert order[0] is function.entry()
    assert len(set(order)) == len(order)
    assert not set(order) & set(layout.forward)
    assert function.exit() not in order

    # Exactly the blocks reachable from the entry, forwarded ones aside.
    reachable = {function.entry()}
    worklist = [function.entry()]
    while worklist:
        for edge in worklist.pop().outs:
            if edge.dest not in reachable:
                reachable.add(edge.dest)
                worklist.append(edge.dest)
    reachable.discard(function.exit())
    assert set(order) == reachable - set(layout.forward)
