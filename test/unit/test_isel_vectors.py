"""Execute SSE2 vectors and legalization, also checking the cases with LLVM."""

from __future__ import annotations

import ctypes
import itertools
import platform
import shutil
import struct
import subprocess
import sys
from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from x86.isel import x86_select_instructions
from x86.policy import NO_FEATURES, X86Policy, x86_policy

SHAPES = [
    (16, "i8", "B"),
    (8, "i16", "H"),
    (4, "i32", "I"),
    (2, "i64", "Q"),
    (4, "float", "f"),
    (2, "double", "d"),
]
SHUFFLES = [
    (2, "double", tuple(mask)) for mask in itertools.product(range(4), repeat=2)
]
SHUFFLES += [(4, "float", mask) for mask in ((3, 2, 1, 0), (0, 1, 4, 5), (7, 0, 4, 2))]
SHUFFLES += [
    (16, "i8", tuple(reversed(range(16)))),
    (8, "i16", (9, 0, 15, 7, 3, 12, 1, 6)),
]


FMA = '"target-features"="+avx,+fma"'
AVX = '"target-features"="+avx"'
SSE3 = '"target-features"="+sse3"'


def _wrapper(name: str, typ: str, body: str, result_type: str | None = None) -> str:
    result_type = typ if result_type is None else result_type
    return f"""
        define void @{name}(ptr %a, ptr %b, ptr %out) {{
            %x = load {typ}, ptr %a, align 1
            %y = load {typ}, ptr %b, align 1
            {body}
            store {result_type} %r, ptr %out, align 1
            ret void
        }}
    """


