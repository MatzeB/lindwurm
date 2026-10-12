"""Byte condition stores keep flags, memory ordering and wider value users."""

from __future__ import annotations

import ctypes
import math
import platform
import shutil
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from ir.ir import Operation
from llvm_parse.parser import parse
from passes.run import PassRunContext
from x86.parse import parse_mir


def _compile(source: str, stop_after: str | None = None) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(
                CGContext(
                    output,
                    {},
                    pass_context=PassRunContext(stop_after=stop_after),
                    check_regalloc=True,
                ),
                function,
                number,
            )
    return output.getvalue()


def _store_source(bits: int, *, signed: bool = False, modifier: str = "") -> str:
    cast = "sext" if signed else "zext"
    extend = f"%value = {cast} i1 %test to i{bits}" if bits != 1 else ""
    value = "%value" if bits != 1 else "%test"
    return f"""
        define void @store{bits}(i64 %x, ptr %p) {{
          %test = icmp eq i64 %x, 0
          {extend}
          store {modifier} i{bits} {value}, ptr %p, align 1
          ret void
        }}
    """


@pytest.mark.parametrize("bits", [1, 8, 16, 32, 64])
@pytest.mark.parametrize("signed", [False, True])
@pytest.mark.parametrize("modifier", ["", "volatile"])
def test_store_width_and_sign(bits: int, signed: bool, modifier: str) -> None:
    source = _store_source(bits, signed=signed, modifier=modifier)
    mir = _compile(source, "x86.combine.x86_combine")
    assert ("SETCCm" in mir) == (bits == 1 or (bits == 8 and not signed))
    _compile(source)


def test_shared_byte_and_wide_uses() -> None:
    source = (Path(__file__).parents[1] / "x86/memory/setcc_store.ll").read_text()
    mir = _compile(source, "x86.combine.x86_combine")
    functions = {f.name: f for f in parse_mir(StringIO(mir))}
    names = [op.name.name for op in functions["two_stores"].entry().operations]
    assert names.count("SETCCr") == 1
    assert names.count("MOV8mr") == 2
    assert "MOVZX32rr8" not in names
    names = [op.name.name for op in functions["wide_use"].entry().operations]
    assert "SETCCm" not in names
    assert "MOVZX32rr8" in names


def _effect_source(effect: str) -> str:
    return f"""
        declare void @clobber(ptr)
        define void @ordered(ptr %p, ptr %q) {{
          %old = load i8, ptr %p
          %zero = icmp eq i8 %old, 0
          %byte = zext i1 %zero to i8
          {effect}
          store i8 %byte, ptr %q
          ret void
        }}
    """


@pytest.mark.parametrize("effect", ["store i8 7, ptr %p", "call void @clobber(ptr %p)"])
def test_store_state_and_flag_clobber(effect: str) -> None:
    source = _effect_source(effect)
    mir = _compile(source, "x86.combine.x86_combine")
    assert "SETCCm" in mir
    (function,) = parse_mir(StringIO(mir))
    operations = function.entry().operations
    store = next(op for op in operations if op.name.name == "SETCCm")
    incoming = store.operands[0].value
    assert isinstance(incoming.owner, Operation)
    assert incoming.owner.name.name in ("MOV8mi", "CALL64pcrel32")
    _compile(source)


@pytest.mark.parametrize("stack", [False, True])
def test_symbol_and_stack_addresses(stack: bool) -> None:
    setup = "%p = alloca i8, align 1" if stack else ""
    pointer = "%p" if stack else "@byte"
    source = f"""
        @byte = internal global i8 0
        declare void @escape(ptr)
        define void @address(i32 %x) {{
          {setup}
          %test = icmp ne i32 %x, 0
          %b = zext i1 %test to i8
          store i8 %b, ptr {pointer}
          call void @escape(ptr {pointer})
          ret void
        }}
    """
    assert "SETCCm" in _compile(source, "x86.combine.x86_combine")
    _compile(source)


def test_cross_block_condition_stays_materialized() -> None:
    source = """
        define void @conditional(i32 %x, i1 %take, ptr %p) {
          %test = icmp eq i32 %x, 0
          %byte = zext i1 %test to i8
          br i1 %take, label %yes, label %done
        yes:
          store i8 %byte, ptr %p
          br label %done
        done:
          ret void
        }
    """
    assert "SETCCm" not in _compile(source, "x86.combine.x86_combine")
    _compile(source)


def _float_source(predicate: str) -> str:
    return f"""
        define void @fp_{predicate}(double %x, double %y, ptr %p) {{
          %test = fcmp {predicate} double %x, %y
          %byte = zext i1 %test to i8
          store i8 %byte, ptr %p
          ret void
        }}
    """


