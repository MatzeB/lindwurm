"""Execute the scalar and extended-precision fallbacks needed by SQLite."""

from __future__ import annotations

import ctypes
import math
import platform
import random
import shutil
import subprocess
import sys
from io import StringIO

import pytest

from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from passes.driver import cg_function
from test.mir.fixtures import parse_mir_fragment
from x86.driver import context as x86_context
from x86.emit import x86_emit_function
from x86.gen.features import X86Feature
from x86.isel.lowering import lower_to_x86
from x86.policy import BASELINE_FEATURES, X86Policy
from x86.print import print_context


def _compile(source: str) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    context = x86_context(output, {})
    for number, function in enumerate(module.functions):
        if function.basic_blocks:
            cg_function(context, function, number)
    return output.getvalue()


def _vector_source() -> str:
    return """
        define void @wide_add(ptr %p, ptr %out) {
            %a = load <4 x double>, ptr %p, align 1
            %b = fadd <4 x double> %a, %a
            store <4 x double> %b, ptr %out, align 1
            ret void
        }
        define i64 @vector_loop(i32 %count) {
        entry: br label %loop
        loop:
            %i = phi i32 [0, %entry], [%next, %loop]
            %v = phi <4 x i64> [zeroinitializer, %entry], [%added, %loop]
            %added = add <4 x i64> %v, <i64 1, i64 2, i64 3, i64 4>
            %next = add i32 %i, 1
            %again = icmp ult i32 %next, %count
            br i1 %again, label %loop, label %exit
        exit:
            %r = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %added)
            ret i64 %r
        }
        declare i64 @llvm.vector.reduce.add.v4i64(<4 x i64>)
        define void @narrow_load_shuffle(ptr %p, ptr %out) {
            %v = load <2 x i8>, ptr %p, align 1
            %w = shufflevector <2 x i8> %v, <2 x i8> zeroinitializer,
                              <4 x i32> <i32 0, i32 1, i32 2, i32 3>
            store <4 x i8> %w, ptr %out, align 1
            ret void
        }
        define i16 @pack(i8 %x, i8 %y) {
            %a = insertelement <2 x i8> poison, i8 %x, i32 0
            %b = insertelement <2 x i8> %a, i8 %y, i32 1
            %r = bitcast <2 x i8> %b to i16
            ret i16 %r
        }
        define void @vector_select_shift(ptr %p, ptr %q, ptr %out) {
            %a = load <4 x i32>, ptr %p, align 1
            %b = load <4 x i32>, ptr %q, align 1
            %shifted = lshr <4 x i32> %a, %b
            %cmp = icmp ult <4 x i32> %a, <i32 10, i32 10, i32 10, i32 10>
            %r = select <4 x i1> %cmp, <4 x i32> %a, <4 x i32> %shifted
            store <4 x i32> %r, ptr %out, align 1
            ret void
        }
        declare <4 x i64> @llvm.masked.gather.v4i64.v4p0(
            <4 x ptr>, i32 immarg, <4 x i1>, <4 x i64>)
        define i64 @gather(ptr %p) {
            %ptrs = getelementptr i64, ptr %p, <4 x i64> <i64 3, i64 0, i64 2, i64 1>
            %v = call <4 x i64> @llvm.masked.gather.v4i64.v4p0(<4 x ptr> %ptrs, i32 1,
                    <4 x i1> <i1 true, i1 true, i1 true, i1 true>, <4 x i64> poison)
            %r = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %v)
            ret i64 %r
        }
    """


