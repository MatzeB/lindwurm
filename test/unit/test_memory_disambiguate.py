"""Shared read-content proofs do not imply safe state-graph contraction."""

from __future__ import annotations

from pathlib import Path

import pytest

from ir.ir import Operation
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_rewrite import rewrite_generic_mir
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION as POLICY
from isel.memory_disambiguate import (
    DISAMBIGUATION_CHOICES,
    accesses_disjoint,
    load_unchanged_at,
    stored_load_value,
    underlying_object,
)
from isel.mir_state import contract_load_state, sink_load_state
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction, set_abnormal_entry
from mir.mioperation import MIOperationProperties
from mir.mistate import (
    STATE_JOIN,
    input_state,
    join_states,
    state_operand,
    state_result,
    type_state,
)
from test.mir.fixtures import transfer_to_mir

INPUT = Path(__file__).parents[1] / "x86/memory/memory_disambiguate.ll"


def _function(name: str, *, rewrite: bool = True) -> MIFunction:
    with INPUT.open() as stream:
        module = parse(stream)
    assert module is not None
    source = next(f for f in module.functions if f.name == name)
    function = transfer_to_mir(source)
    if rewrite:
        rewrite_generic_mir(function)
    return function


@pytest.mark.parametrize(
    "name,expected",
    [
        ("rmw_disjoint", True),
        ("rmw_alias", False),
        ("rmw_partial", False),
        ("rmw_unknown", False),
        ("rmw_volatile", False),
        ("rmw_atomic", False),
        ("rmw_call", False),
        ("rmw_several", True),
        ("obj_globals", True),
        ("obj_global_alias", False),
        ("obj_alloca_argument", True),
        ("obj_noalias_argument", True),
        ("obj_arguments", False),
        ("obj_global_argument", False),
        ("obj_fresh_argument", True),
        ("obj_sized_argument", False),
        ("call_other_object", True),
        ("call_same_object", False),
        ("call_reads_argument", True),
        ("call_errno_wide", True),
        ("call_errno_int", False),
        ("call_hidden", True),
        ("call_escaped_alloca", False),
        ("call_unknown", False),
        ("call_unknown_restrict", True),
        ("call_private_alloca", True),
    ],
)
def test_intervening_writes(name: str, expected: bool) -> None:
    function = _function(name)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = [op for op in block if op.name is ops.I_Store][-1]
    snapshot = tuple((op, tuple(o.value for o in op.operands)) for op in block)
    assert (
        load_unchanged_at(load, input_state(store), function.data_layout, POLICY)
        is expected
    )
    assert tuple((op, tuple(o.value for o in op.operands)) for op in block) == snapshot


def test_contents_proof_does_not_authorize_contraction() -> None:
    function = _function("rmw_disjoint")
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = [op for op in block if op.name is ops.I_Store][-1]
    assert load_unchanged_at(load, input_state(store), function.data_layout, POLICY)
    # The unrelated store still consumes the old read's output. Simply
    # redirecting it to the final RMW would form a dependency cycle.
    assert contract_load_state(load, store) is None


@pytest.mark.parametrize(
    "name,expected", [("rmw_disjoint", True), ("rmw_alias", False)]
)
def test_every_join_input_is_required(name: str, expected: bool) -> None:
    function = _function(name)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = next(op for op in block if op.name is ops.I_Store)
    joined = join_states(block, [state_result(load), state_result(store)])
    assert load_unchanged_at(load, joined, function.data_layout, POLICY) is expected


def test_same_input_needs_no_address_walk() -> None:
    function = _function("rmw_unknown")
    load = next(op for op in function.entry() if op.name is ops.I_Load)
    assert load_unchanged_at(load, input_state(load), function.data_layout, POLICY)


def test_duplicate_join_edges_are_bounded() -> None:
    function = _function("rmw_disjoint")
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    join = Operation(STATE_JOIN, block, MIOperationProperties())
    for _ in range(128):
        join.add_operand(input_state(load))
    after = join.add_result(type_state)
    block.operations.insert(len(block.operations) - 1, join)
    assert not load_unchanged_at(load, after, function.data_layout, POLICY)


def test_long_read_chains_are_bounded() -> None:
    function = _function("rmw_disjoint")
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    state = input_state(load)
    for _ in range(128):
        read = Operation(ops.I_Load, block, ops.MemoryAccessProperties(align=1))
        read.add_operand(load.operands[0].value)
        read.add_operand(state)
        read.add_result(load.results[0].type)
        state = read.add_result(type_state)
        block.operations.insert(len(block.operations) - 1, read)
    assert not load_unchanged_at(load, state, function.data_layout, POLICY)


