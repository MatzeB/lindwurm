"""Scalar FP selects preserve exact arm bits across SSE2, SSE4.1 and AVX."""

from __future__ import annotations

import ctypes
import math
import platform
import shutil
import struct
import subprocess
from io import StringIO
from pathlib import Path

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse

PREDICATES = (
    "false",
    "oeq",
    "ogt",
    "oge",
    "olt",
    "ole",
    "one",
    "ord",
    "ueq",
    "ugt",
    "uge",
    "ult",
    "ule",
    "une",
    "uno",
    "true",
)
FEATURES = {
    "sse2": "+sse2,-sse4.1,-avx",
    "sse41": "+sse4.1,-avx",
    "avx": "+avx",
}
ARMS = {
    "separate": ("%t", "%f"),
    "ab": ("%a", "%b"),
    "ba": ("%b", "%a"),
    "zero_true": ("0.0", "%f"),
    "zero_false": ("%t", "0.0"),
    "negzero_true": ("-0.0", "%f"),
    "negzero_false": ("%t", "-0.0"),
}


def _source(bits: int, pred: str, arms: str, features: str, *, raw: bool) -> str:
    typ = "float" if bits == 32 else "double"
    true, false = ARMS[arms]
    if raw:
        parameters = ", ".join(f"i{bits} %{v}_bits" for v in "abtf")
        casts = "\n".join(f"%{v} = bitcast i{bits} %{v}_bits to {typ}" for v in "abtf")
        result = f"%bits = bitcast {typ} %result to i{bits}\nret i{bits} %bits"
        result_type = f"i{bits}"
    else:
        parameters = ", ".join(f"{typ} %{v}" for v in "abtf")
        casts = ""
        result = f"ret {typ} %result"
        result_type = typ
    return f"""
define {result_type} @select_{bits}_{pred}_{arms}({parameters})
    "target-features"="{features}" {{
    {casts}
    %cond = fcmp {pred} {typ} %a, %b
    %result = select i1 %cond, {typ} {true}, {typ} {false}
    {result}
}}
"""


def _compile(source: str) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(CGContext(output, {}), function, number)
    return output.getvalue()


@pytest.mark.parametrize("mode", FEATURES)
@pytest.mark.parametrize("bits", [32, 64])
def test_compare_mask_and_blend_encodings(mode: str, bits: int) -> None:
    assembly = _compile(_source(bits, "olt", "separate", FEATURES[mode], raw=False))
    suffix = "ss" if bits == 32 else "sd"
    assert f"\t{'v' if mode == 'avx' else ''}cmp{suffix}\t" in assembly
    assert "cmov" not in assembly
    assert "%rax" not in assembly and "%rcx" not in assembly
    if mode == "sse2":
        for mnemonic in ("andps", "andnps", "orps"):
            assert f"\t{mnemonic}\t" in assembly
        assert "blend" not in assembly
    else:
        blend = "blendvps" if bits == 32 else "blendvpd"
        assert f"\t{'v' if mode == 'avx' else ''}{blend}\t" in assembly
        if mode == "sse41":
            assert f"{blend}\t%xmm0," in assembly


@pytest.mark.parametrize("mode", FEATURES)
@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("pred", ["olt", "ogt", "ule", "uge"])
@pytest.mark.parametrize("arms", ["ab", "ba"])
def test_exact_minmax_patterns(mode: str, bits: int, pred: str, arms: str) -> None:
    assembly = _compile(_source(bits, pred, arms, FEATURES[mode], raw=False))
    minimum = pred in ("olt", "ule")
    if arms == "ba":
        minimum = not minimum
    mnemonic = ("v" if mode == "avx" else "") + ("min" if minimum else "max")
    mnemonic += "ss" if bits == 32 else "sd"
    assert f"\t{mnemonic}\t" in assembly
    assert "cmp" not in assembly and "blend" not in assembly


@pytest.mark.parametrize("mode", FEATURES)
@pytest.mark.parametrize("pred", ["ole", "oge", "ult", "ugt"])
def test_equal_and_unordered_arms_must_agree_for_minmax(mode: str, pred: str) -> None:
    assembly = _compile(_source(64, pred, "ab", FEATURES[mode], raw=False))
    assert "minsd" not in assembly and "maxsd" not in assembly


@pytest.mark.parametrize("mode", FEATURES)
@pytest.mark.parametrize("arms", ["zero_true", "zero_false"])
def test_positive_zero_uses_one_logical_operation(mode: str, arms: str) -> None:
    assembly = _compile(_source(64, "olt", arms, FEATURES[mode], raw=False))
    assert "blend" not in assembly and "cmov" not in assembly
    assert "orps" not in assembly
    mnemonic = "andnps" if arms == "zero_true" else "andps"
    assert f"\t{'v' if mode == 'avx' else ''}{mnemonic}\t" in assembly