def _source() -> str:
    source = """
        define i64 @constant_expression() {
            ret i64 ptrtoint (ptr inttoptr (i64 8 to ptr) to i64)
        }
        declare x86_fp80 @llvm.fmuladd.f80(x86_fp80, x86_fp80, x86_fp80)
        define double @multiply_add(double %x, double %y) {
            %a = fpext double %x to x86_fp80
            %b = fpext double %y to x86_fp80
            %v = call x86_fp80 @llvm.fmuladd.f80(x86_fp80 %a, x86_fp80 %b,
                                               x86_fp80 0xK3FFF8000000000000000)
            %r = fptrunc x86_fp80 %v to double
            ret double %r
        }
        define float @float_roundtrip(float %x) {
            %v = fpext float %x to x86_fp80
            %r = fptrunc x86_fp80 %v to float
            ret float %r
        }
        declare void @clobber()
        define double @extended_loop(double %x, i32 %count) {
        entry:
            %initial = fpext double %x to x86_fp80
            br label %loop
        loop:
            %v = phi x86_fp80 [%initial, %entry], [%sum, %loop]
            %n = phi i32 [0, %entry], [%next, %loop]
            %sum = fadd x86_fp80 %v, 0xK3FFF8000000000000000
            call void @clobber()
            %next = add i32 %n, 1
            %again = icmp ult i32 %next, %count
            br i1 %again, label %loop, label %exit
        exit:
            %delta = fsub x86_fp80 %sum, %initial
            %r = fptrunc x86_fp80 %delta to double
            ret double %r
        }
        define double @precision(double %x, double %y) {
            %a = fpext double %x to x86_fp80
            %b = fpext double %y to x86_fp80
            %sum = fadd x86_fp80 %a, %b
            %delta = fsub x86_fp80 %sum, %a
            %r = fptrunc x86_fp80 %delta to double
            ret double %r
        }
        define double @range(double %x, double %y) {
            %a = fpext double %x to x86_fp80
            %b = fpext double %y to x86_fp80
            %product = fmul x86_fp80 %a, %b
            %quotient = fdiv x86_fp80 %product, %a
            %r = fptrunc x86_fp80 %quotient to double
            ret double %r
        }
        define double @negate_select(double %x, double %y, i1 %c) {
            %a = fpext double %x to x86_fp80
            %b = fpext double %y to x86_fp80
            %negative = fneg x86_fp80 %a
            %selected = select i1 %c, x86_fp80 %negative, x86_fp80 %b
            %r = fptrunc x86_fp80 %selected to double
            ret double %r
        }
    """
    for bits in (8, 16, 32, 64):
        source += f"""
            declare i{bits} @llvm.ctpop.i{bits}(i{bits})
            declare i{bits} @llvm.usub.sat.i{bits}(i{bits}, i{bits})
            define i{bits} @pop{bits}(i{bits} %x) {{
                %r = call i{bits} @llvm.ctpop.i{bits}(i{bits} %x)
                ret i{bits} %r
            }}
            define i{bits} @sat{bits}(i{bits} %x, i{bits} %y) {{
                %r = call i{bits} @llvm.usub.sat.i{bits}(i{bits} %x, i{bits} %y)
                ret i{bits} %r
            }}
        """
    for bits in (32, 64):
        source += f"""
            declare ptr @llvm.load.relative.i{bits}(ptr, i{bits})
            define ptr @relative{bits}(ptr %p, i{bits} %i) {{
                %r = call ptr @llvm.load.relative.i{bits}(ptr %p, i{bits} %i)
                ret ptr %r
            }}
            define i{bits} @to_int{bits}(double %x) {{
                %v = fpext double %x to x86_fp80
                %r = fptosi x86_fp80 %v to i{bits}
                ret i{bits} %r
            }}
            define double @from_int{bits}(i{bits} %x) {{
                %v = sitofp i{bits} %x to x86_fp80
                %r = fptrunc x86_fp80 %v to double
                ret double %r
            }}
        """
    for pred in (
        "oeq",
        "one",
        "olt",
        "ole",
        "ogt",
        "oge",
        "ueq",
        "une",
        "ult",
        "ule",
        "ugt",
        "uge",
        "ord",
        "uno",
        "true",
        "false",
    ):
        source += f"""
            define i32 @compare_{pred}(double %x, double %y) {{
                %a = fpext double %x to x86_fp80
                %b = fpext double %y to x86_fp80
                %cmp = fcmp {pred} x86_fp80 %a, %b
                br i1 %cmp, label %yes, label %no
            yes: ret i32 1
            no: ret i32 0
            }}
        """
    return source


