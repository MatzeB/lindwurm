"""A failed bounded proof leaves guarded-load state and placement intact."""

from __future__ import annotations

from dataclasses import replace
from pathlib import Path

import pytest

from isel.guarded_loads import sink_guarded_loads
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION, DisambiguationPolicy
from llvm_parse.parser import parse
from test.mir.fixtures import transfer_to_mir


@pytest.mark.parametrize(
    "name,policy",
    [
        ("guarded_payload", replace(DEFAULT_DISAMBIGUATION, move_work=0)),
        ("source_disjoint", replace(DEFAULT_DISAMBIGUATION, state_work=0)),
    ],
)
def test_exhausted_proof_is_nonmutating(
    name: str, policy: DisambiguationPolicy
) -> None:
    path = Path(__file__).parents[1] / "x86/memory/guarded_load.ll"
    with path.open() as stream:
        module = parse(stream)
    assert module is not None
    function = transfer_to_mir(next(f for f in module.functions if f.name == name))
    before = [
        (op, block, tuple(o.value for o in op.operands))
        for block in function
        for op in block
    ]
    edges = [tuple(o.value for o in edge.operands) for b in function for edge in b.outs]
    assert not sink_guarded_loads(function, policy)
    assert [
        (op, block, tuple(o.value for o in op.operands))
        for block in function
        for op in block
    ] == before
    assert [
        tuple(o.value for o in edge.operands) for b in function for edge in b.outs
    ] == edges
