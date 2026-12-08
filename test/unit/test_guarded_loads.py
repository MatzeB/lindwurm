"""A failed bounded proof leaves guarded-load state and placement intact."""

from __future__ import annotations

from dataclasses import replace
from pathlib import Path

import pytest

from ir.mutate import remove_block_argument, replace_uses_with
from isel import generic_ops as ops
from isel.guarded_loads import sink_guarded_loads
from isel.memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    DisambiguationPolicy,
    load_unchanged_at,
)
from llvm_parse.parser import parse
from mir.arbitrary import arbitrary_state
from mir.mifunction import is_abnormal_entry
from mir.mistate import join_states, state_operand, state_result
from mir.returns_twice import is_dispatch
from mir.verify import MIVerifyContext, check_function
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


def test_stack_restore_is_a_contents_barrier() -> None:
    directory = Path(__file__).parents[1] / "x86/memory"
    with (directory / "guarded_load_returns_twice.ll").open() as stream:
        module = parse(stream)
    assert module is not None
    function = transfer_to_mir(
        next(f for f in module.functions if f.name == "stack_restore_barrier")
    )
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    call = [op for op in function.entry() if op.name is ops.I_BuiltinCall][-1]
    assert not load_unchanged_at(
        load, state_result(call), function.data_layout, DEFAULT_DISAMBIGUATION
    )
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)


@pytest.mark.parametrize(
    "name", ["guarded_setjmp", "guarded_setjmp_indirect", "sjlj_barrier"]
)
def test_second_return_sees_stores_before_the_jump(name: str) -> None:
    """Where a store lies on the way to a call that may jump back, a load in
    front of the setjmp does not read the same bytes behind it: the state
    of the arrival joins that of the jumping call (doc/returns_twice.md)."""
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
    entered = [
        block
        for block in function.blocks
        if is_abnormal_entry(block) and not is_dispatch(block)
    ]
    assert entered
    for block in entered:
        assert not load_unchanged_at(
            load, block.arguments[0], function.data_layout, DEFAULT_DISAMBIGUATION
        )
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)


@pytest.mark.parametrize("through_join", [False, True])
def test_nonlocal_destination_state_is_not_bypassed(through_join: bool) -> None:
    path = Path(__file__).parents[1] / "x86/memory/guarded_load.mi"
    with path.open() as stream:
        module = parse_mir(stream)
    function = next(f for f in module.functions if f.name == "target_store")
    load = next(op for b in function for op in b if op.name is ops.I_Load)
    store = next(op for b in function for op in b if op.name is ops.I_Store)
    state = state_result(load)
    if through_join:
        state = join_states(store.block, (state_operand(store).value, state))
    state_operand(store).set(state)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)
    assert state_operand(store).value is state
    assert load.block is function.entry()


def test_destination_without_state_entry_is_not_rewritten() -> None:
    path = Path(__file__).parents[1] / "x86/memory/guarded_load.mi"
    with path.open() as stream:
        module = parse_mir(stream)
    function = next(f for f in module.functions if f.name == "target_store")
    load = next(op for b in function for op in b if op.name is ops.I_Load)
    store = next(op for b in function for op in b if op.name is ops.I_Store)
    entry = state_operand(store).value
    replace_uses_with(entry, state_result(load))
    remove_block_argument(entry)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)
    assert load.block is function.entry()


def test_unthreaded_destination_effect_is_not_bypassed() -> None:
    path = Path(__file__).parents[1] / "x86/memory/guarded_load.mi"
    with path.open() as stream:
        module = parse_mir(stream)
    function = next(f for f in module.functions if f.name == "target_store")
    load = next(op for b in function for op in b if op.name is ops.I_Load)
    store = next(op for b in function for op in b if op.name is ops.I_Store)
    state_operand(store).set(arbitrary_state(function))
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    assert not sink_guarded_loads(function, DEFAULT_DISAMBIGUATION)
    assert load.block is function.entry()