@pytest.fixture(scope="module", params=("ours", "llvm"))
def library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("clang")
    if cc is None or sys.platform != "linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and clang")
    directory = tmp_path_factory.mktemp("isel-fallbacks")
    path = directory / ("code.s" if request.param == "ours" else "code.ll")
    path.write_text(_compile(_source()) if request.param == "ours" else _source())
    helper = directory / "control.c"
    helper.write_text(
        "unsigned control(void) { unsigned short cw; "
        '__asm__("fnstcw %0" : "=m"(cw)); return cw; }'
        'void clobber(void) { __asm__ volatile("pxor %%xmm0, %%xmm0" ::: "xmm0"); }'
    )
    shared = directory / "code.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(path), str(helper), "-o", str(shared)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(shared))


def test_integer_intrinsics(library: ctypes.CDLL) -> None:
    rng = random.Random(42)  # noqa: S311 -- reproducible test operands
    for bits, typ in (
        (8, ctypes.c_uint8),
        (16, ctypes.c_uint16),
        (32, ctypes.c_uint32),
        (64, ctypes.c_uint64),
    ):
        pop, sat = getattr(library, f"pop{bits}"), getattr(library, f"sat{bits}")
        pop.argtypes, pop.restype = [typ], typ
        sat.argtypes, sat.restype = [typ, typ], typ
        values = [0, 1, (1 << bits) - 1, 1 << (bits - 1)] + [
            rng.getrandbits(bits) for _ in range(50)
        ]
        for x in values:
            assert pop(x) == x.bit_count()
            for y in values:
                assert sat(x, y) == max(0, x - y)
    assert library.constant_expression() == 8


def test_relative_load(library: ctypes.CDLL) -> None:
    table = (ctypes.c_int32 * 5)(12, -100, 0, 100, -12)
    base = ctypes.addressof(table) + 8
    for bits, typ in ((32, ctypes.c_int32), (64, ctypes.c_int64)):
        fn = getattr(library, f"relative{bits}")
        fn.argtypes, fn.restype = [ctypes.c_void_p, typ], ctypes.c_void_p
        for index, displacement in enumerate(table):
            assert fn(base, (index - 2) * 4) == base + displacement


def test_extended_precision(library: ctypes.CDLL) -> None:
    for name, x, y, expected in (
        ("precision", 2.0**53, 1.0, 1.0),
        ("range", 1e308, 4.0, 4.0),
        ("multiply_add", 3.0, 7.0, 22.0),
    ):
        fn = getattr(library, name)
        fn.argtypes, fn.restype = [ctypes.c_double] * 2, ctypes.c_double
        for _ in range(100):  # A leaking x87 stack fails after eight operations.
            assert fn(x, y) == expected
    library.extended_loop.argtypes = [ctypes.c_double, ctypes.c_int]
    library.extended_loop.restype = ctypes.c_double
    assert library.extended_loop(2.0**53, 10) == 10.0
    library.float_roundtrip.argtypes = [ctypes.c_float]
    library.float_roundtrip.restype = ctypes.c_float
    assert library.float_roundtrip(-1.25) == -1.25
    fn = library.negate_select
    fn.argtypes, fn.restype = (
        [ctypes.c_double, ctypes.c_double, ctypes.c_bool],
        ctypes.c_double,
    )
    assert fn(3, 7, True) == -3
    assert fn(3, 7, False) == 7
    for bits, typ in ((32, ctypes.c_int32), (64, ctypes.c_int64)):
        to_int, from_int = (
            getattr(library, f"to_int{bits}"),
            getattr(library, f"from_int{bits}"),
        )
        to_int.argtypes, to_int.restype = [ctypes.c_double], typ
        from_int.argtypes, from_int.restype = [typ], ctypes.c_double
        control = library.control()
        for x in (-99.9, -1.5, -0.9, 0, 1.5, 99.9):
            assert to_int(x) == int(x)
            assert library.control() == control
        for x in (-(1 << (bits - 1)), -3, 0, 7, (1 << (bits - 1)) - 1):
            assert from_int(x) == float(x)