@pytest.mark.parametrize("predicate", ["olt", "ueq", "oeq", "une"])
def test_float_predicates(predicate: str) -> None:
    source = _float_source(predicate)
    mir = _compile(source, "x86.combine.x86_combine")
    assert ("SETCCm" in mir) == (predicate in ("olt", "ueq"))
    _compile(source)


@pytest.fixture(scope="module")
def library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C compiler")
    source = (Path(__file__).parents[1] / "x86/memory/setcc_store.ll").read_text()
    source += "\n".join(_store_source(bits) for bits in (1, 8, 16, 32, 64))
    source += _effect_source("call void @clobber(ptr %p)")
    source += "\n".join(_float_source(pred) for pred in ("olt", "ueq", "oeq", "une"))
    directory = tmp_path_factory.mktemp("setcc-store")
    assembly = directory / "setcc.s"
    assembly.write_text(_compile(source), encoding="utf-8")
    helper = directory / "clobber.s"
    helper.write_text(
        ".text\n.globl clobber\nclobber:\nmovb $7, (%rdi)\n"
        'xorl %eax, %eax\nretq\n.section .note.GNU-stack,"",@progbits\n',
        encoding="utf-8",
    )
    path = directory / "setcc.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(path)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(path))


def test_execute_toggle_and_aliasing_call(library: ctypes.CDLL) -> None:
    library.toggle.argtypes, library.toggle.restype = [ctypes.c_void_p], ctypes.c_void_p
    library.ordered.argtypes, library.ordered.restype = [ctypes.c_void_p] * 2, None
    for old in (0, 1, 2, 128, 255):
        data = (ctypes.c_ubyte * 3)(0xA5, old, 0x5A)
        pointer = ctypes.byref(data, 1)
        assert library.toggle(pointer) == ctypes.addressof(data) + 1
        assert list(data) == [0xA5, int(old == 0), 0x5A]
        data[1] = old
        library.ordered(pointer, pointer)
        assert list(data) == [0xA5, int(old == 0), 0x5A]


@pytest.mark.parametrize("bits", [1, 8, 16, 32, 64])
def test_execute_width_and_upper_bytes(library: ctypes.CDLL, bits: int) -> None:
    function = getattr(library, f"store{bits}")
    function.argtypes, function.restype = [ctypes.c_uint64, ctypes.c_void_p], None
    size = max(1, bits // 8)
    for value in (0, 1, 1 << 32, (1 << 64) - 1):
        data = (ctypes.c_ubyte * 10)(*([0xA5] * 10))
        function(value, ctypes.byref(data, 1))
        expected = [0xA5, int(value == 0), *([0] * (size - 1)), *([0xA5] * (9 - size))]
        assert list(data) == expected


def test_execute_shared_and_indexed(library: ctypes.CDLL) -> None:
    library.two_stores.argtypes = [ctypes.c_int32, ctypes.c_void_p, ctypes.c_void_p]
    library.wide_use.argtypes, library.wide_use.restype = (
        [ctypes.c_int32, ctypes.c_void_p],
        ctypes.c_uint64,
    )
    library.indexed.argtypes = [ctypes.c_int32, ctypes.c_void_p, ctypes.c_uint64]
    for value in (-1, 0, 1):
        data = (ctypes.c_ubyte * 16)(*([0xA5] * 16))
        library.two_stores(value, ctypes.byref(data, 1), ctypes.byref(data, 2))
        assert list(data)[1:3] == [int(value < 0)] * 2
        assert library.wide_use(value, ctypes.byref(data, 4)) == int(value == 0)
        assert data[4] == int(value == 0)
        library.indexed(value, data, 2)
        assert data[11] == int(value > 0)
        assert all(data[i] == 0xA5 for i in range(16) if i not in (1, 2, 4, 11))


@pytest.mark.parametrize("predicate", ["olt", "ueq", "oeq", "une"])
def test_execute_float_predicates(library: ctypes.CDLL, predicate: str) -> None:
    function = getattr(library, f"fp_{predicate}")
    function.argtypes, function.restype = (
        [ctypes.c_double] * 2 + [ctypes.c_void_p],
        None,
    )
    for x, y in ((1.0, 2.0), (2.0, 1.0), (1.0, 1.0), (math.nan, 0.0), (0.0, math.nan)):
        data = (ctypes.c_ubyte * 3)(0xA5, 0xA5, 0xA5)
        function(x, y, ctypes.byref(data, 1))
        expected = {
            "olt": x < y,
            "ueq": x == y or math.isnan(x) or math.isnan(y),
            "oeq": x == y,
            "une": x != y,
        }[predicate]
        assert list(data) == [0xA5, int(expected), 0xA5]
