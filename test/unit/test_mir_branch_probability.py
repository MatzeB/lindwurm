"""Block layout's view of a profile's zero on a loop back edge."""

from __future__ import annotations

from io import StringIO

from graph.loops import compute_loopinfo
from ir.ir import Block, predecessor_blocks, successor_blocks
from mir.branch_probability import estimate_zero_back_edges
from mir.mifunction import (
    MIFunction,
    has_profiled_probabilities,
    successor_probabilities,
)
from test.mir.fixtures import parse_mir_fragment


def _function(loop: str, entry: str) -> MIFunction:
    (function,) = parse_mir_fragment(
        StringIO(f"""func @f {{
  ^entry(%0:state, %c:llvm<i1>):
    g.br [{entry}] %c
    > ^loop %0
    > ^done %0
  ^loop(%1:state):
    g.br [{loop}] %c
    > ^done %1
    > ^back %1
  ^back(%2:state):
    g.br
    > ^loop %2
  ^done(%3:state):
    g.return
    > ^exit %3
  ^exit:
}}
""")
    )
    return function


def _estimate(function: MIFunction) -> dict[str, Block]:
    names = ("entry", "loop", "back", "done", "exit")
    blocks = dict(zip(names, function.blocks, strict=True))
    loops = compute_loopinfo(function.entry(), predecessor_blocks, successor_blocks)
    estimate_zero_back_edges(loops, {blocks["back"]: blocks["loop"]})
    return blocks


def test_zero_back_edge_takes_the_estimate() -> None:
    # The vectorizer's !{i32 1, i32 0} on a latch, its back edge through a
    # split edge block: layout takes the estimate, which favors the back
    # edge, and the branch is no longer profiled. A zero on a forward edge
    # keeps the profile.
    zero = "probabilities=(0x80000000, 0x00000000), profiled=true"
    blocks = _estimate(_function(zero, zero))
    latch = successor_probabilities(blocks["loop"])
    assert latch is not None and latch[1] > latch[0] > 0
    assert not has_profiled_probabilities(blocks["loop"])
    assert successor_probabilities(blocks["entry"]) == (0x80000000, 0)
    assert has_profiled_probabilities(blocks["entry"])


def test_other_weights_keep_the_profile() -> None:
    weighted = "probabilities=(0x60000000, 0x20000000), profiled=true"
    blocks = _estimate(_function(weighted, weighted))
    assert successor_probabilities(blocks["loop"]) == (0x60000000, 0x20000000)
    assert has_profiled_probabilities(blocks["loop"])
