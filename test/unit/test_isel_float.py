"""Scalar SSE2 selection, IEEE edge cases, and interoperability with the C ABI."""

from __future__ import annotations

import ctypes
import math
import platform
import shutil
import struct
import subprocess
from io import StringIO

import pytest

from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir_print.print import print_function
from passes.driver import cg_function
from passes.run import PassRunContext
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.print import print_context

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
TYPES = [("f", "float", "i32"), ("d", "double", "i64")]


def _source() -> str:
    source = """
        declare double @clobber_fp(double)
        declare double @c_mixed(i64, i64, i64, i64, i64, i64, i64, i64,
                                double, double, double, double, double, double,
                                double, double, double, double, i64)
        declare double @c_vasum(double, i32, ...)
        declare void @llvm.va_start.p0(ptr)
        declare void @llvm.va_end.p0(ptr)
    """
    for suffix, ty, ity in TYPES:
        for opcode in ("fadd", "fsub", "fmul", "fdiv"):
            source += f"""
                define {ty} @{opcode}_{suffix}({ty} %a, {ty} %b) {{
                    %v = {opcode} {ty} %a, %b
                    ret {ty} %v
                }}
                define {ty} @{opcode}_mem_{suffix}(ptr %p, i64 %idx, {ty} %a) {{
                    %ptr = getelementptr {ty}, ptr %p, i64 %idx
                    %b = load {ty}, ptr %ptr, align 1
                    %v = {opcode} {ty} %a, %b
                    store {ty} %v, ptr %ptr, align 1
                    ret {ty} %v
                }}
            """
        for pred in PREDICATES:
            source += f"""
                define i1 @{pred}_{suffix}({ty} %a, {ty} %b) {{
                    %v = fcmp {pred} {ty} %a, %b
                    ret i1 %v
                }}
            """
        bits = 32 if ty == "float" else 64
        source += f"""
            declare {ty} @llvm.sqrt.f{bits}({ty})
            declare {ty} @llvm.fabs.f{bits}({ty})
            define {ity} @neg_bits_{suffix}({ity} %bits) {{
                %v = bitcast {ity} %bits to {ty}
                %n = fneg {ty} %v
                %r = bitcast {ty} %n to {ity}
                ret {ity} %r
            }}
            define {ty} @sqrt_{suffix}({ty} %v) {{
                %r = call {ty} @llvm.sqrt.f{bits}({ty} %v)
                ret {ty} %r
            }}
            define {ity} @abs_bits_{suffix}({ity} %bits) {{
                %v = bitcast {ity} %bits to {ty}
                %n = call {ty} @llvm.fabs.f{bits}({ty} %v)
                %r = bitcast {ty} %n to {ity}
                ret {ity} %r
            }}
            define {ty} @select_{suffix}(i1 %c, {ty} %a, {ty} %b) {{
                %v = select i1 %c, {ty} %a, {ty} %b
                ret {ty} %v
            }}
            define {ty} @compare_select_{suffix}({ty} %a, {ty} %b) {{
                %c = fcmp olt {ty} %a, %b
                %v = select i1 %c, {ty} %a, {ty} %b
                ret {ty} %v
            }}
            define {ty} @phi_{suffix}({ty} %a, {ty} %b) {{
            entry:
                %c = fcmp uno {ty} %a, %b
                br i1 %c, label %nan, label %ordered
            nan:
                %n = fneg {ty} %a
                br label %exit
            ordered:
                %sum = fadd {ty} %a, %b
                br label %exit
            exit:
                %v = phi {ty} [%n, %nan], [%sum, %ordered]
                ret {ty} %v
            }}
        """
        for name, literal in (
            ("zero", "0.0"),
            ("negzero", "-0.0"),
            ("number", "-2.25"),
            ("inf", "0x7FF0000000000000"),
            ("nan", "0x7FF8000000000000"),
        ):
            source += (
                f"define {ty} @constant_{name}_{suffix}() {{ ret {ty} {literal} }}\n"
            )
        for opcode, widths in (
            ("sitofp", (32, 64)),
            ("uitofp", (32, 64)),
            ("fptosi", (32, 64)),
            ("fptoui", (32, 64)),
        ):
            for width in widths:
                src, dst = (
                    (f"i{width}", ty) if opcode.endswith("tofp") else (ty, f"i{width}")
                )
                source += f"""
                    define {dst} @{opcode}{width}_{suffix}({src} %a) {{
                        %v = {opcode} {src} %a to {dst}
                        ret {dst} %v
                    }}
                """
    source += """
        define double @extend(float %a) {
            %v = fpext float %a to double
            ret double %v
        }
        define float @truncate(double %a) {
            %v = fptrunc double %a to float
            ret float %v
        }
        define double @across_call(double %a, double %b) {
            %v = fmul double %a, %b
            %c = call double @clobber_fp(double %b)
            %r = fadd double %v, %c
            ret double %r
        }
        define double @loop(double %a, i32 %count) {
        entry:
            br label %head
        head:
            %i = phi i32 [0, %entry], [%next, %body]
            %sum = phi double [%a, %entry], [%added, %body]
            %c = icmp eq i32 %i, %count
            br i1 %c, label %exit, label %body
        body:
            %added = fadd double %sum, 1.25
            %next = add i32 %i, 1
            br label %head
        exit:
            ret double %sum
        }
        define double @mixed(i64 %a0, i64 %a1, i64 %a2, i64 %a3, i64 %a4,
                              i64 %a5, i64 %a6, i64 %a7,
                              double %d0, double %d1, double %d2, double %d3,
                              double %d4, double %d5, double %d6, double %d7,
                              double %d8, double %d9, i64 %last) {
            %a = add i64 %a6, %a7
            %b = add i64 %a, %last
            %c = sitofp i64 %b to double
            %d = fadd double %c, %d0
            %e = fadd double %d, %d8
            %f = fadd double %e, %d9
            ret double %f
        }
        define double @outgoing_mixed() {
            %a = call double @c_mixed(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6,
                i64 7, i64 8, double 1.5, double 2.5, double 3.5, double 4.5,
                double 5.5, double 6.5, double 7.5, double 8.5,
                double 9.5, double 10.5, i64 9)
            %b = call double @mixed(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6,
                i64 7, i64 8, double 1.5, double 2.5, double 3.5, double 4.5,
                double 5.5, double 6.5, double 7.5, double 8.5,
                double 9.5, double 10.5, i64 9)
            %r = fadd double %a, %b
            ret double %r
        }
        define double @vasum(double %first, i32 %count, ...) {
        entry:
            %ap = alloca {i32, i32, ptr, ptr}, align 8
            call void @llvm.va_start.p0(ptr %ap)
            br label %head
        head:
            %i = phi i32 [0, %entry], [%next, %body]
            %sum = phi double [%first, %entry], [%added, %body]
            %c = icmp eq i32 %i, %count
            br i1 %c, label %exit, label %body
        body:
            %v = va_arg ptr %ap, double
            %added = fadd double %sum, %v
            %next = add i32 %i, 1
            br label %head
        exit:
            call void @llvm.va_end.p0(ptr %ap)
            ret double %sum
        }
        define double @outgoing_variadic() {
            %a = call double (double, i32, ...) @c_vasum(double 0.5, i32 9,
                double 1.5, double 2.5, double 3.5, double 4.5, double 5.5,
                double 6.5, double 7.5, double 8.5, double 9.5)
            %b = call double (double, i32, ...) @vasum(double 0.5, i32 9,
                double 1.5, double 2.5, double 3.5, double 4.5, double 5.5,
                double 6.5, double 7.5, double 8.5, double 9.5)
            %r = fadd double %a, %b
            ret double %r
        }
        define float @stack_f(float %f0, float %f1, float %f2, float %f3,
                              float %f4, float %f5, float %f6, float %f7,
                              float %f8, float %f9, i64 %last) {
            %a = fadd float %f8, %f9
            %b = sitofp i64 %last to float
            %r = fadd float %a, %b
            ret float %r
        }
        define float @outgoing_stack_f() {
            %r = call float @stack_f(float 1.5, float 2.5, float 3.5, float 4.5,
                float 5.5, float 6.5, float 7.5, float 8.5, float 9.5, float 10.5,
                i64 3)
            ret float %r
        }
    """
    # More than sixteen simultaneously live XMM values forces full-register
    # spills as well as copies/reloads around a call that destroys every XMM.
    source += "define double @pressure(ptr %p) {\n"
    for i in range(20):
        source += f"%p{i} = getelementptr double, ptr %p, i64 {i}\n"
        source += f"%v{i} = load volatile double, ptr %p{i}\n"
    source += "%r = call double @clobber_fp(double 0.0)\n"
    previous = "r"
    for i in range(20):
        source += f"%sum{i} = fadd double %{previous}, %v{i}\n"
        previous = f"sum{i}"
    return source + f"ret double %{previous}\n}}\n"