def _source() -> str:
    source = "declare void @clobber(ptr)\n"
    for lanes, element, _ in SHAPES:
        typ = f"<{lanes} x {element}>"
        floating = element in ("float", "double")
        ops = (
            ("fadd", "fsub", "fmul", "fdiv")
            if floating
            else ("add", "sub", "and", "or", "xor")
        )
        if element == "i16":
            ops += ("mul",)
        for op in ops:
            source += _wrapper(f"{op}_{element}", typ, f"%r = {op} {typ} %x, %y")
            # With AVX, whose VEX forms read unaligned memory, the load of %y
            # becomes the instruction's memory operand.
            source += _wrapper(
                f"avx_{op}_{element}", typ, f"%r = {op} {typ} %x, %y"
            ).replace("ptr %out) {", f"ptr %out) {AVX} {{")
        for index in range(lanes):
            source += _wrapper(
                f"extract_{element}_{index}",
                typ,
                f"%r = extractelement {typ} %x, i32 {index}",
                element,
            )
            source += _wrapper(
                f"insert_{element}_{index}",
                typ,
                f"""
                %s = load {element}, ptr %b, align 1
                %r = insertelement {typ} %x, {element} %s, i32 {index}
            """,
            )
            # Into poison, whose other lanes a splat of the inserted one
            # covers: the scalar's register is used as it is.
            splat = ", ".join([f"i32 {index}"] * lanes)
            source += _wrapper(
                f"splat_insert_{element}_{index}",
                typ,
                f"""
                %s = load {element}, ptr %b, align 1
                %v = insertelement {typ} poison, {element} %s, i32 {index}
                %r = shufflevector {typ} %v, {typ} poison, <{lanes} x i32> <{splat}>
            """,
            )
        if floating:
            width = 32 if element == "float" else 64
            for intrinsic in ("sqrt", "fabs", "fmuladd"):
                name = f"llvm.{intrinsic}.v{lanes}f{width}"
                params = [typ] * (3 if intrinsic == "fmuladd" else 1)
                source += f"declare {typ} @{name}({', '.join(params)})\n"
                args = (
                    f"{typ} %x, {typ} %y, {typ} %x"
                    if intrinsic == "fmuladd"
                    else f"{typ} %x"
                )
                source += _wrapper(
                    f"{intrinsic}_{element}", typ, f"%r = call {typ} @{name}({args})"
                )
                if intrinsic == "fmuladd":
                    # The same with FMA: vfmadd213ps/pd rather than mul + add.
                    source += _wrapper(
                        f"fmuladd_fma_{element}",
                        typ,
                        f"%r = call {typ} @{name}({args})",
                    ).replace("ptr %out) {", f"ptr %out) {FMA} {{")
            source += _wrapper(f"fneg_{element}", typ, f"%r = fneg {typ} %x")
    for number, (lanes, element, mask) in enumerate(SHUFFLES):
        typ = f"<{lanes} x {element}>"
        indices = ", ".join(f"i32 {i}" for i in mask)
        source += _wrapper(
            f"shuffle_{number}",
            typ,
            f"%r = shufflevector {typ} %x, {typ} %y, <{lanes} x i32> <{indices}>",
        )
    for lanes, element in (
        (1, "float"),
        (2, "i16"),
        (2, "float"),
        (2, "i32"),
        (3, "double"),
        (14, "double"),
    ):
        typ = f"<{lanes} x {element}>"
        source += _wrapper(f"copy_{lanes}_{element}", typ, "", typ).replace(
            f"store {typ} %r", f"store {typ} %x"
        )
    source += """
        define void @wide_order(ptr %a, ptr %b, ptr %out) {
            %v = load <14 x double>, ptr %a, align 1
            store <14 x double> zeroinitializer, ptr %a, align 1
            %r = shufflevector <14 x double> %v, <14 x double> poison,
                              <2 x i32> <i32 6, i32 13>
            store <2 x double> %r, ptr %out, align 1
            ret void
        }
        define void @tail_shuffle(ptr %a, ptr %b, ptr %out) {
            %v = load <3 x double>, ptr %a, align 1
            %r = shufflevector <3 x double> %v, <3 x double> poison,
                              <2 x i32> <i32 2, i32 0>
            store <2 x double> %r, ptr %out, align 1
            ret void
        }
        define void @constant_wide(ptr %a, ptr %b, ptr %out) {
            store <8 x i32> <i32 -1, i32 1, i32 42, i32 2147483647,
                            i32 0, i32 -2147483648, i32 9, i32 13>, ptr %out, align 1
            ret void
        }
        define void @freeze_vector(ptr %a, ptr %b, ptr %out) {
            %v = freeze <4 x i32> undef
            %r = xor <4 x i32> %v, %v
            store <4 x i32> %r, ptr %out, align 1
            ret void
        }
        define void @across_call(ptr %a, ptr %b, ptr %out) {
            %v = load <4 x i32>, ptr %a, align 1
            call void @clobber(ptr %a)
            store <4 x i32> %v, ptr %out, align 1
            ret void
        }
        define void @loop_phi(ptr %a, ptr %b, ptr %out) {
        entry:
            %x = load <2 x double>, ptr %a, align 1
            %y = load <2 x double>, ptr %b, align 1
            br label %loop
        loop:
            %i = phi i32 [0, %entry], [%next, %loop]
            %sum = phi <2 x double> [%x, %entry], [%added, %loop]
            %added = fadd <2 x double> %sum, %y
            %next = add i32 %i, 1
            %done = icmp eq i32 %next, 5
            br i1 %done, label %exit, label %loop
        exit:
            store <2 x double> %added, ptr %out, align 1
            ret void
        }
    """
    # A loaded double that is splatted and also used as a scalar: with SSE3
    # the load is movddup, which the splat and the scalar use share.
    source += _wrapper(
        "splat_load",
        "<2 x double>",
        """
        %s = load double, ptr %b, align 1
        %t = fadd double %s, %s
        %i = insertelement <2 x double> poison, double %s, i64 0
        %splat = shufflevector <2 x double> %i, <2 x double> poison,
                               <2 x i32> zeroinitializer
        %p = fmul <2 x double> %x, %splat
        %r = insertelement <2 x double> %p, double %t, i64 1
        """,
    ).replace("ptr %out) {", f"ptr %out) {SSE3} {{")
    source += _wrapper(
        "unsigned_extract",
        "<4 x i32>",
        "%r = extractelement <4 x i32> %x, i2 -2",
        "i32",
    )
    source += _wrapper(
        "unsigned_insert", "<8 x i16>", "%r = insertelement <8 x i16> %x, i16 42, i3 -1"
    )
    source += _wrapper(
        "unsigned_wide_extract",
        "<14 x double>",
        "%r = extractelement <14 x double> %x, i4 -3",
        "double",
    )
    return source


def _compile(source: str) -> str:
    module = parse(StringIO(source))
    assert module is not None
    output = StringIO()
    for number, function in enumerate(module.functions):
        if function:
            cg_function(CGContext(output, {}), function, number)
    return output.getvalue()


