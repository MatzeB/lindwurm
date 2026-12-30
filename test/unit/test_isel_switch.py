"""Execute scalar switch plans through selection, allocation and emission."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from isel import generic_ops as ops
from isel.switch import (
    AffineResult,
    BitTests,
    ComputeValues,
    ConstantResult,
    If,
    PackedLookup,
    SelectResult,
    Strategy,
    plan_switch,
)
from llvm_parse.parser import parse
from passes.driver import cg_function
from passes.run import PassRunContext
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.isel.lower_switch import POLICY


def _compile(source: str, stop_after: str | None = None) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(
                x86_context(
                    output, {}, pass_context=PassRunContext(stop_after=stop_after)
                ),
                function,
                number,
            )
    return output.getvalue()


def _cases(bits: int) -> list[int]:
    high = 1 << (bits - 1)
    return sorted({0, 1, high - 1, high, high + 1, (1 << bits) - 1} - {1 << bits})


def _dispatch_source(bits: int) -> str:
    values = _cases(bits)
    selector = f"%x = trunc i64 %raw to i{bits}" if bits < 64 else ""
    name = "%x" if bits < 64 else "%raw"
    arms = " ".join(f"i{bits} {value}, label %b{i}" for i, value in enumerate(values))
    blocks = "\n".join(f"b{i}: ret i64 {i + 10}" for i in range(len(values)))
    return f"""
        define i64 @dispatch{bits}(i64 %raw) {{
        entry:
          {selector}
          switch i{bits} {name}, label %default [ {arms} ]
        {blocks}
        default: ret i64 99
        }}
    """


def _row(kind: str, i: int) -> tuple[int, int]:
    if kind == "constant":
        return 7, 42
    if kind == "affine":
        return (250 + i * 7) % 256, 11 + i * 5
    if kind == "packed":
        return (i * i + i + 1) % 7, (i * 5 + 2) % 3
    return (i * i + 5) % 13, 0x123456789ABCDEF if i % 3 else 0xFEDCBA987654321


def _result_source(kind: str, *, base: int = 0, holes: bool = False) -> str:
    arms, blocks, first, second = [], [], [], []
    for i in range(16):
        if holes and i in (3, 11):
            continue
        row = _row(kind, i)
        arms.append(f"i8 {i + base}, label %c{i}")
        side = (
            f"store i64 {i}, ptr %p\n" if kind == "exceptions" and i in (3, 11) else ""
        )
        blocks.append(f"c{i}: {side}br label %join")
        first.append(f"[ {row[0]}, %c{i} ]")
        second.append(f"[ {row[1]}, %c{i} ]")
    first.append("[ 53, %default ]")
    second.append("[ 91, %default ]")
    name = kind + ("_negative" if base else "") + ("_holes" if holes else "")
    return f"""
        define i64 @{name}(i64 %raw, ptr %p) {{
        entry:
          %x = trunc i64 %raw to i8
          store i64 999, ptr %p
          switch i8 %x, label %default [ {" ".join(arms)} ]
        {"\n".join(blocks)}
        default: store i64 21, ptr %p
          br label %join
        join:
          %a = phi i8 {", ".join(first)}
          %b = phi i64 {", ".join(second)}
          %wide = zext i8 %a to i64
          %shift = shl i64 %wide, 32
          %result = xor i64 %shift, %b
          ret i64 %result
        }}
    """


SPECIAL = """
define i64 @wide_mask_index(i8 %x, ptr %p) {
entry:
  switch i8 %x, label %default [
    i8 92, label %a i8 94, label %a
    i8 110, label %b i8 112, label %b
    i8 124, label %c i8 126, label %c
  ]
a: store i64 1, ptr %p
  ret i64 11
b: store i64 2, ptr %p
  ret i64 22
c: store i64 3, ptr %p
  ret i64 33
default: store i64 4, ptr %p
  ret i64 44
}

