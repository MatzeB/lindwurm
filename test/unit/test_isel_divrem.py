from __future__ import annotations

import ctypes
import platform
import shutil
import subprocess
from dataclasses import replace
from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_parse.parser import parse
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function
from x86.driver import context as x86_context
from x86.gen.instructions import I_DIV32r, I_DIV64r, I_IDIV32r, I_IDIV64r, I_MOV32mi
from x86.isel.lowering import lower_to_x86
from x86.policy import X86Policy, x86_policy

OPCODES = ("sdiv", "udiv", "srem", "urem")


def _plain_divisions(function: Function) -> X86Policy:
    """The function's policy with 64-bit divides left unguarded, so that a
    divisor load can fold into DIV64m and IDIV64m (doc/x86_isel.md)."""
    return replace(x86_policy(function), guard_wide_divisions=False)


def _source() -> str:
    source = ""
    for opcode in OPCODES:
        for bits in range(1, 65):
            # Wider parameters deliberately leave garbage above the LLVM width.
            truncation = (
                f"%a = trunc i64 %x to i{bits}\n%b = trunc i64 %y to i{bits}"
                if bits < 64
                else ""
            )
            lhs, rhs = ("%a", "%b") if bits < 64 else ("%x", "%y")
            source += f"""
                define i{bits} @{opcode}{bits}(i64 %x, i64 %y) {{
                    {truncation}
                    %r = {opcode} i{bits} {lhs}, {rhs}
                    ret i{bits} %r
                }}
            """
        for bits in (8, 16, 32, 64):
            source += f"""
                define i{bits} @{opcode}_divisor{bits}(i{bits} %a, ptr %p) {{
                    %b = load i{bits}, ptr %p
                    %r = {opcode} i{bits} %a, %b
                    store i{bits} %r, ptr %p
                    ret i{bits} %r
                }}
            """
        # Divisors arrive in RDX, are shared with the dividend, or start as
        # constants in RAX. Preserve live operands and comparisons across DIV.
        source += f"""
            define i64 @{opcode}_aliases(i64 %a, i64 %b, i64 %divisor) {{
                %first = {opcode} i64 %a, %divisor
                %second = {opcode} i64 %first, %b
                %x = add i64 %second, %divisor
                %r = add i64 %x, %a
                ret i64 %r
            }}
            define i64 @{opcode}_same(i64 %a) {{
                %r = {opcode} i64 %a, %a
                ret i64 %r
            }}
            define i64 @{opcode}_constant(i64 %a) {{
                %r = {opcode} i64 %a, -1
                ret i64 %r
            }}
            define i64 @{opcode}_flags(i64 %a, i64 %b, i64 %divisor) {{
                %c = icmp ult i64 %a, %b
                %r = {opcode} i64 %a, %divisor
                %selected = select i1 %c, i64 %r, i64 %b
                ret i64 %selected
            }}
            define i64 @{opcode}_guarded(i64 %a, i64 %b) {{
            entry:
                %c = icmp eq i64 %b, 0
                br i1 %c, label %zero, label %divide
            zero:
                ret i64 42
            divide:
                %r = {opcode} i64 %a, %b
                ret i64 %r
            }}
            define i64 @{opcode}_memory(ptr %p, i64 %divisor) {{
                %a = load i64, ptr %p
                %r = {opcode} i64 %a, %divisor
                store i64 %r, ptr %p
                ret i64 %r
            }}
        """
        if opcode.endswith("div"):
            source += f"""
                define i64 @{opcode}_exact(i64 %a, i64 %b) {{
                    %r = {opcode} exact i64 %a, %b
                    ret i64 %r
                }}
            """
    source += """
        define i32 @constant32(i32 %a) {
            %r = urem i32 %a, -2147483648
            ret i32 %r
        }
    """
    return source


@pytest.fixture(scope="module", params=["llparse", "llvm"])
def division_library(
    request: pytest.FixtureRequest, tmp_path_factory: pytest.TempPathFactory
) -> ctypes.CDLL:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    directory = tmp_path_factory.mktemp("isel-divrem")
    library = directory / "divrem.so"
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
            cg_function(x86_context(output, {}), function, number)
        assembly = directory / "divrem.s"
        assembly.write_text(output.getvalue(), encoding="utf-8")
        subprocess.run(
            [cc, "-shared", "-fPIC", str(assembly), "-o", str(library)],
            check=True,
            capture_output=True,
        )
    return ctypes.CDLL(str(library))