@pytest.fixture(scope="module", params=["llparse", "llvm"])
def vector_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-vector")
    obj = directory / "vectors.s"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        obj = directory / "vectors.o"
        subprocess.run(
            [clang, "-O2", "-fPIC", "-x", "ir", "-", "-c", "-o", str(obj)],
            input=_source(),
            text=True,
            check=True,
            capture_output=True,
        )
    else:
        obj.write_text(_compile(_source()))
    helper = directory / "helper.c"
    helper.write_text("""
        #include <sys/mman.h>
        #include <unistd.h>
        #include <string.h>
        #include <stddef.h>
        int check_bounds(void (*fn)(void *, void *, void *), size_t n) {
            size_t page = sysconf(_SC_PAGESIZE);
            char *a = mmap(0, 2 * page, PROT_READ | PROT_WRITE,
                           MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            char *b = mmap(0, 2 * page, PROT_READ | PROT_WRITE,
                           MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (a == MAP_FAILED || b == MAP_FAILED) return 2;
            if (mprotect(a + page, page, PROT_NONE) ||
                mprotect(b + page, page, PROT_NONE)) return 3;
            for (size_t i = 0; i < n; ++i) a[page - n + i] = i;
            fn(a + page - n, a + page - n, b + page - n);
            int result = memcmp(a + page - n, b + page - n, n);
            munmap(a, 2 * page);
            munmap(b, 2 * page);
            return result;
        }
        void clobber(char *p) {
            for (int i = 0; i < 16; ++i) p[i] = 0;
            __asm__ volatile (
              "pxor %%xmm0, %%xmm0; pxor %%xmm1, %%xmm1;"
              "pxor %%xmm2, %%xmm2; pxor %%xmm3, %%xmm3;"
              "pxor %%xmm4, %%xmm4; pxor %%xmm5, %%xmm5;"
              "pxor %%xmm6, %%xmm6; pxor %%xmm7, %%xmm7;"
              "pxor %%xmm8, %%xmm8; pxor %%xmm9, %%xmm9;"
              "pxor %%xmm10, %%xmm10; pxor %%xmm11, %%xmm11;"
              "pxor %%xmm12, %%xmm12; pxor %%xmm13, %%xmm13;"
              "pxor %%xmm14, %%xmm14; pxor %%xmm15, %%xmm15;"
              ::: "xmm0", "xmm1", "xmm2", "xmm3", "xmm4",
              "xmm5", "xmm6", "xmm7", "xmm8", "xmm9", "xmm10", "xmm11",
              "xmm12", "xmm13", "xmm14", "xmm15", "memory");
        }
    """)
    library = directory / "vectors.so"
    subprocess.run(
        [cc, "-shared", "-fPIC", "-O2", str(helper), str(obj), "-o", str(library)],
        check=True,
        capture_output=True,
    )
    return ctypes.CDLL(str(library))


def _run(library: ctypes.CDLL, name: str, a: bytes, b: bytes, size: int) -> bytes:
    # Deliberately unaligned inputs/output, with canaries against widened stores.
    first = ctypes.create_string_buffer(b"!" + a + bytes(16))
    second = ctypes.create_string_buffer(b"!" + b + bytes(16))
    out = ctypes.create_string_buffer(b"!" * (size + 3))
    function = getattr(library, name)
    function.argtypes = [ctypes.c_void_p] * 3
    function.restype = None
    function(ctypes.byref(first, 1), ctypes.byref(second, 1), ctypes.byref(out, 1))
    assert out.raw[0:1] == b"!" and out.raw[size + 1 : size + 3] == b"!!"
    return out.raw[1 : size + 1]


@pytest.mark.parametrize("lanes,element,fmt", SHAPES)
def test_arithmetic(
    vector_library: ctypes.CDLL, lanes: int, element: str, fmt: str
) -> None:
    floating = element in ("float", "double")
    width = struct.calcsize(fmt) * 8
    mask = (1 << width) - 1
    a = [float(i + 1) if floating else (mask - i * 13) & mask for i in range(lanes)]
    b = [float(2 * i + 1) if floating else (i * 7 + 3) & mask for i in range(lanes)]
    ops = {
        "fadd" if floating else "add": lambda x, y: x + y,
        "fsub" if floating else "sub": lambda x, y: x - y,
        "fmul" if floating else "mul": lambda x, y: x * y,
    }
    if floating:
        ops["fdiv"] = lambda x, y: x / y
    else:
        if element != "i16":
            del ops["mul"]
        ops.update(
            {
                "and": lambda x, y: int(x) & int(y),
                "or": lambda x, y: int(x) | int(y),
                "xor": lambda x, y: int(x) ^ int(y),
            }
        )
    for op, evaluate in ops.items():
        expected = list(itertools.starmap(evaluate, zip(a, b, strict=True)))
        if not floating:
            expected = [int(x) & mask for x in expected]
        for prefix in ("", "avx_"):
            result = _run(
                vector_library,
                f"{prefix}{op}_{element}",
                struct.pack("<" + fmt * lanes, *a),
                struct.pack("<" + fmt * lanes, *b),
                16,
            )
            assert result == struct.pack("<" + fmt * lanes, *expected)


