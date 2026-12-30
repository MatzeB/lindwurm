"""Inbounds facts recorded while GEPs are still intact."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION, accesses_disjoint
from isel.preparation import lower_geps, record_object_offsets
from llvm_parse.parser import parse
from test.mir.fixtures import transfer_to_mir


@pytest.mark.parametrize("lower", [False, True])
@pytest.mark.parametrize(
    ("address", "apart"),
    [
        ("@external", True),
        ("@weak", True),
        ("%local", True),
        ("%inside", False),
        ("%arg", False),
        ("@alias", False),
    ],
)
def test_object_start(address: str, apart: bool, lower: bool) -> None:
    # A noalias argument could be an interior pointer. The test uses a
    # single variable index followed by the second field, even for i < 0.
    module = parse(
        StringIO(f"""
        @external = external global [0 x i8]
        @weak = extern_weak global i64
        @storage = global [2 x i64] zeroinitializer
        @alias = alias i64, getelementptr (i8, ptr @storage, i64 8)
        define i64 @test(ptr %pp, ptr noalias %arg, i64 %i) {{
          %local = alloca i64
          %p = load ptr, ptr %pp
          %inside = getelementptr i8, ptr @external, i64 1
          %field = getelementptr inbounds {{ i64, i64 }}, ptr %p, i64 %i, i32 1
          %v = load i64, ptr %field
          store i64 0, ptr {address}, align 1
          ret i64 %v
        }}
    """)
    )
    assert module is not None
    fn = next(iter(module.functions))
    if lower:
        lower_geps(fn, keep_object_offsets=True)
    else:
        record_object_offsets(fn)
    mir = transfer_to_mir(fn)
    _, load = [op for op in mir.entry() if op.name is ops.I_Load]
    store = next(op for op in mir.entry() if op.name is ops.I_Store)
    props = load.props(ops.LoadProperties)
    assert props.min_object_offset == 8
    assert props.piece_offset(4) == 12
    assert (
        accesses_disjoint(
            load.operands[0].value,
            8,
            store.operands[1].value,
            8,
            mir.data_layout,
            DEFAULT_DISAMBIGUATION,
            props,
            store.props(ops.StoreProperties),
        )
        is apart
    )


@pytest.mark.parametrize(
    ("prefix", "displacement", "minimum"),
    [("inbounds", -8, 0), ("inbounds", 7, 7), ("", 8, 0)],
)
def test_offset_access_kind(prefix: str, displacement: int, minimum: int) -> None:
    module = parse(
        StringIO(f"""
        define void @access(ptr %p) {{
          %addr = getelementptr {prefix} i8, ptr %p, i64 {displacement}
          %a = load i64, ptr %addr
          %b = load volatile i64, ptr %addr
          store atomic i64 %a, ptr %addr monotonic, align 8
          store i64 %b, ptr %addr
          ret void
        }}
        """)
    )
    assert module is not None
    fn = next(iter(module.functions))
    record_object_offsets(fn)
    mir = transfer_to_mir(fn)
    assert [
        op.props(ops.MemoryAccessProperties).min_object_offset
        for op in mir.entry()
        if op.name in (ops.I_Load, ops.I_Store)
    ] == [minimum, 0, 0, minimum]


@pytest.mark.parametrize(("index", "minimum"), [(-1, 4), (-2, 0), (-3, 0)])
def test_negative_index_after_field(index: int, minimum: int) -> None:
    module = parse(
        StringIO(f"""
        define i32 @field(ptr %p, i64 %i) {{
          %q = getelementptr inbounds [4 x {{i64, [2 x i32]}}], ptr %p,
                 i64 0, i64 %i, i32 1, i64 {index}
          %v = load i32, ptr %q
          ret i32 %v
        }}
    """)
    )
    assert module is not None
    fn = next(iter(module.functions))
    lower_geps(fn, keep_object_offsets=True)
    mir = transfer_to_mir(fn)
    load = next(op for op in mir.entry() if op.name is ops.I_Load)
    assert load.props(ops.LoadProperties).min_object_offset == minimum