HELPERS = r"""
#include <stdarg.h>
double clobber_fp(double v) {
    volatile double saved = v;
    __asm__ volatile(
        "xorps %%xmm0, %%xmm0\n\txorps %%xmm1, %%xmm1\n\t"
        "xorps %%xmm2, %%xmm2\n\txorps %%xmm3, %%xmm3\n\t"
        "xorps %%xmm4, %%xmm4\n\txorps %%xmm5, %%xmm5\n\t"
        "xorps %%xmm6, %%xmm6\n\txorps %%xmm7, %%xmm7\n\t"
        "xorps %%xmm8, %%xmm8\n\txorps %%xmm9, %%xmm9\n\t"
        "xorps %%xmm10, %%xmm10\n\txorps %%xmm11, %%xmm11\n\t"
        "xorps %%xmm12, %%xmm12\n\txorps %%xmm13, %%xmm13\n\t"
        "xorps %%xmm14, %%xmm14\n\txorps %%xmm15, %%xmm15" :::
        "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7",
        "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14", "xmm15");
    return saved + 1.0;
}
double c_mixed(long a0, long a1, long a2, long a3, long a4, long a5, long a6,
               long a7, double d0, double d1, double d2, double d3, double d4,
               double d5, double d6, double d7, double d8, double d9, long last) {
    return a6 + a7 + last + d0 + d8 + d9;
}
double c_vasum(double first, int n, ...) {
    va_list ap;
    va_start(ap, n);
    for (int i = 0; i < n; ++i) first += va_arg(ap, double);
    va_end(ap);
    return first;
}
"""


