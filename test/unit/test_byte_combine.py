"""Byte idioms preserve endianness, exact footprints and state dependencies."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from isel import generic_ops as ops
from isel import matchers as g
from isel.byte_combine import combine_byte_accesses
from isel.generic_rewrite import rewrite_generic_mir
from llvm_ir.data_layout import DataLayout
from llvm_ir.types import IntegerType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import join_states
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context


def _source(
    count: int,
    big: bool,
    *,
    store: bool = False,
    bits: int = 0,
    attributes: str = "",
    modifier: str = "",
    offsets: list[int] | None = None,
    barrier: str = "",
) -> str:
    bits = bits or 8 * count
    offsets = offsets if offsets is not None else list(range(count))
    lines = []
    for i, offset in enumerate(offsets):
        shift = 8 * (count - 1 - i if big else i)
        lines.append(f"%p{i} = getelementptr i8, ptr %p, i64 {offset}")
        suffix = " monotonic, align 1" if modifier == "atomic" else ", align 1"
        if store:
            lines.extend(
                [
                    f"%s{i} = lshr i{bits} %v, {shift}",
                    f"%b{i} = trunc i{bits} %s{i} to i8",
                    f"store {modifier} i8 %b{i}, ptr %p{i}{suffix}",
                ]
            )
        else:
            lines.extend(
                [
                    f"%b{i} = load {modifier} i8, ptr %p{i}{suffix}",
                    f"%z{i} = zext i8 %b{i} to i{bits}",
                    f"%s{i} = shl i{bits} %z{i}, {shift}",
                ]
            )
        if i == 0 and barrier:
            lines.append(barrier)
    if store:
        lines.append("ret void")
        result_type = "void"
    else:
        previous = "%s0"
        for i in range(1, count):
            lines.append(f"%r{i} = or i{bits} {previous}, %s{i}")
            previous = f"%r{i}"
        lines.append(f"ret i{bits} {previous}")
        result_type = f"i{bits}"
    if store:
        lines = [
            line
            for line in lines
            if line != f"%s{count - 1 if big else 0} = lshr i{bits} %v, 0"
        ]
        lines = [
            line.replace(f"%s{count - 1 if big else 0} to", "%v to") for line in lines
        ]
    else:
        index = count - 1 if big else 0
        lines = [
            line for line in lines if line != f"%s{index} = shl i{bits} %z{index}, 0"
        ]
        lines = [line.replace(f"%s{index}", f"%z{index}") for line in lines]
    return (
        f"define {result_type} @compute(ptr %p, i{bits} %v) {attributes} {{\n"
        + "\n".join(lines)
        + "\n}"
    )


def _mir(
    source: str, parallel: bool = True, *, layout: DataLayout | None = None
) -> MIFunction:
    module = parse(StringIO(source))
    assert module is not None
    function = llvm2mir(module.functions[0], parallel_loads=parallel, layout=layout)
    rewrite_generic_mir(function)
    return function


def _check(function: MIFunction) -> None:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors


def _compile(source: str) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    cg_function(x86_context(output, {}), module.functions[0], 0)
    return output.getvalue()


@pytest.mark.parametrize("count", [2, 4, 8])
@pytest.mark.parametrize("big", [False, True])
@pytest.mark.parametrize("store", [False, True])
@pytest.mark.parametrize("target_big", [False, True])
@pytest.mark.parametrize("parallel", [False, True])
def test_combine(
    count: int, big: bool, store: bool, target_big: bool, parallel: bool
) -> None:
    function = _mir(
        _source(count, big, store=store),
        parallel,
        layout=DataLayout(b"E" if target_big else b"e"),
    )
    assert combine_byte_accesses(function, 8)
    accesses = [
        op for block in function for op in block if op.name in (ops.I_Load, ops.I_Store)
    ]
    assert len(accesses) == 1
    access = accesses[0]
    value = access.operands[0].value if store else access.results[0]
    assert g.value_type(value) == IntegerType(count * 8)
    assert access.props(ops.MemoryAccessProperties).align == 1
    assert not hasattr(access.properties, "metadata")
    swaps = [op for block in function for op in block if op.name is ops.I_BSwap]
    assert len(swaps) == int(big != target_big)
    _check(function)
    assert not combine_byte_accesses(function, 8)


@pytest.mark.parametrize("big", [False, True])
@pytest.mark.parametrize("store", [False, True])
def test_wider_integer(big: bool, store: bool) -> None:
    function = _mir(_source(2, big, store=store, bits=64))
    assert combine_byte_accesses(function, 8)
    _check(function)


def _mixed_source(
    leaves: list[tuple[int, int, int]], bits: int, attributes: str = ""
) -> str:
    """OR together loads given as (width, address, least significant byte)."""
    lines = []
    for i, (width, offset, shift) in enumerate(leaves):
        lines += [
            f"%p{i} = getelementptr i8, ptr %p, i64 {offset}",
            f"%b{i} = load i{8 * width}, ptr %p{i}, align 1",
            f"%z{i} = zext i{8 * width} %b{i} to i{bits}",
            f"%s{i} = shl i{bits} %z{i}, {8 * shift}",
        ]
    previous = "%s0"
    for i in range(1, len(leaves)):
        lines.append(f"%r{i} = or i{bits} {previous}, %s{i}")
        previous = f"%r{i}"
    return (
        f"define i{bits} @compute(ptr %p) {attributes} {{\n"
        + "\n".join([*lines, f"ret i{bits} {previous}"])
        + "\n}"
    )


def _native(widths: list[int], big: bool) -> list[tuple[int, int, int]]:
    """Leaves of `widths` from the least significant up, in memory order."""
    total = sum(widths)
    leaves = []
    shift = 0
    for width in widths:
        leaves.append((width, total - shift - width if big else shift, shift))
        shift += width
    return leaves


_WIDTHS = [[2, 1, 1], [1, 1, 2], [1, 2, 1], [2, 2], [4, 2, 1, 1], [4, 4]]


@pytest.mark.parametrize("widths", _WIDTHS)
@pytest.mark.parametrize("big", [False, True])
@pytest.mark.parametrize("parallel", [False, True])
def test_mixed_width(widths: list[int], big: bool, parallel: bool) -> None:
    function = _mir(
        _mixed_source(_native(widths, big), 64),
        parallel,
        layout=DataLayout(b"E" if big else b"e"),
    )
    assert combine_byte_accesses(function, 8)
    loads = [op for block in function for op in block if op.name is ops.I_Load]
    assert len(loads) == 1
    assert g.value_type(loads[0].results[0]) == IntegerType(8 * sum(widths))
    assert not any(op.name is ops.I_BSwap for block in function for op in block)
    _check(function)


@pytest.mark.parametrize(
    "leaves",
    [
        # The other byte order: a wide leaf would need its own bytes swapped.
        _native([2, 1, 1], True),
        _native([2, 2], True),
        # Bytes 2 and 3 at each other's address.
        [(2, 0, 0), (1, 3, 2), (1, 2, 3)],
        # Overlapping leaves, and a gap.
        [(2, 0, 0), (1, 1, 1), (1, 2, 2)],
        [(2, 0, 0), (1, 3, 3)],
        # A leaf whose top byte would be shifted out of the i32.
        [(1, 0, 0), (1, 1, 1), (2, 2, 3)],
    ],
)
def test_mixed_width_rejected(leaves: list[tuple[int, int, int]]) -> None:
    function = _mir(_mixed_source(leaves, 32))
    # An inner OR may still combine, as bytes 0 and 1 of the last case do.
    combine_byte_accesses(function, 8)
    loads = [op for block in function for op in block if op.name is ops.I_Load]
    assert all(g.value_type(load.results[0]) != IntegerType(32) for load in loads)
    _check(function)


@pytest.mark.parametrize("widths", _WIDTHS)
def test_mixed_width_execution(tmp_path: Path, widths: list[int]) -> None:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires an assembler/linker")
    assembly = _compile(_mixed_source(_native(widths, False), 64))
    assert "shl" not in assembly
    asm = tmp_path / "mixed.s"
    asm.write_text(assembly)
    library = tmp_path / "mixed.so"
    subprocess.run(
        [cc, "-shared", "-o", str(library), str(asm)], check=True, capture_output=True
    )
    compute = ctypes.CDLL(str(library)).compute
    compute.argtypes = [ctypes.c_void_p]
    compute.restype = ctypes.c_uint64
    count = sum(widths)
    contents = bytes(range(0xF1, 0xF1 + count + 2))
    buffer = (ctypes.c_ubyte * len(contents))(*contents)
    expected = int.from_bytes(contents[1 : 1 + count], "little")
    assert compute(ctypes.byref(buffer, 1)) == expected


@pytest.mark.parametrize("store", [False, True])
@pytest.mark.parametrize("modifier", ["volatile", "atomic"])
def test_observable_accesses(store: bool, modifier: str) -> None:
    function = _mir(_source(4, True, store=store, modifier=modifier))
    assert not combine_byte_accesses(function, 8)
    _check(function)


@pytest.mark.parametrize("store", [False, True])
@pytest.mark.parametrize("offsets", [[0, 2], [0, 0], [0, 1, 3], [0, 2, 4, 6]])
def test_inexact_footprint(store: bool, offsets: list[int]) -> None:
    function = _mir(_source(len(offsets), True, store=store, bits=32, offsets=offsets))
    assert not combine_byte_accesses(function, 8)
    _check(function)


@pytest.mark.parametrize("parallel", [False, True])
@pytest.mark.parametrize("store", [False, True])
def test_intervening_access(store: bool, parallel: bool) -> None:
    barrier = "%observe = load volatile i8, ptr %p" if store else "store i8 0, ptr %p"
    function = _mir(_source(2, True, store=store, barrier=barrier), parallel)
    assert not combine_byte_accesses(function, 8)
    _check(function)


def test_shared_byte() -> None:
    source = _source(2, True).replace(
        "ret i16 %r1", "%extra = add i8 %b0, %b1\nstore i8 %extra, ptr %p\nret i16 %r1"
    )
    function = _mir(source)
    assert not combine_byte_accesses(function, 8)
    _check(function)


@pytest.mark.parametrize("count", [2, 4, 8])
@pytest.mark.parametrize("big", [False, True])
@pytest.mark.parametrize("store", [False, True])
@pytest.mark.parametrize("features,movbe", [("+movbe", True), ("-movbe", False)])
def test_selection(
    count: int, big: bool, store: bool, features: str, movbe: bool
) -> None:
    assembly = _compile(
        _source(count, big, store=store, attributes=f'"target-features"="{features}"')
    )
    assert assembly.count("movbe") == int(big and movbe)
    if big and not movbe:
        assert ("rolw" if count == 2 else "bswap") in assembly
    assert "shl" not in assembly


@pytest.mark.parametrize("cpu,movbe", [("x86-64-v2", False), ("x86-64-v3", True)])
def test_cpu_feature(cpu: str, movbe: bool) -> None:
    assembly = _compile(_source(4, True, attributes=f'"target-cpu"="{cpu}"'))
    assert ("movbe" in assembly) == movbe


@pytest.mark.parametrize("big", [False, True])
@pytest.mark.parametrize("count", [2, 4, 8])
@pytest.mark.parametrize("movbe", [False, True])
def test_execution(tmp_path: Path, big: bool, count: int, movbe: bool) -> None:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires an assembler/linker")
    if (
        movbe
        and "movbe" not in Path("/proc/cpuinfo").read_text(encoding="utf-8").split()
    ):
        pytest.skip("host has no MOVBE")
    attributes = f'"target-features"="{"+" if movbe else "-"}movbe"'
    source = _compile(_source(count, big, attributes=attributes, bits=64))
    source += (
        _compile(_source(count, big, store=True, attributes=attributes, bits=64))
        .replace("compute", "write_bytes")
        .replace(".Lfunc_end0", ".Lwrite_end")
    )
    asm = tmp_path / "bytes.s"
    asm.write_text(source)
    library = tmp_path / "bytes.so"
    subprocess.run(
        [cc, "-shared", "-o", str(library), str(asm)], check=True, capture_output=True
    )
    lib = ctypes.CDLL(str(library))
    lib.compute.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
    lib.compute.restype = ctypes.c_uint64
    lib.write_bytes.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
    lib.write_bytes.restype = None
    buffer = (ctypes.c_ubyte * 12)(*([0xA5] * 12))
    address = ctypes.byref(buffer, 1)  # Deliberately unaligned, with guard bytes.
    for value in (0, 1, 0xFFFFFFFFFFFFFFFF, 0xFEDCBA9876543210):
        expected = (value & ((1 << (8 * count)) - 1)).to_bytes(
            count, "big" if big else "little"
        )
        lib.write_bytes(address, value)
        assert bytes(buffer)[1 : 1 + count] == expected
        assert buffer[0] == buffer[count + 1] == 0xA5
        assert lib.compute(address, 0) == value & ((1 << (8 * count)) - 1)


@pytest.mark.parametrize("store", [False, True])
def test_state_fork_prevents_serial_contraction(store: bool) -> None:
    function = _mir(_source(2, True, store=store), parallel=False)
    block = function.entry()
    accesses = [op for op in block if op.name in (ops.I_Load, ops.I_Store)]
    block.outs[0].operands[0].set(
        join_states(block, [accesses[0].results[-1], accesses[1].results[-1]])
    )
    assert not combine_byte_accesses(function, 8)
    _check(function)


@pytest.mark.parametrize("store", [False, True])
def test_operation_order_is_not_memory_order(store: bool) -> None:
    function = _mir(_source(2, True, store=store), parallel=False)
    block = function.entry()
    accesses = [op for op in block if op.name in (ops.I_Load, ops.I_Store)]
    a, b = (block.operations.index(op) for op in accesses)
    block.operations[a], block.operations[b] = block.operations[b], block.operations[a]
    assert combine_byte_accesses(function, 8)
    _check(function)


@pytest.mark.parametrize("store", [False, True])
@pytest.mark.parametrize("count", [2, 4, 8])
def test_intrinsic_memory_fold(store: bool, count: int) -> None:
    bits = count * 8
    operation = (
        f"%s = call i{bits} @llvm.bswap.i{bits}(i{bits} %v)\n"
        f"store i{bits} %s, ptr %p, align 1\nret void"
        if store
        else f"%v = load i{bits}, ptr %p, align 1\n"
        f"%s = call i{bits} @llvm.bswap.i{bits}(i{bits} %v)\nret i{bits} %s"
    )
    result_type = "void" if store else f"i{bits}"
    args = f"ptr %p, i{bits} %v" if store else "ptr %p"
    source = f"""declare i{bits} @llvm.bswap.i{bits}(i{bits})
        define {result_type} @compute({args}) "target-features"="+movbe" {{
          {operation}
        }}"""
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    cg_function(x86_context(output, {}), module.functions[-1], 0)
    assert output.getvalue().count("movbe") == 1


def test_target_can_disable_combine() -> None:
    function = _mir(_source(4, True))
    assert not combine_byte_accesses(function, 0)
    _check(function)