def _expected(opcode: str, a: int, b: int) -> int:
    # Python // rounds down; LLVM signed division truncates toward zero.
    quotient = abs(a) // abs(b)
    if (a < 0) != (b < 0):
        quotient = -quotient
    return a - quotient * b if opcode.endswith("rem") else quotient


@pytest.mark.parametrize("bits", range(1, 65))
@pytest.mark.parametrize("opcode", OPCODES)
def test_division(division_library: ctypes.CDLL, bits: int, opcode: str) -> None:
    fn = getattr(division_library, f"{opcode}{bits}")
    fn.argtypes, fn.restype = [ctypes.c_uint64] * 2, ctypes.c_uint64
    mask = (1 << bits) - 1
    high = 1 << (bits - 1)
    values = (0, 1, high - 1, high, high + 1, mask - 1, mask)
    for a in values:
        for b in (1, 3, high, high + 1, mask):
            a, b = a & mask, b & mask
            signed = opcode.startswith("s")
            lhs = a - (1 << bits) if signed and a & high else a
            rhs = b - (1 << bits) if signed and b & high else b
            # Zero divisors and signed MIN / -1 are undefined for both div/rem.
            if b and not (signed and lhs == -high and rhs == -1):
                # Set every unused high bit to expose missing zero-extension.
                dirty_a, dirty_b = (
                    a | (((1 << 64) - 1) ^ mask),
                    b | (((1 << 64) - 1) ^ mask),
                )
                assert fn(dirty_a, dirty_b) & mask == _expected(opcode, lhs, rhs) & mask
                # Also test high bits that do not already replicate the sign.
                assert fn(a, b) & mask == _expected(opcode, lhs, rhs) & mask


def test_u32_constant_divisor(division_library: ctypes.CDLL) -> None:
    constant32 = division_library.constant32
    constant32.argtypes, constant32.restype = [ctypes.c_uint32], ctypes.c_uint32
    assert constant32(2**32 - 1) == 2**31 - 1


@pytest.mark.parametrize("opcode", OPCODES)
def test_fixed_registers_and_control_flow(
    division_library: ctypes.CDLL, opcode: str
) -> None:
    signed = opcode.startswith("s")
    ty = ctypes.c_int64 if signed else ctypes.c_uint64
    mask = (1 << 64) - 1
    aliases = getattr(division_library, f"{opcode}_aliases")
    aliases.argtypes, aliases.restype = [ty] * 3, ty
    flags = getattr(division_library, f"{opcode}_flags")
    flags.argtypes, flags.restype = [ty] * 3, ty
    cases = [(12345, 7, 101), (100, 200, 9)]
    cases += (
        [(-12345, 7, -101), (12345, -7, -101), (-(2**63), -3, 101)]
        if signed
        else [(2**64 - 1, 2**63 + 1, 2**63)]
    )
    for a, b, c in cases:
        expected = _expected(opcode, _expected(opcode, a, c), b) + c + a
        assert aliases(a, b, c) & mask == expected & mask
        expected = _expected(opcode, a, c) if a & mask < b & mask else b
        assert flags(a, b, c) == expected
    same = getattr(division_library, f"{opcode}_same")
    same.argtypes, same.restype = [ty], ty
    assert same(-42 if signed else 2**64 - 1) == int(opcode.endswith("div"))
    constant = getattr(division_library, f"{opcode}_constant")
    constant.argtypes, constant.restype = [ty], ty
    divisor = -1 if signed else mask
    for value in (-42, 42) if signed else (mask - 1, mask):
        assert constant(value) == _expected(opcode, value, divisor)
    guarded = getattr(division_library, f"{opcode}_guarded")
    guarded.argtypes, guarded.restype = [ty] * 2, ty
    assert guarded(7, 0) == 42
    assert guarded(12345, 101) == _expected(opcode, 12345, 101)
    memory = getattr(division_library, f"{opcode}_memory")
    memory.argtypes, memory.restype = [ctypes.POINTER(ty), ty], ty
    value = ty(-12345 if signed else mask)
    expected = _expected(opcode, value.value, 101)
    assert memory(ctypes.byref(value), 101) == expected
    assert value.value == expected
    if opcode.endswith("div"):
        exact = getattr(division_library, f"{opcode}_exact")
        exact.argtypes, exact.restype = [ty] * 2, ty
        assert exact(12345 * 101, 101) == 12345
        if signed:
            assert exact(-12345 * 101, 101) == -12345