@pytest.fixture(scope="module", params=["llparse", "llvm"])
def fp_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-float")
    helper = directory / "helper.c"
    helper.write_text(HELPERS, encoding="utf-8")
    library = directory / "fp.so"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        obj = directory / "fp.o"
        subprocess.run(
            [clang, "-O2", "-fPIC", "-x", "ir", "-", "-c", "-o", str(obj)],
            input=_source(),
            text=True,
            check=True,
            capture_output=True,
        )
    else:
        module = parse(StringIO(_source()))
        assert module is not None
        output = StringIO()
        for number, function in enumerate(module.functions):
            if function.basic_blocks:
                cg_function(x86_context(output, {}), function, number)
        obj = directory / "fp.s"
        obj.write_text(output.getvalue(), encoding="utf-8")
    subprocess.run(
        [cc, "-shared", "-fPIC", "-O2", str(helper), str(obj), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("suffix", ["f", "d"])
@pytest.mark.parametrize(
    "opcode,expected", [("fadd", 5.5), ("fsub", 1.5), ("fmul", 7.0), ("fdiv", 1.75)]
)
def test_arithmetic(
    fp_library: ctypes.CDLL, suffix: str, opcode: str, expected: float
) -> None:
    ty = ctypes.c_float if suffix == "f" else ctypes.c_double
    fn = getattr(fp_library, f"{opcode}_{suffix}")
    fn.argtypes, fn.restype = [ty, ty], ty
    assert fn(3.5, 2.0) == expected
    memory = getattr(fp_library, f"{opcode}_mem_{suffix}")
    memory.argtypes, memory.restype = [ctypes.POINTER(ty), ctypes.c_int64, ty], ty
    values = (ty * 3)(100.0, 2.0, 300.0)
    assert memory(values, 1, 3.5) == expected
    assert list(values) == [100.0, expected, 300.0]
    # Exercise genuinely unaligned addresses, not just weak IR alignment.
    raw = ctypes.create_string_buffer(32)
    unaligned = ctypes.cast(ctypes.addressof(raw) + 1, ctypes.POINTER(ty))
    unaligned[0] = 2.0
    assert memory(unaligned, 0, 3.5) == expected
    assert unaligned[0] == expected
    if opcode == "fdiv":
        assert fn(1.0, 0.0) == math.inf
        assert fn(1.0, -0.0) == -math.inf
        assert math.isnan(fn(0.0, 0.0))
    assert math.isnan(fn(math.nan, 2.0))
    assert math.isnan(fn(2.0, math.nan))


@pytest.mark.parametrize("suffix", ["f", "d"])
def test_sign_bits_and_constants(fp_library: ctypes.CDLL, suffix: str) -> None:
    width = 32 if suffix == "f" else 64
    ity = ctypes.c_uint32 if width == 32 else ctypes.c_uint64
    ty = ctypes.c_float if width == 32 else ctypes.c_double
    infinity = 0x7F800000 if width == 32 else 0x7FF0000000000000
    sign = 1 << (width - 1)
    for opname in ("neg", "abs"):
        fn = getattr(fp_library, f"{opname}_bits_{suffix}")
        fn.argtypes, fn.restype = [ity], ity
        for bits in (
            0,
            1,
            sign,
            sign | 1,
            infinity,
            infinity | sign,
            infinity | 12345,
            infinity | sign | 54321,
        ):
            assert fn(bits) == (bits ^ sign if opname == "neg" else bits & ~sign)
    for name, expected in (
        ("zero", 0.0),
        ("negzero", -0.0),
        ("number", -2.25),
        ("inf", math.inf),
        ("nan", math.nan),
    ):
        fn = getattr(fp_library, f"constant_{name}_{suffix}")
        fn.restype = ty
        result = fn()
        if math.isnan(expected):
            assert math.isnan(result)
        else:
            assert result == expected
            assert math.copysign(1, result) == math.copysign(1, expected)
    sqrt = getattr(fp_library, f"sqrt_{suffix}")
    sqrt.argtypes, sqrt.restype = [ty], ty
    assert sqrt(6.25) == 2.5
    assert math.isnan(sqrt(-1.0))
    assert math.copysign(1.0, sqrt(-0.0)) == -1


@pytest.mark.parametrize("suffix", ["f", "d"])
@pytest.mark.parametrize("pred", PREDICATES)
def test_comparisons(fp_library: ctypes.CDLL, suffix: str, pred: str) -> None:
    ty = ctypes.c_float if suffix == "f" else ctypes.c_double
    fn = getattr(fp_library, f"{pred}_{suffix}")
    fn.argtypes, fn.restype = [ty, ty], ctypes.c_bool
    for a in (-math.inf, -3.0, -0.0, 0.0, 5.0, math.inf, math.nan):
        for b in (-math.inf, -3.0, -0.0, 0.0, 5.0, math.inf, math.nan):
            unordered = math.isnan(a) or math.isnan(b)
            relation = {
                "eq": a == b,
                "ne": a != b,
                "gt": a > b,
                "ge": a >= b,
                "lt": a < b,
                "le": a <= b,
            }
            if pred == "true":
                expected = True
            elif pred == "false":
                expected = False
            elif pred == "ord":
                expected = not unordered
            elif pred == "uno":
                expected = unordered
            elif pred.startswith("u"):
                expected = unordered or relation[pred[1:]]
            else:
                expected = not unordered and relation[pred[1:]]
            assert fn(a, b) == expected, (pred, a, b)


@pytest.mark.parametrize("suffix", ["f", "d"])
def test_select_and_phi(fp_library: ctypes.CDLL, suffix: str) -> None:
    ty = ctypes.c_float if suffix == "f" else ctypes.c_double
    select = getattr(fp_library, f"select_{suffix}")
    select.argtypes, select.restype = [ctypes.c_bool, ty, ty], ty
    assert select(True, 3.25, 9.5) == 3.25
    assert select(False, 3.25, 9.5) == 9.5
    assert math.copysign(1, select(True, -0.0, 0.0)) == -1
    compare = getattr(fp_library, f"compare_select_{suffix}")
    compare.argtypes, compare.restype = [ty, ty], ty
    assert compare(4.0, 7.0) == 4.0
    assert compare(math.nan, 7.0) == 7.0
    phi = getattr(fp_library, f"phi_{suffix}")
    phi.argtypes, phi.restype = [ty, ty], ty
    assert phi(4.0, 7.0) == 11.0
    assert phi(4.0, math.nan) == -4.0


def test_calls_stack_arguments_and_spills(fp_library: ctypes.CDLL) -> None:
    across = fp_library.across_call
    across.argtypes, across.restype = [ctypes.c_double] * 2, ctypes.c_double
    assert across(3.5, 2.0) == 10.0
    pressure = fp_library.pressure
    pressure.argtypes, pressure.restype = (
        [ctypes.POINTER(ctypes.c_double)],
        ctypes.c_double,
    )
    assert pressure((ctypes.c_double * 20)(*range(20))) == 191.0
    loop = fp_library.loop
    loop.argtypes, loop.restype = [ctypes.c_double, ctypes.c_int32], ctypes.c_double
    assert loop(3.5, 10) == 16.0
    for name, expected in (("outgoing_mixed", 91.0), ("outgoing_variadic", 100.0)):
        fn = getattr(fp_library, name)
        fn.restype = ctypes.c_double
        assert fn() == expected
    mixed = fp_library.mixed
    mixed.argtypes = [ctypes.c_int64] * 8 + [ctypes.c_double] * 10 + [ctypes.c_int64]
    mixed.restype = ctypes.c_double
    assert mixed(*range(1, 9), *(i + 1.5 for i in range(10)), 9) == 45.5
    vasum = fp_library.vasum
    vasum.argtypes, vasum.restype = [ctypes.c_double, ctypes.c_int32], ctypes.c_double
    assert vasum(0.5, 9, *(ctypes.c_double(i + 1.5) for i in range(9))) == 50.0
    stack_f = fp_library.stack_f
    stack_f.argtypes = [ctypes.c_float] * 10 + [ctypes.c_int64]
    stack_f.restype = ctypes.c_float
    assert stack_f(*(i + 1.5 for i in range(10)), 3) == 23.0
    fp_library.outgoing_stack_f.restype = ctypes.c_float
    assert fp_library.outgoing_stack_f() == 23.0


@pytest.mark.parametrize("suffix", ["f", "d"])
def test_conversions(fp_library: ctypes.CDLL, suffix: str) -> None:
    ty = ctypes.c_float if suffix == "f" else ctypes.c_double
    for width, ity in ((32, ctypes.c_int32), (64, ctypes.c_int64)):
        to_fp = getattr(fp_library, f"sitofp{width}_{suffix}")
        to_fp.argtypes, to_fp.restype = [ity], ty
        to_int = getattr(fp_library, f"fptosi{width}_{suffix}")
        to_int.argtypes, to_int.restype = [ty], ity
        for x in (-1000000, -1, 0, 1, 1000000):
            assert to_fp(x) == float(x)
            assert to_int(x + 0.75) == int(x + 0.75)
    to_fp = getattr(fp_library, f"uitofp32_{suffix}")
    to_fp.argtypes, to_fp.restype = [ctypes.c_uint32], ty
    assert to_fp(0xFFFFFFFF) == ty(float(0xFFFFFFFF)).value
    to_int = getattr(fp_library, f"fptoui32_{suffix}")
    to_int.argtypes, to_int.restype = [ty], ctypes.c_uint32
    assert to_int(3000000000.0) == 3000000000
    extend = fp_library.extend
    extend.argtypes, extend.restype = [ctypes.c_float], ctypes.c_double
    assert extend(1.1) == ctypes.c_float(1.1).value
    truncate = fp_library.truncate
    truncate.argtypes, truncate.restype = [ctypes.c_double], ctypes.c_float
    assert truncate(1.1) == struct.unpack("f", struct.pack("f", 1.1))[0]


def _rounded_integer(value: int, precision: int) -> float:
    """Round directly to the target precision, avoiding Python double rounding."""
    negative = value < 0
    value = abs(value)
    shift = max(0, value.bit_length() - precision)
    if shift:
        low = value & ((1 << shift) - 1)
        high = value >> shift
        halfway = 1 << (shift - 1)
        if low > halfway or (low == halfway and high & 1):
            high += 1
        value = high << shift
    return float(-value if negative else value)


@pytest.mark.parametrize("suffix,precision", [("f", 24), ("d", 53)])
def test_i64_conversions(fp_library: ctypes.CDLL, suffix: str, precision: int) -> None:
    ty = ctypes.c_float if suffix == "f" else ctypes.c_double
    to_unsigned = getattr(fp_library, f"fptoui64_{suffix}")
    to_unsigned.argtypes, to_unsigned.restype = [ty], ctypes.c_uint64
    from_unsigned = getattr(fp_library, f"uitofp64_{suffix}")
    from_unsigned.argtypes, from_unsigned.restype = [ctypes.c_uint64], ty
    to_signed = getattr(fp_library, f"fptosi64_{suffix}")
    to_signed.argtypes, to_signed.restype = [ty], ctypes.c_int64
    from_signed = getattr(fp_library, f"sitofp64_{suffix}")
    from_signed.argtypes, from_signed.restype = [ctypes.c_int64], ty
    mask = (1 << 64) - 1
    values = {0, 1, (1 << 63) - 1, 1 << 63, (1 << 63) + 1, mask}
    values.update((i * 0x9E3779B97F4A7C15) & mask for i in range(1000))
    for exponent in range(precision, 64):
        halfway = 1 << (exponent - precision)
        for multiple in (1, 3, 5):
            values.update(
                (1 << exponent) + multiple * halfway + delta for delta in (-1, 0, 1)
            )
    for value in sorted(values):
        expected = _rounded_integer(value, precision)
        assert from_unsigned(value) == expected, value
        if expected < 2**64:
            assert to_unsigned(expected) == int(expected)
        signed = value if value < 2**63 else value - 2**64
        expected_signed = _rounded_integer(signed, precision)
        assert from_signed(signed) == expected_signed
        if -(2**63) <= expected_signed < 2**63:
            assert to_signed(expected_signed) == int(expected_signed)
    for value in (-0.75, -0.0, 0.0, 0.75, 123.75):
        assert to_unsigned(value) == int(value)


def _dump_mir(ctx: PassRunContext, _name: str, value: object) -> None:
    if isinstance(value, MIFunction):
        print_function(print_context(ctx.print_out), value)


def test_float_mir_roundtrip() -> None:
    module = parse(StringIO(_source()))
    assert module is not None
    for number, function in enumerate(module.functions):
        if not function.basic_blocks:
            continue
        output = StringIO()
        cg_function(
            x86_context(
                StringIO(),
                {},
                pass_context=PassRunContext(print_out=output, hooks_after=[_dump_mir]),
            ),
            function,
            number,
        )
        text = "".join(
            line
            for line in output.getvalue().splitlines(True)
            if not line.startswith("//")
        )
        printed = StringIO()
        for parsed in parse_mir_fragment(StringIO(text)):
            print_function(print_context(printed), parsed)
        assert printed.getvalue() == text


@pytest.mark.parametrize("ty", ["float", "double"])
@pytest.mark.parametrize("store", [False, True])
def test_atomic_fp_uses_integer_memory_access(ty: str, store: bool) -> None:
    instruction = (
        f"store atomic {ty} %value, ptr %p seq_cst, align 8"
        if store
        else f"%x = load atomic {ty}, ptr %p seq_cst, align 8"
    )
    module = parse(
        StringIO(f"""
        define void @atomic_fp(ptr %p, {ty} %value) {{
            {instruction}
            ret void
        }}
    """)
    )
    assert module is not None
    output = StringIO()
    cg_function(x86_context(output, {}), module.functions[0], 0)
    opcode = "xchg" if store else "mov"
    suffix = "l" if ty == "float" else "q"
    assert f"\t{opcode}{suffix}\t" in output.getvalue()