define i64 @islands(i64 %x) {
entry:
  switch i64 %x, label %undefined [
    i64 0, label %a i64 2, label %b i64 5, label %a i64 7, label %b
    i64 100, label %c i64 102, label %d i64 105, label %c i64 107, label %d
  ]
a: ret i64 11
b: ret i64 22
c: ret i64 33
d: ret i64 44
undefined: unreachable
}
define i64 @exhaustive_masks(i8 %x) {
entry:
  switch i8 %x, label %default [
    i8 0, label %a i8 1, label %b i8 2, label %a i8 3, label %b
    i8 4, label %a i8 5, label %b i8 6, label %a i8 7, label %b
  ]
a: ret i64 11
b: ret i64 22
default: ret i64 33
}
define i64 @masks(i64 %raw, ptr %p) {
entry:
  %x = trunc i64 %raw to i8
  switch i8 %x, label %default [
    i8 0, label %a i8 2, label %b i8 3, label %a i8 5, label %b
    i8 8, label %a i8 9, label %b i8 11, label %a i8 15, label %b
  ]
a: store i64 1, ptr %p
  ret i64 11
b: store i64 2, ptr %p
  ret i64 22
default: store i64 3, ptr %p
  ret i64 33
}
define i64 @loop(i64 %n) {
entry: br label %header
header:
  %i = phi i64 [ %n, %entry ], [ %next, %body ]
  switch i64 %i, label %body [ i64 0, label %done i64 1, label %done ]
body:
  %next = sub i64 %i, 1
  br label %header
done: ret i64 %i
}
define i64 @self_loop(i64 %n) {
entry: br label %header
header:
  %i = phi i64 [ %n, %entry ], [ %next, %header ]
  %next = sub i64 %i, 1
  switch i64 %i, label %header [ i64 0, label %done ]
done: ret i64 %next
}
define i64 @shared(i64 %x) {
entry:
  %other = icmp eq i64 %x, 42
  br i1 %other, label %a, label %dispatch
dispatch:
  switch i64 %x, label %bad [
    i64 0, label %a i64 1, label %b i64 2, label %c i64 3, label %join
  ]
a: br label %join
b: br label %join
c: br label %join
join:
  %r = phi i64 [ 7, %a ], [ 12, %b ], [ 17, %c ], [ 22, %dispatch ]
  ret i64 %r
bad: ret i64 99
}
define double @fp(i8 %x) {
entry: switch i8 %x, label %bad [
  i8 0, label %a i8 1, label %b i8 2, label %c i8 3, label %d
]
a: br label %join
b: br label %join
c: br label %join
d: br label %join
join:
  %r = phi double [ -0.0, %a ], [ -0.0, %b ], [ -0.0, %c ], [ -0.0, %d ]
  ret double %r
bad: ret double 1.0
}
define i64 @constant_selector(ptr %p) {
entry:
  store i64 7, ptr %p
  switch i8 3, label %bad [ i8 3, label %done ]
done: ret i64 9
bad: call void @unsupported_dead_block()
  unreachable
}
declare void @unsupported_dead_block()
define i64 @empty(ptr %p) {
entry:
  %x = load i8, ptr %p
  switch i8 %x, label %done []
done: ret i64 91
}
"""


@pytest.fixture(scope="module")
def switch_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-switch")
    assembly, library = directory / "switch.s", directory / "switch.so"
    source = "\n".join(_dispatch_source(bits) for bits in range(1, 65))
    source += "\n".join(
        _result_source(kind)
        for kind in ("constant", "affine", "packed", "select", "exceptions")
    )
    source += SPECIAL
    source += _result_source("packed", base=-8, holes=True)
    assembly.write_text(_compile(source), encoding="utf-8")
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("bits", range(1, 65))
def test_dispatch_all_widths(switch_library: ctypes.CDLL, bits: int) -> None:
    run = getattr(switch_library, f"dispatch{bits}")
    run.argtypes, run.restype = [ctypes.c_uint64], ctypes.c_uint64
    cases = _cases(bits)
    mask = (1 << bits) - 1
    values = (
        range(1 << bits) if bits <= 8 else [*cases, 42, mask - 2, (1 << (bits - 1)) - 2]
    )
    for value in values:
        value &= mask
        expected = cases.index(value) + 10 if value in cases else 99
        for garbage in (0, 0xAAAAAAAAAAAAAAAA, 0x5555555555555555):
            assert run(value | (garbage & ~mask)) == expected


@pytest.mark.parametrize(
    "kind", ["constant", "affine", "packed", "select", "exceptions"]
)
def test_results_and_state(switch_library: ctypes.CDLL, kind: str) -> None:
    run = getattr(switch_library, kind)
    run.argtypes, run.restype = (
        [ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)],
        ctypes.c_uint64,
    )
    for i in range(256):
        cell = ctypes.c_uint64(0)
        a, b = _row(kind, i) if i < 16 else (53, 91)
        assert run(i | 0xDEADBEEF00000000, ctypes.byref(cell)) == ((a << 32) ^ b)
        expected = (
            21 if i >= 16 else i if kind == "exceptions" and i in (3, 11) else 999
        )
        assert cell.value == expected


def test_masks_and_default_holes(switch_library: ctypes.CDLL) -> None:
    run = switch_library.masks
    run.argtypes, run.restype = (
        [ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)],
        ctypes.c_uint64,
    )
    for i in range(256):
        expected = 1 if i in (0, 3, 8, 11) else 2 if i in (2, 5, 9, 15) else 3
        cell = ctypes.c_uint64(0)
        assert run(i, ctypes.byref(cell)) == expected * 11
        assert cell.value == expected


def test_unreachable_default_still_separates_islands(
    switch_library: ctypes.CDLL,
) -> None:
    run = switch_library.islands
    run.argtypes, run.restype = [ctypes.c_uint64], ctypes.c_uint64
    for i, expected in [
        (0, 11),
        (2, 22),
        (5, 11),
        (7, 22),
        (100, 33),
        (102, 44),
        (105, 33),
        (107, 44),
    ]:
        assert run(i) == expected


def test_exhaustive_masks_keep_outer_range_check(switch_library: ctypes.CDLL) -> None:
    run = switch_library.exhaustive_masks
    run.argtypes, run.restype = [ctypes.c_uint8], ctypes.c_uint64
    for i in range(256):
        assert run(i) == (11 + (i % 2) * 11 if i < 8 else 33)


def test_negative_base_and_result_holes(switch_library: ctypes.CDLL) -> None:
    run = switch_library.packed_negative_holes
    run.argtypes = [ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)]
    run.restype = ctypes.c_uint64
    for i in range(-128, 128):
        index = i + 8
        matched = 0 <= index < 16 and index not in (3, 11)
        a, b = _row("packed", index) if matched else (53, 91)
        cell = ctypes.c_uint64(0)
        assert run(i, ctypes.byref(cell)) == ((a << 32) ^ b)
        assert cell.value == (999 if matched else 21)


def _plans(source: str) -> list[Strategy]:
    module = parse(StringIO(source))
    assert module is not None
    roots = [
        plan_switch(inst, POLICY, layout=module.data_layout).root
        for fn in module.functions
        if fn.basic_blocks
        for block in llvm2mir(fn)
        for inst in block
        if inst.name is ops.I_Switch
    ]
    nodes = []
    while roots:
        node = roots.pop()
        nodes.append(node)
        if isinstance(node, If):
            roots.extend((node.yes, node.no))
        elif isinstance(node, (BitTests, ComputeValues)):
            roots.append(node.miss)
    return nodes


@pytest.mark.parametrize(
    "kind,expression",
    [
        ("constant", ConstantResult),
        ("affine", AffineResult),
        ("packed", PackedLookup),
        ("select", SelectResult),
    ],
)
def test_execution_fixtures_exercise_scalar_strategies(
    kind: str, expression: type
) -> None:
    nodes = _plans(_result_source(kind))
    assert any(
        isinstance(node, ComputeValues)
        and any(isinstance(e, expression) for e in node.expressions)
        for node in nodes
    )
    assert not POLICY.allow_value_tables


def test_execution_fixtures_exercise_masks_and_guarded_values() -> None:
    assert any(
        isinstance(node, BitTests) and node.exhaustive for node in _plans(SPECIAL)
    )
    nodes = _plans(_result_source("packed", base=-8, holes=True))
    assert any(
        isinstance(node, ComputeValues) and node.valid_mask is not None
        for node in nodes
    )


def test_loops_shared_blocks_and_direct_phi_edge(switch_library: ctypes.CDLL) -> None:
    for name in ("loop", "self_loop", "shared"):
        run = getattr(switch_library, name)
        run.argtypes, run.restype = [ctypes.c_uint64], ctypes.c_uint64
        for i in range(64):
            expected = (0 if i == 0 else 1) if name == "loop" else (1 << 64) - 1
            if name == "shared":
                expected = 7 if i == 42 else 7 + i * 5 if i < 4 else 99
            assert run(i) == expected


def test_constant_fp_and_selector(switch_library: ctypes.CDLL) -> None:
    run = switch_library.fp
    run.argtypes, run.restype = [ctypes.c_uint8], ctypes.c_double
    for i in range(256):
        bits = ctypes.c_uint64.from_buffer_copy(ctypes.c_double(run(i))).value
        assert bits == (1 << 63 if i < 4 else 0x3FF0000000000000)
    cell = ctypes.c_uint64(0)
    switch_library.constant_selector.argtypes = [ctypes.POINTER(ctypes.c_uint64)]
    assert switch_library.constant_selector(ctypes.byref(cell)) == 9
    assert cell.value == 7
    switch_library.empty.argtypes = [ctypes.POINTER(ctypes.c_uint64)]
    assert switch_library.empty(ctypes.byref(cell)) == 91


def test_no_exit_switch_loop() -> None:
    assembly = _compile("""
        define void @forever(ptr %p) {
        entry: br label %loop
        loop:
          %x = load volatile i8, ptr %p
          switch i8 %x, label %loop [ i8 0, label %other ]
        other: store volatile i8 1, ptr %p
          br label %loop
        }
    """)
    assert "forever:" in assembly and "\tj" in assembly
    assert "\tmov" in assembly


def test_wide_switch_rejected() -> None:
    with pytest.raises(
        ValueError, match="Switch materialization requires integer widths"
    ):
        _compile("""
            define void @wide(i64 %x) {
              %selector = zext i64 %x to i129
              switch i129 %selector, label %done []
            done: ret void
            }
        """)


def test_bit_test_width_covers_indices_not_just_mask(
    switch_library: ctypes.CDLL,
) -> None:
    nodes = _plans(SPECIAL)
    assert any(isinstance(n, BitTests) and n.index.size == 35 for n in nodes)
    run = switch_library.wide_mask_index
    run.argtypes = [ctypes.c_uint8, ctypes.POINTER(ctypes.c_uint64)]
    run.restype = ctypes.c_uint64
    for i in range(256):
        cell = ctypes.c_uint64()
        expected = {92: 1, 94: 1, 110: 2, 112: 2, 124: 3, 126: 3}.get(i, 4)
        assert run(i, ctypes.byref(cell)) == expected * 11
        assert cell.value == expected
