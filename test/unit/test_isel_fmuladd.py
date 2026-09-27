"""Feature-gated scalar fmuladd selection and fused/non-fused execution."""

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
from llvm_parse.parser import parse
from mir.print import print_function
from passes.run import PassRunContext
from x86.parse import parse_mir
from x86.print import print_context


def _source(bits: int, attributes: str = "", groups: str = "") -> str:
    ty = "float" if bits == 32 else "double"
    return f"""
        declare {ty} @llvm.fmuladd.f{bits}({ty}, {ty}, {ty})
        define {ty} @compute({ty} %a, {ty} %b, {ty} %c, ptr %p) {attributes} {{
            %old = load {ty}, ptr %p
            %r = call {ty} @llvm.fmuladd.f{bits}({ty} %a, {ty} %b, {ty} %c)
            store {ty} %r, ptr %p
            %result = fadd {ty} %r, %old
            ret {ty} %result
        }}
        {groups}
    """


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


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize(
    "attributes,groups,fused,avx",
    [
        ("", "", False, False),
        ('"target-features"="+avx"', "", False, True),
        ('"target-features"="+fma"', "", True, True),
        ('"target-features"="+avx,+fma"', "", True, True),
        ('"target-features"="+fma,-fma"', "", False, True),
        ('"target-features"="+fma,-avx"', "", False, False),
        ("#0", 'attributes #0 = { "target-features"="+avx,+fma" }', True, True),
    ],
)
def test_instruction_selection(
    bits: int, attributes: str, groups: str, fused: bool, avx: bool
) -> None:
    source = _source(bits, attributes, groups)
    assembly = _compile(source)
    suffix = "ss" if bits == 32 else "sd"
    assert "call" not in assembly
    assert assembly.count(f"vfmadd213{suffix}") == int(fused)
    prefix = "v" if avx else ""
    assert assembly.count(f"\t{prefix}mul{suffix}\t") == int(not fused)
    assert assembly.count(f"\t{prefix}add{suffix}\t") == (1 if fused else 2)

    # The FMA's tied destination and scalar register classes survive MIR IO.
    mir = _compile(source, "x86.isel.x86_select_instructions")
    (function,) = list(parse_mir(StringIO(mir)))
    output = StringIO()
    print_function(print_context(output), function)
    assert output.getvalue() == mir


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("fused", [False, True])
def test_execution(tmp_path: Path, bits: int, fused: bool) -> None:
    if platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires the Linux x86-64 ABI")
    cc = shutil.which("cc")
    if cc is None:
        pytest.skip("requires a C compiler")
    attributes = '"target-features"="+avx,+fma"' if fused else ""
    assembly = tmp_path / "fmuladd.s"
    assembly.write_text(_compile(_source(bits, attributes)), encoding="utf-8")
    helper = tmp_path / "cpu.c"
    helper.write_text(
        'int has_fma(void) { return __builtin_cpu_supports("avx") && '
        '__builtin_cpu_supports("fma"); }\n',
        encoding="utf-8",
    )
    library = tmp_path / "fmuladd.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), str(helper), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    lib = ctypes.CDLL(str(library))
    if fused and not lib.has_fma():
        pytest.skip("host cannot execute FMA/AVX")
    ty = ctypes.c_float if bits == 32 else ctypes.c_double
    compute = lib.compute
    compute.argtypes, compute.restype = [ty, ty, ty, ctypes.POINTER(ty)], ty
    memory = ty(8.0)
    assert compute(2.0, 3.0, 4.0, ctypes.byref(memory)) == 18.0
    assert memory.value == 10.0
    # (1+e)*(1-e)-1 is -e^2 if fused, but zero with intermediate rounding.
    exponent = -23 if bits == 32 else -52
    epsilon = 2.0**exponent
    memory.value = 0.0
    result = compute(1.0 + epsilon, 1.0 - epsilon, -1.0, ctypes.byref(memory))
    assert result == (-(epsilon**2) if fused else 0.0)
    assert memory.value == result
    memory.value = 0.0
    assert math.isnan(compute(math.inf, 0.0, 1.0, ctypes.byref(memory)))
    assert math.isnan(memory.value)


@pytest.mark.parametrize("bits", [32, 64])
def test_invalid_signature(bits: int) -> None:
    ty = "float" if bits == 32 else "double"
    source = f"""
        declare {ty} @llvm.fmuladd.f{bits}({ty}, {ty})
        define {ty} @bad({ty} %a, {ty} %b) {{
            %v = call {ty} @llvm.fmuladd.f{bits}({ty} %a, {ty} %b)
            ret {ty} %v
        }}
    """
    with pytest.raises(ValueError, match="Invalid floating-point intrinsic"):
        _compile(source)
