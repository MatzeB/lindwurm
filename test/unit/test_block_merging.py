"""Block merging asks its caller what has to agree at the top of two
blocks: blocks with different entry states, or without one, stay apart.
It also asks how often blocks run before it lets one jump to a tail."""

from __future__ import annotations

from collections.abc import Callable, Sequence
from functools import partial
from pathlib import Path

from ir.ir import Block, Operation
from mir.mifunction import MIFunction
from scheduler.block_merging import CommonTails, merge_identical_blocks
from x86.mutate import make_jump
from x86.parse import parse_mir

INPUT = Path(__file__).parent.parent / "x86/frame_layout/block_merging.mi"
TAILS = Path(__file__).parent.parent / "x86/frame_layout/common_tails.mi"


def _function(path: Path, name: str) -> MIFunction:
    with path.open(encoding="utf-8") as stream:
        module = parse_mir(stream)
    return next(function for function in module.functions if function.name == name)


def _returns() -> MIFunction:
    return _function(INPUT, "returns")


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


def _same_state(state: object, _operations: Sequence[Operation]) -> object:
    return state


def _constant(visits: float, _block: Block) -> float:
    return visits


def _visits(visits: float) -> Callable[[Block], float]:
    return partial(_constant, visits)


def _tails(visits: float) -> CommonTails:
    return CommonTails(3, 0.5, partial(_visits, visits), _same_state, make_jump)


def _returning(function: MIFunction) -> int:
    return len(function.exit().ins)


def test_rare_blocks_share_their_tail() -> None:
    function = _function(TAILS, "exits")
    assert _returning(function) == 3
    states = partial(_equal_states, function)
    assert merge_identical_blocks(function, states, _tails(0.25)) == 2
    assert _returning(function) == 1


def test_frequent_blocks_keep_their_tail() -> None:
    function = _function(TAILS, "exits")
    blocks = list(function.blocks)
    states = partial(_equal_states, function)
    assert merge_identical_blocks(function, states, _tails(1.0)) == 0
    assert function.blocks == blocks


def test_tails_need_equal_states() -> None:
    function = _function(TAILS, "exits")
    states = partial(_distinct_states, function)
    assert merge_identical_blocks(function, states, _tails(0.25)) == 0
