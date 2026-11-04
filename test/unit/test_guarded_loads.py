"""A failed bounded proof leaves guarded-load state and placement intact."""

from __future__ import annotations

from dataclasses import replace
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel.guarded_loads import sink_guarded_loads
from isel.memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    DisambiguationPolicy,
    load_unchanged_at,
)
from llvm_parse.parser import parse
from mir.mistate import state_result
from test.mir.fixtures import transfer_to_mir
from x86.parse import parse_mir


@pytest.mark.parametrize(
    "name,policy",
    [
        ("guarded_payload", replace(DEFAULT_DISAMBIGUATION, move_work=0)),
        ("source_disjoint", replace(DEFAULT_DISAMBIGUATION, state_work=0)),
        ("dynamic_payload", DEFAULT_DISAMBIGUATION),
        ("indexed_payload", DEFAULT_DISAMBIGUATION),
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


@pytest.mark.parametrize(
    "name",
    [
        "declaration_barrier",
        "site_barrier",
        "local_barrier",
        "stack_restore_barrier",
        "sjlj_barrier",
    ],
)
def test_nonlocal_effect_is_a_contents_barrier(name: str) -> None:
    directory = Path(__file__).parents[1] / "x86/memory"
    if name == "sjlj_barrier":
        with (directory / "guarded_load_sjlj.mi").open() as stream:
            (function,) = parse_mir(stream).functions
    else:
        with (directory / "guarded_load_returns_twice.ll").open() as stream:
            module = parse(stream)
        assert module is not None
        function = transfer_to_mir(next(f for f in module.functions if f.name == name))
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    call = [
        op for op in function.entry() if op.name in (ops.I_Call, ops.I_BuiltinCall)
    ][-1]
    assert not load_unchanged_at(
        load, state_result(call), function.data_layout, DEFAULT_DISAMBIGUATION
    )
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)