@pytest.mark.parametrize("lanes,element,fmt", SHAPES)
def test_lanes(vector_library: ctypes.CDLL, lanes: int, element: str, fmt: str) -> None:
    size = struct.calcsize(fmt)
    # Treat floating lanes as bits too, including NaN payloads and signed zeros.
    a = bytes(range(128, 144))
    b = bytes(range(240, 256))
    for index in range(lanes):
        assert (
            _run(vector_library, f"extract_{element}_{index}", a, b, size)
            == a[index * size : (index + 1) * size]
        )
        expected = bytearray(a)
        expected[index * size : (index + 1) * size] = b[:size]
        assert _run(vector_library, f"insert_{element}_{index}", a, b, 16) == expected
        splat = _run(vector_library, f"splat_insert_{element}_{index}", a, b, 16)
        assert splat == b[:size] * lanes


@pytest.mark.parametrize("number", range(len(SHUFFLES)))
def test_shuffles(vector_library: ctypes.CDLL, number: int) -> None:
    lanes, _, indices = SHUFFLES[number]
    size = 16 // lanes
    a, b = bytes(range(16)), bytes(range(16, 32))
    combined = a + b
    expected = b"".join(combined[i * size : (i + 1) * size] for i in indices)
    assert _run(vector_library, f"shuffle_{number}", a, b, 16) == expected


@pytest.mark.parametrize(
    "lanes,element,size",
    [
        (1, "float", 4),
        (2, "i16", 4),
        (2, "float", 8),
        (2, "i32", 8),
        (3, "double", 24),
        (14, "double", 112),
    ],
)
def test_memory_sizes(
    vector_library: ctypes.CDLL, lanes: int, element: str, size: int
) -> None:
    a = bytes(range(size))
    assert _run(vector_library, f"copy_{lanes}_{element}", a, a, size) == a


def test_state_and_phi(vector_library: ctypes.CDLL) -> None:
    data = bytes(range(112))
    assert (
        _run(vector_library, "wide_order", data, data, 16)
        == data[48:56] + data[104:112]
    )
    assert (
        _run(vector_library, "tail_shuffle", data, data, 16) == data[16:24] + data[:8]
    )
    assert _run(vector_library, "across_call", data, data, 16) == data[:16]
    assert _run(vector_library, "freeze_vector", data, data, 16) == bytes(16)
    expected = struct.pack("<8I", 0xFFFFFFFF, 1, 42, 0x7FFFFFFF, 0, 0x80000000, 9, 13)
    assert _run(vector_library, "constant_wide", data, data, 32) == expected
    assert _run(
        vector_library,
        "loop_phi",
        struct.pack("<2d", 3, -7),
        struct.pack("<2d", 1, 2),
        16,
    ) == struct.pack("<2d", 8, 3)


@pytest.mark.parametrize("element,fmt,lanes", [("float", "f", 4), ("double", "d", 2)])
def test_float_intrinsics(
    vector_library: ctypes.CDLL, element: str, fmt: str, lanes: int
) -> None:
    data = struct.pack("<" + fmt * lanes, *[float((i + 1) ** 2) for i in range(lanes)])
    expected = struct.pack("<" + fmt * lanes, *[float(i + 1) for i in range(lanes)])
    assert _run(vector_library, f"sqrt_{element}", data, data, 16) == expected
    expected = struct.pack(
        "<" + fmt * lanes, *[float((i + 1) ** 4 + (i + 1) ** 2) for i in range(lanes)]
    )
    assert _run(vector_library, f"fmuladd_{element}", data, data, 16) == expected
    assert _run(vector_library, f"fmuladd_fma_{element}", data, data, 16) == expected
    width = 32 if fmt == "f" else 64
    values = [
        1 << (width - 1),
        ((1 << (8 if fmt == "f" else 11)) - 1) << (23 if fmt == "f" else 52) | 0x1234,
    ]
    values = (values * 2)[:lanes]
    intfmt = "I" if fmt == "f" else "Q"
    data = struct.pack("<" + intfmt * lanes, *values)
    for op in ("fneg", "fabs"):
        expected = [
            v ^ (1 << (width - 1)) if op == "fneg" else v & ((1 << (width - 1)) - 1)
            for v in values
        ]
        assert _run(vector_library, f"{op}_{element}", data, data, 16) == struct.pack(
            "<" + intfmt * lanes, *expected
        )