def test_stored_value_is_a_shared_history_query() -> None:
    function = _function("stored_direct", rewrite=False)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = next(op for op in block if op.name is ops.I_Store)
    assert (
        stored_load_value(load, function.data_layout, POLICY) is store.operands[0].value
    )


def test_stored_value_join_edges_are_also_bounded() -> None:
    function = _function("stored_direct", rewrite=False)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = next(op for op in block if op.name is ops.I_Store)
    join = Operation(STATE_JOIN, block, MIOperationProperties())
    for _ in range(128):
        join.add_operand(state_result(store))
    after = join.add_result(type_state)
    block.operations.insert(len(block.operations) - 1, join)
    state_operand(load).set(after)
    assert stored_load_value(load, function.data_layout, POLICY) is None


@pytest.mark.parametrize(
    "name,expected",
    [
        ("rmw_disjoint", True),
        ("rmw_several", True),
        ("obj_globals", True),
        ("rmw_alias", False),
        ("rmw_partial", False),
        ("rmw_unknown", False),
        ("rmw_call", False),
        ("obj_arguments", False),
    ],
)
def test_sinking_makes_contraction_possible(name: str, expected: bool) -> None:
    function = _function(name)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = [op for op in block if op.name is ops.I_Store][-1]
    before = input_state(load)
    moved = sink_load_state(load, input_state(store), function.data_layout, POLICY, ())
    assert moved is expected
    if not moved:
        assert input_state(load) is before
        return
    # The load reads at the last store's input; the stores in between take
    # its old input, and the last store waits for the read.
    assert input_state(load) is not before
    assert all(
        input_state(op) is not state_result(load)
        for op in block
        if op.name is ops.I_Store and op is not store
    )
    assert contract_load_state(load, store) is not None


def test_sinking_keeps_selected_writers_of_the_bytes() -> None:
    function = _function("rmw_disjoint")
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    first, last = [op for op in block if op.name is ops.I_Store]
    layout = function.data_layout
    # The last store writes the load's bytes; once selected, its state
    # cannot be rewired to wait for the moved read.
    assert not sink_load_state(load, input_state(last), layout, POLICY, {last})
    # The store in between is a user of the load's output: selected, it
    # already reads that state.
    assert not sink_load_state(load, input_state(last), layout, POLICY, {first})


@pytest.mark.parametrize(
    "name,choice,expected",
    [
        ("rmw_disjoint", "same-base", True),
        ("rmw_disjoint", "objects", False),
        ("obj_globals", "same-base", False),
        ("obj_globals", "objects", True),
        ("obj_noalias_argument", "objects", True),
        ("rmw_disjoint", "none", False),
        ("obj_globals", "none", False),
    ],
)
def test_policy_chooses_the_proofs(name: str, choice: str, expected: bool) -> None:
    function = _function(name)
    block = function.entry()
    load = next(op for op in block if op.name is ops.I_Load)
    store = [op for op in block if op.name is ops.I_Store][-1]
    policy = DISAMBIGUATION_CHOICES[choice]
    assert (
        load_unchanged_at(load, input_state(store), function.data_layout, policy)
        is expected
    )


BLOCK_OBJECTS = Path(__file__).parents[1] / "x86/memory/block_objects.ll"


@pytest.mark.parametrize(
    "name,expected",
    [
        ("two_allocations", True),
        ("earlier_round", False),
        ("same_allocation", False),
        ("noalias_plain", True),
        ("noalias_based", False),
        ("two_seeds", False),
        ("loaded_seed", False),
        ("alloca_lifetimes", True),
        ("select_one_object", True),
        ("select_two_objects", False),
        ("after_landing_pads", True),
    ],
)
def test_objects_through_block_arguments(name: str, expected: bool) -> None:
    with BLOCK_OBJECTS.open() as stream:
        module = parse(stream)
    assert module is not None
    function = transfer_to_mir(next(f for f in module.functions if f.name == name))
    operations = [op for block in function.blocks for op in block.operations]
    load = next(
        op
        for op in operations
        if op.name is ops.I_Load and g.value_type(op.results[0]) == IntegerType(32)
    )
    store = next(op for op in operations if op.name is ops.I_Store)
    assert (
        accesses_disjoint(
            load.operands[0].value,
            4,
            store.operands[1].value,
            4,
            function.data_layout,
            POLICY,
        )
        is expected
    )


def test_abnormal_entry_stops_object_walk() -> None:
    """Even a placeholder that names an object cannot bind the runtime."""
    with BLOCK_OBJECTS.open() as stream:
        module = parse(stream)
    assert module is not None
    function = transfer_to_mir(
        next(f for f in module.functions if f.name == "two_allocations")
    )
    load = next(op for b in function for op in b if op.name is ops.I_Load)
    pointer = load.operands[0].value
    assert underlying_object(pointer) is not None
    set_abnormal_entry(load.block)
    assert underlying_object(pointer) is None