def test_extended_comparisons(library: ctypes.CDLL) -> None:
    for x in (-math.inf, -1.0, -0.0, 0.0, 1.0, math.inf, math.nan):
        for y in (-math.inf, -1.0, 0.0, 1.0, math.inf, math.nan):
            unordered = math.isnan(x) or math.isnan(y)
            expected = {
                "eq": x == y,
                "ne": x != y,
                "lt": x < y,
                "le": x <= y,
                "gt": x > y,
                "ge": x >= y,
            }
            predicates = {
                "ord": not unordered,
                "uno": unordered,
                "true": True,
                "false": False,
            }
            for suffix, result in expected.items():
                predicates["o" + suffix] = not unordered and result
                predicates["u" + suffix] = unordered or result
            for pred, result in predicates.items():
                fn = getattr(library, f"compare_{pred}")
                fn.argtypes, fn.restype = [ctypes.c_double] * 2, ctypes.c_int
                assert fn(x, y) == int(result), (pred, x, y)


@pytest.fixture(scope="module", params=("ours", "llvm"))
def vector_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("clang")
    if cc is None or sys.platform != "linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and clang")
    directory = tmp_path_factory.mktemp("isel-vector-fallbacks")
    path = directory / ("code.s" if request.param == "ours" else "code.ll")
    source = _vector_source()
    path.write_text(_compile(source) if request.param == "ours" else source)
    shared = directory / "code.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", str(path), "-o", str(shared)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(shared))


def test_vector_fallback(vector_library: ctypes.CDLL) -> None:
    a, out = (ctypes.c_double * 4)(1.0, 2.0, -3.0, 4.0), (ctypes.c_double * 4)()
    vector_library.wide_add(a, out)
    assert list(out) == [2.0, 4.0, -6.0, 8.0]
    bytes_in, bytes_out = (ctypes.c_uint8 * 2)(128, 255), (ctypes.c_uint8 * 4)()
    vector_library.narrow_load_shuffle(bytes_in, bytes_out)
    assert list(bytes_out) == [128, 255, 0, 0]
    vector_library.vector_loop.restype = ctypes.c_int64
    assert vector_library.vector_loop(10) == 100
    vector_library.pack.argtypes, vector_library.pack.restype = (
        [ctypes.c_uint8] * 2,
        ctypes.c_uint16,
    )
    assert vector_library.pack(0xFE, 0x80) == 0x80FE
    a, b, out = (
        (ctypes.c_uint32 * 4)(7, 0x80000000, 1000, 9),
        (ctypes.c_uint32 * 4)(1, 31, 2, 3),
        (ctypes.c_uint32 * 4)(),
    )
    vector_library.vector_select_shift(a, b, out)
    assert list(out) == [7, 1, 250, 9]
    vector_library.gather.restype = ctypes.c_int64
    assert vector_library.gather((ctypes.c_int64 * 4)(7, -5, 99, -17)) == 84


def test_extended_precision_mir_roundtrip() -> None:
    module = parse(StringIO(_source()))
    assert module is not None
    function = next(f for f in module.functions if f.name == "extended_loop")
    seen: list[MIFunction] = []
    context = x86_context(StringIO(), {})
    context.pass_context.hooks_after.append(
        lambda _ctx, _name, value: seen.append(value)
        if isinstance(value, MIFunction)
        else None
    )
    cg_function(context, function, 0)
    original = seen[-1]
    text = StringIO()
    print_function(print_context(text), original)
    (parsed,) = parse_mir_fragment(StringIO(text.getvalue()))
    verifier = MIVerifyContext()
    check_function(verifier, parsed)
    assert not verifier.errors
    first, second = StringIO(), StringIO()
    x86_emit_function(first, "roundtrip", original)
    x86_emit_function(second, "roundtrip", parsed)
    assert first.getvalue() == second.getvalue()


@pytest.mark.parametrize("disabled", [X86Feature.FeatureX87, X86Feature.FeatureSSE2])
def test_extended_precision_requires_features(disabled: X86Feature) -> None:
    module = parse(StringIO(_source()))
    assert module is not None
    function = next(f for f in module.functions if f.name == "precision")
    with pytest.raises(ValueError, match="internal fp80 requires x87 and SSE2"):
        lower_to_x86(function, X86Policy(features=BASELINE_FEATURES & ~disabled))
