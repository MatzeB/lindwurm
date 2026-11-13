"""Exact load footprints, state barriers and bounded reconstruction queries."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.loaded_bytes import combine_loaded_bytes
from isel.memory_disambiguate import (
    DEFAULT_DISAMBIGUATION,
    address_difference,
    memory_address,
)
from llvm_ir.data_layout import DataLayout
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.types import IntegerType, VectorType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import input_state, state_operand, state_result
from mir.state_join import join_states
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import transfer_to_mir

INPUT = Path(__file__).parents[1] / "x86/memory/loaded_bytes.ll"


def _source(name: str) -> str:
    text = INPUT.read_text()
    start = text.rfind("define ", 0, text.index(f"@{name}("))
    end = text.index("\n}", start) + 2
    return text[: text.index("define ")] + text[start:end]


def _function(
    name: str, *, parallel: bool = True, text: str | None = None, endian: str = "e"
) -> MIFunction:
    module = parse(StringIO(_source(name) if text is None else text))
    assert module is not None
    source = next(function for function in module.functions if function.name == name)
    return transfer_to_mir(
        source, parallel_loads=parallel, layout=DataLayout(f"{endian}-p:64:64")
    )


def _combine(function: MIFunction, limit: int = 32) -> bool:
    changed = combine_loaded_bytes(function, limit, DEFAULT_DISAMBIGUATION)
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors
    return changed


@pytest.mark.parametrize("parallel", [False, True])
@pytest.mark.parametrize(
    "name,expected",
    [
        ("read_pairs", True),
        ("read_hole", False),
        ("read_volatile", False),
        ("read_after_alias_store", False),
        ("read_after_disjoint_store", True),
        ("read_shared", True),
        ("read_reduction", True),
    ],
)
def test_reconstruction(name: str, expected: bool, parallel: bool) -> None:
    function = _function(name, parallel=parallel)
    assert _combine(function) is expected


def test_atomic_read_remains_observable() -> None:
    function = _function("read_pairs")
    load = next(op for block in function for op in block if op.name is ops.I_Load)
    # The byte query must reject atomic accesses even before legalization
    # decides whether this particular vector access needs expansion.
    load.properties = replace(
        load.props(ops.LoadProperties), ordering=AtomicOrdering.MONOTONIC
    )
    assert not _combine(function)


@pytest.mark.parametrize("limit", [0, 1, 4])
def test_target_limit(limit: int) -> None:
    assert not _combine(_function("read_pairs"), limit)


def test_big_endian_does_not_use_native_little_endian_tiling() -> None:
    assert not _combine(_function("read_pairs", endian="E"))


def test_unknown_call_between_reads() -> None:
    text = _source("read_after_alias_store").replace(
        "  store i8 0, ptr %write_ptr, align 1", "  call void @clobber(ptr %p)"
    )
    text += "\ndeclare void @clobber(ptr)\n"
    assert not _combine(_function("read_after_alias_store", text=text))


def test_offset_adjusts_pointer_and_alignment() -> None:
    text = _source("read_pairs").replace(
        "load <8 x i8>, ptr %p, align 1", "load <16 x i8>, ptr %p, align 16"
    )
    for a, b in [(3, 7), (2, 6), (1, 5), (0, 4)]:
        text = text.replace(
            f"<8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 {a}, i32 {b}>",
            f"<16 x i8> %bytes, <16 x i8> poison, <2 x i32> <i32 {a + 1}, i32 {b + 1}>",
        )
    function = _function("read_pairs", text=text)
    assert _combine(function)
    loads = [op for block in function for op in block if op.name is ops.I_Load]
    assert len(loads) == 1
    load = loads[0]
    assert g.value_type(load.results[0]) == VectorType(IntegerType(32), 2)
    assert load.props(ops.LoadProperties).align == 1
    assert g.matches(load.operands[0].value, I_PtrAdd)
    assert g.int_constant(g.input_value(load.operands[0].value, 1)) == 1


def test_deep_reconstruction_declines_without_recursing_indefinitely() -> None:
    text = _source("read_pairs")
    chain = []
    source = "%bytes"
    for i in range(80):
        chain.extend(
            [
                f"  %wide{i} = zext <8 x i8> {source} to <8 x i16>",
                f"  %small{i} = trunc <8 x i16> %wide{i} to <8 x i8>",
            ]
        )
        source = f"%small{i}"
    text = text.replace(
        "  %c0 = shufflevector", "\n".join(chain) + "\n  %c0 = shufflevector"
    )
    text = text.replace(
        "shufflevector <8 x i8> %bytes", f"shufflevector <8 x i8> {source}"
    )
    assert not _combine(_function("read_pairs", text=text))


@pytest.mark.parametrize("index", ["i64", "i32"])
def test_gep_addresses_before_lowering(index: str) -> None:
    text = f"""
        define ptr @addresses(ptr %p, {index} %i) {{
          %a = getelementptr i32, ptr %p, {index} %i
          %b = getelementptr i8, ptr %a, i64 3
          ret ptr %b
        }}
    """
    function = _function("addresses", text=text)
    geps = [op for block in function for op in block if op.name is ops.I_GetElementPtr]
    first = memory_address(
        geps[0].results[0], function.data_layout, DEFAULT_DISAMBIGUATION
    )
    second = memory_address(
        geps[1].results[0], function.data_layout, DEFAULT_DISAMBIGUATION
    )
    assert first is not None and second is not None
    assert address_difference(first, second) == 3
    if index == "i32":
        assert first.base is geps[0].results[0]
    else:
        assert first.base is geps[0].operands[0].value
        assert list(first.terms.values()) == [4]
    assert (
        memory_address(
            geps[1].results[0],
            function.data_layout,
            replace(DEFAULT_DISAMBIGUATION, address_work=0),
        )
        is None
    )


def test_parallel_reads_merge_at_the_one_a_store_waits_for() -> None:
    function = _function("read_after_alias_store", parallel=False)
    operations = [op for block in function for op in block]
    reads = [op for op in operations if op.name is ops.I_Load]
    store = next(op for op in operations if op.name is ops.I_Store)
    first, last = reads
    # Keep the low-byte read ordered before the aliasing store, but let the
    # high-byte read run on an independent state branch. Joining only the
    # high-byte read's observers would let the store overtake a merged read:
    # the low-byte read is the frontier, and the store waits for the merged
    # read as it waited for that one.
    state_operand(last).set(input_state(first))
    users = tuple(state_result(last).uses)
    joined = join_states(last.block, (state_result(last), state_result(store)))
    for use in users:
        use.set(joined)
    assert _combine(function)
    merged = next(
        op
        for block in function
        for op in block
        if op.name is ops.I_Load and op not in reads
    )
    assert state_operand(store).value is state_result(merged)