@pytest.mark.parametrize(
    "source,match",
    [
        (
            "%v = load volatile <4 x double>, ptr %a\n"
            " %r = extractelement <4 x double> %v, i32 0",
            "volatile or atomic",
        ),
        (
            "%v = load <2 x double>, ptr %a\n"
            " %r = extractelement <2 x double> %v, i32 %index",
            "indices must be constant",
        ),
        (
            "%v = load <4 x double>, ptr %a\n"
            " %w = fadd <4 x double> %v, %v\n"
            " %r = extractelement <4 x double> %w, i32 0",
            "wide vector operation",
        ),
    ],
)
def test_unsupported(source: str, match: str) -> None:
    with pytest.raises(ValueError, match=match):
        _compile(f"define double @f(ptr %a, i32 %index) {{ {source}\n ret double %r }}")


def test_page_boundaries(vector_library: ctypes.CDLL) -> None:
    subprocess.run(
        [
            sys.executable,
            "-c",
            """
import ctypes
import sys
lib = ctypes.CDLL(sys.argv[1])
lib.check_bounds.argtypes = [ctypes.c_void_p, ctypes.c_size_t]
for name, size in [("copy_1_float", 4), ("copy_2_float", 8),
                   ("copy_3_double", 24), ("copy_14_double", 112)]:
    assert lib.check_bounds(getattr(lib, name), size) == 0
""",
            str(vector_library._name),
        ],
        check=True,
        capture_output=True,
    )


def test_unsigned_lane_indices(vector_library: ctypes.CDLL) -> None:
    data = bytes(range(112))
    assert _run(vector_library, "unsigned_extract", data, data, 4) == data[8:12]
    assert (
        _run(vector_library, "unsigned_insert", data, data, 16)
        == data[:14] + b"\x2a\x00"
    )
    assert _run(vector_library, "unsigned_wide_extract", data, data, 8) == data[104:112]


@pytest.mark.parametrize(
    "attributes,groups,allowed",
    [
        ("", "", True),
        ('"target-cpu"="x86-64"', "", True),
        ('"target-cpu"="pentium3"', "", False),
        ('"target-cpu"="pentium4"', "", True),
        ('"tune-cpu"="pentium3"', "", True),
        ('"target-features"="-sse2"', "", False),
        ('"target-features"="-sse"', "", False),
        ('"target-features"="+sse,-sse2"', "", False),
        ('"target-features"="-sse,+sse2"', "", True),
        ('"target-features"="+sse2,-sse2"', "", False),
        ('"target-features"="-sse2,+sse2"', "", True),
        ('"target-features"="-sse2,+avx2"', "", True),
        ('"target-features"="+avx2,-sse2"', "", False),
        ('"target-cpu"="haswell" "target-features"="-sse2"', "", False),
        ("#0", 'attributes #0 = { "target-features"="-sse2" }', False),
        (
            '#0 "target-features"="+sse2"',
            'attributes #0 = { "target-features"="-sse2" }',
            True,
        ),
        (
            '"target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma"',
            "",
            True,
        ),
    ],
)
def test_vector_features(attributes: str, groups: str, allowed: bool) -> None:
    # Test the direct API as well as the driver, which supplies a resolved policy.

    source = f"""
        define void @features(ptr %p) {attributes} {{
            %a = load <2 x double>, ptr %p, align 1
            %b = fadd <2 x double> %a, %a
            store <2 x double> %b, ptr %p, align 1
            ret void
        }}
        {groups}
    """
    module = parse(StringIO(source))
    assert module is not None
    if allowed:
        llvm_function = module.functions[0]
        x86_select_instructions(llvm_function, x86_policy(llvm_function))
        assert "addpd" in _compile(source)
    else:
        with pytest.raises(ValueError, match="requires SSE2"):
            llvm_function = module.functions[0]
            x86_select_instructions(llvm_function, x86_policy(llvm_function))
        with pytest.raises(ValueError, match="requires SSE2"):
            _compile(source)


