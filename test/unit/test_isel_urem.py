from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from io import StringIO

import pytest

from cg_test import CGContext, cg_function
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from x86.instructions import I_DIV32r, I_DIV64r, I_MOV32mi
from x86.isel import x86_select_instructions


def _source() -> str:
    source = ""
    for bits in range(1, 65):
        # Wider parameters deliberately leave garbage above the LLVM width.
        truncation = (
            f"%a = trunc i64 %x to i{bits}\n%b = trunc i64 %y to i{bits}"
            if bits < 64
            else ""
        )
        lhs, rhs = ("%a", "%b") if bits < 64 else ("%x", "%y")
        source += f"""
            define i{bits} @rem{bits}(i64 %x, i64 %y) {{
                {truncation}
                %r = urem i{bits} {lhs}, {rhs}
                ret i{bits} %r
            }}
        """
    source += """
        define i64 @aliases(i64 %a, i64 %b, i64 %divisor) {
            %first = urem i64 %a, %divisor
            %second = urem i64 %first, %b
            %x = add i64 %second, %divisor
            %r = add i64 %x, %a
            ret i64 %r
        }
        define i64 @same(i64 %a) {
            %r = urem i64 %a, %a
            ret i64 %r
        }
        define i64 @constant64(i64 %a) {
            %r = urem i64 %a, -1
            ret i64 %r
        }
        define i32 @constant32(i32 %a) {
            %r = urem i32 %a, -2147483648
            ret i32 %r
        }
        define i64 @guarded(i64 %a, i64 %b) {
        entry:
            %c = icmp eq i64 %b, 0
            br i1 %c, label %zero, label %divide
        zero:
            ret i64 42
        divide:
            %r = urem i64 %a, %b
            ret i64 %r
        }
        define i64 @flags(i64 %a, i64 %b, i64 %divisor) {
            %c = icmp ult i64 %a, %b
            %r = urem i64 %a, %divisor
            %selected = select i1 %c, i64 %r, i64 %b
            ret i64 %selected
        }
        define i64 @memory(ptr %p, i64 %divisor) {
            %a = load i64, ptr %p
            %r = urem i64 %a, %divisor
            store i64 %r, ptr %p
            ret i64 %r
        }
    """
    return source


@pytest.fixture(scope="module", params=["llparse", "llvm"])
def remainder_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-urem")
    library = directory / "urem.so"
    if request.param == "llvm":
        clang = shutil.which("clang")
        if clang is None:
            pytest.skip("differential check requires clang")
        subprocess.run(
            [clang, "-shared", "-fPIC", "-O2", "-x", "ir", "-", "-o", str(library)],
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
            cg_function(CGContext(output, None, {}), function, number)
        assembly = directory / "urem.s"
        assembly.write_text(output.getvalue(), encoding="utf-8")
        subprocess.run(
            [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
            check=True,
            capture_output=True,
        )
    return ctypes.CDLL(str(library))


@pytest.mark.parametrize("bits", range(1, 65))
def test_unsigned_remainder(remainder_library: ctypes.CDLL, bits: int) -> None:
    fn = getattr(remainder_library, f"rem{bits}")
    fn.argtypes, fn.restype = [ctypes.c_uint64] * 2, ctypes.c_uint64
    mask = (1 << bits) - 1
    high = 1 << (bits - 1)
    values = (0, 1, high - 1, high, high + 1, mask - 1, mask)
    for a in values:
        for b in (1, 3, high, high + 1, mask):
            a, b = a & mask, b & mask
            if b:
                # Set every unused high bit to expose missing zero-extension.
                dirty_a, dirty_b = (
                    a | (((1 << 64) - 1) ^ mask),
                    b | (((1 << 64) - 1) ^ mask),
                )
                assert fn(dirty_a, dirty_b) & mask == a % b


def test_register_conflicts_state_and_flags(remainder_library: ctypes.CDLL) -> None:
    aliases = remainder_library.aliases
    aliases.argtypes, aliases.restype = [ctypes.c_uint64] * 3, ctypes.c_uint64
    flags = remainder_library.flags
    flags.argtypes, flags.restype = [ctypes.c_uint64] * 3, ctypes.c_uint64
    for a, b, c in ((12345, 7, 101), (2**64 - 1, 2**63 + 1, 2**63), (100, 200, 9)):
        assert aliases(a, b, c) == ((a % c) % b + c + a) % 2**64
        assert flags(a, b, c) == (a % c if a < b else b)
    same = remainder_library.same
    same.argtypes, same.restype = [ctypes.c_uint64], ctypes.c_uint64
    assert same(2**64 - 1) == 0
    constant64 = remainder_library.constant64
    constant64.argtypes, constant64.restype = [ctypes.c_uint64], ctypes.c_uint64
    assert constant64(2**64 - 1) == 0
    assert constant64(2**64 - 2) == 2**64 - 2
    constant32 = remainder_library.constant32
    constant32.argtypes, constant32.restype = [ctypes.c_uint32], ctypes.c_uint32
    assert constant32(2**32 - 1) == 2**31 - 1
    guarded = remainder_library.guarded
    guarded.argtypes, guarded.restype = [ctypes.c_uint64] * 2, ctypes.c_uint64
    assert guarded(7, 0) == 42
    assert guarded(2**64 - 1, 7) == (2**64 - 1) % 7
    memory = remainder_library.memory
    memory.argtypes = [ctypes.POINTER(ctypes.c_uint64), ctypes.c_uint64]
    memory.restype = ctypes.c_uint64
    value = ctypes.c_uint64(2**64 - 1)
    assert memory(ctypes.byref(value), 101) == (2**64 - 1) % 101
    assert value.value == (2**64 - 1) % 101


@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("used", [False, True])
def test_divide_selected_once_and_threads_state(bits: int, used: bool) -> None:
    result_type = f"i{bits}" if used else "void"
    result = f"i{bits} %r" if used else "void"
    module = parse(
        StringIO(f"""
        define {result_type} @state(i{bits} %a, i{bits} %b, ptr %p) {{
            %r = urem i{bits} %a, %b
            store i32 42, ptr %p
            ret {result}
        }}
    """)
    )
    assert module is not None
    function = x86_select_instructions(module.functions[0])
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors
    operations = function.entry().operations
    (divide,) = [op for op in operations if op.name in (I_DIV32r, I_DIV64r)]
    store = next(op for op in operations if op.name is I_MOV32mi)
    assert store.operands[0].value is divide.results[0]
    assert len(divide.results) == 4  # state, quotient, remainder, clobbered EFLAGS


def test_unsupported_wide_remainder() -> None:
    module = parse(
        StringIO("""
        define void @wide() {
            %r = urem i128 42, 13
            ret void
        }
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match="urem supports scalar integer widths"):
        x86_select_instructions(module.functions[0])
