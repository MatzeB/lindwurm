"""Integer min/max: signedness, narrow high bits, and state forwarding."""

from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from passes.run import PassRunContext

KINDS = ("smin", "smax", "umin", "umax")


def _compile(source: str, stop_after: str | None = None) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(
                CGContext(
                    output, {}, pass_context=PassRunContext(stop_after=stop_after)
                ),
                function,
                number,
            )
    return output.getvalue()


def _source() -> str:
    source = ""
    for kind in KINDS:
        for bits in range(1, 65):
            ty = f"i{bits}"
            source += f"declare {ty} @llvm.{kind}.{ty}({ty}, {ty})\n"
            truncations = (
                f"%a = trunc i64 %x to {ty}\n%b = trunc i64 %y to {ty}"
                if bits < 64
                else ""
            )
            a, b = ("%a", "%b") if bits < 64 else ("%x", "%y")
            extension = f"%wide = zext {ty} %r to i64" if bits < 64 else ""
            result = "%wide" if bits < 64 else "%r"
            source += f"""
                define i64 @{kind}{bits}(i64 %x, i64 %y) {{
                    {truncations}
                    %r = call {ty} @llvm.{kind}.{ty}({ty} {a}, {ty} {b})
                    {extension}
                    ret i64 {result}
                }}
            """
        source += f"""
            define i64 @{kind}_memory(ptr %p, i64 %x) {{
                %a = load i64, ptr %p
                %r = call i64 @llvm.{kind}.i64(i64 %a, i64 %x)
                store i64 %r, ptr %p
                ret i64 %a
            }}
            define i64 @{kind}_same(i64 %x) {{
                %r = call i64 @llvm.{kind}.i64(i64 %x, i64 %x)
                ret i64 %r
            }}
            define i64 @{kind}_constant_left(i64 %x) {{
                %r = call i64 @llvm.{kind}.i64(i64 -1, i64 %x)
                ret i64 %r
            }}
            define i64 @{kind}_constant_right(i64 %x) {{
                %r = call i64 @llvm.{kind}.i64(i64 %x, i64 -1)
                ret i64 %r
            }}
        """
    return source


@pytest.fixture(scope="module")
def minmax_library(tmp_path_factory: pytest.TempPathFactory) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-minmax")
    assembly, library = directory / "minmax.s", directory / "minmax.so"
    assembly.write_text(_compile(_source()), encoding="utf-8")
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


def _expected(kind: str, bits: int, a: int, b: int) -> int:
    mask = (1 << bits) - 1
    a, b = a & mask, b & mask
    if kind.startswith("s"):
        high = 1 << (bits - 1)
        a, b = (a ^ high) - high, (b ^ high) - high
    return (min(a, b) if kind.endswith("min") else max(a, b)) & mask


@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize("bits", range(1, 65))
def test_all_widths(minmax_library: ctypes.CDLL, kind: str, bits: int) -> None:
    run = getattr(minmax_library, f"{kind}{bits}")
    run.argtypes, run.restype = [ctypes.c_uint64] * 2, ctypes.c_uint64
    high = 1 << (bits - 1)
    mask = (1 << bits) - 1
    values = (0, 1, high - 1, high, high + 1, mask - 1, mask)
    for a in values:
        for b in values:
            # Truncations leave contradictory garbage above each logical value.
            a = (a & mask) | (0xAAAAAAAAAAAAAAAA & ~mask)
            b = (b & mask) | (0x5555555555555555 & ~mask)
            assert run(a, b) == _expected(kind, bits, a, b)


@pytest.mark.parametrize("kind", KINDS)
def test_constants_shared_inputs_and_memory(
    minmax_library: ctypes.CDLL, kind: str
) -> None:
    memory = getattr(minmax_library, f"{kind}_memory")
    memory.argtypes = [ctypes.POINTER(ctypes.c_uint64), ctypes.c_uint64]
    memory.restype = ctypes.c_uint64
    for value in (0, 1, (1 << 63) - 1, 1 << 63, (1 << 64) - 1):
        cell = ctypes.c_uint64(value)
        assert memory(ctypes.byref(cell), 7) == value
        assert cell.value == _expected(kind, 64, value, 7)
        for suffix in ("same", "constant_left", "constant_right"):
            run = getattr(minmax_library, f"{kind}_{suffix}")
            run.argtypes, run.restype = [ctypes.c_uint64], ctypes.c_uint64
            expected = value if suffix == "same" else _expected(kind, 64, value, -1)
            assert run(value) == expected


@pytest.mark.parametrize("kind", KINDS)
@pytest.mark.parametrize("bits,suffix", [(8, "b"), (16, "w"), (32, "l"), (64, "q")])
def test_native_width_uses_compare_and_cmov(kind: str, bits: int, suffix: str) -> None:
    source = f"""
        declare i{bits} @llvm.{kind}.i{bits}(i{bits}, i{bits})
        define i{bits} @compute(i{bits} %a, i{bits} %b) {{
            %r = call i{bits} @llvm.{kind}.i{bits}(i{bits} %a, i{bits} %b)
            ret i{bits} %r
        }}
    """
    assembly = _compile(source)
    assert f"\tcmp{suffix}\t" in assembly
    assert "\tcmov" in assembly
    assert "\tcall" not in assembly


@pytest.mark.parametrize("kind", KINDS)
def test_constant_uses_immediate_comparison(kind: str) -> None:
    source = f"""
        declare i32 @llvm.{kind}.i32(i32, i32)
        define i32 @compute(i32 %a) {{
            %r = call i32 @llvm.{kind}.i32(i32 %a, i32 7)
            ret i32 %r
        }}
    """
    assert "\tcmpl\t$7," in _compile(source)


@pytest.mark.parametrize(
    "name,ty,parameters,arguments,message",
    [
        ("smin.i32", "i32", "i32", "i32 %a", "Invalid"),
        ("smax.i32", "i64", "i64, i64", "i64 %a, i64 %b", "Invalid"),
        ("umin.i32", "i32", "i32, i64", "i32 %a, i64 %b", "Invalid"),
        ("umax.f32", "float", "float, float", "float %a, float %b", "Invalid"),
        ("smin.i128", "i128", "i128, i128", "i128 %a, i128 %b", "Unsupported"),
        ("smax.i32", "i32", "i32, ...", "i32 %a, i32 %b", "Invalid"),
    ],
)
def test_invalid_overloads(
    name: str, ty: str, parameters: str, arguments: str, message: str
) -> None:
    call_type = f"{ty} ({parameters})" if "..." in parameters else ty
    # Arguments rather than constants, which simplification would fold.
    signature = ", ".join(
        f"{argument.split()[0]} {argument.split()[1]}"
        for argument in arguments.split(", ")
    )
    source = f"""
        declare {ty} @llvm.{name}({parameters})
        define {ty} @bad({signature}) {{
            %r = call {call_type} @llvm.{name}({arguments})
            ret {ty} %r
        }}
    """
    with pytest.raises(ValueError, match=f"{message} integer min/max"):
        _compile(source, "x86.isel.x86_select_instructions")