@pytest.mark.parametrize("mode", FEATURES)
@pytest.mark.parametrize("pred", ["one", "ueq"])
def test_extended_predicates_require_avx(mode: str, pred: str) -> None:
    assembly = _compile(_source(64, pred, "separate", FEATURES[mode], raw=False))
    if mode == "avx":
        assert "vcmpsd" in assembly and "vblendvpd" in assembly
        assert "cmov" not in assembly
    else:
        assert "cmov" in assembly and "blend" not in assembly


@pytest.mark.parametrize("condition", ["integer", "shared", "different_width"])
def test_cmov_fallback(condition: str) -> None:
    compare = "%c = fcmp olt double %a, %b"
    parameters = "double %a, double %b, i1 %flag, ptr %p"
    extra = ""
    if condition == "integer":
        compare = "%c = icmp eq i1 %flag, true"
    elif condition == "shared":
        extra = "store i1 %c, ptr %p"
    else:
        parameters += ", float %x, float %y"
        compare = "%c = fcmp olt float %x, %y"
    assembly = _compile(f"""
define double @fallback({parameters}) {{
    {compare}
    {extra}
    %r = select i1 %c, double %a, double %b
    ret double %r
}}
""")
    assert "cmov" in assembly


@pytest.fixture(scope="module", params=list(FEATURES))
def select_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    mode = request.param
    needed = {"sse2": "sse2", "sse41": "sse4_1", "avx": "avx"}[mode]
    if needed not in Path("/proc/cpuinfo").read_text(encoding="utf-8").split():
        pytest.skip(f"host lacks {needed}")
    source = "".join(
        _source(bits, pred, arms, FEATURES[mode], raw=True)
        for bits in (32, 64)
        for pred in PREDICATES
        for arms in ARMS
    )
    directory = tmp_path_factory.mktemp(f"fp-select-{mode}")
    assembly = directory / "select.s"
    assembly.write_text(_compile(source), encoding="utf-8")
    library = directory / "select.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


def _float(raw: int, bits: int) -> float:
    return struct.unpack(
        "<f" if bits == 32 else "<d", raw.to_bytes(bits // 8, "little")
    )[0]


def _holds(pred: str, a: float, b: float) -> bool:
    unordered = math.isnan(a) or math.isnan(b)
    if pred in ("false", "true", "ord", "uno"):
        return {"false": False, "true": True, "ord": not unordered, "uno": unordered}[
            pred
        ]
    relation = {
        "eq": a == b,
        "ne": a != b,
        "lt": a < b,
        "le": a <= b,
        "gt": a > b,
        "ge": a >= b,
    }[pred[1:]]
    return unordered or relation if pred.startswith("u") else not unordered and relation


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("pred", PREDICATES)
def test_exact_result_bits(select_library: ctypes.CDLL, bits: int, pred: str) -> None:
    # Pass bit patterns through integer ABI arguments: Python/ctypes would
    # otherwise quiet float32 signaling NaNs during conversion to a C float.
    if bits == 32:
        values = [
            0,
            0x80000000,
            0x3F800000,
            0xBF800000,
            1,
            0x80000001,
            0x7F800000,
            0xFF800000,
            0x7FC12345,
            0xFFC23456,
            0x7F812345,
        ]
        integer = ctypes.c_uint32
    else:
        values = [
            0,
            0x8000000000000000,
            0x3FF0000000000000,
            0xBFF0000000000000,
            1,
            0x8000000000000001,
            0x7FF0000000000000,
            0xFFF0000000000000,
            0x7FF8123456789ABC,
            0xFFF823456789ABCD,
            0x7FF0123456789ABC,
        ]
        integer = ctypes.c_uint64
    for arms, (true, false) in ARMS.items():
        function = getattr(select_library, f"select_{bits}_{pred}_{arms}")
        function.argtypes, function.restype = [integer] * 4, integer
        for i, a in enumerate(values):
            for j, b in enumerate(values):
                # Rotate independent arms through zeros, infinities and NaNs.
                t, f = values[(i + j) % len(values)], values[(i + j + 3) % len(values)]
                operands = {
                    "%a": a,
                    "%b": b,
                    "%t": t,
                    "%f": f,
                    "0.0": 0,
                    "-0.0": 1 << (bits - 1),
                }
                chosen = (
                    true if _holds(pred, _float(a, bits), _float(b, bits)) else false
                )
                assert function(a, b, t, f) == operands[chosen], (
                    pred,
                    arms,
                    hex(a),
                    hex(b),
                )
