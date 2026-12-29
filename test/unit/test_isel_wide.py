from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from test.mir.fixtures import transfer_to_mir as llvm2mir
from x86.driver import context as x86_context
from x86.isel.abi_phases import plan_x86_abi

MASK = (1 << 64) - 1
CONSTANTS = (0, 1, -1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x100000000, -0x80000001)


@pytest.fixture(scope="module")
def wide_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    sources = []
    for opcode in ("add", "sub"):
        sources.append(f"""
            define i64 @{opcode}_rr(i64 %a, i64 %b) {{
                %r = {opcode} i64 %a, %b
                ret i64 %r
            }}
            define i64 @{opcode}_rm(i64 %a, ptr %p) {{
                %b = load i64, ptr %p
                %r = {opcode} i64 %a, %b
                ret i64 %r
            }}
        """)
        for index, constant in enumerate(CONSTANTS):
            sources.append(f"""
                define i64 @{opcode}_imm_{index}(i64 %a) {{
                    %r = {opcode} i64 %a, {constant}
                    ret i64 %r
                }}
            """)
    for index, constant in enumerate(CONSTANTS):
        sources.append(f"""
            define i64 @constant_{index}() {{ ret i64 {constant} }}
            define void @store_{index}(ptr %p) {{
                store i64 {constant}, ptr %p
                ret void
            }}
            define i32 @compare_{index}(i64 %a) {{
                %c = icmp eq i64 %a, {constant}
                br i1 %c, label %yes, label %no
            yes:
                ret i32 42
            no:
                ret i32 5
            }}
        """)
    sources.append("""
        define i32 @pointer_equal(ptr %a, ptr %b) {
            %c = icmp eq ptr %a, %b
            br i1 %c, label %yes, label %no
        yes:
            ret i32 42
        no:
            ret i32 5
        }
        define ptr @pointer_roundtrip(ptr %slot, ptr %value) {
            store ptr %value, ptr %slot
            %r = load ptr, ptr %slot
            ret ptr %r
        }
        define ptr @store_null(ptr %slot) {
            store ptr null, ptr %slot
            %r = load ptr, ptr %slot
            ret ptr %r
        }
        define ptr @null_phi(i32 %choice, ptr %value) {
        entry:
            %c = icmp eq i32 %choice, 0
            br i1 %c, label %yes, label %join
        yes:
            br label %join
        join:
            %r = phi ptr [null, %entry], [%value, %yes]
            ret ptr %r
        }
        define i64 @compare_preserves_pointer(ptr %a) {
            %c = icmp eq ptr %a, null
            br i1 %c, label %zero, label %nonzero
        zero:
            ret i64 17
        nonzero:
            %r = ptrtoint ptr %a to i64
            ret i64 %r
        }
    """)
    module = parse(StringIO("\n".join(sources)))
    assert module is not None
    assembly = StringIO()
    context = x86_context(assembly, {})
    for number, function in enumerate(module.functions):
        cg_function(context, function, number)
    directory = tmp_path_factory.mktemp("isel-wide")
    source = directory / "wide.s"
    source.write_text(assembly.getvalue(), encoding="utf-8")
    library = directory / "wide.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(source), "-o", str(library)],
        capture_output=True,
        check=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("opcode", ["add", "sub"])
def test_wide_arithmetic(wide_library: ctypes.CDLL, opcode: str) -> None:
    register = getattr(wide_library, opcode + "_rr")
    register.argtypes = [ctypes.c_uint64, ctypes.c_uint64]
    register.restype = ctypes.c_uint64
    memory = getattr(wide_library, opcode + "_rm")
    memory.argtypes = [ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64)]
    memory.restype = ctypes.c_uint64
    for a in (0, 0x123456789ABCDEF0, MASK):
        for index, b in enumerate(CONSTANTS):
            expected = (a + b if opcode == "add" else a - b) & MASK
            assert register(a, b & MASK) == expected
            assert memory(a, ctypes.byref(ctypes.c_uint64(b & MASK))) == expected
            immediate = getattr(wide_library, f"{opcode}_imm_{index}")
            immediate.argtypes = [ctypes.c_uint64]
            immediate.restype = ctypes.c_uint64
            assert immediate(a) == expected


def test_wide_constants_stores_and_comparisons(wide_library: ctypes.CDLL) -> None:
    for index, constant in enumerate(CONSTANTS):
        value = constant & MASK
        materialize = getattr(wide_library, f"constant_{index}")
        materialize.restype = ctypes.c_uint64
        assert materialize() == value
        store = getattr(wide_library, f"store_{index}")
        store.argtypes = [ctypes.POINTER(ctypes.c_uint64)]
        slot = ctypes.c_uint64(MASK)
        store(ctypes.byref(slot))
        assert slot.value == value
        compare = getattr(wide_library, f"compare_{index}")
        compare.argtypes = [ctypes.c_uint64]
        assert compare(value) == 42
        assert compare(value ^ (1 << 40)) == 5


def test_pointer_values_and_null(wide_library: ctypes.CDLL) -> None:
    equal = wide_library.pointer_equal
    equal.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    roundtrip = wide_library.pointer_roundtrip
    roundtrip.argtypes = [ctypes.POINTER(ctypes.c_void_p), ctypes.c_void_p]
    roundtrip.restype = ctypes.c_void_p
    store_null = wide_library.store_null
    store_null.argtypes = [ctypes.POINTER(ctypes.c_void_p)]
    store_null.restype = ctypes.c_void_p
    phi = wide_library.null_phi
    phi.argtypes = [ctypes.c_int32, ctypes.c_void_p]
    phi.restype = ctypes.c_void_p
    preserve = wide_library.compare_preserves_pointer
    preserve.argtypes = [ctypes.c_void_p]
    preserve.restype = ctypes.c_uint64
    for address in (0, 1 << 32, 0x123456789ABC):
        pointer = address or None
        assert equal(pointer, pointer) == 42
        assert equal(pointer, address ^ (1 << 40)) == 5
        slot = ctypes.c_void_p()
        assert roundtrip(ctypes.byref(slot), pointer) == pointer
        assert slot.value == pointer
        assert store_null(ctypes.byref(slot)) is None
        assert slot.value is None
        assert phi(0, pointer) == pointer
        assert phi(1, pointer) is None
        assert preserve(pointer) == (address or 17)


def test_abi_planning_requires_lowered_wide_integers() -> None:
    """Planning skips boundaries of types it does not know, so it checks that
    lower_wide_integers ran rather than leaving i128 calls unplanned."""
    module = parse(
        StringIO("""
        target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
        define i128 @f(i128 %a, i128 %b) {
          %sum = add i128 %a, %b
          ret i128 %sum
        }
    """)
    )
    assert module is not None
    function = llvm2mir(module.functions[0])
    with pytest.raises(AssertionError, match="lower_wide_integers has to run first"):
        plan_x86_abi(function)
