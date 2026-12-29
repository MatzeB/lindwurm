"""BMI2 feature gating and execution with dirty upper bits and boundary counts."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from passes.driver import cg_function
from x86.driver import context as x86_context


def _compile(source: str) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(x86_context(output, {}), function, number)
    return output.getvalue()


def _shifts(bits: int, attributes: str) -> str:
    source = ""
    for op in ("shl", "lshr", "ashr"):
        narrow = (
            f"%v = trunc i64 %x to i{bits}\n%n = trunc i64 %count to i{bits}"
            if bits < 64
            else ""
        )
        value, count = ("%v", "%n") if bits < 64 else ("%x", "%count")
        extend = f"%wide = zext i{bits} %r to i64" if bits < 64 else ""
        result = "%wide" if bits < 64 else "%r"
        source += f"""
            define i64 @{op}{bits}(i64 %x, i64 %count) {attributes} {{
                {narrow}
                %r = {op} i{bits} {value}, {count}
                {extend}
                ret i64 {result}
            }}
        """
    return source


@pytest.mark.parametrize(
    ("attributes", "enabled"),
    [
        ("", False),
        ('"target-features"="+bmi"', False),
        ('"target-features"="+avx2,-bmi2"', False),
        ('"target-features"="+bmi2,-avx,-bmi"', True),
        ('"target-cpu"="haswell"', True),
        ('"target-cpu"="haswell" "target-features"="-bmi2"', False),
    ],
)
@pytest.mark.parametrize("bits", [32, 64])
def test_features(attributes: str, enabled: bool, bits: int) -> None:
    assembly = _compile(_shifts(bits, attributes))
    for mnemonic in ("shlx", "shrx", "sarx"):
        assert (mnemonic in assembly) == enabled
    assert ("%cl" in assembly) != enabled
    source = f"""
        declare i{bits} @llvm.fshl.i{bits}(i{bits}, i{bits}, i{bits})
        define i{bits} @rotate(i{bits} %x) {attributes} {{
            %r = call i{bits} @llvm.fshl.i{bits}(i{bits} %x, i{bits} %x, i{bits} 7)
            ret i{bits} %r
        }}
        define i{bits} @shift(i{bits} %x) {attributes} {{
            %r = shl i{bits} %x, 7
            ret i{bits} %r
        }}
    """
    assembly = _compile(source)
    assert ("rorx" in assembly) == enabled
    assert "\tshl" in assembly and "shlx" not in assembly
    if enabled:
        assert f"${bits - 7}," in assembly
    division = _compile(f"""
        define i64 @quotient(i64 %x) {attributes} {{
            %r = udiv i64 %x, 7
            ret i64 %r
        }}
        define i64 @signed_quotient(i64 %x) {attributes} {{
            %r = sdiv i64 %x, 7
            ret i64 %r
        }}
    """)
    assert ("mulxq" in division) == enabled
    assert "imulq" in division


def _rotates(bits: int, attributes: str) -> str:
    source = ""
    for direction in ("l", "r"):
        name = f"llvm.fsh{direction}.i{bits}"
        source += f"declare i{bits} @{name}(i{bits}, i{bits}, i{bits})\n"
        for count in (0, 1, 7, bits - 1, bits, bits + 1, -1):
            source += f"""
                define i{bits} @rot{direction}{bits}_{count & 255}(i{bits} %x)
                    {attributes} {{
                    %r = call i{bits} @{name}(i{bits} %x, i{bits} %x, i{bits} {count})
                    ret i{bits} %r
                }}
            """
    return source


def _memory_and_masks(attributes: str) -> str:
    source = ""
    for bits in (8, 16, 32, 64):
        for op in ("shl", "lshr", "ashr"):
            source += f"""
                define i{bits} @mem_{op}{bits}(ptr %p, i{bits} %count) {attributes} {{
                    %x = load i{bits}, ptr %p, align 1
                    %r = {op} i{bits} %x, %count
                    ret i{bits} %r
                }}
                define i{bits} @mask_{op}{bits}(i{bits} %x, i{bits} %count)
                    {attributes} {{
                    %n = and i{bits} %count, {bits - 1}
                    %r = {op} i{bits} %x, %n
                    ret i{bits} %r
                }}
            """
    source += f"""
        define i32 @load_store(ptr %p, i32 %n) {attributes} {{
            %x = load i32, ptr %p
            store i32 0, ptr %p
            %r = lshr i32 %x, %n
            ret i32 %r
        }}
        define i32 @compare_shift(i32 %x, i32 %n) {attributes} {{
            %c = icmp slt i32 %x, %n
            %s = shl i32 %x, %n
            %r = select i1 %c, i32 %s, i32 %x
            ret i32 %r
        }}
    """
    return source


def test_memory_forms() -> None:
    assembly = _compile(_memory_and_masks('"target-features"="+bmi2"'))
    for stem in ("shlx", "shrx", "sarx"):
        for suffix in ("l", "q"):
            assert any(
                f"\t{stem}{suffix}\t" in line and "(%" in line
                for line in assembly.splitlines()
            )
    # Only exact-width loads can fold; the byte/word loads remain explicit.
    assert "movzbl" in assembly and "movzwl" in assembly
    assert "movsbl" in assembly and "movswl" in assembly


@pytest.fixture(scope="module", params=[False, True])
def library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C compiler")
    directory = tmp_path_factory.mktemp("bmi2")
    attributes = '"target-features"="+bmi2,-avx"' if request.param else ""
    source = "".join(_shifts(bits, attributes) for bits in range(1, 65))
    source += "".join(_rotates(bits, attributes) for bits in (32, 64))
    source += _memory_and_masks(attributes)
    assembly = directory / "bmi2.s"
    assembly.write_text(_compile(source), encoding="utf-8")
    helper = directory / "cpu.c"
    helper.write_text(
        'int has_bmi2(void) { return __builtin_cpu_supports("bmi2"); }\n',
        encoding="utf-8",
    )
    shared = directory / "bmi2.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(shared)],
        check=True,
        capture_output=True,
    )
    result = ctypes.CDLL(str(shared))
    if request.param and not result.has_bmi2():
        pytest.skip("host cannot execute BMI2")
    return result


def _expected(op: str, bits: int, value: int, count: int) -> int:
    mask = (1 << bits) - 1
    value &= mask
    if op == "ashr" and value & (1 << (bits - 1)):
        value -= 1 << bits
    return (value << count if op == "shl" else value >> count) & mask


@pytest.mark.parametrize("bits", range(1, 65))
def test_shift_execution(library: ctypes.CDLL, bits: int) -> None:
    mask = (1 << bits) - 1
    dirty = ((1 << 64) - 1) ^ mask
    for op in ("shl", "lshr", "ashr"):
        run = getattr(library, f"{op}{bits}")
        run.argtypes = [ctypes.c_uint64, ctypes.c_uint64]
        run.restype = ctypes.c_uint64
        for value in (0, 1, mask, mask >> 1, 1 << (bits - 1), 0xABCD1234567890):
            for count in range(bits):
                expected = _expected(op, bits, value, count)
                assert run(value, count) == expected
                assert run(value | dirty, count | dirty) == expected


@pytest.mark.parametrize("bits", [32, 64])
def test_rotate_execution(library: ctypes.CDLL, bits: int) -> None:
    mask = (1 << bits) - 1
    for direction in ("l", "r"):
        for count in (0, 1, 7, bits - 1, bits, bits + 1, -1):
            run = getattr(library, f"rot{direction}{bits}_{count & 255}")
            run.argtypes = [ctypes.c_uint64]
            run.restype = ctypes.c_uint64
            for value in (0, 1, mask, 1 << (bits - 1), 0x123456789ABCDEF & mask):
                right = (-count if direction == "l" else count) % bits
                expected = ((value >> right) | (value << (bits - right))) & mask
                assert run(value) & mask == expected


def test_memory_masks_and_flags(library: ctypes.CDLL) -> None:
    for bits in (8, 16, 32, 64):
        mask = (1 << bits) - 1
        for op in ("shl", "lshr", "ashr"):
            memory = getattr(library, f"mem_{op}{bits}")
            memory.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
            memory.restype = ctypes.c_uint64
            masked = getattr(library, f"mask_{op}{bits}")
            masked.argtypes = [ctypes.c_uint64, ctypes.c_uint64]
            masked.restype = ctypes.c_uint64
            for value in (1, mask, mask >> 1, 1 << (bits - 1)):
                data = ctypes.c_uint64(value)
                for count in range(bits):
                    expected = _expected(op, bits, value, count)
                    assert memory(ctypes.byref(data), count) & mask == expected
                    assert masked(value, count + bits * 3) & mask == expected
    memory = ctypes.c_uint32(0x80000000)
    library.load_store.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
    library.load_store.restype = ctypes.c_uint32
    assert library.load_store(ctypes.byref(memory), 3) == 0x10000000
    assert memory.value == 0
    library.compare_shift.argtypes = [ctypes.c_int32, ctypes.c_uint32]
    library.compare_shift.restype = ctypes.c_uint32
    for value in (-123, 0, 1, 7, 0x7FFFFFFF):
        for count in range(32):
            expected = value << count if value < count else value
            assert library.compare_shift(value, count) == expected & 0xFFFFFFFF