@pytest.mark.parametrize("opcode", OPCODES)
@pytest.mark.parametrize("bits", [32, 64])
@pytest.mark.parametrize("used", [False, True])
def test_divide_selected_once_and_threads_state(
    bits: int, used: bool, opcode: str
) -> None:
    result_type = f"i{bits}" if used else "void"
    result = f"i{bits} %r" if used else "void"
    module = parse(
        StringIO(f"""
        define {result_type} @state(i{bits} %a, i{bits} %b, ptr %p) {{
            %r = {opcode} i{bits} %a, %b
            store i32 42, ptr %p
            ret {result}
        }}
    """)
    )
    assert module is not None
    llvm_function = module.functions[0]
    function = lower_to_x86(llvm_function, _plain_divisions(llvm_function))
    verify = MIVerifyContext()
    check_function(verify, function)
    assert not verify.errors
    operations = function.entry().operations
    op = ((I_DIV32r, I_DIV64r), (I_IDIV32r, I_IDIV64r))[opcode.startswith("s")][
        bits == 64
    ]
    (divide,) = [operation for operation in operations if operation.name is op]
    store = next(op for op in operations if op.name is I_MOV32mi)
    assert store.operands[0].value is divide.results[0]
    assert len(divide.results) == 4  # state, quotient, remainder, clobbered EFLAGS


@pytest.mark.parametrize("opcode", OPCODES)
def test_unsupported_wide_division(opcode: str) -> None:
    module = parse(
        StringIO(f"""
        define void @wide(ptr %p) {{
            %x = load i256, ptr %p
            %r = {opcode} i256 %x, 13
            store i256 %r, ptr %p
            ret void
        }}
    """)
    )
    assert module is not None
    with pytest.raises(ValueError, match=f"wide integer operation {opcode} on i256"):
        llvm_function = module.functions[0]
        lower_to_x86(llvm_function, _plain_divisions(llvm_function))


@pytest.mark.parametrize("opcode", OPCODES)
@pytest.mark.parametrize("bits", [8, 16, 32, 64])
def test_memory_divisor_execution(
    division_library: ctypes.CDLL, opcode: str, bits: int
) -> None:
    signed = opcode.startswith("s")
    ty = getattr(ctypes, f"c_{'int' if signed else 'uint'}{bits}")
    function = getattr(division_library, f"{opcode}_divisor{bits}")
    function.argtypes, function.restype = [ty, ctypes.POINTER(ty)], ty
    for a in (-101, 101) if signed else (101, (1 << bits) - 1):
        for b in (-7, 7) if signed else (7, (1 << (bits - 1)) + 1):
            divisor = ty(b)
            expected = _expected(opcode, a, b)
            assert function(a, ctypes.byref(divisor)) == expected
            assert divisor.value == expected


@pytest.mark.parametrize("opcode", OPCODES)
@pytest.mark.parametrize("bits", [8, 16, 32, 64])
@pytest.mark.parametrize("case", ["plain", "volatile", "atomic", "store", "shared"])
def test_memory_divisor_selection(opcode: str, bits: int, case: str) -> None:
    qualifier = case + " " if case in ("volatile", "atomic") else ""
    ordering = f" monotonic, align {bits // 8}" if case == "atomic" else ""
    between = f"store i{bits} 7, ptr %p" if case == "store" else ""
    shared = f"store i{bits} %b, ptr %out" if case == "shared" else ""
    module = parse(
        StringIO(f"""
        define i{bits} @f(i{bits} %a, ptr %p, ptr %out) {{
            %b = load {qualifier}i{bits}, ptr %p{ordering}
            {between}
            %r = {opcode} i{bits} %a, %b
            {shared}
            ret i{bits} %r
        }}
    """)
    )
    assert module is not None
    function = module.functions[0]
    selected = lower_to_x86(function, _plain_divisions(function))
    verify = MIVerifyContext()
    check_function(verify, selected)
    assert not verify.errors
    prefix = "IDIV" if opcode.startswith("s") else "DIV"
    width = max(32, bits) if opcode.startswith("s") else bits
    form = "m" if case == "plain" and bits == width else "r"
    divides = [
        op
        for block in selected.blocks
        for op in block.operations
        if op.name.name.startswith(prefix)
    ]
    assert len(divides) == 1
    assert divides[0].name.name == f"{prefix}{width}{form}"