def test_explicit_policy_without_sse2() -> None:
    module = parse(
        StringIO("""
        define void @f(ptr %p) {
            store <4 x i32> zeroinitializer, ptr %p
            ret void
        }
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="requires SSE2"):
        x86_select_instructions(module.functions[0], X86Policy(features=NO_FEATURES))


def test_sse2_not_required_for_integer_function() -> None:
    assert "retq" in _compile("""
        define i32 @f(i32 %a) "target-features"="-sse,-sse2" {
            %b = add i32 %a, 7
            ret i32 %b
        }
    """)


def test_packed_memory_operands() -> None:
    # The loaded multiplicand of fmuladd(x, y, x) is the memory operand of the
    # `132` form; the loaded %y that of the AVX arithmetic.
    assembly = _compile(_source())
    assert "vfmadd132ps\t(%rsi)" in assembly and "vfmadd132pd\t(%rsi)" in assembly
    for op in ("vaddps", "vsubpd", "vmulpd", "vdivps", "vpaddb", "vpsubq"):
        assert f"{op}\t(%rsi)" in assembly
    for op in ("vpmullw", "vandps", "vorps", "vxorps"):
        assert f"{op}\t(%rsi)" in assembly


def test_splat_load(vector_library: ctypes.CDLL) -> None:
    a = struct.pack("<dd", 3.0, 5.0)
    b = struct.pack("<dd", 2.0, 7.0)
    result = _run(vector_library, "splat_load", a, b, 16)
    assert result == struct.pack("<dd", 6.0, 4.0)


def test_movddup() -> None:
    assembly = _compile(_source())
    assert "movddup\t(%rsi)" in assembly
    # A splat of a computed double: movddup rather than a tied shufpd.
    assembly = _compile(f"""
        define void @f(ptr %a, double %x, double %y) {SSE3} {{
            %s = fadd double %x, %y
            %i = insertelement <2 x double> poison, double %s, i64 0
            %r = shufflevector <2 x double> %i, <2 x double> poison,
                               <2 x i32> zeroinitializer
            store <2 x double> %r, ptr %a, align 1
            store double %x, ptr %a, align 1
            ret void
        }}
    """)
    assert "movddup\t%xmm" in assembly and "shufpd" not in assembly


@pytest.mark.parametrize("align,folded", [(16, True), (8, False)])
def test_sse_memory_operand_alignment(align: int, folded: bool) -> None:
    # SSE memory operands fault unless 16-byte aligned.
    assembly = _compile(f"""
        define void @f(ptr %a, ptr %b, ptr %out) {{
            %x = load <2 x double>, ptr %a, align {align}
            %y = load <2 x double>, ptr %b, align {align}
            %r = fsub <2 x double> %x, %y
            store <2 x double> %r, ptr %out, align 1
            ret void
        }}
    """)
    assert ("subpd\t(%rsi)" in assembly) is folded


def test_scalar_fmuladd_memory_operands() -> None:
    # A loaded addend is the memory operand of the `213` form, a loaded
    # multiplicand, with the addend in a register, that of the `132` form.
    assembly = _compile(f"""
        declare double @llvm.fmuladd.f64(double, double, double)
        define double @addend(double %x, double %y, ptr %p) {FMA} {{
            %c = load double, ptr %p, align 8
            %r = call double @llvm.fmuladd.f64(double %x, double %y, double %c)
            ret double %r
        }}
        define double @factor(double %x, double %c, ptr %p) {FMA} {{
            %y = load double, ptr %p, align 8
            %r = call double @llvm.fmuladd.f64(double %x, double %y, double %c)
            ret double %r
        }}
    """)
    assert "vfmadd213sd\t(%rdi)" in assembly
    assert "vfmadd132sd\t(%rdi)" in assembly


def test_whole_subset_with_only_sse2() -> None:
    source = (
        _source()
        .replace(f"{FMA} ", "")
        .replace(f"{AVX} ", "")
        .replace(f"{SSE3} ", "")
        .replace(
            "ptr %out) {",
            'ptr %out) "target-cpu"="x86-64" '
            '"target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" {',
        )
    )
    assembly = _compile(source)
    assert "sqrtpd" in assembly and "pmullw" in assembly and "pshufd" in assembly
    assert "vfmadd" not in assembly
