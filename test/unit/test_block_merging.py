"""Block merging asks its caller what has to agree at the top of two
blocks: blocks with different entry states, or without one, stay apart."""

from __future__ import annotations

from functools import partial
from pathlib import Path

from ir.ir import Block
from mir.mifunction import MIFunction
from scheduler.block_merging import merge_identical_blocks
from x86.parse import parse_mir

INPUT = Path(__file__).parent.parent / "x86/frame_layout/block_merging.mi"


def _returns() -> MIFunction:
    with INPUT.open() as stream:
        module = parse_mir(stream)
    return next(function for function in module.functions if function.name == "returns")


def _equal_states(function: MIFunction) -> dict[Block, object]:
    return dict.fromkeys(function.blocks, 0)


def _distinct_states(function: MIFunction) -> dict[Block, object]:
    return {block: index for index, block in enumerate(function.blocks)}


def _no_states() -> dict[Block, object]:
    return {}


def test_equal_states_merge() -> None:
    function = _returns()
    blocks = len(function.blocks)
    assert merge_identical_blocks(function, partial(_equal_states, function)) == 2
    assert len(function.blocks) == blocks - 2


def test_different_states_stay() -> None:
    function = _returns()
    blocks = list(function.blocks)
    assert merge_identical_blocks(function, partial(_distinct_states, function)) == 0
    assert function.blocks == blocks


def test_unlisted_blocks_stay() -> None:
    function = _returns()
    assert merge_identical_blocks(function, _no_states) == 0
