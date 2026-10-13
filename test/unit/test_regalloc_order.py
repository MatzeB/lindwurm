"""Allocation follows important predecessor chains, independently of storage."""

from __future__ import annotations

from collections.abc import Mapping
from io import StringIO
from math import inf

from ir.ir import Block
from mir.mifunction import MIFunction, set_value_name
from mir.verify import MIVerifyContext, check_function
from regalloc.order import preference_block_order
from test.mir.fixtures import parse_mir_fragment
from x86.gen.instructions import I_MOV64rr
from x86.regalloc import x86_allocate_registers


def _graph(
    edges: Mapping[str, tuple[str, ...]],
) -> tuple[MIFunction, dict[str, Block]]:
    function = MIFunction(container=None)
    blocks = {name: Block(parent=function) for name in edges}
    function.blocks.extend(blocks.values())
    for name, targets in edges.items():
        set_value_name(blocks[name], name)
        for target in targets:
            blocks[name].add_successor(blocks[target])
    return function, blocks


def test_hot_predecessor_wins_even_if_it_is_the_second_incoming_edge() -> None:
    function, blocks = _graph(
        {
            "entry": ("hot", "cold"),
            "cold": ("join",),
            "hot": ("join",),
            "join": ("exit",),
            "exit": (),
        }
    )
    original = list(function.blocks)
    weights = dict.fromkeys(function.blocks, 1.0)
    weights[blocks["hot"]] = 100.0
    order = preference_block_order(function, weights)
    # RPO is entry,cold,hot,join,exit. The chain heuristic deliberately lets
    # the cold join predecessor wait until after the favored chain.
    assert order == [blocks[n] for n in ("entry", "hot", "join", "exit", "cold")]
    assert function.blocks == original


def test_accumulated_predecessor_score_matters_not_only_its_own_frequency() -> None:
    function, blocks = _graph(
        {
            "entry": ("upstream", "other"),
            "other": ("join",),
            "upstream": ("tail",),
            "tail": ("join",),
            "join": (),
        }
    )
    weights = {
        blocks[n]: w
        for n, w in {
            "entry": 1.0,
            "upstream": 100.0,
            "tail": 1.0,
            "other": 50.0,
            "join": 1.0,
        }.items()
    }
    order = preference_block_order(function, weights)
    assert order == [blocks[n] for n in ("entry", "upstream", "tail", "join", "other")]


def test_backedges_self_edges_and_unreachable_blocks_terminate() -> None:
    function, blocks = _graph(
        {
            "entry": ("loop",),
            "exit": (),
            "loop": ("loop", "body", "exit"),
            "body": ("loop",),
            "dead": ("dead",),
        }
    )
    weights = dict.fromkeys(function.blocks, inf)
    order = preference_block_order(function, weights)
    assert len(order) == len(set(order)) == len(function.blocks)
    assert order[0] is blocks["entry"]
    assert order.index(blocks["loop"]) < order.index(blocks["body"])
    assert order[-1] is blocks["dead"]
    assert preference_block_order(function, weights) == order


def test_closed_and_irreducible_cycles_use_predicted_frequencies() -> None:
    function, blocks = _graph(
        {
            "entry": ("a", "b"),
            "a": ("b",),
            "b": ("a",),
            "exit": (),
        }
    )
    order = preference_block_order(function)
    assert len(order) == len(set(order)) == len(function.blocks)
    assert order[0] is blocks["entry"]
    assert order[-1] is blocks["exit"]


def test_return_before_predecessor_in_storage_does_not_shuffle_saved_values() -> None:
    function = next(
        iter(
            parse_mir_fragment(
                StringIO("""
func @preserve scheduled {
  ^entry(%saved:x.rbx):
    x.JMP_1
    > ^body
  ^return():
    x.RET64
    > ^exit %saved
  ^body():
    x.JMP_1
    > ^return
  ^exit(%out:x.rbx):
}
""")
            )
        )
    )
    x86_allocate_registers(function, allocator="two-phase")
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors, "\n".join(verify.errors)
    assert not any(
        op.name is I_MOV64rr for block in function.blocks for op in block.operations
    )
